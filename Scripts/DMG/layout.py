"""A single, fixed-size Finder icon-view store, built without Finder or templates."""
import os
import plistlib
import struct
import sys
from pathlib import Path


def require(ok, detail):
    if not ok:
        raise ValueError(detail)


def u32(*words):
    return struct.pack('>' + len(words) * 'I', *words)


def record(name, key, kind, value):
    if kind == b'blob':
        value = u32(len(value)) + value
    return u32(len(name)) + name.encode('utf-16be') + key + kind + value


def plist(values):
    return plistlib.dumps(values, fmt=plistlib.FMT_BINARY)


def local_alias(data):
    # Carbon may include a nested alias to the build machine's writable DMG.
    # Retain only the on-volume target. Drop tag 20 and its volume flag.
    require(data[6:8] == b'\0\x02' and data[10:19] == b'\x08SnapDeck', 'Alias format')
    result = bytearray(data[:150])
    pos = 150
    while pos < len(data):
        tag, n = struct.unpack_from('>hH', data, pos)
        end = pos+4+n+(n%2)
        require(end <= len(data), 'Truncated alias')
        if tag == 20:
            result[136] &= ~4
        else:
            require(tag in {-1, 0, 1, 2, 14, 15, 16, 17, 18, 19}, 'Unknown alias field')
            result.extend(data[pos:end])
        pos = end
    require(result.endswith(b'\xff\xff\0\0'), 'Alias terminator')
    struct.pack_into('>H', result, 4, len(result))
    return bytes(result)


def layout(alias):
    require(b'/private/' not in alias and b'/Users/' not in alias and b'.build' not in alias,
            'Local path in background alias')
    window = dict(WindowBounds='{{160, 140}, {720, 448}}', ShowPathbar=False,
                  ShowStatusBar=False, ShowSidebar=False, ShowToolbar=False,
                  ShowTabView=False, ContainerShowSidebar=False, SidebarWidth=0)
    icons = dict(viewOptionsVersion=1, backgroundType=2, backgroundImageAlias=alias,
                 backgroundColorRed=1., backgroundColorGreen=1., backgroundColorBlue=1.,
                 gridOffsetX=0., gridOffsetY=0., gridSpacing=100., arrangeBy='none',
                 showIconPreview=True, showItemInfo=False, labelOnBottom=True,
                 textSize=13., iconSize=108., scrollPositionX=0., scrollPositionY=0.)
    entries = [
        record('.', b'bwsp', b'blob', plist(window)),
        record('.', b'icvp', b'blob', plist(icons)),
        record('.', b'vSrn', b'long', u32(1)),
        record('.', b'vstl', b'type', b'icnv'),
        record('Applications', b'Iloc', b'blob', u32(532, 247, 0xffffffff, 0xffff0000)),
        record('SnapDeck.app', b'Iloc', b'blob', u32(188, 247, 0xffffffff, 0xffff0000)),
    ]
    # Offsets are relative to byte four. Blocks 0/1/2 hold allocator, DSDB and leaf.
    header = b'Bud1' + u32(2048, 2048, 2048, 0x100c, 0x87, 0x200b, 0)
    tree = u32(2, 0, len(entries), 1, 4096)
    allocator = u32(3, 0) + u32(2048 | 11, 32 | 5, 4096 | 12).ljust(1024, b'\0')
    allocator += u32(1) + b'\x04DSDB' + u32(1)
    for k in range(32):
        allocator += u32(1, 1 << k) if 6 <= k <= 10 or 13 <= k <= 30 else u32(0)
    leaf = u32(0, len(entries)) + b''.join(entries)
    require(len(allocator) <= 2048 and len(leaf) <= 4096, 'Store capacity exceeded')
    return (u32(1) + (header + tree).ljust(2048, b'\0') + allocator.ljust(2048, b'\0')
            + leaf.ljust(4096, b'\0'))


if __name__ == '__main__':
    mode, volume, alias_path = sys.argv[1:]
    root = Path(volume)
    require(os.path.ismount(root), 'Expected a separate volume')
    ds = root / '.DS_Store'
    expected = layout(Path(alias_path).read_bytes())
    if mode == 'write':
        with ds.open('xb') as f:
            f.write(expected)
    elif mode == 'verify':
        require(os.statvfs(root).f_flag & os.ST_RDONLY, 'Writable mount')
        require(ds.read_bytes() == expected, 'Unexpected icon view or positions')
        require(sorted(x.name for x in root.iterdir() if not x.name.startswith('.'))
                == ['Applications', 'SnapDeck.app'], 'Unexpected visible contents')
        require(os.readlink(root / 'Applications') == '/Applications', 'Wrong link')
        require(not (root / 'SnapDeck.app').is_symlink(), 'App symlink')
        print('Read-only volume, contents, symlink, icon coordinates and view settings verified')
    else:
        raise ValueError(mode)
