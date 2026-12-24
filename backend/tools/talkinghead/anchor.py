"""The Highlights Show's studio anchor: lip-syncs one still picture to each line, and fits graphics to the set's screen.

    tools/talkinghead/venv/bin/python tools/talkinghead/anchor.py jobs.json

jobs.json: {"picture": "anchor.png", "corners": [[x, y] * 4], "shots": [{"audio": "open.wav", "video": "open.mp4",
"screen": "screen.png", "overlay": "overlay.png"}, ...]}
corners: the studio screen's corners in the picture (top left, top right, bottom right, bottom left), as fractions of its
width and height. Each shot gets `video` (the anchor saying `audio`; skipped if it's already there) and `overlay` (a
transparent picture the video's size with `screen` in place). Full-quality rendering, about 7 s per second of video.

Setup (free, runs on this Mac; models download on first use, ~250 MB):
    python3.11 -m venv tools/talkinghead/venv
    tools/talkinghead/venv/bin/pip install torch \
        "git+https://github.com/Ampixa/talkinghead.git@887c7fc0581cd58ec68ab5f3951722befa861109"

The picture needs a front-facing invented person (never a real one) with his mouth closed.
"""
import json
import os
import sys

import cv2
import numpy as np

MAX_SIDE = 1920


def even_picture(path, out):
    """A copy no bigger than MAX_SIDE with even sides: the library crashes resizing an odd-sized picture itself."""
    image = cv2.imread(path, cv2.IMREAD_COLOR)
    if image is None:
        raise SystemExit(f"can't read the anchor picture {path}")
    height, width = image.shape[:2]
    scale = min(1.0, MAX_SIDE / max(height, width))
    if scale < 1:
        image = cv2.resize(image, (round(width * scale), round(height * scale)), interpolation=cv2.INTER_AREA)
    image = image[: image.shape[0] // 2 * 2, : image.shape[1] // 2 * 2]
    cv2.imwrite(out, image)
    return image.shape[1], image.shape[0]


def fit_screen(screen, overlay, corners, size):
    image = cv2.cvtColor(cv2.imread(screen, cv2.IMREAD_COLOR), cv2.COLOR_BGR2BGRA)
    height, width = image.shape[:2]
    source = np.float32([[0, 0], [width, 0], [width, height], [0, height]])
    target = np.float32([[x * size[0], y * size[1]] for x, y in corners])
    cv2.imwrite(overlay, cv2.warpPerspective(image, cv2.getPerspectiveTransform(source, target), size, flags=cv2.INTER_AREA))


def main(jobs_path):
    jobs = json.load(open(jobs_path))
    picture = os.path.join(os.path.dirname(os.path.abspath(jobs_path)), "picture.png")
    size = even_picture(jobs["picture"], picture)
    for shot in jobs["shots"]:
        fit_screen(shot["screen"], shot["overlay"], jobs["corners"], size)

    waiting = [shot for shot in jobs["shots"] if not os.path.exists(shot["video"])]
    if not waiting:
        return
    from ampixa_talkinghead import Avatar

    avatar = Avatar(picture, renderer="full")
    for shot in waiting:
        partial = shot["video"] + ".part.mp4"
        avatar.speak(shot["audio"], partial)
        os.replace(partial, shot["video"])


if __name__ == "__main__":
    main(sys.argv[1])
