"""Decode the on-disk Finder store separately from the writer."""
import io
import plistlib
import struct
from pathlib import Path
import sys


def verify(root):
    data = io.BytesIO((root / '.DS_Store').read_bytes())

    def read(fmt):
        fmt = '>' + fmt
        return struct.unpack(fmt, data.read(struct.calcsize(fmt)))

    version, magic, allocator, size, duplicate = read('I4sIII')
    assert version == 1 and magic == b'Bud1' and allocator == duplicate
    data.seek(4 + allocator)
    count, _ = read('II')
    assert count == 3
    addresses = read('3I')

    def block(index):
        addr = addresses[index]
        data.seek(4 + (addr & ~31))
        return 1 << (addr & 31)

    assert block(0) == size
    data.seek(8 + 1024, 1)
    assert read('IB4sI') == (1, 4, b'DSDB', 1)
    regions = [(b & ~31, 1 << (b & 31)) for b in addresses]
    for power in range(32):
        for _ in range(read('I')[0]):
            regions.append((read('I')[0], 1 << power))
    cursor = 32
    for start, length in sorted(regions):
        assert start == cursor and start % length == 0
        cursor += length
    assert cursor == 1 << 31

    block(1)
    page, depth, records, nodes, pagesize = read('IIIII')
    assert depth == 0 and nodes == 1 and block(page) == pagesize
    assert records == 6 and read('II') == (0, records)
    values = {}
    for _ in range(records):
        name = data.read(2 * read('I')[0]).decode('utf-16be')
        key, kind = read('4s4s')
        value = data.read(read('I')[0] if kind == b'blob' else 4)
        values[name, key] = value
    assert values['.', b'vstl'] == b'icnv'
    window = plistlib.loads(values['.', b'bwsp'])
    icons = plistlib.loads(values['.', b'icvp'])
    assert window['WindowBounds'].endswith('{720, 448}}')
    assert not window['ShowToolbar'] and not window['ShowSidebar']
    assert icons['arrangeBy'] == 'none' and icons['iconSize'] == 108
    assert icons['backgroundType'] == 2
    assert b'/.background/Install.tiff' in icons['backgroundImageAlias']
    for name, x in [('SnapDeck.app', 188), ('Applications', 532)]:
        assert struct.unpack('>IIII', values[name, b'Iloc'])[:2] == (x, 247)
    print('Decoded Finder store: 720x448, icons 108, app (188,247), folder (532,247)')


if __name__ == '__main__':
    if not __debug__:
        sys.exit('Finder store verification needs assertions')
    verify(Path(sys.argv[1]))
