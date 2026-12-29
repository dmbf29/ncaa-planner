#!/usr/bin/env python3
"""Turn a game tape (game_tape.py) into a play-by-play log: every snap, timestamped, with the situation before it and
what happened. Highlights, the scoring summary and turnovers are picked from this log.

    backend/tools/roster_video/venv/bin/python tools/scouting/plays.py streams/douglascribs/2026-12-07_18-02-28.ts

Writes <recording>.plays.json. How a play is found, all from the scoreboard:

* The play clock counts down once a second before the snap, stops at the snap and resets (to 40 or 25, or "--" after a
  score) when the play is over. A value that should have ticked but holds is a snap; the snap happened during the second
  that value first showed. The play ends at the first reading that isn't that value, or where the scoreboard is covered
  by a banner (TOUCHDOWN).
* The situation before a snap (quarter, clock, down & distance, ball spot, scores) is the majority of the readings in the
  seconds before it. The ball spot ("12▲") sits on the side of the team that has the ball, and its arrow says which half
  of the field the ball is in (▲ = the opponent's half), so yards to the goal = 12 there, 100 - 12 for "12▼".
* What happened is read from the next play's situation: who has the ball, where, which down, and the score.

Kick-offs and extra points show KICKOFF / PAT in the down slot. Everything is in seconds from the start of the recording.
"""
import collections
import gzip
import json
import os
import re
import sys

FPS = 2
UP = set("^A4▲")
DOWN = set("vVY7▼T")
LABELS = (
    ("KICKOFF", re.compile(r"KICK\s?OF|CKOFF", re.I)),
    ("PAT GOOD", re.compile(r"PAT\s?GOOD", re.I)),
    ("NO GOOD", re.compile(r"NO\s?GOOD|PAT\s?(FAIL|MISS)", re.I)),
    ("2PT", re.compile(r"2.?PT|TWO.?POINT", re.I)),
    ("PAT", re.compile(r"^\s*PAT\s*$", re.I)),
    ("TOUCHDOWN", re.compile(r"TOUCH|CHDOWN|ICHD|UCHD", re.I)),
    ("FIELD GOAL", re.compile(r"FIELD\s?GOAL|FG\s?GOOD", re.I)),
    ("FUMBLE", re.compile(r"F[U0]MB", re.I)),
    ("INTERCEPTION", re.compile(r"INTERCEP", re.I)),
    ("SACK", re.compile(r"\bSACK", re.I)),
    ("SAFETY", re.compile(r"SAFETY", re.I)),
    ("TURNOVER", re.compile(r"TURNOVER|ON DOWNS", re.I)),
    ("FIRST DOWN", re.compile(r"FIRST\s?DOWN", re.I)),
    ("PENALTY", re.compile(r"FLAG|PENALTY", re.I)),
    ("TIMEOUT", re.compile(r"TIME\s?OUT", re.I)),
    ("HALFTIME", re.compile(r"HALF\s?TIME|END OF", re.I)),
    ("FINAL", re.compile(r"\bFINAL\b", re.I)),
    ("TWO MINUTE", re.compile(r"TWO.?MIN", re.I)),
)
DOWN_DIST = re.compile(r"\b([1-4I])\s?(?:st|nd|rd|th|s|n|r)\w*\s*&\s*(\d{1,2}|Goal|GL|Inches|In)", re.I)
QUARTER = re.compile(r"^\s*([1-4I])\s?(st|nd|rd|th)\s*\|?\s*$", re.I)
# Overtime prints OVERTIME in the quarter slot, with no game clock beside it (seen 2026-12-12; later periods may number it,
# so "2OT" / "OT2" count too). Quarter 5 is the first overtime period.
OVERTIME = re.compile(r"^\s*(\d)?\s*(?:st|nd|rd|th)?\s*(?:OT|OVER\s?TIME)\s*(\d)?\s*\|?\s*$", re.I)
RESULT_LABELS = {"TOUCHDOWN", "FUMBLE", "INTERCEPTION", "SAFETY"}  # shown only when a play happened
# Vision often reads the clock's 0 as a letter O ("O:15", Latin or Cyrillic) and a blurry 2 as "₴" ("₴:57")
CLOCK = re.compile(r"([\dOoОо₴]{1,2})[:.]([\dOoОо₴]{2})")
CLOCK_GLYPHS = str.maketrans("OoОо₴", "00002")
SPOT = re.compile(r"^([^\d\s]?)\s*(\d{1,2})\s*([^\d\s]?)$")
MAX_PLAY = 20  # seconds a play clock may hold before it's a timeout, injury or review rather than a play
CONTEXT = 8  # seconds before a snap the situation is read from
GAP_LOOKBACK = 60  # seconds a snap may look back across a board-less gap (pause, timeout) for the countdown before it
# The board's ball marker jumps to the other team at the kick on a punt (2-4 s after the snap in ~290 of them), but only at
# the catch on an interception. Checked on video and box scores 2026-12-29: 8 of the 9 4th-down "punts" that flipped at 4.5 s
# or later were passes or runs (one real punt did too): a pick when it flipped mid-play, a stop on downs at the whistle.
LATE_FLIP = 4.5
ONSIDE_SPOT = 40  # a kicking team that has the ball further than this from the goal may have recovered its own onside kick
# An onside kick shows only KICKOFF too, but it's over at once and the next snap is near midfield: 1.5-5 s from the ball
# marker moving to the end, with the receiving team 36-49 yards from the goal (17 of ~620 kick-offs, the 5 with video all
# onside, 2026-12-29). A normal return that reaches midfield takes 9 s or more.
ONSIDE_HOLD = 5
ONSIDE_YTG = (35, 55)
KICKOFF_NEXT = 90  # seconds: a snap later than this after a kick-off may not be the first one, so it doesn't say who got the ball
PUNT_HOLD = 8  # seconds: a punt holds the play clock 7.5-10.5 s (flight and return); a 4th-down run or pass 3.5-7 s


# --- reading one frame -------------------------------------------------------------------------------------------------

def read_frame(f):
    """The scoreboard fields in one tape frame."""
    s = {"t": f["t"], "score": f.get("s") or [None, None]}
    for text, x, y, _h in f.get("c", []):
        text = text.strip()
        if y < 631:  # top row: the ball spot either side of the EA SPORTS logo
            if "SPORT" in text.upper():
                s["board"] = True
                continue
            spot = read_spot(text)
            if spot:
                s["spot"], s["arrow"] = spot
                s["side"] = "L" if x < 640 else "R"
        elif y < 651:  # quarter, game clock, play clock
            q = QUARTER.match(text)
            if q and x < 600:
                s["qtr"] = 1 if q.group(1) in "1Ii" else int(q.group(1))
                continue
            ot = OVERTIME.match(text)
            if ot and x < 600:
                s["qtr"] = 4 + int(ot.group(1) or ot.group(2) or 1)
                continue
            c = CLOCK.search(text)
            if c and 590 < x < 680:
                s["clock"] = int(c.group(1).translate(CLOCK_GLYPHS)) * 60 + int(c.group(2).translate(CLOCK_GLYPHS))
                s["board"] = True
                # Vision sometimes reads the play clock into the same item: "2:52 11", "2:54 | 15"
                rest = re.fullmatch(r"[\s|]+(\d{1,2})\s*", text[c.end():])
                if rest and int(rest.group(1)) <= 40:
                    s["pc"] = int(rest.group(1))
                continue
            if x >= 672:
                text = text.replace("₴", "2").lstrip("| ")
                if re.fullmatch(r"\d{1,2}", text) and int(text) <= 40:
                    s["pc"] = int(text)
                elif re.fullmatch(r"[-–—_\s]+", text):
                    s["pc"] = "-"
        else:  # the down & distance slot, which also carries the event labels
            dd = DOWN_DIST.search(text)
            if dd:
                s["down"] = 1 if dd.group(1) in "1Ii" else int(dd.group(1))
                d = dd.group(2).lower()
                s["dist"] = "goal" if d in ("goal", "gl") else "inches" if d.startswith("in") else int(d)
                continue
            for name, pattern in LABELS:
                if pattern.search(text):
                    s.setdefault("labels", []).append(name)
                    break
    shapes = f.get("a") or [None, None]
    if "side" in s:  # the arrow read from its shape beats Vision's guess at the glyph
        shape = shapes[0 if s["side"] == "L" else 1]
        if shape:
            s["arrow"] = shape
    elif s.get("board") and (shapes[0] is None) != (shapes[1] is None):
        # Vision missed the yard line (common on low-bitrate streams), but only one side has an arrow: that's the ball
        s["side"] = "L" if shapes[0] else "R"
        s["arrow"] = shapes[0] or shapes[1]
    return s


def read_spot(text):
    """(yard line, arrow) from "12 ▲" / "▼25" / "50", arrow "up" (opponent's half), "down" or None."""
    text = text.replace("₴", "2")  # Vision's reading of a blurry 2
    m = SPOT.match(text)
    if not m:
        # an arrow read as a digit, after the yard line ("124" for "12▲", "127" for "12▼") or before it ("4 49", "449")
        after = re.fullmatch(r"(\d{1,2})\s*([47])", text)
        before = re.fullmatch(r"([47])\s*(\d{1,2})", text)
        if after and 1 <= int(after.group(1)) <= 50:
            return int(after.group(1)), "up" if after.group(2) == "4" else "down"
        if before and 1 <= int(before.group(2)) <= 50:
            return int(before.group(2)), "up" if before.group(1) == "4" else "down"
        return None
    n = int(m.group(2))
    if not 1 <= n <= 50:
        return None
    marks = set(m.group(1) + m.group(3))
    arrow = "up" if marks & UP else "down" if marks & DOWN else None
    return n, arrow


# --- finding the snaps -------------------------------------------------------------------------------------------------

def down_state(frames, lo, hi):
    """The majority (down, dist, side) read in frames[lo:hi], or None."""
    reads = [(f.get("down"), f.get("dist"), f.get("side")) for f in frames[max(lo, 0):hi] if f.get("down") and f.get("side")]
    return majority(reads)


def snaps(frames):
    """[(snap_time, end_time, end_reason)] from the play clock.

    Before the snap the clock counts down once a second; at the snap it holds. A hold is a play when it ends in a reset
    (40, 25, "--"), when a banner covers the board, or when the down & distance or the team with the ball changes while
    it holds (after a punt the clock can sit on 25 and simply stay there for the other team's first down). A hold that
    just counts on (v - 1 ... v - 3) with the same down & distance afterwards was a pause: the cut-scene after a whistle,
    or a timeout called before the snap."""
    out = []
    i, n, floor = 0, len(frames), 0
    while i < n:
        f = frames[i]
        v = f.get("pc")
        if not isinstance(v, int):
            i += 1
            continue
        # where did this value start, and did the clock reach it by counting down? (never back into the last play)
        start = i
        while start > floor and frames[start - 1].get("pc") == v:
            start -= 1
        prev = next((frames[k].get("pc") for k in range(start - 1, max(start - 3 * FPS - 1, -1), -1) if frames[k].get("pc") is not None), None)
        counted = prev in (v + 1, v + 2)  # v + 2 when the read of v + 1 was lost
        if prev is None:
            # the board was gone right before (a pause or timeout screen mid-countdown) and came back already frozen: the
            # clock counted down to v before the gap if the last reading before it was v (or one above) on the same down &
            # distance. (After a score banner the board also comes back frozen, but on PAT: no down, so it doesn't count.)
            k = start - 1
            while k > floor and start - k <= GAP_LOOKBACK * FPS and frames[k].get("pc") is None and not frames[k].get("board"):
                k -= 1
            same_down = frames[k].get("down") is not None and all(frames[k].get(key) == frames[start].get(key) for key in ("down", "dist", "side"))
            counted = k >= floor and start - k > 3 * FPS and frames[k].get("pc") in (v, v + 1, v + 2) and same_down
        # how long does it hold (unreadable frames in between don't break it)
        j, last_seen = i, i
        while j + 1 < n and frames[j + 1].get("pc") in (v, None):
            j += 1
            if frames[j].get("pc") == v:
                last_seen = j
            if frames[j].get("pc") is None and j - last_seen > 2 * FPS:  # board gone for a while (a banner): the play is over
                break
        held = (last_seen - start + 1) / FPS
        if counted and held >= 1.5 and v > 0:
            snap = frames[start]["t"] + 0.5
            pre = down_state(frames, start - 1 * FPS, start + 1)  # as shown right at the hold, not the play before it
            # end: the first frame after the snap that isn't the frozen value (a reset, "--", the board gone) or that
            # already shows the next down
            k = start + 1
            while k < n and frames[k].get("pc") == v and not changed(pre, frames[k]):
                k += 1
            gone = k < n and frames[k].get("pc") is None
            end = frames[k]["t"] if k < n else frames[-1]["t"]
            if gone:  # a banner: the play is over when the board went, unless it comes back still frozen (a flicker)
                back = next((m for m in range(k, min(k + 3 * FPS, n)) if frames[m].get("pc") is not None), None)
                if back is not None and frames[back].get("pc") == v and not changed(pre, frames[back]):
                    k = back
                    while k < n and frames[k].get("pc") in (v, None) and not changed(pre, frames[k]):
                        k += 1
                    end = frames[min(k, n - 1)]["t"]
                    gone = False
            after = frames[k].get("pc") if k < n else None
            # a hold that shows a play's result (FUMBLE, TOUCHDOWN, ...) was a play, even when the clock then reads like it
            # counted on (28 held, then reset to 25 as the game ended on a fumble in overtime, with no next down to compare)
            result_shown = any(RESULT_LABELS & set(frames[m].get("labels", [])) for m in range(start, min(k + 1, n)))
            # or the score changes right after it: a touchdown banner can cover the board a frame after the clock ticked
            # once (31 held, "30", banner), which otherwise reads like a pause
            result_shown = result_shown or (pre is not None and scored_after(frames, start, k))
            counted_on = not result_shown and isinstance(after, int) and v - 3 <= after < v
            if counted_on:
                post = next((down_state(frames, m, m + 2 * FPS) for m in range(k, min(k + 20 * FPS, n)) if frames[m].get("down")), None)
                counted_on = post is None or pre is None or post == pre
            reason = "banner" if gone else "paused" if counted_on else "reset"
            if reason != "paused":
                out.append((snap, end, reason))
                i = floor = max(k, i + 1)
                continue
        i = j + 1
    return out


SCORE_WINDOW = 10  # seconds after a hold in which a touchdown on the scoreboard means it was a play


def scored_after(frames, start, k):
    """True when a touchdown banner covered the board right after the hold (within 1.5 s of frame k) and the score then
    went up by 6, read twice in a row within SCORE_WINDOW seconds (two reads, so one misread digit doesn't count). The
    banner has to follow at once: a pause just before a scoring play is followed by that play, not by the banner."""
    def full(f):
        return all(isinstance(x, int) for x in f.get("score") or [None])
    if not any(not frames[m].get("board") for m in range(k, min(k + 3 * FPS + 1, len(frames)))):
        return False
    before = next((tuple(frames[m]["score"]) for m in range(start, max(start - 4 * FPS, -1), -1) if full(frames[m])), None)
    if before is None:
        return False
    reads = [tuple(f["score"]) for f in frames[k:k + SCORE_WINDOW * FPS] if full(f)]
    return any(a == b and sum(a) - sum(before) == 6 for a, b in zip(reads, reads[1:]))


def changed(pre, frame):
    """True when a frame shows a different down & distance than before the snap. (The team with the ball changes mid-play
    on a punt, at the kick, so that alone doesn't end it.)"""
    if not pre or not frame.get("down"):
        return False
    return (frame["down"], frame.get("dist")) != pre[:2]


def kickoffs(frames):
    """[(kick_time, end_time, kicking_side)] from the KICKOFF label, which a kick-off shows in the down slot instead of a
    play clock. The ball spot moves to the receiving team's side the moment the ball is kicked; the label gives way to
    the receiving team's 1st & 10 when the return is over. Without a readable side change, the kick is a few seconds
    before the game clock starts (it starts when the returner touches the ball)."""
    out = []
    i, n = 0, len(frames)
    while i < n:
        if "KICKOFF" not in frames[i].get("labels", []):
            i += 1
            continue
        start = j = i
        while j + 1 < n and ("KICKOFF" in frames[j + 1].get("labels", []) or (frames[j + 1].get("down") is None and j + 1 - start < 120 * FPS
                                                                                and any("KICKOFF" in frames[m].get("labels", []) for m in range(j + 1, min(j + 1 + 3 * FPS, n))))):
            j += 1
        run = frames[start:j + 1]
        if len(run) < 2:
            i = j + 1
            continue
        sides = [f.get("side") for f in run]
        kicker = majority(sides[: max(2, len(sides) // 4)])
        kick = next((run[m]["t"] for m in range(len(run) - 1) if kicker and sides[m] not in (None, kicker) and sides[m + 1] not in (None, kicker)), None)
        if kick is None:
            clocks = [(f["t"], f.get("clock")) for f in run if f.get("clock") is not None]
            moved = next((t for (t, c), (_t0, c0) in zip(clocks[1:], clocks) if c < c0), None)
            kick = max(run[0]["t"], moved - 3.5) if moved is not None else None
        end = next((f["t"] for f in frames[j + 1:j + 1 + 10 * FPS] if f.get("down")), frames[min(j + 1, n - 1)]["t"])
        if kick is not None:
            out.append((kick, end, kicker))
        i = j + 1
    return out


# --- the situation around a snap ---------------------------------------------------------------------------------------

def majority(values):
    values = [v for v in values if v is not None]
    return collections.Counter(values).most_common(1)[0][0] if values else None


def situation(frames, t0, t1):
    """The majority reading of each field between t0 and t1."""
    window = [f for f in frames if t0 <= f["t"] < t1]
    s = {}
    for key in ("qtr", "clock", "down", "dist", "side"):
        s[key] = majority([f.get(key) for f in window])
    side = s["side"]
    spots = [(f.get("spot"), f.get("arrow")) for f in window if f.get("side") == side and f.get("spot")]
    s["spot"] = majority([sp for sp, _a in spots])
    s["arrow"] = majority([a for sp, a in spots if sp == s["spot"]])
    s["score"] = [majority([f["score"][k] for f in window]) for k in (0, 1)]
    s["labels"] = sorted({label for f in window for label in f.get("labels", [])})
    # the clock read latest is the one at the snap
    clocks = [f.get("clock") for f in window if f.get("clock") is not None]
    if clocks:
        s["clock"] = clocks[-1]
    return s


def goal_spot(spot):
    """Goal to go is inside the 10, so a two-digit spot there is a one-digit yard line with its ▲ read as a 4, in front
    ("▲3" as "43") or behind ("1▲" as "14"). Seen across 2029's recordings: 43, 45, 47, 49, 14, 34, 24."""
    if spot <= 10:
        return spot
    tens, ones = divmod(spot, 10)
    if tens == 4 and ones:
        return ones
    if ones == 4 and tens:
        return tens
    return spot


def yards_to_goal(s):
    if s.get("spot") is None:
        return None
    if s["spot"] == 50:
        return 50
    if s.get("dist") == "goal":
        # goal to go is always in the opponent's half, whatever the arrow looked like
        return goal_spot(s["spot"])
    if s.get("arrow") is None:
        return None
    return s["spot"] if s["arrow"] == "up" else 100 - s["spot"]


def score_track(frames):
    """Per side, a cleaned score timeline: [(time, score)] keeping a value once it holds for 3 readings and never going down.
    Only frames where the scoreboard itself is up count: a banner across the bar ("GEORGIA SOUTHERN") can put a letter
    in the score box that reads as a 6."""
    out = []
    for k in (0, 1):
        cur, track, run, run_start = 0, [(0.0, 0)], [], None
        for f in frames:
            v = f["score"][k] if f.get("board") else None
            if v is None:
                continue
            if run and v == run[-1]:
                run.append(v)
            else:
                run, run_start = [v], f["t"]
            if v != cur and len(run) >= 3 and v > cur and v - cur <= 9:
                cur = v
                track.append((run_start, v))
            elif v != cur and len(run) >= 12 and v > cur:  # a bigger jump that holds (a missed play): accept it
                cur = v
                track.append((run_start, v))
        out.append(track)
    return out


def score_at(track, t):
    v = 0
    for when, score in track:
        if when <= t:
            v = score
    return v


# --- the log -----------------------------------------------------------------------------------------------------------

def build(tape):
    frames = [read_frame(f) for f in tape["frames"]]
    tracks = score_track(frames)
    found = snaps(frames)
    kicks = kickoffs(frames)
    # a kick-off's own play clock never runs, so a snap found inside one is noise
    found = [x for x in found if not any(k - 2 <= x[0] <= e for k, e, _s in kicks)]
    events = sorted([(snap, end, reason, None) for snap, end, reason in found] + [(k, e, "kickoff", side) for k, e, side in kicks])
    plays = []
    prev_end = 0
    for snap, end, reason, kicker in events:
        before = situation(frames, max(snap - CONTEXT, prev_end + 1), snap)
        prev_end = end
        held = end - snap
        if reason == "kickoff":
            before.update(down=None, dist=None, side=kicker, labels=sorted(set(before["labels"]) | {"KICKOFF"}))
        plays.append({"snap": snap, "end": end, "end_reason": reason, "held": held, **before,
                      "ytg": yards_to_goal(before), "score_before": [score_at(tr, snap) for tr in tracks]})

    fix_arrows(plays)
    plays = drop_repeats(plays)
    # a hold the board said nothing about (no down, no team, no label, gone at once) is noise between two real plays;
    # left in, it hides the next play from the one before it (a punt then can't be told from a turnover on downs)
    plays = [p for p in plays if not (p.get("down") is None and not p.get("side") and not p.get("labels") and p["held"] < 1)]

    # what happened: the next play's situation, labels and score changes in between
    for k, p in enumerate(plays):
        nxt = plays[k + 1] if k + 1 < len(plays) else None
        until = nxt["snap"] if nxt else frames[-1]["t"]
        # the stream cut out before the next snap: what came of this play was never recorded
        gap = next((g for g in tape.get("gaps", []) if p["snap"] <= g < until), None)
        if gap is not None:
            nxt, until = None, gap
        p["after_labels"] = sorted({lb for f in frames if p["snap"] <= f["t"] < until for lb in f.get("labels", [])})
        p["score_after"] = [score_at(tr, until - 0.5) for tr in tracks]
        p["flip"] = flip_time(frames, p)
        p["next"] = {key: nxt.get(key) for key in ("snap", "side", "down", "dist", "ytg", "spot", "labels")} if nxt else None
        if not nxt and {"FUMBLE", "INTERCEPTION"} & set(p["after_labels"]):
            # the game's last play (an overtime fumble) has no next snap to say who has the ball: the board's ball spot
            # right after the play does
            side = majority([f.get("side") for f in frames if p["end"] <= f["t"] < p["end"] + 5 and f.get("board")])
            p["next"] = {"side": side} if side else None
    for p in plays:
        classify(p)
    plays = [p for p in plays if p["kind"] != "none"]
    fill_quarters(plays)
    for n, p in enumerate(plays, 1):
        p["n"] = n
    teams = team_names(tape["frames"])
    return {"file": tape["file"], "fps": tape["fps"], "duration_s": tape["duration_s"], "teams": teams,
            "score_timeline": [[[t, v] for t, v in tr] for tr in tracks], "plays": [public(p) for p in plays]}


def flip_time(frames, p):
    """Seconds from the snap until the ball marker is on the other team's side (two readings in a row), or None."""
    if not p.get("side"):
        return None
    seen = [f for f in frames if p["snap"] <= f["t"] < p["end"] + 4 and f.get("side")]
    return next((a["t"] - p["snap"] for a, b in zip(seen, seen[1:]) if p["side"] not in (a["side"], b["side"])), None)


def fill_quarters(plays):
    """A play whose quarter wasn't read gets the one around it: the previous play's, or the next play's when the clock
    went back up in between (a new quarter started)."""
    for k, p in enumerate(plays):
        if p.get("qtr") is not None:
            continue
        prev = next((q for q in reversed(plays[:k]) if q.get("qtr") is not None), None)
        nxt = next((q for q in plays[k + 1:] if q.get("qtr") is not None), None)
        if prev and nxt and nxt["qtr"] > prev["qtr"] and p.get("clock") is not None and prev.get("clock") is not None \
                and p["clock"] > prev["clock"]:
            p["qtr"] = nxt["qtr"]
        elif prev or nxt:
            p["qtr"] = (prev or nxt)["qtr"]


FLIP_COST = 8  # what it costs to overrule the arrow as read


def fix_arrows(plays):
    """A misread arrow puts the ball on the wrong half (own 25 read as the opponent's 25), often on the first snap after a
    kick-off, before there's an earlier spot to compare with. Each possession (one team's run of snaps) is solved as a
    whole: every spot is either its yard line or 100 minus it, and the down & distance say how far the ball should have
    moved (3rd & 7 then 4th & 2 is 5 yards; a first down is at least the distance), so the reading of the whole possession
    that agrees best with the downs wins, at FLIP_COST a play for overruling an arrow. Goal to go is never flipped."""
    run = []
    for p in plays + [None]:
        scrimmage = p is not None and p.get("down") is not None and p.get("spot") is not None
        if run and (not scrimmage or p["side"] != run[-1]["side"]):
            _fix_possession(run)
            run = []
        if scrimmage:
            run.append(p)


def _options(p):
    if p["spot"] == 50 or p.get("dist") == "goal":
        return [p["ytg"] if p.get("ytg") is not None else p["spot"]]
    return sorted({p["spot"], 100 - p["spot"]})


def _move_cost(p, q, a, b):
    """How badly a gain of a - b fits p's down & distance and the next snap's (q)."""
    gain = a - b
    dist, next_dist = _yards(p.get("dist")), _yards(q.get("dist"))
    if q["down"] == 1:
        return 2 * max(0, (dist or 1) - gain) if p.get("dist") != "goal" else 0
    if q["down"] == p["down"] + 1 and dist is not None and next_dist is not None:
        return 2 * abs(gain - (dist - next_dist))
    return abs(gain) / 5


def _yards(dist):
    return dist if isinstance(dist, int) else 0.5 if dist == "inches" else None


def _fix_possession(run):
    # Viterbi over the two readings of each spot
    best = [{y: (0 if p.get("ytg") in (None, y) else FLIP_COST, [y]) for y in _options(p)} for p in run[:1]]
    for p, q in zip(run, run[1:]):
        layer = {}
        for b in _options(q):
            node = 0 if q.get("ytg") in (None, b) else FLIP_COST
            layer[b] = min(((cost + _move_cost(p, q, a, b) + node, path + [b]) for a, (cost, path) in best[-1].items()),
                           key=lambda option: option[0])
        best.append(layer)
    _, path = min(best[-1].values(), key=lambda option: option[0])
    for p, y in zip(run, path):
        if p.get("ytg") != y:
            p["ytg"] = y
            p["arrow_fixed"] = True


def drop_repeats(plays):
    """A down that is played again (same team, down and distance, ball within a couple of yards) didn't count: a short
    hold of the clock, offsetting penalties, or a timeout called as the ball was snapped."""
    out = []
    for k, p in enumerate(plays):
        nxt = plays[k + 1] if k + 1 < len(plays) else None
        same = (nxt and p.get("down") and all(p.get(key) == nxt.get(key) for key in ("side", "down", "dist"))
                and p["score_before"] == nxt["score_before"])
        if same and p["down"] == 1 and p.get("dist") == 10:  # 1st & 10 twice is also a 10+ yard gain: only the same spot repeats
            same = p.get("spot") is None or nxt.get("spot") is None or abs(p["spot"] - nxt["spot"]) <= 2
        if same:
            continue
        out.append(p)
    return out


def replayed(p, nxt):
    """The next snap is the same down at a different distance (a penalty), rather than the next down or a new first down."""
    if nxt.get("down") != p.get("down") or nxt.get("dist") == p.get("dist"):
        return False
    if p["down"] == 1:  # 1st & 10 again (or & goal) after a gain is a new first down; 1st & 15 / 1st & 5 is a penalty
        return nxt.get("dist") not in (10, "goal")
    return True


def classify(p):
    """kind: kickoff / pat / scrimmage / none, and for scrimmage plays a result."""
    labels = set(p["labels"])
    nxt = p["next"] or {}
    gained = [a - b for a, b in zip(p["score_after"], p["score_before"])]
    side_idx = {"L": 0, "R": 1}.get(p["side"])
    p["points"] = gained
    if p["held"] > MAX_PLAY and gained == [0, 0]:
        p["kind"] = "none"  # a timeout, injury or review: the clock held without a play
        return
    if "KICKOFF" in labels and p.get("down") is None:
        p["kind"] = "kickoff"
        # the kicking team (p["side"]) scored on it, or has the ball deep in the other half: the returner lost it
        kept = nxt.get("side") == p["side"] and nxt.get("down") and nxt["snap"] - p["snap"] <= KICKOFF_NEXT \
            and nxt.get("ytg") is not None and nxt["ytg"] <= ONSIDE_SPOT and gained == [0, 0]
        if side_idx is not None and (gained[side_idx] >= 6 or kept):
            p["result"] = "fumble lost"
        elif gained == [0, 0] and nxt.get("down") == 1 and nxt.get("side") and p["side"] and nxt.get("ytg") is not None \
                and nxt["snap"] - p["snap"] <= KICKOFF_NEXT and p["held"] <= ONSIDE_HOLD and ONSIDE_YTG[0] <= nxt["ytg"] <= ONSIDE_YTG[1]:
            # none recovered by the kicking team has been recorded yet, so that half is untested
            p["result"] = "onside kick recovered" if nxt["side"] == p["side"] else "onside kick"
        return
    # the PAT label isn't always read before the kick (an overtime extra point showed only PAT GOOD, after it)
    if p.get("down") is None and ({"PAT", "2PT"} & labels or {"PAT GOOD", "NO GOOD"} & set(p["after_labels"])):
        p["kind"] = "pat"
        p["result"] = "good" if sum(gained) else "no good"
        return
    if p.get("down") is None:
        p["kind"] = "unknown"
        return
    p["kind"] = "scrimmage"
    flags = []
    off = side_idx
    defn = 1 - off if off is not None else None
    same_side = nxt.get("side") == p["side"] if nxt.get("side") and p["side"] else None
    next_is_kick = "KICKOFF" in set(nxt.get("labels") or []) and nxt.get("down") is None
    next_is_pat = bool({"PAT", "2PT"} & set(nxt.get("labels") or [])) and nxt.get("down") is None
    after = set(p["after_labels"])
    for lb in ("FUMBLE", "SACK", "INTERCEPTION", "PENALTY"):
        if lb in after:
            flags.append(lb.lower())
    late_flip = p["down"] == 4 and p.get("flip") is not None and p["flip"] >= LATE_FLIP  # the ball was never kicked
    result = None
    if off is not None and gained[off] >= 6 or (off is not None and next_is_pat and nxt.get("side") == p["side"] and gained[off] == 0 and "TOUCHDOWN" in after):
        result = "touchdown"
    elif off is not None and gained[off] == 3:
        result = "field goal"
    elif defn is not None and gained[defn] >= 6:
        # on 4th down with the clock held as long as a kick takes, it's a punt returned (or blocked) for a score
        result = "punt return touchdown" if p["down"] == 4 and p["held"] >= PUNT_HOLD and not late_flip else "defensive touchdown"
    elif defn is not None and gained[defn] == 2:
        result = "safety"
    elif p["down"] == 4 and next_is_kick and p["held"] >= PUNT_HOLD:
        # a kick-off next with no score from this play: a punt as the half ran out (or a return touchdown whose score was
        # misread; it isn't called one without seeing the points)
        result = "punt"
    elif same_side is False and not next_is_kick:
        if p["down"] == 4:
            ytg, nytg = p.get("ytg"), nxt.get("ytg")
            moved = (nytg - (100 - ytg)) if ytg is not None and nytg is not None else None
            # a punt: the ball flies (15+ yards of field position), or ends in a touchback, or the clock holds as long as a
            # kick and return take; a turnover on downs (or a missed field goal) hands the ball over where it was
            touchback = ytg is not None and ytg >= 35 and nytg is not None and nytg >= 75
            # the other team starting at its 20 far from where the ball was: a touchback, even when the arrow was misread
            # and the 20 was taken for the opponent's
            touchback = touchback or (ytg is not None and nxt.get("spot") == 20 and abs((100 - ytg) - 80) > 10 and abs((100 - ytg) - 20) > 10)
            # the other team starting on the same yard line: the ball changed hands where it was. Checked on the yard line's
            # number, so a misread arrow can't hide it, and before the hold time: a slow 4th-down play can hold like a punt.
            same_spot = p.get("spot") is not None and nxt.get("spot") is not None and abs(p["spot"] - nxt["spot"]) <= 2 and not touchback
            # but a ~40-yard punt from one 30 lands on the other 30, the same number: not when the arrows say the ball was
            # mirrored across midfield
            mirrored = ytg is not None and nytg is not None and abs(nytg - ytg) <= 4 and abs(ytg - 50) > 4
            same_spot = same_spot and not mirrored
            if same_spot:
                result = "turnover on downs"
            elif late_flip:
                result = "interception" if p["flip"] < p["held"] else "turnover on downs"
            elif (moved is not None and moved >= 15) or touchback or p["held"] >= PUNT_HOLD or (ytg is not None and ytg > 45 and moved is None):
                result = "punt"
            else:
                result = "turnover on downs"  # or a missed field goal: the ball changes hands close to where it was
        else:
            result = "fumble lost" if "FUMBLE" in after else "interception"
    elif same_side and replayed(p, nxt):
        result = "penalty"  # the same down again with a new distance: the play didn't count
    elif same_side and nxt.get("down") == 1:
        result = "first down"
    elif same_side:
        result = "no gain" if nxt.get("down") == p["down"] else "short"
    if p["down"] == 4 and off is not None and 1 <= gained[off] <= 3 and (defn is None or gained[defn] == 0):
        result = "field goal"  # 1 or 2 is a score misread on the way to 3; there's no other way to get them on 4th down
    p["result"] = result
    p["flags"] = flags
    # measured to the next real snap only: a reading with no down (a replay or banner after a fumble) has a spot whose
    # arrow can't be trusted, which once made a 4-yard fumble return a 36-yard gain
    if same_side and nxt.get("down") is not None and p.get("ytg") is not None and nxt.get("ytg") is not None:
        p["yards"] = p["ytg"] - nxt["ytg"]
    dist = p.get("dist") if isinstance(p.get("dist"), int) else 1 if p.get("dist") == "inches" else None
    if result == "first down" and "penalty" in flags and p.get("yards") is not None and dist and p["yards"] < dist - 1:
        result = p["result"] = "penalty"  # a flag, and the sticks moved without the distance gained: a first down by penalty
    if result in ("field goal", "punt", "turnover on downs", "interception", "fumble lost", "penalty"):
        p.pop("yards", None)
    if result == "touchdown" and p.get("ytg") is not None:
        p["yards"] = p["ytg"]


def team_names(raw):
    names = [[], []]
    for f in raw:
        for k, key in enumerate(("l", "r")):
            for text, _x, _y, _h in f.get(key, []):
                t = re.sub(r"^\S{1,2}\s+(?=[A-Z]{2})", "", text.strip())  # a poll rank ("24 MIAMI", "a UL MONROE")
                if re.fullmatch(r"[A-Z][A-Z .&'()]{2,}", t):
                    names[k].append(t)
    return [collections.Counter(n).most_common(1)[0][0] if n else None for n in names]


def clock_text(seconds):
    return None if seconds is None else f"{seconds // 60}:{seconds % 60:02d}"


def public(p):
    out = {"n": p["n"], "snap": p["snap"], "end": p["end"], "end_reason": p["end_reason"], "kind": p["kind"],
           "quarter": p["qtr"], "clock": clock_text(p["clock"]), "side": p["side"], "down": p.get("down"), "dist": p.get("dist"),
           "spot": p.get("spot"), "ytg": p.get("ytg"), "result": p.get("result"), "yards": p.get("yards"),
           "flags": p.get("flags") or None, "points": p["points"] if any(p["points"]) else None,
           "score_before": p["score_before"], "score_after": p["score_after"], "labels": sorted(set(p["labels"]) | set(p["after_labels"])) or None}
    return {k: v for k, v in out.items() if v is not None}


def plays_file(path):
    base = path[:-3] if path.endswith(".ts") else path
    tape = json.load(gzip.open(base + ".tape.json.gz", "rt"))
    if os.path.exists(base + ".gaps.json"):  # a game joined from two recordings: the seconds where the stream cut out
        tape["gaps"] = json.load(open(base + ".gaps.json"))
    log = build(tape)
    if tape.get("gaps"):
        log["gaps"] = tape["gaps"]
    with open(base + ".plays.json", "w") as fh:
        json.dump(log, fh, indent=1)
    return base + ".plays.json", log


def describe(p):
    dd = f"{p.get('down')}&{p.get('dist')}" if p.get("down") else p["kind"]
    sec = int(p["snap"])
    return (f"{p['n']:>3} {sec // 60:>3}:{sec % 60:02d} {p['end'] - p['snap']:>4.1f}s Q{p.get('quarter')} {p.get('clock') or '?':>5} "
            f"{p.get('side') or '?'} {dd:<10} ytg {str(p.get('ytg')):>4}  {p.get('result') or '':<20} {str(p.get('yards', '')):>4}  "
            f"{p['score_before']}->{p['score_after']} {','.join(p.get('flags') or [])} [{p['end_reason']}]")


if __name__ == "__main__":
    out, log = plays_file(sys.argv[1])
    if "-v" in sys.argv:
        for p in log["plays"]:
            print(describe(p))
    kinds = collections.Counter(p["kind"] for p in log["plays"])
    print(f"{len(log['plays'])} plays {dict(kinds)} teams {log['teams']} -> {out}")
