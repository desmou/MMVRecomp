#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
"""The ROM and patch steps of scripts/build.sh that bash cannot do itself: taking a file out of a .zip, and
applying a BPS or IPS patch. scripts/build.ps1 does the same in PowerShell on Windows. Standard library only.

    patch_rom.py from-zip <zip> <size> <sha1|sha256> <digest> <out>
                                    writes the entry of that size and digest to out
    patch_rom.py bps <patch> <source> <out>
                                    writes source with the BPS patch applied
    patch_rom.py ips <patch> <source> <out>
                                    writes source with the IPS patch applied

Exit codes: 0 done; 3 the .zip holds no such file; 4 the .zip cannot be read; 5 the patch is damaged or for
another ROM, with the reason on stderr; 2 wrong arguments.
"""
import hashlib
import sys
import zipfile
from pathlib import Path


class Damaged(Exception):
    pass


def from_zip(archive, size, kind, digest, out):
    try:
        with zipfile.ZipFile(archive) as opened:
            for entry in opened.infolist():
                if entry.is_dir() or entry.file_size != size:
                    continue
                data = opened.read(entry)
                if hashlib.new(kind, data).hexdigest() == digest:
                    Path(out).write_bytes(data)
                    return 0
    except (OSError, zipfile.BadZipFile, NotImplementedError, RuntimeError):
        return 4
    return 3


def apply_bps(bps, source):
    """BPS: a header, actions that copy from the source, the patch or the output, and three CRC32s."""
    at = 4

    def number():
        nonlocal at
        value, shift = 0, 1
        while True:
            if at >= len(bps):
                raise Damaged('The patch is damaged.')
            byte = bps[at]
            at += 1
            value += (byte & 0x7F) * shift
            if byte & 0x80:
                return value
            shift <<= 7
            value += shift

    if len(bps) < 19 or bps[:4] != b'BPS1':
        raise Damaged('The patch is not a BPS file.')
    source_size, target_size, metadata = number(), number(), number()
    at += metadata
    if source_size != len(source):
        raise Damaged('The patch is for a different ROM.')
    target = bytearray(target_size)
    end = len(bps) - 12
    o = source_at = target_at = 0
    while at < end:
        action = number()
        length = (action >> 2) + 1
        if o + length > target_size:
            raise Damaged('The patch is damaged.')
        kind = action & 3
        if kind == 0:
            target[o:o + length] = source[o:o + length]
        elif kind == 1:
            target[o:o + length] = bps[at:at + length]
            at += length
        elif kind == 2:
            move = number()
            source_at += -(move >> 1) if move & 1 else move >> 1
            if source_at < 0 or source_at + length > len(source):
                raise Damaged('The patch is damaged.')
            target[o:o + length] = source[source_at:source_at + length]
            source_at += length
        else:
            move = number()
            target_at += -(move >> 1) if move & 1 else move >> 1
            if target_at < 0 or target_at >= o:
                raise Damaged('The patch is damaged.')
            # The run may reach into the bytes it is writing, which repeats them: copy byte by byte.
            for i in range(length):
                target[o + i] = target[target_at + i]
            target_at += length
        o += length
    if o != target_size:
        raise Damaged('The patch is damaged.')
    return bytes(target)


def apply_ips(ips, source):
    """IPS: "PATCH", then records of a 3-byte offset and 2-byte length (0: a run of one byte), then "EOF"."""
    if len(ips) < 8 or ips[:5] != b'PATCH':
        raise Damaged('The patch is not an IPS file.')
    target = bytearray(source)
    at = 5
    while True:
        if at + 3 > len(ips):
            raise Damaged('The patch is damaged.')
        if ips[at:at + 3] == b'EOF':
            break
        if at + 5 > len(ips):
            raise Damaged('The patch is damaged.')
        offset = int.from_bytes(ips[at:at + 3], 'big')
        length = int.from_bytes(ips[at + 3:at + 5], 'big')
        at += 5
        if length:
            if at + length > len(ips) or offset + length > len(target):
                raise Damaged('The patch is damaged.')
            target[offset:offset + length] = ips[at:at + length]
            at += length
        else:
            if at + 3 > len(ips):
                raise Damaged('The patch is damaged.')
            length = int.from_bytes(ips[at:at + 2], 'big')
            if offset + length > len(target):
                raise Damaged('The patch is damaged.')
            target[offset:offset + length] = ips[at + 2:at + 3] * length
            at += 3
    return bytes(target)


def main(argv):
    if len(argv) == 6 and argv[0] == 'from-zip' and argv[3] in ('sha1', 'sha256') and argv[2].isdigit():
        return from_zip(argv[1], int(argv[2]), argv[3], argv[4].lower(), argv[5])
    if len(argv) == 4 and argv[0] in ('bps', 'ips'):
        apply = apply_bps if argv[0] == 'bps' else apply_ips
        try:
            result = apply(Path(argv[1]).read_bytes(), Path(argv[2]).read_bytes())
        except Damaged as reason:
            print(reason, file=sys.stderr)
            return 5
        Path(argv[3]).write_bytes(result)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
