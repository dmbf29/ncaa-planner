#!/usr/bin/env python3
"""Read the player banners the game shows after a play: a strip over one side of the scoreboard with the player's name
and his game totals so far ("#0 KEVIN BOJORQUEZ  CATCH 2  YDS 30", "JAMESON MEVIS  YDS 227  TDS 2  INTS 0",
"MATT HILL  TACKLE 5"). Not every play gets one (touchdowns get the celebration instead), but the totals are running
totals, so they can be compared across the game (Highlights::PlayerCredits does that).

    backend/tools/roster_video/venv/bin/python tools/scouting/banners.py streams/etothebman/2026-12-08_09-55-39.ts

Needs the recording's .plays.json. For every scrimmage play, frames from its end to the next snap (at most WINDOW
seconds) are read with Apple Vision; writes <recording>.banners.json:

    {"banners": [{"play": 31, "t": 565.0, "side": "R", "team_text": "ALABAMA FOOTBALL", "name": "KEVIN BOJORQUEZ",
                  "stats": {"CATCH": 2, "YDS": 30}, "reads": 4}, ...]}
"""
import collections
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from multiprocessing import Pool

from PIL import Image

STRIP_Y, STRIP_H = 592, 92  # the scoreboard row, where the banner sits (1280x720)
WINDOW = 9  # seconds after a play's end to look for its banner
FPS = 2
LABELS = {"RUSH", "CATCH", "YDS", "TDS", "TD", "INTS", "INT", "TACKLE", "TACKLES", "SACK", "SACKS", "COMP", "ATT", "CMP",
          "REC", "CAR", "PCT", "FGM", "FGA", "XP", "LONG", "AVG", "FF", "PD", "TFL", "RET", "PUNTS"}
NOT_NAMES = {"FOOTBALL", "SOUTHERN", "ALABAMA", "SPORTS", "GOAL", "EA", "1ST", "2ND", "3RD", "4TH"}


def ocr(path):
    from ocrmac import ocrmac
    img = Image.open(path)
    img = img.resize((img.width * 2, img.height * 2))
    w, h = img.size
    out = []
    for text, _conf, (x, y, bw, bh) in ocrmac.OCR(img, recognition_level="accurate").recognize():
        out.append((text.strip(), (x + bw / 2) * w / 2, (1 - (y + bh / 2)) * h / 2 + STRIP_Y))
    return out


def clean_name(text):
    """'[8 MATT HILL' -> 'MATT HILL', 'DEE SEARCY 47' -> 'DEE SEARCY', '• JAMESON MEVIS' -> 'JAMESON MEVIS'."""
    words = re.findall(r"[A-Za-z][A-Za-z.'\-]*", text)
    words = [w for w in words if w.upper() == w]  # the banner is all caps; stray lowercase is noise
    # leading jersey-number misreads ("IE", "El", "LE", "I8") are 1-2 letters before a real first name
    while len(words) > 2 and len(words[0]) <= 2:
        words = words[1:]
    while len(words) > 2 and len(words[-1]) <= 2:
        words = words[:-1]
    name = " ".join(words)
    if len(words) < 2 or any(w in NOT_NAMES for w in words) or any(w in LABELS for w in words):
        return None
    return name


def parse(items):
    """The banner in one frame's OCR items, or None."""
    labels = [(t.upper(), x, y) for t, x, y in items if t.upper().strip("_ .") in LABELS]
    if not labels:
        return None
    labels = [(t.strip("_ ."), x, y) for t, x, y in labels]
    stats = {}
    for label, lx, ly in labels:
        below = [(abs(x - lx), t) for t, x, y in items if re.fullmatch(r"\d{1,4}", t) and 8 < y - ly < 35 and abs(x - lx) < 30]
        if below:
            stats[label] = int(min(below)[1])
        elif label in ("TDS", "INTS"):
            stats[label] = 0  # Vision skips a lone 0 under its label
    if not stats:
        return None
    side = "R" if sum(x for _l, x, _y in labels) / len(labels) > 640 else "L"
    names = []
    for t, x, y in items:
        if y > 625 or (x > 640) != (side == "R"):
            continue
        name = clean_name(t)
        if name:
            names.append(name)
    team = next((t.upper() for t, x, y in items if "FOOTBALL" in t.upper() and (x > 640) == (side == "R")), None)
    if not names:
        return None
    return {"side": side, "name": names[0], "stats": stats, "team_text": team}


def read_play(job):
    path, n, start, length = job
    tmp = tempfile.mkdtemp()
    try:
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-ss", str(start), "-i", path, "-t", str(length),
                        "-vf", f"fps={FPS},crop=1280:{STRIP_H}:0:{STRIP_Y}", f"{tmp}/%03d.png"], check=True)
        reads = []
        for i, frame in enumerate(sorted(glob.glob(f"{tmp}/*.png"))):
            banner = parse(ocr(frame))
            if banner:
                banner["t"] = round(start + i / FPS, 1)
                reads.append(banner)
        return n, reads
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def merge(n, reads):
    """One banner per player shown after a play: the most common name and, per stat, the most common value."""
    out = []
    by_side = collections.defaultdict(list)
    for r in reads:
        by_side[r["side"]].append(r)
    for side, rs in by_side.items():
        name, count = collections.Counter(r["name"] for r in rs).most_common(1)[0]
        mine = [r for r in rs if r["name"] == name] or rs
        stats = {}
        for key in {k for r in mine for k in r["stats"]}:
            value, votes = collections.Counter(r["stats"][key] for r in mine if key in r["stats"]).most_common(1)[0]
            if votes >= 2 or len(mine) == 1:
                stats[key] = value
        team = collections.Counter(r["team_text"] for r in mine if r["team_text"]).most_common(1)
        out.append({"play": n, "t": mine[0]["t"], "side": side, "team_text": team[0][0] if team else None,
                    "name": name, "stats": stats, "reads": count})
    return out


def banners_file(path):
    base = path[:-3] if path.endswith(".ts") else path
    log = json.load(open(base + ".plays.json"))
    plays = log["plays"]
    jobs = []
    for i, p in enumerate(plays):
        if p["kind"] != "scrimmage":
            continue
        nxt = next((q["snap"] for q in plays[i + 1:] if q["snap"] > p["end"]), p["end"] + WINDOW)
        length = max(min(nxt - p["end"], WINDOW), 1)
        jobs.append((base + ".ts", p["n"], p["end"], length))
    banners = []
    with Pool(max(os.cpu_count() - 2, 2)) as pool:
        for n, reads in sorted(pool.imap_unordered(read_play, jobs)):
            if reads:
                banners += merge(n, reads)
    with open(base + ".banners.json", "w") as fh:
        json.dump({"banners": banners}, fh, indent=1)
    return base + ".banners.json", banners


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        out, banners = banners_file(arg)
        print(out, len(banners), "banners")
        for b in banners:
            print(f"  play {b['play']:>3} {b['t']:>7} {b['side']} {b['name']:<22} {b['stats']} {b['team_text']}")
