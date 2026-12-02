#!/usr/bin/env python3
"""Draws Barbatana, Finbar's original pixel-art shark, and writes the default pack.

Usage: python3 tools/gen-default-pack.py Packs/barbatana [--sheet docs/barbatana-sheet.png]

Everything is drawn from code (no source images), so the art is original and
can be released under CC BY 4.0. Replace it with your own sprites any time.
"""

import argparse
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pixelgif as pg  # noqa: E402

W, H = 48, 30          # logical canvas; written at 2x → 96×60 px (30 pt tall on the Touch Bar)
SCALE = 2

C = {name: pg.hex_color(value) for name, value in {
    "outline": "#17212c",
    "back": "#4b6a86",
    "body": "#5f83a1",
    "belly": "#e6eef3",
    "gill": "#3b566e",
    "eye": "#0a0e13",
    "shine": "#ffffff",
    "mouth": "#3a1d2a",
    "teeth": "#ffffff",
    "blush": "#f08aa6",
    "bubble": "#8fd3f4",
    "zzz": "#cfe3f0",
    "spark": "#ffd45c",
    "red": "#e5484d",
    "speed": "#8fd3f4",
}.items()}

GLYPHS = {
    "?": ["###", "..#", ".##", "...", ".#."],
    "!": ["#", "#", "#", ".", "#"],
    "z": ["###", "..#", ".#.", "#..", "###"],
    "Z": ["####", "..#.", ".#..", "####"],
    "+": [".#.", "###", ".#."],
    "x": ["#.#", ".#.", "#.#"],
    "o": [".#.", "#.#", ".#."],
    ".": ["#"],
    "-": ["###"],
}


def put(img, x, y, color):
    if 0 <= x < W and 0 <= y < H:
        img[y][x] = color


def glyph(img, ch, x, y, color):
    for dy, row in enumerate(GLYPHS[ch]):
        for dx, c in enumerate(row):
            if c == "#":
                put(img, x + dx, y + dy, color)


def in_triangle(px, py, a, b, c):
    def sign(p1, p2, p3):
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
    p = (px + 0.5, py + 0.5)
    d1, d2, d3 = sign(p, a, b), sign(p, b, c), sign(p, c, a)
    has_neg = d1 < 0 or d2 < 0 or d3 < 0
    has_pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (has_neg and has_pos)


def shark(img, ox, oy, tail=0, eyes="open", mouth="closed", tint=None, blush=False):
    """Draws the shark facing right with its local origin at (ox, oy)."""
    cy = 10
    mask = {}  # (x, y) -> color

    # Body: tapered toward the tail, rounded at the nose.
    for x in range(6, 38):
        t = (x - 6) / 31
        top = 1 + 5.2 * math.sin(math.pi * t ** 1.6)
        bottom = 1 + 4.2 * math.sin(math.pi * t ** 1.6)
        for y in range(0, 20):
            if cy - top <= y + 0.5 <= cy + bottom + 0.5:
                if y >= cy + 1:
                    mask[(x, y)] = C["belly"]
                elif y <= cy - 3:
                    mask[(x, y)] = C["back"]
                else:
                    mask[(x, y)] = C["body"]

    def tri(a, b, c, color):
        xs = [p[0] for p in (a, b, c)]
        ys = [p[1] for p in (a, b, c)]
        for y in range(int(min(ys)) - 1, int(max(ys)) + 2):
            for x in range(int(min(xs)) - 1, int(max(xs)) + 2):
                if in_triangle(x, y, a, b, c):
                    mask[(x, y)] = color

    tri((17.5, cy - 10.5), (19.5, cy - 4), (27, cy - 4), C["back"])            # dorsal fin
    tri((23, cy + 2.5), (29, cy + 2.5), (20.5, cy + 8.5), C["body"])          # pectoral fin
    body_keys = set(mask)
    tri((9.5, cy - 2.5), (9.5, cy + 1.5), (0, cy - 8.5 + tail), C["back"])     # tail, upper lobe
    tri((9.5, cy - 0.5), (9.5, cy + 3), (1.5, cy + 6.5 + tail), C["body"])     # tail, lower lobe
    thin = set(mask) - body_keys  # thin parts get a softer edge so they stay visible on black

    if tint:
        mask = {k: blend(v, tint, 0.45) if v != C["belly"] else blend(v, tint, 0.25) for k, v in mask.items()}

    # Outline: mask pixels touching the outside.
    for (x, y), color in mask.items():
        edge = any((x + dx, y + dy) not in mask for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        edge_color = C["gill"] if (x, y) in thin else C["outline"]
        put(img, ox + x, oy + y, edge_color if edge else color)

    # Gills.
    for gx in (26, 28):
        for gy in (cy - 1, cy, cy + 1):
            put(img, ox + gx, oy + gy, C["gill"])

    # Eye.
    ex, ey = ox + 32, oy + cy - 2
    if eyes == "open":
        put(img, ex, ey, C["eye"])
        put(img, ex + 1, ey, C["eye"])
        put(img, ex, ey - 1, C["shine"])
    elif eyes == "up":
        put(img, ex, ey - 1, C["eye"])
        put(img, ex + 1, ey - 1, C["eye"])
    elif eyes == "closed":
        put(img, ex - 1, ey, C["outline"])
        put(img, ex, ey + 1, C["outline"])
        put(img, ex + 1, ey + 1, C["outline"])
    elif eyes == "x":
        glyph(img, "x", ex - 1, ey - 1, C["outline"])

    # Mouth.
    mx, my = ox + 31, oy + cy + 2
    if mouth == "closed":
        for dx in range(4):
            put(img, mx + dx, my, C["outline"])
    elif mouth == "smile":
        put(img, mx, my - 1, C["outline"])
        for dx in range(1, 4):
            put(img, mx + dx, my, C["outline"])
        put(img, mx + 4, my - 1, C["outline"])
    elif mouth == "open":
        for dx in range(5):
            put(img, mx + dx, my, C["mouth"])
            put(img, mx + dx, my + 1, C["mouth"])
        for dx in (0, 2, 4):
            put(img, mx + dx, my, C["teeth"])
    elif mouth == "wobble":
        for dx in range(4):
            put(img, mx + dx, my + (dx % 2), C["outline"])

    if blush:
        put(img, ox + 30, oy + cy, C["blush"])
        put(img, ox + 31, oy + cy, C["blush"])


def blend(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,)


# Shark placement on the canvas: occupies x 2..39, y 10..28 at rest.
OX, OY = 2, 10


def frames_idle():
    out = []
    for tail, bob in zip([0, 1, 0, -1], [0, 0, 1, 1]):
        img = pg.blank(W, H)
        shark(img, OX, OY + bob, tail=tail)
        out.append(img)
    return out, [0.18] * 4


def frames_working():
    out = []
    for i, tail in enumerate([1, -1, 1, -1]):
        img = pg.blank(W, H)
        shark(img, OX + 1, OY, tail=tail, eyes="open", mouth="closed")
        for row, length in ((OY + 6 + (i % 2), 3), (OY + 10, 4), (OY + 13 - (i % 2), 2)):
            for dx in range(length):
                put(img, dx, row, C["speed"])
        out.append(img)
    return out, [0.08] * 4


def frames_thinking():
    out = []
    for i in range(6):
        img = pg.blank(W, H)
        shark(img, OX, OY, tail=1 if i % 3 == 0 else 0, eyes="up", mouth="closed")
        for start, ch in ((0, "."), (2, "o"), (4, "o")):
            step = (i + 6 - start) % 6
            y = OY + 6 - step * 2
            if y >= 0:
                glyph(img, ch, 41 + (step % 2), y, C["bubble"])
        out.append(img)
    return out, [0.2] * 6


def frames_happy():
    out = []
    for i, lift in enumerate([0, 3, 5, 5, 3, 0]):
        img = pg.blank(W, H)
        shark(img, OX, OY - lift, tail=(-1, 1)[i % 2], eyes="closed" if lift >= 5 else "open", mouth="open", blush=True)
        if 1 <= i <= 4:
            glyph(img, "+", 42, 2 + (i % 2), C["spark"])
            glyph(img, "+", 13 - (i % 2), 3 + ((i + 1) % 2), C["spark"])
            put(img, 46, 8, C["spark"])
        out.append(img)
    return out, [0.1] * 6


def frames_error():
    out = []
    for i, dx in enumerate([0, 1, -1, 1, -1, 0]):
        img = pg.blank(W, H)
        shark(img, OX + dx, OY, tail=0, eyes="x", mouth="wobble", tint=C["red"] if i % 2 == 0 else None)
        glyph(img, "!", 40, 1, C["red"])
        glyph(img, "!", 43, 2 + (i % 2), C["red"])
        out.append(img)
    return out, [0.1] * 6


def frames_waiting():
    out = []
    for i in range(6):
        img = pg.blank(W, H)
        shark(img, OX, OY, tail=(0, 0, 1, 0, 0, -1)[i], eyes="closed" if i == 3 else "open", mouth="closed")
        glyph(img, "?", 41, 1 + (1 if i in (1, 2) else 0), C["spark"])
        out.append(img)
    return out, [0.25] * 6


def frames_sleeping():
    out = []
    for i in range(6):
        img = pg.blank(W, H)
        shark(img, OX, OY + 1 + (i // 3), tail=0, eyes="closed", mouth="closed")
        glyph(img, "z", 40, 9 - i, C["zzz"])
        if i >= 2:
            glyph(img, "Z", 43, 7 - (i - 2) * 2, C["zzz"])
        out.append(img)
    return out, [0.35] * 6


STATES = {
    "idle": (frames_idle, {"motion": "walk", "speed": 16}),
    "thinking": (frames_thinking, {"motion": "stay"}),
    "working": (frames_working, {"motion": "walk", "speed": 48}),
    "happy": (frames_happy, {"motion": "stay"}),
    "error": (frames_error, {"motion": "stay"}),
    "waiting": (frames_waiting, {"motion": "stay"}),
    "sleeping": (frames_sleeping, {"motion": "stay"}),
}

LICENSE_TEXT = """Barbatana — the default Finbar pack

The GIFs in this folder are original pixel art drawn by tools/gen-default-pack.py.
They are licensed under the Creative Commons Attribution 4.0 International
License (CC BY 4.0): https://creativecommons.org/licenses/by/4.0/

Attribution: "Barbatana" by dunkelhai and the Finbar contributors.
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out", help="output pack folder, e.g. Packs/barbatana")
    parser.add_argument("--sheet", help="also write a sprite sheet PNG (one row per state)")
    args = parser.parse_args()

    os.makedirs(args.out, exist_ok=True)
    manifest_states = {}
    sheet_rows = []
    for name, (make, options) in STATES.items():
        frames, delays = make()
        pg.write_gif(os.path.join(args.out, f"{name}.gif"), [pg.scale(f, SCALE) for f in frames], delays)
        manifest_states[name] = {"gifs": [f"{name}.gif"], **options}
        sheet_rows.append(frames)
        print(f"  {name}.gif  {len(frames)} frames")

    manifest = {
        "schemaVersion": 1,
        "name": "Barbatana",
        "author": "dunkelhai",
        "license": "CC-BY-4.0",
        "description": "A small original pixel-art shark that swims along the Touch Bar.",
        "pixelArt": True,
        "facing": "right",
        "states": manifest_states,
    }
    with open(os.path.join(args.out, "pack.json"), "w") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    with open(os.path.join(args.out, "LICENSE.txt"), "w") as f:
        f.write(LICENSE_TEXT)

    if args.sheet:
        columns = max(len(r) for r in sheet_rows)
        sheet = pg.blank(W * columns, H * len(sheet_rows))
        for r, frames in enumerate(sheet_rows):
            for c, frame in enumerate(frames):
                for y in range(H):
                    sheet[r * H + y][c * W:(c + 1) * W] = frame[y]
        os.makedirs(os.path.dirname(os.path.abspath(args.sheet)), exist_ok=True)
        pg.write_png(args.sheet, sheet)
        print(f"  sheet: {args.sheet} ({W}x{H} frames, {columns} columns)")
    print(f"Wrote pack to {args.out}")


if __name__ == "__main__":
    main()
