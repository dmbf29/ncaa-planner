"""Progress signal for scout_watch.py's stall guard.

Apple Vision can hang for good inside a text-recognition call after the Mac sleeps mid-run (seen 2026-12-02: one OCR
call sat at 0% CPU for 1.5 h after waking). scout_watch.py runs each script as a child process with SCOUT_HEARTBEAT set
to a file, and kills and retries the child when that file stops being touched. Scripts call beat() before each OCR
call, and run() for ffmpeg so a long frame extraction still counts as progress. Without SCOUT_HEARTBEAT (a script run
by hand) both are no-ops apart from running the command.
"""
import os
import subprocess
import time

PATH = os.environ.get("SCOUT_HEARTBEAT")


def beat():
    if PATH:
        with open(PATH, "a"):
            os.utime(PATH)


def run(cmd, check=False, **kwargs):
    """subprocess.run that beats while the command runs."""
    with subprocess.Popen(cmd, **kwargs) as proc:
        while proc.poll() is None:
            beat()
            time.sleep(5)
    if check and proc.returncode:
        raise subprocess.CalledProcessError(proc.returncode, cmd)
    return subprocess.CompletedProcess(cmd, proc.returncode)
