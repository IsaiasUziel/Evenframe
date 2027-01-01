#!/usr/bin/env python3
"""Draws the Evenframe logo and writes it in the two formats the project uses.

    python3 tools/make_logo.py

    media/logo.png   400 x 400, for the README and the project page
    media/icon.tga   64 x 64, 32 bits, uncompressed: the texture the game loads

Standard library only. The drawing is a rounded tile, a frame, and four bars of the same
height at the same distance from each other: frames that arrive at an even pace. Shapes are
signed distance functions, so the same code draws both sizes with smooth edges. The files
hold pixels and nothing else: no text chunks, no dates.
"""

import os
import struct
import zlib

TOP = (28, 43, 69)       # tile, upper edge
BOTTOM = (14, 22, 36)    # tile, lower edge
FRAME = (234, 242, 255)
BARS = (102, 204, 255)


def rounded_box(x, y, cx, cy, hx, hy, radius):
    """Distance from (x, y) to a rounded rectangle; negative inside."""
    qx = abs(x - cx) - (hx - radius)
    qy = abs(y - cy) - (hy - radius)
    outside = (max(qx, 0.0) ** 2 + max(qy, 0.0) ** 2) ** 0.5
    return outside + min(max(qx, qy), 0.0) - radius


def coverage(distance):
    """How much of a pixel a shape covers, from its distance in pixels."""
    return min(1.0, max(0.0, 0.5 - distance))


def over(pixel, colour, alpha):
    """Puts a colour with some opacity on top of a pixel (r, g, b, a; all 0..1)."""
    r, g, b, a = pixel
    out = alpha + a * (1.0 - alpha)
    if out <= 0.0:
        return (0.0, 0.0, 0.0, 0.0)
    mix = [(c * alpha + p * a * (1.0 - alpha)) / out for c, p in zip(colour, (r, g, b))]
    return (mix[0], mix[1], mix[2], out)


def draw(size):
    """Rows of (r, g, b, a) bytes, top row first."""
    s = float(size)
    rows = []
    for row in range(size):
        y = row + 0.5
        shade = row / (s - 1.0)
        tile = tuple((TOP[i] + (BOTTOM[i] - TOP[i]) * shade) / 255.0 for i in range(3))
        line = bytearray()
        for column in range(size):
            x = column + 0.5
            pixel = (0.0, 0.0, 0.0, 0.0)
            pixel = over(pixel, tile, coverage(rounded_box(x, y, s / 2, s / 2, s * 0.47, s * 0.47, s * 0.2)))
            ring = abs(rounded_box(x, y, s / 2, s / 2, s * 0.3, s * 0.3, s * 0.075)) - s * 0.0225
            pixel = over(pixel, tuple(c / 255.0 for c in FRAME), coverage(ring))
            for step in (-1.5, -0.5, 0.5, 1.5):
                bar = rounded_box(x, y, s / 2 + step * s * 0.105, s / 2, s * 0.0275, s * 0.15, s * 0.0275)
                pixel = over(pixel, tuple(c / 255.0 for c in BARS), coverage(bar))
            line += bytes(int(round(channel * 255.0)) for channel in pixel)
        rows.append(bytes(line))
    return rows


def write_png(path, size, rows):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + row for row in rows)
    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n")
        handle.write(chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)))
        handle.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        handle.write(chunk(b"IEND", b""))


def write_tga(path, size, rows):
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 8)
    with open(path, "wb") as handle:
        handle.write(header)
        for row in reversed(rows):  # the first row of the file is the bottom one
            for index in range(0, len(row), 4):
                r, g, b, a = row[index:index + 4]
                handle.write(bytes((b, g, r, a)))


def main():
    media = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "media")
    os.makedirs(media, exist_ok=True)
    write_png(os.path.join(media, "logo.png"), 400, draw(400))
    write_tga(os.path.join(media, "icon.tga"), 64, draw(64))
    print("media/logo.png and media/icon.tga written")


if __name__ == "__main__":
    main()
