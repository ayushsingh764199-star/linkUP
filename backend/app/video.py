"""Prepares uploaded MP4/MOV files without re-encoding them (quality and fps stay exactly as filmed).

An MP4 is a list of boxes: [4-byte size][4-byte name][content]. Two matter here:
  mdat = the pictures and sound        moov = the index (where every frame is)

1. Phones write moov LAST, so a player must reach the end of the file before it can start.
   We move it to the front: playback starts at once ("fast start").
2. moov can also hold where the video was filmed (GPS). We blank those boxes.

Uploads can be broken or hostile, so every size is checked and any surprise means
"leave the order alone", never a crash.
"""
import struct

INSIDE = {b"trak", b"mdia", b"minf", b"stbl"}  # boxes on the way from moov to the frame tables


class Odd(ValueError):
    """The file isn't laid out the way we expect."""


def boxes(data, start: int, end: int):
    """Yields (name, start, content start, end) for the boxes between two positions."""
    count = 0
    while start < end:
        count += 1
        if end - start < 8 or count > 10_000:
            raise Odd
        size, name = struct.unpack_from(">I4s", data, start)
        head = 8
        if size == 1:  # a 64-bit size follows
            if end - start < 16:
                raise Odd
            size, head = struct.unpack_from(">Q", data, start + 8)[0], 16
        elif size == 0:  # "until the end"
            size = end - start
        if size < head or size > end - start:
            raise Odd
        yield name, start, start + head, start + size
        start += size


def blank_private(moov: bytearray, start: int = 8, end: int | None = None, depth: int = 0) -> None:
    """Turns metadata boxes (location, phone model…) into empty space of the same size."""
    for name, a, body, b in list(boxes(moov, start, len(moov) if end is None else end)):
        if name in (b"udta", b"meta", b"uuid"):
            moov[a + 4:a + 8] = b"free"
            moov[body:b] = bytes(b - body)
        elif name == b"trak" and depth < 2:
            blank_private(moov, body, b, depth + 1)


def shift_tables(moov: bytearray, start: int, end: int, before: int, by: int, depth: int = 0) -> None:
    """Frame positions that lie before the old index move `by` bytes further."""
    for name, _, body, b in list(boxes(moov, start, end)):
        if name in INSIDE and depth < 6:
            shift_tables(moov, body, b, before, by, depth + 1)
        elif name in (b"stco", b"co64"):
            kind = ">I" if name == b"stco" else ">Q"
            step = struct.calcsize(kind)
            if b - body < 8:
                raise Odd
            n = struct.unpack_from(">I", moov, body + 4)[0]
            if n * step > b - body - 8:
                raise Odd
            for at in range(body + 8, body + 8 + n * step, step):
                pos = struct.unpack_from(kind, moov, at)[0]
                if pos < before:
                    pos += by
                    if kind == ">I" and pos > 0xFFFFFFFF:
                        raise Odd
                    struct.pack_into(kind, moov, at, pos)


def prepare(data: bytes) -> list:
    """Returns the pieces to write to disk, in order."""
    view = memoryview(data)
    try:
        top = list(boxes(data, 0, len(data)))
        names = [t[0] for t in top]
        if names.count(b"moov") != 1 or b"mdat" not in names:
            return [view]
        _, a, body, b = top[names.index(b"moov")]
        if body - a != 8 or b - a > 40_000_000:
            return [view]
        moov = bytearray(view[a:b])
        blank_private(moov)
    except (Odd, struct.error):
        return [view]
    as_is = [view[:a], moov, view[b:]]
    if names[0] != b"ftyp" or names.index(b"mdat") > names.index(b"moov") or b"moof" in names:
        return as_is  # the index is already in front (or it's a streaming file)
    front = top[0][3]
    try:
        moved = bytearray(moov)
        shift_tables(moved, 8, len(moved), before=a, by=len(moved))
    except (Odd, struct.error):
        return as_is
    return [view[:front], moved, view[front:a], view[b:]]
