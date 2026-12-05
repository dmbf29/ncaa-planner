#!/usr/bin/env python3
"""Read the team card of the opponent picker (Dynasty > Schedule > pick a team) with Apple Vision (no AI API).

    backend/tools/roster_video/venv/bin/python tools/capture/read_team_card.py image.png

Returns {"name": "ALABAMA", "rank": 13, "rank_unread": false, "overall": 92, "offense": 91, "defense": 94, "prestige": 5.0}. The card sits on the
right of the screen (name, five stars, then the OVR/OFF/DEF badges); the logo grid on the left is ignored. `rank` is the
number printed before the name for a ranked team, else None; `rank_unread` means a rank was printed but its digit couldn't be read. Prestige is counted from the stars' pixels, half a star at a
time: Vision can't read stars, and a half-filled star is a bright left half over a hollow right half.
"""
import json
import re
import sys

from PIL import Image

from read_table import vision_items

NAME_BOX = (0.55, 0.07, 0.97, 0.22)       # x0, y0, x1, y1 as fractions of the image
STARS_BOX = (0.800, 0.312, 0.910, 0.372)
FILLED_BRIGHTNESS = 170
HALF_FILLED = 0.08                          # share of a half-star's box that must be bright (a solid star only covers ~25% of its box; an outline ~1%)
STARS_INSET, STARS_SPAN = 0.027, 0.94       # where the five stars sit inside STARS_BOX, as fractions of its width


def inside(box, w, h, cx, cy):
    return box[0] * w <= cx <= box[2] * w and box[1] * h <= cy <= box[3] * h


def read_stars(img):
    w, h = img.size
    region = img.crop((int(STARS_BOX[0] * w), int(STARS_BOX[1] * h), int(STARS_BOX[2] * w), int(STARS_BOX[3] * h))).convert("L")
    star_w = region.width * STARS_SPAN / 5
    left = region.width * STARS_INSET
    halves = []
    for star in range(5):
        for half in range(2):
            x0 = int(left + star * star_w + half * star_w / 2)
            part = region.crop((x0, 0, int(x0 + star_w / 2), region.height))
            pixels = list(part.get_flattened_data() if hasattr(part, "get_flattened_data") else part.getdata())
            halves.append(sum(1 for p in pixels if p > FILLED_BRIGHTNESS) / len(pixels) > HALF_FILLED)
    return sum(halves) * 0.5


BADGE_CENTRES = (0.790, 0.856, 0.922)     # x of the OVR / OFF / DEF circles
BADGE_NUMBER_Y = (0.375, 0.455)


def read_number(img, box, low=1, high=99, min_peak=0):
    """A number read from just its own crop, stretched: far more reliable than the full-screen pass for the badges.
    min_peak: skip a crop with no pixel this bright (stretching an empty dark crop turns its noise into digits)."""
    from PIL import ImageOps
    w, h = img.size
    crop = img.crop((int(box[0] * w), int(box[1] * h), int(box[2] * w), int(box[3] * h))).convert("L")
    if min_peak and max(crop.getextrema()) < min_peak:
        return None
    crop = ImageOps.autocontrast(crop).resize((crop.width * 3, crop.height * 3)).convert("RGB")
    for text, *_rest in sorted(vision_items(crop), key=lambda it: -it[3]):
        digits = re.sub(r"\D", "", text.translate(str.maketrans("OolI", "0011")))
        if digits and low <= int(digits) <= high:
            return int(digits)
    return None


# The boxes above are fractions of the reference framing: the picker recorded as a crop of the game (2816x1238, the
# OVR and DEF badge labels at these pixels). A full Remote Play window capture frames the card differently, so it is
# first mapped onto that framing using the same two labels.
REFERENCE_SIZE = (2816, 1238)
REFERENCE_LABELS = {"OVR": (2226.6, 551.6), "OFF": (2412.8, 551.6), "DEF": (2599.1, 551.6)}
_scale_by_size = {}   # last scale found for each screenshot size: a capture's screens all share one framing


def normalize(img, items=None):
    """Return img cropped/scaled to the reference framing; None if it isn't a team card (no OVR/OFF/DEF label: e.g. a
    screen of another app, captured before Remote Play was brought to the front). Any two labels fix the scale; Vision
    sometimes misses one (usually OVR), and with a single label the scale of an earlier screen of the same size is used."""
    items = vision_items(img) if items is None else items
    labels = {}
    for it in items:
        label = it[0].strip().upper()
        if label in REFERENCE_LABELS and label not in labels:
            labels[label] = it
    found = [label for label in REFERENCE_LABELS if label in labels]
    if len(found) >= 2:
        a, b = found[0], found[-1]
        scale = (labels[b][1] - labels[a][1]) / (REFERENCE_LABELS[b][0] - REFERENCE_LABELS[a][0])
        if scale > 0:
            _scale_by_size[img.size] = scale
    else:
        scale = _scale_by_size.get(img.size)
    if not found or not scale or scale <= 0:
        return None
    anchor = found[0]
    x0 = labels[anchor][1] - REFERENCE_LABELS[anchor][0] * scale
    y0 = labels[anchor][2] - REFERENCE_LABELS[anchor][1] * scale
    box = (round(x0), round(y0), round(x0 + REFERENCE_SIZE[0] * scale), round(y0 + REFERENCE_SIZE[1] * scale))
    if abs(scale - 1) < 0.01 and abs(box[0]) <= 4 and abs(box[1]) <= 4:
        return img  # already in the reference framing (a frame of the recording)
    return img.crop(box).resize(REFERENCE_SIZE)  # crop pads with black past the edges


def read_team_card(img, framed=False):
    """framed=True when img is already in the reference framing (frames of the picker recording)."""
    if not framed:
        img = normalize(img)
        if img is None:
            return {"name": None, "rank": None, "overall": None, "offense": None, "defense": None, "prestige": None, "rank_unread": False}
    w, h = img.size
    items = vision_items(img)

    name_items = sorted((it for it in items if inside(NAME_BOX, w, h, it[1], it[2])), key=lambda it: -it[3])
    tallest = name_items[0][3] if name_items else 0
    line = sorted((it for it in name_items if abs(it[2] - name_items[0][2]) < tallest * 0.6), key=lambda it: it[1])
    text = " ".join(it[0] for it in line).strip()
    match = re.match(r"^(\d{1,2})\s+(.+)$", text)
    rank, name = (int(match.group(1)), match.group(2)) if match else (None, text)

    # Ranked teams print their poll rank in small type just left of the name, low on the line. Vision either misses it
    # or glues it to the name as a stray glyph ("«GEORGIA"), so read that spot on its own.
    glued = False
    if rank is None and line:
        left, mid = line[0][4] / w, line[0][2] / h
        glued = bool(re.match(r"^[^A-Za-z0-9]", name or ""))
        x0 = left - 0.002 if glued else left - 0.05
        rank = read_number(img, (x0, mid - 0.02, x0 + 0.02 if glued else left - 0.004, mid + 0.05), 1, 25, min_peak=150)
    name = re.sub(r"^[^A-Za-z0-9]+", "", name or "") or None

    overall, offense, defense = (
        read_number(img, (c - 0.026, BADGE_NUMBER_Y[0], c + 0.026, BADGE_NUMBER_Y[1]), 20, 99)
        or next((int(it[0]) for it in items if abs(it[1] / w - c) < 0.03 and 0.36 < it[2] / h < 0.5 and re.fullmatch(r"[2-9]\d", it[0].strip())), None)
        for c in BADGE_CENTRES
    )
    return {"name": name or None, "rank": rank, "overall": overall, "offense": offense, "defense": defense, "prestige": read_stars(img),
            "rank_unread": rank is None and glued}


if __name__ == "__main__":
    print(json.dumps(read_team_card(Image.open(sys.argv[1]).convert("RGB"))))
