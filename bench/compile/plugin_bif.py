"""Read just the plugin envelope in the pinned Nimony's BIF v5.

See src/lib/{bif,nifcore}.nim and src/nimony/lib/plugins.nim. A file's
pools also contain arbitrary user names; only the token references count.
"""

from io import BytesIO
from struct import unpack_from


IDENT, TAG, EXTENSION, LINE_INFO = 8, 9, 10, 11


def _uint(stream):
    """Nimony std/varints (SQLite-style, not LEB128)."""
    first = stream.read(1)
    if not first:
        raise ValueError('Missing BIF integer')
    n = first[0]
    if n <= 240:
        return n
    width = max(1, n - 247)
    tail = stream.read(width)
    if len(tail) != width:
        raise ValueError('Truncated BIF integer')
    if n <= 248:
        return 240 + 256 * (n - 241) + tail[0]
    return (2288 if n == 249 else 0) + int.from_bytes(tail, 'big')


def _entry(stream, end):
    size = _uint(stream)
    if stream.tell() + size > end:
        raise ValueError('Truncated BIF string pool')
    return stream.read(size)


def header(data, *, request=False):
    """Return the operation in (stmts IDENT ...), or the first reply's tag.

    An empty expansion or a single atom is a final reply, not a marker.
    """
    stream = BytesIO(data)
    if stream.read(8) != b'NIFBIN\x00\x05':
        raise ValueError('Expected little-endian BIF v5')
    end = int.from_bytes(stream.read(8), 'little')  # start of the index
    count, tags, strings, _, _ = (_uint(stream) for _ in range(5))
    start = (stream.tell() + 3) & ~3  # aligned uint32 token block
    if not start + 4 * count <= end < len(data):
        raise ValueError('Invalid BIF token block or index offset')
    stream.seek(start + 4 * count)
    names = [_entry(stream, end) for _ in range(tags)]

    def token(i):
        return unpack_from('<I', data, start + 4 * i)[0]

    def payload(i, limit):
        bits = token(i) >> 4
        i += 1
        if i < limit and token(i) & 15 == EXTENSION:
            bits |= (token(i) >> 4) << 28
            i += 1
        return bits, i

    i = 0
    while i < count and token(i) & 15 == TAG:
        # Tag payload: 9-bit pool id, then the subtree's body length.
        bits, i = payload(i, count)
        while i < count and token(i) & 15 in (LINE_INFO, EXTENSION):
            i += 1
        tag_id = bits & 511
        stop = i + (bits >> 9)
        if not 1 <= tag_id <= tags or stop > count:
            raise ValueError('Invalid BIF tag or subtree length')
        tag = names[tag_id - 1]
        if tag in (b'unusedname', b'dependency'):
            i = stop  # compiler sidecars precede the plugin tree
            continue
        if not request:
            return tag
        if tag != b'stmts' or i == stop or token(i) & 15 != IDENT:
            raise ValueError('Expected a plugin call (stmts IDENT ...)')
        # Every known operation is longer than the 3-byte inline limit.
        ref, _ = payload(i, stop)
        string_id = ref >> 1
        if ref & 1 or not 1 <= string_id <= strings:
            raise ValueError('Expected a pooled plugin identifier')
        for _ in range(string_id - 1):
            _entry(stream, end)
        return _entry(stream, end).decode('utf-8')
    if request:
        raise ValueError('Missing plugin call')
    return None
