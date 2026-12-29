#!/usr/bin/env python3
"""Check the play-by-play logs against the box scores of the games they recorded. There is no test suite; this is it.

    cd backend && bin/rails runner ../tools/scouting/box_scores.rb          # the answer key: streams/.box_scores.json
    backend/tools/roster_video/venv/bin/python tools/scouting/regress.py [--rebuild] [-v] [game_id ...]

For every game with a box score and a tape (game_tape.py), the log is built again (--rebuild re-reads plays.py's rules
from the tape; without it an existing .plays.json is used) and each team's line is compared with its box score:

  score     final score off the scoreboard
  plays     offensive plays (rushes + passes; punts, kicks and extra points don't count)
  punts
  3rd       third-down attempts / conversions
  4th       fourth-down attempts / conversions (not punts or field goals)
  TO        turnovers lost (interceptions + fumbles)

A play nullified by a penalty still shows on the video, so `plays` runs a little high; the rest should match exactly.

Some recordings start after kick-off. A game whose first snap isn't in the 1st quarter's opening minute at 0-0 is marked
"late" and its counting stats (plays, punts, 3rd, 4th, TO) are shown but left out of the totals; only its final score
is scored.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plays as plays_mod  # noqa: E402

STREAMS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "streams")
KICKS = ("punt", "field goal", "punt return touchdown", "penalty")  # not offensive plays in the box score
CONVERTED = ("first down", "touchdown")
TURNOVERS = ("interception", "fumble lost")


def tally(log, side):
    mine = [p for p in log["plays"] if p["kind"] == "scrimmage" and p.get("side") == side]
    offense = [p for p in mine if p.get("result") not in KICKS]
    # a kick-off the returner lost is under the kicking team's side
    kickoffs_lost = sum(1 for p in log["plays"] if p["kind"] == "kickoff" and p.get("result") == "fumble lost" and p.get("side") not in (side, None))
    third = [p for p in mine if p.get("down") == 3 and p.get("result") != "penalty"]
    fourth = [p for p in mine if p.get("down") == 4 and p.get("result") not in KICKS]
    scores = log["score_timeline"][0 if side == "L" else 1]
    return {
        "score": scores[-1][1] if scores else None,
        "plays": len(offense),
        "punts": sum(1 for p in mine if p.get("result") in ("punt", "punt return touchdown")),
        "3rd": (len(third), sum(1 for p in third if p.get("result") in CONVERTED)),
        "4th": (len(fourth), sum(1 for p in fourth if p.get("result") in CONVERTED)),
        "TO": sum(1 for p in mine if p.get("result") in TURNOVERS or p.get("result") == "defensive touchdown") + kickoffs_lost,
    }


def late_start(log):
    """True when the recording joined the game after the opening snaps."""
    first = next((p for p in log["plays"] if p["kind"] in ("kickoff", "scrimmage")), None)
    if not first:
        return True
    clock = first.get("clock") or "0:00"
    secs = int(clock.split(":")[0]) * 60 + int(clock.split(":")[1]) if ":" in str(clock) else 0
    return first.get("quarter") != 1 or first.get("score_before") not in ([0, 0], None) or secs < 5 * 60 + 30


def expected(box):
    return {
        "score": box["final_score"],
        "plays": box["total_plays"],
        "punts": box["punts"],
        "3rd": (box["third_down_attempts"], box["third_down_conversions"]),
        "4th": (box["fourth_down_attempts"], box["fourth_down_conversions"]),
        "TO": box["turnovers"],
    }


def main():
    rebuild = "--rebuild" in sys.argv
    verbose = "-v" in sys.argv
    only = {int(a) for a in sys.argv[1:] if a.isdigit()}
    games = json.load(open(os.path.join(STREAMS, ".box_scores.json")))
    keys = ("score", "plays", "punts", "3rd", "4th", "TO")
    exact = {k: 0 for k in keys}
    err = {k: 0 for k in keys}
    checked = {k: 0 for k in keys}
    sides_checked = 0
    print(f"{'game':>5} {'recording':<36} side      " + "  ".join(f"{k:>11}" for k in keys))
    for game in games:
        if only and game["game_id"] not in only:
            continue
        base = os.path.join(STREAMS, game["recording"])
        if not os.path.exists(base + ".tape.json.gz"):
            continue
        if rebuild or not os.path.exists(base + ".plays.json"):
            _out, log = plays_mod.plays_file(base + ".ts")
        else:
            log = json.load(open(base + ".plays.json"))
        late = late_start(log)
        for side, box in zip(("L", "R"), game["sides"]):
            got, want = tally(log, side), expected(box)
            sides_checked += 1
            cells = []
            for k in keys:
                g, w = got[k], want[k]
                if late and k != "score":
                    cells.append(f"{fmt(g) + ('' if g == w else '≠' + fmt(w)):>11}")
                    continue
                checked[k] += 1
                if g == w:
                    exact[k] += 1
                    cells.append(f"{fmt(g):>11}")
                else:
                    err[k] += sum(abs(a - b) for a, b in zip(g, w)) if isinstance(g, tuple) else abs((g or 0) - (w or 0))
                    cells.append(f"{fmt(g) + '≠' + fmt(w):>11}")
            print(f"{game['game_id']:>5} {game['recording']:<36} {side} {box['team'][:7]:<7} " + "  ".join(cells) + ("  (late start)" if late else ""))
        if verbose:
            for p in log["plays"]:
                print("      " + plays_mod.describe(p))
    print()
    print(f"{sides_checked} team lines.  exact:  " + "  ".join(f"{k} {exact[k]}/{checked[k]}" for k in keys))
    print("total abs error:  " + "  ".join(f"{k} {err[k]}" for k in keys))


def fmt(v):
    return "/".join(map(str, v)) if isinstance(v, tuple) else str(v)


if __name__ == "__main__":
    main()
