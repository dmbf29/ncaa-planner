#!/usr/bin/env python3
"""Read the scoring plays of a recorded Twitch stream of a Dynasty game off the broadcast scoreboard (local only, no AI API)

    backend/tools/roster_video/venv/bin/python tools/scouting/scout.py streams/etothebman/2026-10-31_20-44-37.ts

Writes <stream>.scout.json (teams, scoring plays, last scoreboard reading) and a short <stream>.scout.md next to the
recording. The app's scoring summary, recording-to-game matching and highlights are built from it. How it works:

1. ffmpeg pulls one 1280x720 frame per second.
2. An accurate Apple Vision pass reads the scoreboard bar (quarter, clock, teams, score) on every other frame.
3. Each side's score is followed through the readings; a jump that holds for a few readings is a scoring play.

(It used to also read the play-call screens to log which plays a coach called; that was dropped as unused.)
"""
import collections
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import warnings

warnings.filterwarnings("ignore")

from PIL import Image  # noqa: E402

import heartbeat  # noqa: E402

BOARD_CROP = (250, 612, 1030, 685)
OVERTIME = r"(\d)?\s*(?:st|nd|rd|th)?\s*(?:OT|OVER\s?TIME)\s*(\d)?\s*\|?"

def ocr(img, level):
    from ocrmac import ocrmac
    heartbeat.beat()
    return ocrmac.OCR(img, recognition_level=level).recognize()


def extract_frames(path, out_dir):
    heartbeat.run(
        ["ffmpeg", "-nostdin", "-v", "error", "-i", path, "-vf", "fps=1,scale=1280:720:flags=lanczos", "-q:v", "3", os.path.join(out_dir, "%05d.jpg")],
        check=True, stderr=subprocess.DEVNULL,
    )
    return sorted(int(f[:-4]) for f in os.listdir(out_dir) if f.endswith(".jpg"))



def read_board(img):
    """Accurate OCR of the scoreboard bar: [{r, t, x, y, h}] with x = left edge, y = centre, in 1280x720 px."""
    x0, y0, x1, y1 = BOARD_CROP
    crop = img.crop(BOARD_CROP).resize(((x1 - x0) * 2, (y1 - y0) * 2))
    return [{"r": "board", "t": text, "x": x0 + x * (x1 - x0), "y": y0 + (1 - y - h / 2) * (y1 - y0), "h": h * (y1 - y0)}
            for text, _conf, (x, y, w, h) in ocr(crop, "accurate")]


def parse_board(items):
    b = [i for i in items if i["r"] == "board"]
    txt = " ".join(i["t"] for i in sorted(b, key=lambda i: (round(i["y"] / 8), i["x"])))
    s = {}
    m = re.search(r"(1st|2nd|3rd|4th)\s*&\s*(\d+|Goal|Inches)", txt, re.I)
    if m:
        s["down"] = int(m.group(1)[0])
        s["dist"] = m.group(2).lower()
    q = [i["t"] for i in b if re.fullmatch(r"(1st|2nd|3rd|4th)\s*\|?", i["t"].strip(), re.I) and i["x"] < 600]
    if q:
        s["qtr"] = int(q[0][0])
    # overtime prints OVERTIME in the quarter slot and has no game clock (later periods may read 2OT / OT2)
    ot = [re.fullmatch(OVERTIME, i["t"].strip(), re.I) for i in b if i["x"] < 600]
    ot = next((m for m in ot if m), None)
    if ot:
        s["qtr"] = 4 + int(ot.group(1) or ot.group(2) or 1)
    clock = [i["t"] for i in b if re.fullmatch(r"\d{1,2}:\d\d", i["t"])]
    if clock:
        s["clock"] = clock[0]
    # score digits are about 30 px tall; team records ("3 - 7") and the play clock are 10-16 px and must not count
    scores = sorted((i for i in b if re.fullmatch(r"\d{1,2}", i["t"]) and i["h"] > 22), key=lambda i: i["x"])
    # only the two score boxes: the play clock sits between them and player-card overlays (RUSH 3 / YDS 15) can
    # reach into the crop, and both would otherwise read as a score
    left = [i for i in scores if 440 < i["x"] < 565]
    right = [i for i in scores if 712 < i["x"] < 800]
    if left:
        s["left_score"] = int(left[-1]["t"])
    else:
        # Vision often reads the left team's name and score as one item ("4USC 14", "3UL MONROE 35", "MIAMI (OH] 14")
        merged = [re.search(r"[A-Za-z]\D*\s(\d{1,2})$", i["t"].strip()) for i in b if 330 < i["x"] < 500]
        merged = [m for m in merged if m]
        if merged:
            s["left_score"] = int(merged[0].group(1))
    if right:
        s["right_score"] = int(right[0]["t"])
    else:
        # ... and the right score with the team name ("14 GA SOUTHERN"); a rank starts further right, after the score box
        merged = [re.match(r"(\d{1,2})\s+\S", i["t"].strip()) for i in b if 700 < i["x"] < 785]
        merged = [m for m in merged if m]
        if merged:
            s["right_score"] = int(merged[0].group(1))
    # a real scoreboard always shows the clock, or OVERTIME in its place: digits read without either come from an overlay
    # or a replay graphic (Vision sometimes merges the clock with a neighbour, e.g. "4:55 | 21", so look for it anywhere in
    # the bar's centre)
    if "clock" not in s and not ot and not any(re.search(r"\b\d{1,2}:\d\d\b", i["t"]) for i in b if 560 < i["x"] < 680):
        s.pop("left_score", None)
        s.pop("right_score", None)
    # a ranked team prints as "22 GA SOUTHERN" (or "4USC"); the rank is dropped. Short names (LSU, USC, BYU) count too.
    def team(lo, hi):
        found = [re.sub(r"^\d{1,2}\s*", "", i["t"].strip()) for i in b if lo < i["x"] < hi]
        return next((n for n in found if re.fullmatch(r"[A-Z][A-Z .&']{2,}", n) and not re.search(r"SPORTS|SOUTHER[NM]?$|GEORG|SUN BELT|^SEC|^ACC", n) or n.startswith("GA ")), None)
    left_name = [team(350, 480)]
    right_name = [team(740, 900)]
    left_name, right_name = [n for n in left_name if n], [n for n in right_name if n]
    if left_name:
        s["left_team"] = left_name[0]
    if right_name:
        s["right_team"] = right_name[0]
    return s


def read_scoreboards(frames_dir, seconds, step=2):
    """{second: board} for every `step`th frame."""
    return {t: parse_board(read_board(Image.open(os.path.join(frames_dir, f"{t:05d}.jpg")))) for t in seconds[::step]}


def side_changes(boards, key, confirm=2):
    """[(second, old, new)] for one side's score. A reading counts once enough consecutive readings agree and the jump
    is a real scoring play: 3 (field goal, 3 readings), 6-8 (touchdown, 2), 1 or 2 within 90s of a touchdown (extra point
    / conversion, 2) or a bare 2 (safety, 8 readings). That drops single misreads (63, 88) and a stray 1 or 2. If a jump
    isn't one of those but the new score holds for 8 readings (a missed play in between), it is accepted and split into
    touchdowns and field goals (`approx`). A missing reading is skipped; the game starts 0-0 (Vision skips a lone 0)."""
    cur, changes, last_td = 0, [], None
    run, run_start = [], None
    for t in sorted(boards):
        v = boards[t].get(key)
        if v is None:
            continue
        if run and v == run[-1]:
            run.append(v)
        else:
            run, run_start = [v], t
        delta, n = v - cur, len(run)
        after_td = last_td is not None and run_start - last_td < 90
        ok = (delta == 3 and n >= 3) or (delta in (6, 7, 8) and n >= confirm) or (delta in (1, 2) and after_td and n >= confirm) or (delta == 2 and n >= 8)
        if not ok and delta > 0 and n >= 8:
            changes.append((run_start, cur, v, True))
            cur = v
            continue
        if ok:
            changes.append((run_start, cur, v, False))
            last_td = run_start if delta >= 6 else last_td
            cur = v
    return changes


def scoring_plays(boards, teams):
    left = side_changes(boards, "left_score")
    right = side_changes(boards, "right_score")
    raw = sorted([(t, 0, a, b, ap) for t, a, b, ap in left] + [(t, 1, a, b, ap) for t, a, b, ap in right])
    # fill quarter/clock from the boards (quarter carried forward, clock read at the change)
    qtr_at, q = {}, 1
    for t in sorted(boards):
        q = boards[t].get("qtr") or q
        qtr_at[t] = q
    plays = []
    for t, side, a, b, approx in raw:
        pts = b - a
        if approx:  # a jump we couldn't see play by play: split it into touchdowns (7) and field goals (3)
            n7 = next(n for n in range(pts // 7, -1, -1) if (pts - 7 * n) % 3 == 0) if any((pts - 7 * n) % 3 == 0 for n in range(pts // 7 + 1)) else pts // 7
            kinds = ["Touchdown"] * n7 + ["Field goal"] * ((pts - 7 * n7) // 3) + (["Score"] if (pts - 7 * n7) % 3 else [])
            for kind in kinds:
                p = 7 if kind == "Touchdown" else 3 if kind == "Field goal" else pts - 7 * n7 - 3 * kinds.count("Field goal")
                plays.append({"time": t, "quarter": qtr_at.get(t, 1), "clock": None, "side": side, "team": teams[side] if len(teams) == 2 else None,
                              "kind": kind, "points": p, "approx": True, "extra": "extra point" if kind == "Touchdown" else None})
            continue
        near = min((x for x in boards if x >= t and boards[x].get("clock")), default=None, key=lambda x: x - t)
        clock = boards[near]["clock"] if near is not None and near - t < 30 else None
        last = plays[-1] if plays else None
        if pts in (1, 2) and last and last["side"] == side and last["points"] == 6 and t - last["time"] < 90 and "extra" not in last:
            last["extra"] = "extra point" if pts == 1 else "2-point conversion"
            last["points"] += pts
            continue
        kind = {3: "Field goal", 2: "Safety"}.get(pts) or ("Touchdown" if pts >= 6 else "Score")
        plays.append({"time": t, "quarter": qtr_at.get(t, 1), "clock": clock, "side": side, "team": teams[side] if len(teams) == 2 else None,
                      "kind": kind, "points": pts})
    for p in plays:
        if p["kind"] == "Touchdown" and "extra" not in p:
            p["extra"] = "no extra point" if p["points"] == 6 else None
        if p["kind"] == "Touchdown" and p["points"] == 8:
            p["extra"] = "2-point conversion"
        if p["kind"] == "Touchdown" and p["points"] == 7:
            p["extra"] = "extra point"
    return plays



# Vision often reads a team's poll rank as a letter stuck to the name: 5 -> S ("SUL MONROE"), 1 -> T or I ("T LSU")
RANK_LOOKALIKES = "SITLl|BZG"


def team_name(readings):
    """The most-read name for one side, after folding "SUL MONROE" into "UL MONROE" when the bare name was also read."""
    seen = set(readings)

    def bare(n):
        rest = n[1:].lstrip()
        return rest if n[0] in RANK_LOOKALIKES and rest in seen else n

    return collections.Counter(bare(n) for n in readings).most_common(1)[0][0]


def analyze(path):
    tmp = tempfile.mkdtemp(prefix="scout_")
    try:
        seconds = extract_frames(path, tmp)
        boards = read_scoreboards(tmp, seconds)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    teams = [team_name([b[k] for b in boards.values() if k in b]) for k in ("left_team", "right_team") if any(k in b for b in boards.values())]
    if len(teams) == 2 and teams[0] == teams[1]:  # e.g. Bulls vs Bulls: the broadcast prints the same name for both
        teams = [f"{teams[0]} (left)", f"{teams[1]} (right)"]
    last = next(({"left": b["left_score"], "right": b["right_score"]} for _t, b in sorted(boards.items(), reverse=True)
                 if "left_score" in b and "right_score" in b), None)
    scoring = scoring_plays(boards, teams if len(teams) == 2 else [])
    totals = [0, 0]
    for p in scoring:
        totals[p["side"]] += p["points"]
        p["score"] = list(totals)
    return {"file": path, "duration_s": len(seconds), "teams": teams, "last_score": last, "scoring": scoring}


def markdown(r):
    teams = " vs ".join(r["teams"]) or "?"
    lines = [f"# Game tape: {teams}", "", f"`{os.path.basename(r['file'])}` - {r['duration_s'] // 60} min.", ""]
    if r.get("scoring"):
        lines += ["## Scoring summary", ""]
        for q in sorted({p["quarter"] for p in r["scoring"]}):
            lines += [f"Quarter {q}:" if q <= 4 else f"Overtime {q - 4}:", ""]
            for p in (p for p in r["scoring"] if p["quarter"] == q):
                note = f" ({p['extra']})" if p.get("extra") else ""
                lines.append(f"* {p['clock'] or '?'} {p['team'] or ('Left' if p['side'] == 0 else 'Right')} {p['kind']}{note}  [{p['score'][0]}-{p['score'][1]}]")
            lines.append("")
    return "\n".join(lines) + "\n"


def scout_file(path, force=False):
    base = os.path.splitext(path)[0]
    if os.path.exists(base + ".scout.json") and not force:
        return base + ".scout.json"
    report = analyze(path)
    with open(base + ".scout.json", "w") as f:
        json.dump(report, f, indent=2)
    with open(base + ".scout.md", "w") as f:
        f.write(markdown(report))
    return base + ".scout.json"


if __name__ == "__main__":
    print(scout_file(sys.argv[1], force="--force" in sys.argv))
