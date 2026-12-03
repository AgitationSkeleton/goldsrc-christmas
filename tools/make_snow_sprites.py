#!/usr/bin/env python3
"""Generate the goldsrc-christmas snowflake sprites (Half-Life SPR v2).

Original artwork (a few pixels), GPL-3.0 with the rest of the project.
SPR_VP_PARALLEL (always faces the viewer) + SPR_ALPHTEST (palette index 255
is transparent). Index 255 is also coloured near-white so that, even on a
renderer that ignored alpha-test, a flake would read as a pale dot rather
than a black square.
"""
import math, os, struct, sys

SPR_VP_PARALLEL = 2
SPR_ALPHTEST = 3

FLAKES = {
    "gxmas_snow1.spr": [
        ".##.",
        "#oo#",
        "#oo#",
        ".##.",
    ],
    "gxmas_snow2.spr": [
        "..##..",
        ".#oo#.",
        "#oooo#",
        "#oooo#",
        ".#oo#.",
        "..##..",
    ],
}

def build(rows):
    h = len(rows); w = len(rows[0])
    pal = bytearray(256 * 3)
    pal[0:3] = bytes((255, 255, 255))      # core
    pal[3:6] = bytes((222, 230, 242))      # soft edge
    pal[255*3:255*3+3] = bytes((236, 241, 248))  # alpha-test key (transparent)
    px = bytearray()
    for r in rows:
        for c in r:
            px.append({"o": 0, "#": 1, ".": 255}[c])
    radius = math.sqrt((w / 2) ** 2 + (h / 2) ** 2)
    out = bytearray()
    out += b"IDSP" + struct.pack("<iii", 2, SPR_VP_PARALLEL, SPR_ALPHTEST)
    out += struct.pack("<f", radius)
    out += struct.pack("<iii", w, h, 1)          # width, height, numframes
    out += struct.pack("<f", 0.0)                # beamlength
    out += struct.pack("<i", 0)                  # synctype ST_SYNC
    out += struct.pack("<h", 256) + pal
    out += struct.pack("<i", 0)                  # SPR_SINGLE
    out += struct.pack("<iiii", -(w // 2), h // 2, w, h)
    out += px
    return bytes(out)

def main():
    dst = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "sprites")
    os.makedirs(dst, exist_ok=True)
    for name, rows in FLAKES.items():
        data = build(rows)
        with open(os.path.join(dst, name), "wb") as f:
            f.write(data)
        print(name, len(data), "bytes")

if __name__ == "__main__":
    main()
