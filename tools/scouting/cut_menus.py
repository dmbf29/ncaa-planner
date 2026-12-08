"""Cuts the game's menus out of a stream recording: play call, stats comparisons, kicker range and the pause screen.
Everything else stays (pre-snap, the play, replays, celebrations, cutscenes), so a 45-minute game comes out around 30.

    backend/tools/roster_video/venv/bin/python tools/scouting/cut_menus.py streams/x/2026-12-08_09-55-39.ts END out.mp4

END is where the game ends in the recording (seconds; GameScoring::Edges#final_end). Writes out.mp4 and out.cuts.json
(the kept [start, end] stretches).

Menus: every menu screen has dark gray panels across the lower part of the frame (the play cards, and the strip under
them), the same test as backend/app/services/game_scoring/menu_frame.rb. The pause screen has a dark list down the left
and a navy background. Checked on the 2029 games: menus score 0.99-1.79, field shots at most 0.79.

Timing: every STEP-th decoded frame is read, at n / frame rate seconds (these recordings are constant 29.97 fps from a
keyframe at 0); `-vf fps` would be ~0.2 s off. Pieces are cut by seeking SEEK_PREROLL s early and trimming with the
trim filters, because a plain `-ss T -i` on these .ts files can land up to ~1.6 s late.
"""
import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import numpy as np

W, H = 64, 36
STEP = 8  # frames between reads (~0.27 s)
BANDS = [(0.58, 0.80), (0.82, 0.90)]
MENU = 0.9  # summed dark-gray share of BANDS
FILL = 1.0  # field shots this short between two menus are part of the menu (a fade)
MIN_MENU = 1.0  # menu runs shorter than this are left in (a flicker)
PAD = 0.5  # seconds cut on each side of a menu (its fade in and out)
MIN_KEEP = 0.5
SEEK_PREROLL = 3


def frame_rate(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=r_frame_rate",
                          "-of", "csv=p=0", path], capture_output=True, text=True).stdout.split()[0]
    num, den = out.split("/")
    return int(num) / int(den)


def dark(a):
    return (a.max(axis=-1) < 70) & ((a.max(axis=-1).astype(int) - a.min(axis=-1)) < 18)


def is_menu(a):
    score = sum(dark(a[int(H * y0):int(H * y1)]).mean() for y0, y1 in BANDS)
    if score > MENU:
        return True
    left = dark(a[int(H * .15):int(H * .95), :int(W * .2)]).mean()
    body = a[int(H * .1):int(H * .9), int(W * .2):].astype(int)
    r, g, b = body[..., 0], body[..., 1], body[..., 2]
    navy = ((b > r + 15) & (b > g) & (b < 140)).mean()
    return left >= 0.45 and navy >= 0.4  # the pause screen


def scan(path, end):
    """[(time, menu?)] every STEP frames up to `end`."""
    rate = frame_rate(path)
    proc = subprocess.Popen(["ffmpeg", "-nostdin", "-v", "error", "-i", path, "-t", str(end),
                             "-vf", f"select='not(mod(n\\,{STEP}))',scale={W}:{H}", "-fps_mode", "passthrough",
                             "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
    out, k, size = [], 0, W * H * 3
    while True:
        buf = proc.stdout.read(size)
        if len(buf) < size:
            break
        out.append((k * STEP / rate, is_menu(np.frombuffer(buf, np.uint8).reshape(H, W, 3))))
        k += 1
    proc.wait()
    return out


def keep_ranges(frames, end):
    step = frames[1][0] - frames[0][0]
    flags = [m for _, m in frames]

    def runs():
        out, start = [], None
        for i, f in enumerate(flags + [False]):
            if f and start is None:
                start = i
            if not f and start is not None:
                out.append((start, i))
                start = None
        return out

    first = runs()
    for (_, a_end), (b_start, _) in zip(first, first[1:]):
        if (b_start - a_end) * step <= FILL:
            flags[a_end:b_start] = [True] * (b_start - a_end)
    menus = [(frames[a][0] - PAD, frames[b - 1][0] + step + PAD) for a, b in runs() if (b - a) * step >= MIN_MENU]
    keep, t = [], 0.0
    for a, b in menus:
        if a - t > MIN_KEEP:
            keep.append([round(t, 3), round(a, 3)])
        t = max(t, b)
    if end - t > MIN_KEEP:
        keep.append([round(t, 3), round(end, 3)])
    return keep


def cut(path, start, finish, out):
    pre = min(start, SEEK_PREROLL)
    length = finish - start
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-ss", f"{start - pre:.3f}", "-i", path,
                    "-vf", f"trim=start={pre:.3f}:duration={length:.3f},setpts=PTS-STARTPTS",
                    "-af", f"atrim=start={pre:.3f}:duration={length:.3f},asetpts=PTS-STARTPTS",
                    "-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-b:a", "160k", "-ar", "48000", out], check=True)


def main(path, end, output):
    frames = scan(path, end)
    keep = keep_ranges(frames, end)
    total = sum(b - a for a, b in keep)
    print(f"{len(keep)} stretches, {total / 60:.1f} of {end / 60:.1f} min kept")
    with tempfile.TemporaryDirectory() as tmp:
        pieces = [os.path.join(tmp, f"{i:04d}.mp4") for i in range(len(keep))]
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(lambda job: cut(path, *job[0], job[1]), zip(keep, pieces)))
        listing = os.path.join(tmp, "list.txt")
        with open(listing, "w") as f:
            f.writelines(f"file '{p}'\n" for p in pieces)
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", listing,
                        "-c", "copy", "-movflags", "+faststart", output], check=True)
    with open(os.path.splitext(output)[0] + ".cuts.json", "w") as f:
        json.dump({"source": path, "end": end, "keep": keep}, f)
    print(output)


if __name__ == "__main__":
    main(sys.argv[1], float(sys.argv[2]), sys.argv[3])
