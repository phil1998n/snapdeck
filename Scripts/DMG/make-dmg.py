#!/usr/bin/python3
"""Build a local, compressed SnapDeck disk image without Finder or notarization."""
import contextlib
import os
import plistlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from layout import local_alias, require

HERE = Path(__file__).resolve().parent
MOUNT = Path('/Volumes/SnapDeck')


def run(*args):
    subprocess.run(args, check=True)


def output(*args):
    return subprocess.check_output(args)


@contextlib.contextmanager
def mounted(image, readonly):
    require(not os.path.lexists(MOUNT), f'Already in use: {MOUNT}')
    options = ['-readonly'] if readonly else []
    report = output('/usr/bin/hdiutil', 'attach', '-nobrowse', '-noautoopen', '-plist',
                    *options, image)
    entries = plistlib.loads(report)['system-entities']
    disk, = [e['dev-entry'] for e in entries if re.fullmatch('/dev/disk[0-9]+', e['dev-entry'])]
    try:
        volume, = [e for e in entries if 'mount-point' in e]
        require(volume['mount-point'] == str(MOUNT) and volume['dev-entry'] == disk+'s1'
                and volume['content-hint'] == 'Apple_HFS' and os.path.ismount(MOUNT),
                f'Unexpected mount: {volume}')
        match = f"{volume['dev-entry']} on {MOUNT} ("
        require(any(line.startswith(match) and 'nobrowse' in line
                    for line in output('/sbin/mount').decode().splitlines()), 'Unexpected device')
        require(bool(os.statvfs(MOUNT).f_flag & os.ST_RDONLY) == readonly, 'Unexpected mount mode')
        yield MOUNT
    finally:
        run('/usr/bin/hdiutil', 'detach', disk)


def build(app, target, scratch):
    require(app.name == 'SnapDeck.app' and app.is_dir() and not app.is_symlink(), 'Expected SnapDeck.app')
    require(target.suffix == '.dmg' and not os.path.lexists(target), 'Supply a new .dmg path')
    run('/usr/bin/codesign', '--verify', '--deep', '--strict', app)
    art = scratch/'art'
    run('/usr/bin/xcrun', 'clang', '-fobjc-arc', '-Wno-deprecated-declarations', '-framework',
        'AppKit', '-framework', 'CoreServices', HERE/'artwork.m', '-o', art)
    run(art, 'draw', app/'Contents/Resources/SnapDeck.icns', scratch/'install')
    background = scratch/'Install.tiff'
    run('/usr/bin/tiffutil', '-cathidpicheck', scratch/'install1.tif', scratch/'install2.tif',
        '-out', background)
    raw, final = scratch/'temp.dmg', scratch/'verified.dmg'
    alias = scratch/'background.alias'
    run('/usr/bin/hdiutil', 'create', '-size', '40m', '-fs', 'HFS+', '-volname', 'SnapDeck', raw)
    with mounted(raw, False) as root:
        run('/usr/bin/ditto', '--noextattr', '--norsrc', '--noacl', app, root/app.name)
        (root/'Applications').symlink_to('/Applications')
        (root/'.background').mkdir()
        path = root/'.background/Install.tiff'
        run('/bin/cp', '-X', background, path)
        run(art, 'alias', path, alias)
        alias.write_bytes(local_alias(alias.read_bytes()))
        run('/usr/bin/python3', '-B', HERE/'layout.py', 'write', root, alias)
    run('/usr/bin/hdiutil', 'convert', raw, '-format', 'UDZO', '-imagekey', 'zlib-level=9', '-o', final)
    run('/usr/bin/hdiutil', 'verify', final)
    with mounted(final, True) as root:
        run('/usr/bin/python3', '-B', HERE/'layout.py', 'verify', root, alias)
        run('/usr/bin/python3', '-B', HERE/'review.py', root)
        run(art, 'check', alias, root/'.background/Install.tiff')
        run('/usr/bin/cmp', background, root/'.background/Install.tiff')
        require({p.name for p in root.iterdir()} ==
                {'.background', '.DS_Store', 'Applications', 'SnapDeck.app'}, 'Unexpected files')
        require(list((root/'.background').iterdir()) == [root/'.background/Install.tiff'],
                'Unexpected background files')
        run('/usr/bin/diff', '-qr', app, root/app.name)
        run('/usr/bin/codesign', '--verify', '--deep', '--strict', '--verbose=2', root/app.name)
    os.link(final, target)
    run('/usr/bin/shasum', '-a', '256', target)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit('Usage: /usr/bin/python3 -B make-dmg.py path/to/SnapDeck.app new.dmg')
    app, target = [Path(p).absolute() for p in sys.argv[1:]]
    os.umask(0o022)
    with tempfile.TemporaryDirectory(prefix='.snapdeck-', dir=target.parent) as tmp:
        build(app, target, Path(tmp))
