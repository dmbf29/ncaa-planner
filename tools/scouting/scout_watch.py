#!/usr/bin/env python3
"""Scout every finished recording under streams/ that has no report yet. Safe to run on a schedule (launchd, see below).

    backend/tools/roster_video/venv/bin/python tools/scouting/scout_watch.py [--dry-run]

A recording counts as finished once its file hasn't been written to for IDLE_MINUTES (streamlink writes continuously
while the stream is live). When one session produced several files (disconnects, duplicate recorders), only the
largest file within CLUSTER_MINUTES of its start is scouted and the rest get a .scout.skip marker. Each scouted
recording is then also read by game_tape.py + plays.py (the play-by-play log the scoring summary and highlights are
built from, ~2 minutes a game), then key_plays.py (turnovers) and game_edges.py (game end, extra points). Those two run
last because the recording inbox and the video pipeline card only offer a recording for attaching once their files
exist, so a game can't be attached before its play log is there. The recorder script isn't touched. A lock file keeps overlapping runs from scouting the same game twice.

Each step runs as a child process with a heartbeat file (see heartbeat.py). Apple Vision can hang for good after the Mac
sleeps mid-run, so a step whose heartbeat hasn't moved for STALL_MINUTES of awake time is killed and run again, up to
ATTEMPTS times. Awake time is measured with time.monotonic(), which stops while the Mac sleeps, so a lid closed for an
hour doesn't by itself count as a stall.
"""
import datetime
import glob
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

STREAMS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "streams")
IDLE_MINUTES = 10
CLUSTER_MINUTES = 15
MIN_BYTES = 50 * 1024 * 1024
STALL_MINUTES = 10
ATTEMPTS = 3
HERE = os.path.dirname(os.path.abspath(__file__))


def started_at(path):
    try:
        return datetime.datetime.strptime(os.path.basename(path)[:19], "%Y-%m-%d_%H-%M-%S")
    except ValueError:
        return None


def mark_skip(f, dry, covered_by=None):
    if not dry:
        with open(f[:-3] + ".scout.skip", "w") as marker:
            marker.write(f"{os.path.basename(covered_by)[:-3]}.scout.md\n" if covered_by else "")


def pending(channel_dir, dry=False):
    files = [f for f in sorted(glob.glob(os.path.join(channel_dir, "*.ts"))) if "_trimmed" not in f and started_at(f)]
    done = lambda f: os.path.exists(f[:-3] + ".scout.json") or os.path.exists(f[:-3] + ".scout.skip")
    idle = lambda f: time.time() - os.path.getmtime(f) > IDLE_MINUTES * 60
    big = [f for f in files if os.path.getsize(f) >= MIN_BYTES]
    for f in files:
        if f not in big and idle(f):
            mark_skip(f, dry)  # too short to be a game
    todo = []
    for f in big:
        if done(f) or not idle(f):
            continue
        rivals = [g for g in big if g != f and abs((started_at(g) - started_at(f)).total_seconds()) < CLUSTER_MINUTES * 60]
        bigger = [g for g in rivals if (os.path.getsize(g), g) > (os.path.getsize(f), f)]
        if bigger:
            mark_skip(f, dry, max(bigger, key=lambda g: (os.path.getsize(g), g)))  # a bigger file covers this session
            continue
        todo.append(f)
    return todo


def notify(f):
    """A macOS notification that a recording is ready to attach to its game."""
    if sys.platform != "darwin":
        return
    try:
        import json
        teams = " vs ".join(json.load(open(f[:-3] + ".scout.json")).get("teams") or [])
        channel = os.path.basename(os.path.dirname(f))
        subprocess.run(["osascript", "-e", f'display notification "{channel}: {teams}. Open the dynasty page to attach it to its game." with title "New game recording"'], check=False)
    except Exception:
        pass


def run_step(script, f):
    """Run one script on recording f, killing and retrying it when its heartbeat stalls. True once it succeeds."""
    for attempt in range(1, ATTEMPTS + 1):
        work = tempfile.mkdtemp(prefix="scout_step_")  # the child's TMPDIR: a killed child leaves its frames here
        beat = os.path.join(work, "heartbeat")
        env = dict(os.environ, SCOUT_HEARTBEAT=beat, TMPDIR=work)
        try:
            # its own process group, so a kill also takes any ffmpeg it started
            proc = subprocess.Popen([sys.executable, os.path.join(HERE, script), f], env=env, start_new_session=True)
            last_mtime, last_change = None, time.monotonic()
            while proc.poll() is None:
                time.sleep(15)
                mtime = os.path.getmtime(beat) if os.path.exists(beat) else None
                if mtime != last_mtime:
                    last_mtime, last_change = mtime, time.monotonic()
                elif time.monotonic() - last_change > STALL_MINUTES * 60:
                    print(f"{script} stalled (no progress for {STALL_MINUTES} min), killing attempt {attempt}:", f, flush=True)
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()
                    break
            else:
                if proc.returncode == 0:
                    return True
                print(f"{script} failed (exit {proc.returncode}):", f, flush=True)
                return False  # a real error, not a hang: retrying won't help
        finally:
            shutil.rmtree(work, ignore_errors=True)
    print(f"{script} gave up after {ATTEMPTS} stalled attempts:", f, flush=True)
    return False


def main():
    dry = "--dry-run" in sys.argv
    lock = os.path.join(STREAMS, ".scout.lock")
    if os.path.exists(lock) and time.time() - os.path.getmtime(lock) < 3 * 3600:
        print("another scout run is active")
        return
    todo = [f for d in sorted(glob.glob(os.path.join(STREAMS, "*/"))) for f in pending(d, dry)]
    if dry:
        print("\n".join(todo) or "nothing to scout")
        return
    open(lock, "w").close()
    try:
        for f in todo:
            print("scouting", f, flush=True)
            if not run_step("scout.py", f):  # no .scout.json, so the next run tries this recording again
                continue
            # the play-by-play log (the scoreboard twice a second, then the plays), then turnovers and where the game / extra
            # points end; those two last, since a recording is offered for attaching once their files exist
            for script in ("game_tape.py", "plays.py", "key_plays.py", "game_edges.py"):
                run_step(script, f)
            notify(f)
    finally:
        os.remove(lock)


if __name__ == "__main__":
    main()
