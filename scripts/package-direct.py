#!/usr/bin/env python3
"""Rebuild an existing YTMUltimate IPA with the complete proxy-free tweak.

Retains the stock app, extensions, and unrelated addons. Replaces the old main
tweak and resources, removes its obsolete launch shim, and adds the current
widget storage bridge. The installer must re-sign the resulting IPA.
"""
import argparse
import importlib.util
from pathlib import Path
import plistlib
import struct
import tempfile
import zipfile

spec = importlib.util.spec_from_file_location('repair', Path(__file__).with_name('patch-repair.py'))
repair = importlib.util.module_from_spec(spec)
spec.loader.exec_module(repair)
LEGACY_SHIM = 'YTMU_NowPlayingLaunch_v0.1.dylib'
LOAD_COMMANDS = {0xc, 0x80000018, 0x8000001f}


def without_legacy_shim(data):
    """Compact load commands only; all section/linkedit offsets remain fixed."""
    if len(data) < 32 or struct.unpack_from('<I', data)[0] != 0xfeedfacf:
        raise ValueError('Expected thin 64-bit Mach-O')
    count, size = struct.unpack_from('<II', data, 16)
    end = 32 + size
    if end > len(data):
        raise ValueError('Truncated load commands')
    pos, commands, removed = 32, [], 0
    for _ in range(count):
        if pos + 8 > end:
            raise ValueError('Truncated load command')
        cmd, length = struct.unpack_from('<II', data, pos)
        if length < 8 or pos + length > end:
            raise ValueError('Invalid load command')
        command = data[pos:pos + length]
        skip = False
        if cmd in LOAD_COMMANDS:
            if length < 24:
                raise ValueError('Truncated dylib load command')
            offset = struct.unpack_from('<I', command, 8)[0]
            if not 24 <= offset < length:
                raise ValueError('Invalid dylib name offset')
            name = command[offset:].split(b'\0')[0].decode()
            skip = name.rsplit('/', 1)[-1] == LEGACY_SHIM
        if skip:
            removed += 1
        else:
            commands.append(command)
        pos += length
    if pos != end:
        raise ValueError('Load command count disagrees with size')
    joined = b''.join(commands)
    result = bytearray(data)
    result[32:end] = joined.ljust(size, b'\0')
    struct.pack_into('<II', result, 16, count - removed, len(joined))
    return bytes(result)


def package(source, output, tweak, bridge, resources, ldid='ldid'):
    source, output, tweak, bridge, resources = map(Path, (source, output, tweak, bridge, resources))
    if source.resolve() == output.resolve():
        raise ValueError('Use a separate output')
    tweak_bytes = tweak.read_bytes()
    if b'YTMURegularYouTube' not in tweak_bytes or b'YTMUWGCore' in tweak_bytes or b'YTMUWGSettingsController' in tweak_bytes:
        raise ValueError('Expected the complete rebuilt, proxy-free tweak')
    with zipfile.ZipFile(source) as old, tempfile.TemporaryDirectory() as work:
        names = old.namelist()
        hosts = [n for n in names if n.startswith('Payload/') and n.count('/') == 2 and n.endswith('.app/Info.plist')]
        if len(hosts) != 1:
            raise ValueError('Expected exactly one app')
        root = hosts[0].removesuffix('Info.plist')
        info = plistlib.loads(old.read(hosts[0]))
        if info.get('CFBundleExecutable') != 'YouTubeMusic':
            raise ValueError('Expected YouTube Music')
        executable = root + info['CFBundleExecutable']
        target = root + 'Frameworks/YTMusicUltimate.dylib'
        if target not in names:
            raise ValueError('Expected the existing YTMusicUltimate injection')
        # Keeping this dependency prevents a partial overlay from appearing to work.
        host = without_legacy_shim(old.read(executable))
        if b'YTMusicUltimate.dylib\0' not in host:
            raise ValueError('Main tweak is not loaded by the host')
        bundle = root + 'YTMusicUltimate.bundle/'
        staged = Path(work) / 'rebuilt.ipa'
        with zipfile.ZipFile(staged, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as new:
            for entry in old.infolist():
                if entry.filename.startswith(bundle) or entry.filename == root + 'Frameworks/' + LEGACY_SHIM:
                    continue
                if entry.filename.endswith('WireGuard-THIRD_PARTY_LICENSES.txt'):
                    continue
                data = old.read(entry.filename)
                if entry.filename == executable:
                    data = host
                elif entry.filename == target:
                    data = tweak_bytes
                new.writestr(entry, data)
            for path in sorted(resources.rglob('*')):
                if not path.is_file() or path.name == '.DS_Store':
                    continue
                entry = zipfile.ZipInfo(bundle + path.relative_to(resources).as_posix())
                entry.external_attr = 0o100644 << 16
                entry.compress_type = zipfile.ZIP_DEFLATED
                new.writestr(entry, path.read_bytes())
        repair.patch(staged, output, bridge, ldid)
    with zipfile.ZipFile(output) as result:
        if result.testzip():
            raise ValueError('Output archive CRC failed')
        if result.read(target) != tweak_bytes:
            raise ValueError('Full main tweak replacement failed')
        if any(LEGACY_SHIM in n or 'WireGuard' in n for n in result.namelist()):
            raise ValueError('Obsolete shim or WireGuard asset remains')
    print(f'Built YouTube Music {info["CFBundleShortVersionString"]}: {output}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--tweak', type=Path, required=True)
    parser.add_argument('--bridge', type=Path, required=True)
    parser.add_argument('--resources', type=Path, default=Path(__file__).resolve().parents[1] / 'layout/Library/Application Support/YTMusicUltimate.bundle')
    parser.add_argument('--ldid', default='ldid')
    args = parser.parse_args()
    package(args.source, args.output, args.tweak, args.bridge, args.resources, args.ldid)
