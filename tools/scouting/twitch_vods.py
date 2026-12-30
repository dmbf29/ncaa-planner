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
  the listener saw live; an unknown category is downloaded. A short one that is a piece of a restarted stream (another
  broadcast of the channel ends or starts within RESTART_MINUTES of it) is downloaded too, with a notification to join
  the pieces; it gets a .scout.dismissed marker, since a few minutes of a game must never be attached and posted alone.
  Its other half may only appear later, so a broadcast skipped as short is looked at again on every run.
* covered: a recording in streams/<channel>/ started within COVER_MINUTES of it and spans at least COVER_SHARE of it
  (the live recorder caught it).
* otherwise downloaded with streamlink to streams/<channel>/<start>.ts, named by the stream's start in this Mac's local
  time like the recorder's files. It is written as .ts.part and renamed when complete, so scout_watch.py only sees
  finished files, and the watcher is started right away instead of waiting for its next scheduled run (start_scout).

A stream that ended with nothing saved to show for it gets a macOS notification (again every REMIND_HOURS until it turns
up or a recording covers it): on some networks Twitch lists no saved broadcasts at all without a VPN, which otherwise
looks the same as nothing new. The streams seen live on earlier runs are kept in streams/.twitch_streams.json.

A failed download (Twitch VODs don't play on some networks without a VPN) is tried again on every run, with a macOS
notification the first time. What each broadcast came to is kept in streams/.twitch_vods.json, and what the last run
found per channel in streams/.twitch_check.json, for the game page's Video Pipeline card (GameScoring::StreamCheck).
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
SEEN = os.path.join(api.STREAMS, ".twitch_streams.json")
CHECK = os.path.join(api.STREAMS, ".twitch_check.json")
SCOUT_JOB = "com.ncaaplanner.scout"
RECENT_DAYS = 10
KEPT_DAYS = 7  # how long Twitch keeps a regular account's broadcasts; no reminders after that
ENDED_MINUTES = 5  # a broadcast can take a moment to be listed after the stream ends
REMIND_HOURS = 6
MIN_MINUTES = 15
RESTART_MINUTES = 20  # a stream started again this soon after the last one ended is probably the same game
MIN_PIECE_MINUTES = 2
NEARBY_HOURS = 3  # Twitch can list a wildly wrong length, so an earlier broadcast must also have started this recently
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
    creates the file as the stream starts; this one survives a change of time zone). A file this script downloaded was
    created after its stream ended, often just as a restarted one began, so only its name counts."""
    starts = []
    try:
        starts.append(datetime.datetime.strptime(os.path.basename(path)[:19], "%Y-%m-%d_%H-%M-%S").astimezone())
    except ValueError:
        pass
    birth = getattr(os.stat(path), "st_birthtime", None)
    fetched = {v.get("file") for v in api.read_json(STATE, {}).values() if v.get("status") == "downloaded"}
    if birth and os.path.relpath(path, api.STREAMS) not in fetched:
        starts.append(datetime.datetime.fromtimestamp(birth).astimezone())
    return starts


def media_seconds(path):
    """The length of a recording's picture. Not the file's own duration: a stream that dropped can end with sound stamped
    hours later (a 5-minute recording that claimed 22 hours), which would make it "cover" the restarted stream."""
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=duration",
                          "-of", "default=nw=1:nk=1", path], capture_output=True, text=True).stdout.split()
    try:
        return float(out[0])
    except (IndexError, ValueError):
        return 0.0


def restarted(video, videos):
    """Whether a broadcast is one piece of a restarted stream: another of the channel's broadcasts starts soon after it ends,
    or ended soon before it starts."""
    start = started(video)
    end = start + datetime.timedelta(seconds=duration_seconds(video["duration"]))
    soon = datetime.timedelta(minutes=RESTART_MINUTES)
    for other in videos:
        if other["id"] == video["id"]:
            continue
        other_start = started(other)
        if other_start >= start:
            if other_start - end <= soon:
                return True
        elif start - other_start <= datetime.timedelta(hours=NEARBY_HOURS):
            if start - (other_start + datetime.timedelta(seconds=duration_seconds(other["duration"]))) <= soon:
                return True
    return False


def covering_file(channel, start, seconds):
    """A recording of this channel that already has the broadcast: it starts close to it and spans nearly all of it (the
    two halves of a restarted stream can start minutes apart without sharing a second)."""
    for path in sorted(glob.glob(os.path.join(api.STREAMS, channel, "*.ts"))):
        if "_trimmed" in path or "_joined" in path:
            continue
        offsets = [(s - start).total_seconds() for s in file_start(path)]
        offsets = [offset for offset in offsets if abs(offset) <= COVER_MINUTES * 60]
        if offsets:
            length = media_seconds(path)
            if any(min(seconds, offset + length) - max(0, offset) >= COVER_SHARE * seconds for offset in offsets):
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


def remember_live(seen, channels, live, now):
    """Notes every stream that is live now: {stream id: {channel, started_at, last_live}}. `channels`: {user id: name}."""
    for user_id, stream in live.items():
        entry = seen.setdefault(stream["id"], {"channel": channels[user_id], "started_at": stream["started_at"]})
        entry["last_live"] = now.isoformat()


def warn_missing(seen, live, listed, now):
    """Notify about streams that ended without a saved broadcast or a recording. `listed`: {channel: stream ids Twitch lists}.
    Streams that are settled or too old are dropped from `seen`."""
    live_ids = {stream["id"] for stream in live.values()}
    for stream_id, entry in list(seen.items()):
        channel = entry["channel"]
        start = datetime.datetime.fromisoformat(entry["started_at"].replace("Z", "+00:00"))
        last = datetime.datetime.fromisoformat(entry["last_live"])
        seconds = (last - start).total_seconds()
        if stream_id in live_ids or now - last < datetime.timedelta(minutes=ENDED_MINUTES):
            continue
        category = api.category_of(stream_id)
        if (stream_id in listed.get(channel, ()) or now - start > datetime.timedelta(days=KEPT_DAYS)
                or seconds < MIN_MINUTES * 60 or (category and not re.search(ALLOWED_CATEGORY, category, re.I))
                or covering_file(channel, start, seconds)):
            del seen[stream_id]
            continue
        warned = entry.get("warned_at")
        if warned and now - datetime.datetime.fromisoformat(warned) < datetime.timedelta(hours=REMIND_HOURS):
            continue
        # with no broadcast listed for anyone it's the network; otherwise this channel may just not save them
        advice = "It may not save past broadcasts." if any(listed.values()) else "Turn on the US VPN and it will download."
        print(f"MISSING {channel} {entry['started_at']} (stream {stream_id}): no saved broadcast listed. {advice}", flush=True)
        notify(f"No saved broadcast of {channel}'s {start.astimezone().strftime('%b %-d %-I:%M %p')} stream. {advice}")
        entry["warned_at"] = now.isoformat()


def start_scout():
    """Start the scout watcher's launchd job now. Does nothing if it's already running (it looks for new recordings
    again before it stops) or isn't installed; its own schedule picks the recording up either way."""
    if sys.platform == "darwin":
        subprocess.run(["launchctl", "kickstart", f"gui/{os.getuid()}/{SCOUT_JOB}"], capture_output=True, check=False)


def settle(video, channel, live, dry, videos=()):
    """What to do with one saved broadcast: (status, details)."""
    if video["stream_id"] and live.get(video["user_id"], {}).get("id") == video["stream_id"]:
        return "live", {}
    seconds = duration_seconds(video["duration"])
    short = seconds < MIN_MINUTES * 60
    if short and (seconds < MIN_PIECE_MINUTES * 60 or not restarted(video, videos)):
        return "skipped", {"reason": f"only {seconds // 60} min", "short": True}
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
    if short:
        open(path[:-3] + ".scout.dismissed", "w").close()
    download(video, channel, path)
    if short:
        notify(f"{channel} restarted the stream: a {seconds // 60}-minute piece was saved. Join it to the rest of the game.")
    return "downloaded", {"file": os.path.relpath(path, api.STREAMS), "minutes": seconds // 60}


def main():
    dry = "--dry-run" in sys.argv
    if not dry and os.path.exists(LOCK) and time.time() - os.path.getmtime(LOCK) < 3 * 3600:
        print("another twitch_vods run is active")
        return
    if not dry:
        open(LOCK, "w").close()
    check = {"channels": {}, "error": None}
    try:
        state = api.read_json(STATE, {})
        ids = api.user_ids(api.channels())
        live = api.live_streams(list(ids.values()))
        api.remember_categories(live.values())
        now = datetime.datetime.now(datetime.timezone.utc)
        seen_live, listed = api.read_json(SEEN, {}), {}
        remember_live(seen_live, {user_id: channel for channel, user_id in ids.items()}, live, now)
        if not dry:
            api.write_json(SEEN, seen_live)  # before any download, which can take a while or be cut short
        cutoff = now - datetime.timedelta(days=RECENT_DAYS)
        for channel, user_id in sorted(ids.items()):
            videos = api.helix("videos", [("user_id", user_id), ("type", "archive"), ("first", 20)])["data"]
            listed[channel] = {video["stream_id"] for video in videos}
            found = check["channels"][channel] = {"listed": len(videos), "live": user_id in live, "failed": None}
            for video in videos:
                seen = state.get(video["id"], {})
                if started(video) < cutoff or (seen.get("status") in SETTLED and not seen.get("short")):
                    continue
                label = f"{channel} {video['created_at']} ({video['duration']}, video {video['id']})"
                try:
                    status, details = settle(video, channel, live, dry, videos)
                except api.TwitchError as e:
                    attempts = seen.get("attempts", 0) + 1
                    found["failed"] = str(e)[:300]
                    print(f"FAILED {label}: {e}", flush=True)
                    if attempts == 1:
                        notify(f"Couldn't download {channel}'s broadcast. Will retry; Twitch VODs may need the VPN.")
                    state[video["id"]] = {"channel": channel, "status": "failed", "attempts": attempts, "error": str(e)[:300]}
                    continue
                if seen.get("short") and status == "skipped":
                    continue  # still nothing next to it, and already logged
                print(f"{status.upper()} {label} {json.dumps(details) if details else ''}".rstrip(), flush=True)
                if status in SETTLED:
                    state[video["id"]] = {"channel": channel, "status": status, "created_at": video["created_at"], **details}
                if status == "downloaded":
                    api.write_json(STATE, state)  # scout_watch.py reads it: a downloaded file is finished at once
                    start_scout()
        if not dry:
            api.write_json(STATE, state)
            warn_missing(seen_live, live, listed, now)
            api.write_json(SEEN, seen_live)
    except Exception as e:
        check["error"] = str(e)[:300] or type(e).__name__
        raise
    finally:
        if not dry:
            check["finished_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
            api.write_json(CHECK, check)
            if os.path.exists(LOCK):
                os.remove(LOCK)


if __name__ == "__main__":
    main()
