#!/bin/bash
# Records the league's Twitch channels into streams/<channel>/<start time>.ts while they stream the football game.
#
# Only streams whose Twitch category matches ALLOWED_CATEGORY (a case-insensitive grep -E pattern) are recorded, so a
# coach streaming something else (another game, Just Chatting) doesn't fill the disk or the scout queue. The category is
# re-checked every CHECK_EVERY seconds while recording, and the recording stops if the streamer switches games.
# Every category seen is appended to streams/<channel>/categories.log.
#
#   tools/scouting/twitch-recorder.sh
#   ALLOWED_CATEGORY='College Football|NCAA Football' tools/scouting/twitch-recorder.sh

# Stop every background recorder (and its streamlink) when this script exits
trap 'trap - EXIT INT TERM; kill 0' EXIT INT TERM

CHANNELS=(
  "etothebman"
  "d0rn21"
  "buerckdaddy16"
  "douglascribs"
)

SAVE_DIR="${SAVE_DIR:-$HOME/code/dmbf29/ncaa-planner/streams}"
ALLOWED_CATEGORY="${ALLOWED_CATEGORY:-College Football}"
CHECK_EVERY="${CHECK_EVERY:-300}"  # seconds between category checks while recording
POLL_EVERY=60                      # seconds between checks while a channel is offline
SKIP_WAIT=300                      # seconds before re-checking a channel that's live with another category

# The live stream's Twitch category, or nothing when the channel is offline (or Twitch didn't answer).
# Live is decided by streamlink finding streams, not by the category: Twitch sometimes sends no metadata for a live
# channel (every field null), and treating that as offline meant whole games went unrecorded. A live channel with no
# category reads as UNKNOWN_CATEGORY.
UNKNOWN_CATEGORY="(category unknown)"
category() {
  streamlink --json "https://www.twitch.tv/$1" 2>/dev/null |
    jq -r --arg unknown "$UNKNOWN_CATEGORY" \
      'if (.streams // {}) | length > 0 then (.metadata.category // $unknown) else empty end' 2>/dev/null
}

# A channel whose category Twitch didn't say is recorded: better a stray recording than a missed game.
allowed() {
  [ "$1" = "$UNKNOWN_CATEGORY" ] && return 0
  printf '%s' "$1" | grep -qiE "$ALLOWED_CATEGORY"
}

note() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $2" >> "$SAVE_DIR/$1/categories.log"
  echo "[$1] $2"
}

record_channel() {
  local channel="$1"
  local folder="$SAVE_DIR/$channel"
  local current
  local waiting=""

  mkdir -p "$folder"

  while true; do
    current="$(category "$channel")"
    if [ -z "$current" ]; then
      # Say so once each time the channel goes quiet, not on every check.
      if [ -z "$waiting" ]; then
        echo "[$channel] Offline. Checking every ${POLL_EVERY}s for a stream in '$ALLOWED_CATEGORY'..."
        waiting=1
      fi
      sleep "$POLL_EVERY"
      continue
    fi
    waiting=""
    if ! allowed "$current"; then
      note "$channel" "live in '$current', not recording"
      sleep "$SKIP_WAIT"
      continue
    fi

    note "$channel" "live in '$current', recording"
    streamlink \
      --output "$folder/{time:%Y-%m-%d_%H-%M-%S}.ts" \
      "https://www.twitch.tv/$channel" \
      best &
    local pid=$!

    local waited=0
    while kill -0 "$pid" 2>/dev/null; do
      sleep 15
      waited=$((waited + 15))
      if [ "$waited" -ge "$CHECK_EVERY" ]; then
        waited=0
        current="$(category "$channel")"
        # An empty answer is the stream ending (or a Twitch hiccup): leave that to streamlink.
        if [ -n "$current" ] && ! allowed "$current"; then
          note "$channel" "switched to '$current', stopping the recording"
          kill "$pid" 2>/dev/null
        fi
      fi
    done
    wait "$pid" 2>/dev/null

    echo "[$channel] Recording ended."
    sleep "$POLL_EVERY"
  done
}

command -v jq >/dev/null || { echo "jq is required (brew install jq)"; exit 1; }

for channel in "${CHANNELS[@]}"; do
  record_channel "$channel" &
done

wait
