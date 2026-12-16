#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 desmou
"""Makes the Linux download from the folder scripts/package.ps1 has staged for Windows.

    python scripts/package_linux.py --stage dist/mega-man-v-X-windows-x64 --dist dist

The Linux download holds what the Windows one holds (this project's files and the patched gb-recompiled), with the
Linux launcher (launcher/launcher_linux.sh, as MegaManVRecomp) in place of MegaManVRecomp.exe, and the launcher's
icon as icon.png for the applications menu. Text files get LF line endings (the staged gb-recompiled has Windows
ones), scripts get the executable bit, and the archive is the same bytes for the same files: entries sorted, one
fixed time, no owner. The build id the stage holds is checked against the files as packed, computed as
scripts/build.sh computes it, so the Linux launcher and its build agree on what is current.
Standard library only. Prints the archive's file name.
"""
import argparse
import gzip
import hashlib
import importlib.util
import struct
import sys
import tarfile
import zlib
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent
# Importing launcher/make_icon.py must leave no __pycache__ in the checkout the release is made from.
sys.dont_write_bytecode = True
LAUNCHER = 'MegaManVRecomp'
WINDOWS_LAUNCHER = 'MegaManVRecomp.exe'
MTIME = 946684800  # 2000-01-01
# What the launcher needs beside it, as launcher_linux.sh checks
NEEDED = ('VERSION', 'BUILD_ID', 'rom_identity.txt', 'dx_identity.txt', 'buster_identity.txt', 'framework_pins.txt',
          'recomplauncher.json', 'scripts/build.sh', 'scripts/patch_rom.py', 'scripts/test.sh',
          'gb-recompiled/.mmv-prepared', 'gb-recompiled/runtime/include/gbrt.h')
# The files scripts/build.sh and build.ps1 take the build id from, in their order
ID_FILES = ('patches/gb-recompiled-runtime.patch', 'src/mmv_enhancements.c', 'entry_points.txt', 'entry_points_dx.txt',
            'dx_identity.txt', 'entry_points_buster.txt', 'entry_points_dxbuster.txt', 'buster_identity.txt')


def key_values(data):
    found = {}
    for line in data.decode('utf-8').splitlines():
        name, equals, value = line.partition('=')
        if equals and '#' not in name and name.strip():
            found.setdefault(name.strip(), value.strip())
    return found


def build_id(files):
    pins = key_values(files['framework_pins.txt'][0])
    parts = ['format=2', f"framework={pins['gb-recompiled']}", f"sdl2={pins['sdl2']}"]
    parts += [hashlib.sha256(files[name][0]).hexdigest() for name in ID_FILES]
    return hashlib.sha256(' '.join(parts).encode('ascii')).hexdigest()[:16]


def icon_png(size=256):
    spec = importlib.util.spec_from_file_location('make_icon', ROOT / 'launcher' / 'make_icon.py')
    make_icon = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(make_icon)
    pixels = make_icon.rgba(size)
    rows = b''.join(b'\0' + pixels[y * size * 4:(y + 1) * size * 4] for y in range(size))

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xFFFFFFFF)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)) +
            chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))


def linux_text(name, data):
    """LF line endings for a text file (no NUL byte), except the batch files cmd.exe needs as they are."""
    if b'\0' in data or name.endswith(('.cmd', '.bat')):
        return data
    return data.replace(b'\r\n', b'\n')


def mode_of(name):
    if name == LAUNCHER or name.endswith('.sh') or (name.startswith('scripts/') and name.endswith('.py')):
        return 0o755
    return 0o644


def staged_files(stage):
    files = {}
    for path in sorted(stage.rglob('*')):
        if not path.is_file():
            continue
        name = path.relative_to(stage).as_posix()
        if name == WINDOWS_LAUNCHER:
            continue
        files[name] = (linux_text(name, path.read_bytes()), mode_of(name))
    files[LAUNCHER] = (linux_text(LAUNCHER, (ROOT / 'launcher' / 'launcher_linux.sh').read_bytes()), 0o755)
    files['icon.png'] = (icon_png(), 0o644)
    return files


def write_tarball(target, prefix, files):
    """A gzip tar of files (name -> (data, mode)) below prefix: the same bytes for the same files."""
    entries = {prefix: None}
    for name in files:
        parent = PurePosixPath(name).parent
        while str(parent) != '.':
            entries[f'{prefix}/{parent}'] = None
            parent = parent.parent
        entries[f'{prefix}/{name}'] = files[name]
    with open(target, 'xb') as raw, \
            gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0, compresslevel=9) as packed, \
            tarfile.open(fileobj=packed, mode='w', format=tarfile.PAX_FORMAT) as archive:
        for path in sorted(entries):
            item = tarfile.TarInfo(path)
            item.mtime, item.uid, item.gid, item.uname, item.gname = MTIME, 0, 0, '', ''
            if entries[path] is None:
                item.type, item.mode = tarfile.DIRTYPE, 0o755
                archive.addfile(item)
            else:
                data, item.mode = entries[path]
                item.size = len(data)
                archive.addfile(item, _Reader(data))


class _Reader:
    def __init__(self, data):
        self.data, self.at = data, 0

    def read(self, size=-1):
        end = len(self.data) if size is None or size < 0 else self.at + size
        chunk = self.data[self.at:end]
        self.at += len(chunk)
        return chunk


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--stage', required=True, type=Path, help='the folder scripts/package.ps1 staged for Windows')
    parser.add_argument('--dist', required=True, type=Path, help='where the archive is written')
    args = parser.parse_args()
    stage = args.stage.resolve()
    if not (stage / WINDOWS_LAUNCHER).is_file():
        sys.exit(f'{stage} is not a staged Windows download: {WINDOWS_LAUNCHER} is missing.')
    files = staged_files(stage)
    missing = [name for name in NEEDED if name not in files]
    if missing:
        sys.exit('The stage lacks files the Linux launcher needs: ' + ', '.join(missing))
    version = files['VERSION'][0].decode('ascii').strip()
    staged_id = files['BUILD_ID'][0].decode('ascii').strip()
    if build_id(files) != staged_id:
        sys.exit(f'BUILD_ID {staged_id} is not the id of the files packed for Linux ({build_id(files)}).')
    if b'GBRT_HOST_TRAP_ADDR' not in files['gb-recompiled/runtime/include/gbrt.h'][0]:
        sys.exit('The runtime patch is not applied to the staged gb-recompiled.')
    name = f'mega-man-v-{version}-linux-x64'
    target = args.dist.resolve() / f'{name}.tar.gz'
    if target.exists():
        target.unlink()
    write_tarball(target, name, files)
    with tarfile.open(target) as archive:
        members = {member.name: member for member in archive.getmembers()}
    if members[f'{name}/{LAUNCHER}'].mode != 0o755 or len([m for m in members.values() if m.isfile()]) != len(files):
        sys.exit(f'{target} did not read back as written.')
    print(target.name)


if __name__ == '__main__':
    main()
