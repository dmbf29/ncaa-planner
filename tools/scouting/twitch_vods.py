#!/usr/bin/env python3
"""Download the coaches' saved Twitch broadcasts (past broadcasts / VODs) that no local recording covers, so a game
gets into the pipeline even when this Mac wasn't recording it live. Safe to run on a schedule (launchd, see
com.ncaaplanner.twitch-vods.plist); twitch_events.py also runs it as soon as a stream ends.

    backend/tools/roster_video/venv/bin/python tools/scouting/twitch_vods.py [--dry-run]

Each run lists every channel's saved broadcasts from the last RECENT_DAYS (Twitch keeps them 7 days on a regular
account, longer for Affiliates and Partners) and, for each one it hasn't settled yet:

* still live: left for a later run (the broadcast is still growing).
* shorter than MIN_MINUTES, or streamed in a category that doesn't match ALLOWED_CATEGORY (the same rule as
  twitch-recorder.sh): skipped. A broadcast doesn't say its category, so that is only known for streams the poller or
  the listener saw live; an unknown category is downloaded.
* covered: a recording in streams/<channel>/ started within COVER_MINUTES of it and runs at least COVER_SHARE of its
  length (the live recorder caught it).
* otherwise downloaded with streamlink to streams/<channel>/<start>.ts, named by the stream's start in this Mac's local
  time like the recorder's files. It is written as .ts.part and renamed when complete, so scout_watch.py only sees
  finished files, then scouts it like any recording.

A failed download (Twitch VODs don't play on some networks without a VPN) is tried again on every run, with a macOS
notification the first time. What each broadcast came to is kept in streams/.twitch_vods.json.
"""
import datetime
import glob
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import twitch_api as api  # noqa: E402

STATE = os.path.join(api.STREAMS, ".twitch_vods.json")
LOCK = os.path.join(api.STREAMS, ".twitch_vods.lock")
RECENT_DAYS = 10
MIN_MINUTES = 15
COVER_MINUTES = 15
COVER_SHARE = 0.9
ALLOWED_CATEGORY = os.environ.get("ALLOWED_CATEGORY", "College Football")
SETTLED = ("downloaded", "covered", "skipped")


def duration_seconds(text):
    """Twitch's "1h2m3s" as seconds."""
    parts = dict((unit, int(n)) for n, unit in re.findall(r"(\d+)([hms])", text))
    return parts.get("h", 0) * 3600 + parts.get("m", 0) * 60 + parts.get("s", 0)


def started(video):
    return datetime.datetime.fromisoformat(video["created_at"].replace("Z", "+00:00"))


def file_start(path):
    """When a recording began: its name, in this Mac's local time when it was made, and its creation time (the recorder
    creates the file as the stream starts; this one survives a change of time zone)."""
    starts = []
    try:
        starts.append(datetime.datetime.strptime(os.path.basename(path)[:19], "%Y-%m-%d_%H-%M-%S").astimezone())
    except ValueError:
        pass
    birth = getattr(os.stat(path), "st_birthtime", None)
    if birth:
        starts.append(datetime.datetime.fromtimestamp(birth).astimezone())
    return starts


def media_seconds(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         capture_output=True, text=True).stdout.strip()
    try:
        return float(out)
    except ValueError:
        return 0.0


def covering_file(channel, start, seconds):
    """A recording of this channel that already has the broadcast: it starts close to it and is nearly as long."""
    for path in sorted(glob.glob(os.path.join(api.STREAMS, channel, "*.ts"))):
        if "_trimmed" in path:
            continue
        if any(abs((s - start).total_seconds()) <= COVER_MINUTES * 60 for s in file_start(path)):
            if media_seconds(path) >= COVER_SHARE * seconds:
                return path
    return None


def notify(message):
    if sys.platform == "darwin":
        subprocess.run(["osascript", "-e", f'display notification "{message}" with title "Twitch VOD"'], check=False)


def download(video, channel, path):
    """True once the broadcast is saved at `path`."""
    part = path + ".part"
    result = subprocess.run(["streamlink", "--force", "--stream-segment-threads", "4", "--output", part,
                             f"https://www.twitch.tv/videos/{video['id']}", "best"], capture_output=True, text=True)
    if result.returncode == 0 and os.path.exists(part) and os.path.getsize(part) > 0:
        os.replace(part, path)
        return True
    if os.path.exists(part):
        os.remove(part)
    error = (result.stderr or result.stdout).strip().splitlines()
    raise api.TwitchError(error[-1] if error else f"streamlink exited {result.returncode}")


def settle(video, channel, live, dry):
    """What to do with one saved broadcast: (status, details)."""
    if video["stream_id"] and live.get(video["user_id"], {}).get("id") == video["stream_id"]:
        return "live", {}
    seconds = duration_seconds(video["duration"])
    if seconds < MIN_MINUTES * 60:
        return "skipped", {"reason": f"only {seconds // 60} min"}
    category = api.category_of(video["stream_id"]) if video["stream_id"] else None
    if category is not None and not re.search(ALLOWED_CATEGORY, category, re.I):
        return "skipped", {"reason": f"category {category!r}"}
    start = started(video)
    covered = covering_file(channel, start, seconds)
    if covered:
        return "covered", {"file": os.path.relpath(covered, api.STREAMS)}
    path = os.path.join(api.STREAMS, channel, start.astimezone().strftime("%Y-%m-%d_%H-%M-%S") + ".ts")
    if dry:
        return "would download", {"file": os.path.relpath(path, api.STREAMS), "minutes": seconds // 60}
    os.makedirs(os.path.dirname(path), exist_ok=True)
    download(video, channel, path)
    return "downloaded", {"file": os.path.relpath(path, api.STREAMS), "minutes": seconds // 60}


def main():
    dry = "--dry-run" in sys.argv
    if not dry and os.path.exists(LOCK) and time.time() - os.path.getmtime(LOCK) < 3 * 3600:
        print("another twitch_vods run is active")
        return
    if not dry:
        open(LOCK, "w").close()
    try:
        state = api.read_json(STATE, {})
        ids = api.user_ids(api.channels())
        live = api.live_streams(list(ids.values()))
        api.remember_categories(live.values())
        cutoff = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=RECENT_DAYS)
        for channel, user_id in sorted(ids.items()):
            videos = api.helix("videos", [("user_id", user_id), ("type", "archive"), ("first", 20)])["data"]
            for video in videos:
                seen = state.get(video["id"], {})
                if seen.get("status") in SETTLED or started(video) < cutoff:
                    continue
                label = f"{channel} {video['created_at']} ({video['duration']}, video {video['id']})"
                try:
                    status, details = settle(video, channel, live, dry)
                except api.TwitchError as e:
                    attempts = seen.get("attempts", 0) + 1
                    print(f"FAILED {label}: {e}", flush=True)
                    if attempts == 1:
                        notify(f"Couldn't download {channel}'s broadcast. Will retry; Twitch VODs may need the VPN.")
                    state[video["id"]] = {"channel": channel, "status": "failed", "attempts": attempts, "error": str(e)[:300]}
                    continue
                print(f"{status.upper()} {label} {json.dumps(details) if details else ''}".rstrip(), flush=True)
                if status in SETTLED:
                    state[video["id"]] = {"channel": channel, "status": status, "created_at": video["created_at"], **details}
        if not dry:
            api.write_json(STATE, state)
    finally:
        if not dry and os.path.exists(LOCK):
            os.remove(LOCK)


if __name__ == "__main__":
    main()
