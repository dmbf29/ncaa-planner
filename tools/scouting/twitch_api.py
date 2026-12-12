"""Twitch API helpers for twitch_vods.py (the catch-up poller) and twitch_events.py (the live listener).

* Credentials: TWITCH_CLIENT_ID / TWITCH_CLIENT_SECRET in backend/.env (a Confidential app at dev.twitch.tv whose OAuth
  redirect URL is REDIRECT_URI).
* The app access token (client credentials) is enough for listing streams and saved broadcasts. EventSub over a
  WebSocket needs a user access token instead: `twitch_events.py --authorize` signs in once and saves it, and it is
  refreshed here when it expires. Both are cached under streams/ (git-ignored).
* The channels are the CHANNELS list in twitch-recorder.sh, so the live recorder and these scripts follow the same
  coaches.
"""
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
STREAMS = os.path.join(ROOT, "streams")
ENV_FILE = os.path.join(ROOT, "backend", ".env")
RECORDER = os.path.join(HERE, "twitch-recorder.sh")
APP_TOKEN = os.path.join(STREAMS, ".twitch_app_token.json")
USER_TOKEN = os.path.join(STREAMS, ".twitch_user_token.json")
CATEGORIES = os.path.join(STREAMS, ".twitch_categories.json")
REDIRECT_URI = "http://localhost:3005"
HELIX = "https://api.twitch.tv/helix/"
TOKEN_URL = "https://id.twitch.tv/oauth2/token"


class TwitchError(Exception):
    pass


def env():
    values = {}
    with open(ENV_FILE) as fh:
        for line in fh:
            line = line.strip()
            if "=" in line and not line.startswith("#"):
                key, value = line.split("=", 1)
                values[key.strip()] = value.strip().strip('"').strip("'")
    if not values.get("TWITCH_CLIENT_ID") or not values.get("TWITCH_CLIENT_SECRET"):
        raise TwitchError("TWITCH_CLIENT_ID and TWITCH_CLIENT_SECRET must be set in backend/.env")
    return values


def channels():
    """The logins in twitch-recorder.sh's CHANNELS=( ... ) list."""
    with open(RECORDER) as fh:
        block = re.search(r"^CHANNELS=\((.*?)^\)", fh.read(), re.M | re.S)
    if not block:
        raise TwitchError(f"no CHANNELS list in {RECORDER}")
    return re.findall(r'"([^"]+)"', block.group(1))


def read_json(path, default):
    try:
        with open(path) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return default


def write_json(path, data):
    """Written to a temporary file and renamed, so a reader never sees half a file."""
    tmp = f"{path}.tmp{os.getpid()}"
    with open(tmp, "w") as fh:
        json.dump(data, fh, indent=1, sort_keys=True)
    os.replace(tmp, path)


def post_form(url, fields):
    request = urllib.request.Request(url, data=urllib.parse.urlencode(fields).encode())
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        raise TwitchError(f"{url} returned {e.code}: {e.read()[:200]!r}") from e


def app_token(force=False):
    cached = read_json(APP_TOKEN, {})
    if not force and cached.get("access_token") and cached.get("expires_at", 0) > time.time() + 300:
        return cached["access_token"]
    creds = env()
    got = post_form(TOKEN_URL, {"client_id": creds["TWITCH_CLIENT_ID"], "client_secret": creds["TWITCH_CLIENT_SECRET"],
                                "grant_type": "client_credentials"})
    write_json(APP_TOKEN, {"access_token": got["access_token"], "expires_at": time.time() + got["expires_in"]})
    return got["access_token"]


def save_user_token(got):
    write_json(USER_TOKEN, {"access_token": got["access_token"], "refresh_token": got["refresh_token"],
                            "expires_at": time.time() + got.get("expires_in", 3600)})


def user_token(force=False):
    """The signed-in user's access token, refreshed when it is about to expire. TwitchError when nobody has signed in."""
    cached = read_json(USER_TOKEN, {})
    if not cached.get("refresh_token"):
        raise TwitchError("No Twitch sign-in yet: run tools/scouting/twitch_events.py --authorize")
    if not force and cached.get("expires_at", 0) > time.time() + 300:
        return cached["access_token"]
    creds = env()
    got = post_form(TOKEN_URL, {"client_id": creds["TWITCH_CLIENT_ID"], "client_secret": creds["TWITCH_CLIENT_SECRET"],
                                "grant_type": "refresh_token", "refresh_token": cached["refresh_token"]})
    save_user_token(got)
    return got["access_token"]


def helix(path, params=None, method="GET", body=None, user=False):
    """A Helix API call: the parsed JSON response. Params may repeat a key (a list of pairs). Retries once with a fresh
    token on a 401."""
    query = urllib.parse.urlencode(params or [], doseq=True)
    url = HELIX + path + (f"?{query}" if query else "")
    for attempt in range(2):
        token = user_token(force=attempt > 0) if user else app_token(force=attempt > 0)
        headers = {"Client-Id": env()["TWITCH_CLIENT_ID"], "Authorization": f"Bearer {token}"}
        data = None
        if body is not None:
            data = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            if e.code == 401 and attempt == 0:
                continue
            raise TwitchError(f"{method} {path} returned {e.code}: {e.read()[:300]!r}") from e


def user_ids(logins):
    """{login: user id} for the logins Twitch knows."""
    data = helix("users", [("login", login) for login in logins])["data"]
    return {user["login"].lower(): user["id"] for user in data}


def live_streams(ids):
    """{user id: stream} for the channels live right now."""
    if not ids:
        return {}
    data = helix("streams", [("user_id", user_id) for user_id in ids] + [("first", 100)])["data"]
    return {stream["user_id"]: stream for stream in data}


def remember_categories(streams):
    """Notes each live stream's category by stream id. A saved broadcast doesn't say what was streamed, so the poller
    looks it up here (it is only known for streams seen live, by the poller or the listener)."""
    if not streams:
        return
    known = read_json(CATEGORIES, {})
    known.update({stream["id"]: stream.get("game_name") or "" for stream in streams})
    write_json(CATEGORIES, known)


def category_of(stream_id):
    return read_json(CATEGORIES, {}).get(stream_id)
