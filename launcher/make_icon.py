# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
"""Draw the launcher icon: a cut-corner tile with the numeral V in flat facets.

    python launcher/make_icon.py        writes launcher/icon.ico

Standard library only. Adapted from the Command Mission Recomp icon script
(GPL-3.0-only). The result is committed, so a build does not need Python.
"""
import math
import pathlib
import struct

# Coordinates on a 64-unit square. Each facet uses a flat, fully opaque color.
FACETS = [
    ((13, 30, 46), [(3, 0), (63, 0), (63, 53), (53, 63), (0, 63), (0, 4)]),
    ((27, 60, 77), [(3, 0), (51, 0), (0, 52), (0, 4)]),
    ((255, 111, 112), [(47, 4), (59, 4), (56, 7), (44, 7)]),
    ((22, 117, 157), [(9, 14), (17, 14), (26, 40)]),
    ((16, 151, 167), [(9, 14), (26, 40), (32, 58)]),
    ((111, 245, 233), [(17, 14), (24, 14), (32, 34), (26, 40)]),
    ((32, 199, 196), [(26, 40), (32, 34), (32, 58)]),
    ((216, 255, 247), [(40, 14), (47, 14), (38, 40), (32, 34)]),
    ((96, 226, 222), [(32, 34), (38, 40), (32, 58)]),
    ((35, 109, 146), [(47, 14), (55, 14), (32, 58), (38, 40)]),
]


def rgba(size):
    """Sample each pixel on a 4x4 grid and keep transparency at the tile edges."""
    side = size * 4
    canvas = bytearray(side * side * 4)
    for color, points in FACETS:
        scaled = [(x * side / 64, y * side / 64) for x, y in points]
        edges = list(zip(scaled, scaled[1:] + scaled[:1]))
        pixel = bytes((*color, 255))
        for row in range(side):
            y = row + 0.5
            xs = sorted(x1 + (y - y1) * (x2 - x1) / (y2 - y1)
                        for (x1, y1), (x2, y2) in edges if min(y1, y2) <= y < max(y1, y2))
            for first, last in zip(xs[::2], xs[1::2]):
                start, end = math.ceil(first - 0.5), math.ceil(last - 0.5)
                offset = 4 * (row * side + start)
                canvas[offset:offset + (end - start) * 4] = pixel * (end - start)
    result = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            offset = (4 * y * side + 4 * x) * 4
            samples = b''.join(canvas[i:i + 16] for i in range(offset, offset + 4 * side * 4, side * 4))
            count = sum(samples[3::4]) // 255
            if count:
                color = [sum(samples[channel::4]) // count for channel in range(3)]
                i = 4 * (y * size + x)
                result[i:i + 4] = bytes((*color, (255 * count + 8) // 16))
    return bytes(result)


def icon_image(size, pixels):
    row_size = size * 4
    xor = bytearray()
    mask = bytearray()
    for y in reversed(range(size)):
        row = pixels[y * row_size:(y + 1) * row_size]
        bgra = bytearray(row)
        bgra[0::4], bgra[2::4] = row[2::4], row[0::4]
        xor.extend(bgra)
        bits = bytearray(4 * ((size + 31) // 32))
        for x, alpha in enumerate(row[3::4]):
            if alpha == 0:
                bits[x // 8] |= 128 >> (x % 8)
        mask.extend(bits)
    return struct.pack('<IiiHHIIiiII', 40, size, 2 * size, 1, 32, 0, len(xor), 0, 0, 0, 0) + xor + mask


def windows_icon():
    images = {size: icon_image(size, rgba(size)) for size in (16, 24, 32, 48, 64, 128, 256)}
    header = bytearray(struct.pack('<HHH', 0, 1, len(images)))
    position = len(header) + 16 * len(images)
    for size, image in images.items():
        dim = size % 256
        header.extend(struct.pack('<BBBBHHII', dim, dim, 0, 0, 1, 32, len(image), position))
        position += len(image)
    return bytes(header) + b''.join(images.values())


if __name__ == '__main__':
    target = pathlib.Path(__file__).with_name('icon.ico')
    target.write_bytes(windows_icon())
    print(f'wrote {target} ({target.stat().st_size} bytes)')
