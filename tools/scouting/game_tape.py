#!/usr/bin/env python3
"""One pass over a recorded Dynasty game: read the broadcast scoreboard twice a second and save the raw readings
(local only, no AI API). Everything else (the play-by-play log, highlights, the scoring summary) is worked out from this
file by tools/scouting/plays.py, so its rules can change without decoding the video again.

    backend/tools/roster_video/venv/bin/python tools/scouting/game_tape.py streams/douglascribs/2026-12-07_18-02-28.ts

Writes <recording>.tape.json.gz:

  {file, version, fps, duration_s, frames: [{t, c: [...], s: [left, right], a: [left, right], l: [...], r: [...]}]}

`c` is the scoreboard's centre box (ball spot, quarter, game clock, play clock, and the down & distance slot, which also
shows TOUCHDOWN / PAT GOOD / KICKOFF / FUMBLE ...) as Apple Vision's accurate reading, [text, x, y, h] in 1280x720 pixels
(x = left edge, y = centre). `s` is the two scores, read by matching the big white digits against templates
(score_digits.npz), null where a box holds no readable score (a banner or a player card over it). Vision can't be used
for them: it skips a lone digit, so 0 and often 6 never read. `a` is the arrow beside the ball spot on each side of the
clock box ("up" = the ball is in the opponent's half, "down" = in its own half, null = no arrow), read from its shape:
Vision reads the little triangle as anything from "^" to "·". `l` and `r` are the team boxes (rank and name), read every
TEAM_EVERY frames. <recording>.tape.npy holds a 64x36 grey thumbnail of every frame, for telling game action from menus
and replays without decoding the video again.

The broadcast lays the scoreboard out the same way on every channel (1080p, 720p, 480p all scale to it), so the crops are
fixed. Each field box is read on its own: reading the whole bar at once loses lone digits (a 0 score, a play clock of 7)
and merges neighbours ("181 | 4.03137" for 1st | 4:03 | 37).
"""
import gzip
import json
import os
import subprocess
import sys
import warnings
import queue
from multiprocessing import Pool

warnings.filterwarnings("ignore")

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import heartbeat  # noqa: E402

FPS = 2
W, H = 1280, 720
# at 1280x720
CENTRE = (557, 616, 723, 680)
LEFT = (330, 626, 490, 670)
RIGHT = (790, 626, 950, 670)
SCORE_BOXES = ((490, 628, 558, 666), (724, 628, 792, 666))
SPOT_BOXES = ((568, 621, 602, 631), (682, 621, 711, 631))  # the ball spot's digits and arrow, inside the clock box's border
SCALE = {"c": 4, "l": 3, "r": 3}
TEAM_EVERY = 20
THUMB = (64, 36)
VERSION = 2
DIGITS = np.load(os.path.join(os.path.dirname(os.path.abspath(__file__)), "score_digits.npz"))
DIGIT_MAX_DIST = 0.12  # a real digit matches its template within ~0.08 (99th percentile); overlays don't
DIGIT_MIN_MARGIN = 0.02
FRAME_TIMEOUT = 45  # seconds with no reading back before the readers are restarted
MAX_TRIES = 4


def glyphs(box):
    """The white glyphs in a score box, left to right, each a boolean array cut to its ink."""
    a = box.astype(int)
    white = (a.min(axis=2) > 175) & ((a.max(axis=2) - a.min(axis=2)) < 60)
    cols = white.sum(axis=0) > 1
    out, x = [], 0
    while x < len(cols):
        if cols[x]:
            start = x
            while x < len(cols) and cols[x]:
                x += 1
            g = white[:, start:x]
            rows = np.where(g.sum(axis=1) > 0)[0]
            if len(rows) and x - start >= 3 and rows[-1] - rows[0] >= 18:
                out.append(g[rows[0]:rows[-1] + 1])
        x += 1
    return out


def read_arrow(box):
    """"up" / "down" for the ball spot's arrow in one spot box, or None. The arrow is a small triangle at either end of the
    spot's ink, about half as tall as the digits; it can touch a digit, so its columns are told apart by their height."""
    ink = box.astype(int).mean(axis=2) < 150
    extent = []
    for x in range(ink.shape[1]):
        rows = np.where(ink[:, x])[0]
        extent.append(rows[-1] - rows[0] + 1 if len(rows) else 0)
    xs = [x for x, e in enumerate(extent) if e]
    for end in (xs[:8], xs[::-1][:8]):
        cols = []
        for x in end:
            if extent[x] > 6:
                break
            cols.append(x)
        if len(cols) < 3:
            continue
        tri = ink[:, min(cols):max(cols) + 1]
        rows = np.where(tri.sum(axis=1) > 0)[0]
        widths = tri[rows[0]:rows[-1] + 1].sum(axis=1)
        half = max(len(widths) // 2, 1)
        top, bottom = widths[:half].sum(), widths[-half:].sum()
        if bottom > top * 1.3:
            return "up"
        if top > bottom * 1.3:
            return "down"
    return None


def read_score(box):
    """The score in one team box, or None."""
    gs = glyphs(box)
    if not 1 <= len(gs) <= 2:
        return None
    value = 0
    for g in gs:
        norm = np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize((16, 24), Image.BILINEAR), dtype=np.float32).ravel() / 255
        dist = ((DIGITS["T"] - norm) ** 2).mean(axis=1) + 0.5 * (DIGITS["A"] - g.shape[1] / g.shape[0]) ** 2
        order = np.argsort(dist)
        if dist[order[0]] > DIGIT_MAX_DIST or dist[order[1]] - dist[order[0]] < DIGIT_MIN_MARGIN:
            return None
        value = value * 10 + int(order[0])
    return value


def read(img, box, scale):
    from ocrmac import ocrmac
    x0, y0, x1, y1 = box
    crop = img.crop(box).resize(((x1 - x0) * scale, (y1 - y0) * scale), Image.LANCZOS)
    out = []
    for text, _conf, (x, y, w, h) in ocrmac.OCR(crop, recognition_level="accurate").recognize():
        out.append([text, round(x0 + x * (x1 - x0), 1), round(y0 + (1 - y - h / 2) * (y1 - y0), 1), round(h * (y1 - y0), 1)])
    return out


def work(job):
    i, crops = job
    frame = {"t": i / FPS}
    frame["s"] = crops.pop("s")
    frame["a"] = crops.pop("a")
    for key, (box, raw) in crops.items():
        img = Image.frombytes("RGB", (box[2] - box[0], box[3] - box[1]), raw)
        frame[key] = read(img, (0, 0, img.width, img.height), SCALE[key])
        frame[key] = [[t, round(x + box[0], 1), round(y + box[1], 1), h] for t, x, y, h in frame[key]]
    return frame


def work_chunk(jobs):
    return [work(job) for job in jobs]


def frames(path):
    """(index, crops, thumbnail) for every frame at FPS."""
    proc = subprocess.Popen(["ffmpeg", "-nostdin", "-v", "fatal", "-i", path, "-vf", f"fps={FPS},scale={W}:{H}:flags=bicubic",
                             "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
    i = 0
    while True:
        buf = proc.stdout.read(W * H * 3)
        if len(buf) < W * H * 3:
            break
        heartbeat.beat()
        a = np.frombuffer(buf, np.uint8).reshape(H, W, 3)
        crops = {"c": (CENTRE, a[CENTRE[1]:CENTRE[3], CENTRE[0]:CENTRE[2]].tobytes()),
                 "s": [read_score(a[y0:y1, x0:x1]) for x0, y0, x1, y1 in SCORE_BOXES],
                 "a": [read_arrow(a[y0:y1, x0:x1]) for x0, y0, x1, y1 in SPOT_BOXES]}
        if i % TEAM_EVERY == 0:
            crops["l"] = (LEFT, a[LEFT[1]:LEFT[3], LEFT[0]:LEFT[2]].tobytes())
            crops["r"] = (RIGHT, a[RIGHT[1]:RIGHT[3], RIGHT[0]:RIGHT[2]].tobytes())
        thumb = np.asarray(Image.fromarray(a).convert("L").resize(THUMB, Image.BILINEAR))
        yield i, crops, thumb
        i += 1
    proc.wait()


def tape(path):
    """Every frame's readings, in order, and the thumbnails. Apple Vision now and then deadlocks inside a worker (a text
    request waits forever on the Neural Engine, more often while other apps use the media hardware) and that frame never
    comes back. So the whole video is decoded first, and whenever no reading arrives for FRAME_TIMEOUT seconds the pool is
    replaced and only the frames still missing are read again; after MAX_TRIES restarts in a row
    without a single new reading, whatever is still missing is left blank."""
    jobs, thumbs = [], []
    for i, crops, thumb in frames(path):
        jobs.append((i, crops))
        thumbs.append(thumb)
    out, stuck = {}, 0
    while len(out) < len(jobs) and stuck < MAX_TRIES:
        todo = [j for j in jobs if j[0] not in out]
        before = len(out)
        pool, done = Pool(8), queue.Queue()
        try:
            chunks = [todo[k:k + 4] for k in range(0, len(todo), 4)]
            for chunk in chunks:
                pool.apply_async(work_chunk, (chunk,), callback=done.put, error_callback=done.put)
            for _ in chunks:
                got = done.get(timeout=FRAME_TIMEOUT)
                if isinstance(got, BaseException):
                    raise got
                heartbeat.beat()
                for frame in got:
                    out[round(frame["t"] * FPS)] = frame
        except queue.Empty:
            print(f"Vision stalled with {len(jobs) - len(out)} frames left, restarting the readers", file=sys.stderr, flush=True)
            heartbeat.beat()  # it recovers by itself, so scout_watch.py shouldn't take this for a hang
        finally:
            pool.terminate()
            pool.join()
        stuck = stuck + 1 if len(out) == before else 0
    blank = [i for i, _ in jobs if i not in out]
    if blank:
        print(f"{len(blank)} frames left blank after {MAX_TRIES} stalls in a row", file=sys.stderr)
    frames_ = [out.get(i) or {"t": i / FPS, "c": [], "s": [None, None], "a": [None, None]} for i, _ in jobs]
    return frames_, np.stack(thumbs) if thumbs else np.zeros((0, THUMB[1], THUMB[0]), np.uint8)


def tape_file(path, force=False):
    base = path[:-3] if path.endswith(".ts") else path
    out = base + ".tape.json.gz"
    if os.path.exists(out) and not force:
        return out
    frames_, thumbs = tape(path)
    np.save(base + ".tape.npy", thumbs)
    with gzip.open(out + ".part", "wt") as fh:
        json.dump({"file": os.path.abspath(path), "version": VERSION, "fps": FPS, "duration_s": len(frames_) / FPS, "frames": frames_}, fh)
    os.replace(out + ".part", out)
    return out


if __name__ == "__main__":
    print(tape_file(sys.argv[1], force="--force" in sys.argv))
