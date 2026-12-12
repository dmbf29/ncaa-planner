#!/usr/bin/env python3
"""Hear the coaches' streams start and end while this Mac is awake (Twitch EventSub over a WebSocket, so no public
server is needed), and run twitch_vods.py as soon as one ends instead of waiting for its next scheduled run. The
schedule still catches anything missed while the Mac slept or this was disconnected.

    backend/tools/roster_video/venv/bin/python tools/scouting/twitch_events.py --authorize   # once: sign in to Twitch
    backend/tools/roster_video/venv/bin/python tools/scouting/twitch_events.py               # run (launchd keeps it up)

EventSub over a WebSocket needs a user access token: --authorize opens Twitch's consent page in the browser and
catches the redirect on twitch_api.REDIRECT_URI (no scopes are asked for: stream.online / stream.offline are public).

On stream.online the stream's category is noted (a saved broadcast doesn't say it, and the poller skips streams that
weren't football). On stream.offline the poller runs OFFLINE_DELAY seconds later. Twitch sends a keepalive every few
seconds; with nothing for longer than the session's keepalive timeout, or on any error, this reconnects (after a
growing pause) and subscribes again.
"""
import http.server
import json
import os
import secrets
import subprocess
import sys
import threading
import time
import urllib.parse
import webbrowser

import websocket

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import twitch_api as api  # noqa: E402

WS_URL = "wss://eventsub.wss.twitch.tv/ws"
OFFLINE_DELAY = 90  # seconds after a stream ends before downloading its broadcast
NO_TOKEN_WAIT = 3600  # seconds to wait before checking again for a sign-in, so launchd doesn't restart this in a loop
HERE = os.path.dirname(os.path.abspath(__file__))


def log(message):
    print(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {message}", flush=True)


# --- sign-in -----------------------------------------------------------------------------------------------------------

def authorize():
    creds = api.env()
    state = secrets.token_urlsafe(16)
    redirect = urllib.parse.urlparse(api.REDIRECT_URI)
    got = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if query.get("state", [None])[0] != state:
                self.send_response(400)
                self.end_headers()
                return
            got.update({key: values[0] for key, values in query.items()})
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.end_headers()
            self.wfile.write(b"Signed in to Twitch for NCAA Planner. You can close this tab.")

        def log_message(self, *args):
            pass

    server = http.server.HTTPServer((redirect.hostname, redirect.port or 80), Handler)
    url = "https://id.twitch.tv/oauth2/authorize?" + urllib.parse.urlencode(
        {"client_id": creds["TWITCH_CLIENT_ID"], "redirect_uri": api.REDIRECT_URI, "response_type": "code", "scope": "", "state": state})
    print(f"Opening Twitch's sign-in page (if nothing opens, visit it yourself):\n{url}", flush=True)
    webbrowser.open(url)
    while "code" not in got and "error" not in got:
        server.handle_request()
    server.server_close()
    if "error" in got:
        raise api.TwitchError(f"Twitch sign-in failed: {got.get('error_description') or got['error']}")
    token = api.post_form(api.TOKEN_URL, {"client_id": creds["TWITCH_CLIENT_ID"], "client_secret": creds["TWITCH_CLIENT_SECRET"],
                                          "code": got["code"], "grant_type": "authorization_code", "redirect_uri": api.REDIRECT_URI})
    api.save_user_token(token)
    print(f"Saved the Twitch sign-in to {api.USER_TOKEN}")


# --- events ------------------------------------------------------------------------------------------------------------

def run_poller():
    log("running twitch_vods.py")
    subprocess.Popen([sys.executable, os.path.join(HERE, "twitch_vods.py")])


def on_online(event):
    try:
        streams = api.live_streams([event["broadcaster_user_id"]])
        api.remember_categories(streams.values())
        category = next(iter(streams.values()), {}).get("game_name")
    except api.TwitchError as e:
        category = f"? ({e})"
    log(f"{event['broadcaster_user_login']} went live: {category}")


def on_offline(event):
    log(f"{event['broadcaster_user_login']} ended the stream; downloading its broadcast in {OFFLINE_DELAY}s")
    threading.Timer(OFFLINE_DELAY, run_poller).start()


def subscribe(session_id, user_ids):
    for user_id in user_ids:
        for kind in ("stream.online", "stream.offline"):
            api.helix("eventsub/subscriptions", method="POST", user=True, body={
                "type": kind, "version": "1", "condition": {"broadcaster_user_id": user_id},
                "transport": {"method": "websocket", "session_id": session_id}})
    log(f"listening to {len(user_ids)} channels")


def listen(user_ids):
    """One connection, until it drops. Follows Twitch's session_reconnect (its subscriptions move with it)."""
    url, subscribed = WS_URL, False
    while True:
        ws = websocket.create_connection(url, timeout=30)
        try:
            while True:
                message = json.loads(ws.recv())
                kind = message["metadata"]["message_type"]
                payload = message.get("payload", {})
                if kind == "session_welcome":
                    session = payload["session"]
                    ws.settimeout((session.get("keepalive_timeout_seconds") or 10) + 10)
                    if not subscribed:
                        subscribe(session["id"], user_ids)
                        subscribed = True
                elif kind == "notification":
                    sub = payload["subscription"]["type"]
                    if sub == "stream.online":
                        on_online(payload["event"])
                    elif sub == "stream.offline":
                        on_offline(payload["event"])
                elif kind == "session_reconnect":
                    url = payload["session"]["reconnect_url"]
                    log("Twitch asked to reconnect")
                    break
                elif kind == "revocation":
                    log(f"subscription revoked: {payload.get('subscription', {}).get('status')}")
        finally:
            ws.close()


def main():
    if "--authorize" in sys.argv:
        authorize()
        return
    pause = 5
    while True:
        try:
            api.user_token()
        except api.TwitchError as e:
            log(f"{e}; checking again in {NO_TOKEN_WAIT // 60} min")
            time.sleep(NO_TOKEN_WAIT)
            continue
        started = time.monotonic()
        try:
            ids = api.user_ids(api.channels())
            listen(list(ids.values()))
        except (websocket.WebSocketException, OSError, api.TwitchError, ValueError, KeyError) as e:
            log(f"disconnected: {e}")
        # a connection that lasted a while starts the backoff over
        pause = 5 if time.monotonic() - started > 600 else min(pause * 2, 300)
        log(f"reconnecting in {pause}s")
        time.sleep(pause)


if __name__ == "__main__":
    main()
