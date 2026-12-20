"""Makes fonts.gfx: the settings menu's own typefaces, as DefineFont3 tags.

    python make.py BarlowCondensed-SemiBold.ttf AlbertSans[wght].ttf fonts.gfx

Needs fonttools, skia-pathops and uharfbuzz. Both fonts: SIL OFL 1.1.
"""
import io
import struct
import sys

import pathops
import uharfbuzz as hb
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.ttLib.removeOverlaps import removeOverlaps
from fontTools.varLib import instancer

EM = 20480
CHARACTERS = [chr(c) for c in range(32, 127)] + list("…×·–—’äéöü")


class Bits:
    def __init__(self):
        self.bits = []

    def put(self, value, count):
        self.bits += [value >> i & 1 for i in reversed(range(count))]

    def done(self):
        self.bits += [0] * (-len(self.bits) % 8)
        return bytes(sum(b << 7 - i for i, b in enumerate(self.bits[n:n + 8])) for n in range(0, len(self.bits), 8))


def size(*values):
    return max(2, *(v.bit_length() + 1 for v in values))


def shape(glyphs, name, place):
    pen = DecomposingRecordingPen(glyphs)
    glyphs[name].draw(pen)
    out, at, start = Bits(), (0, 0), None
    out.put(0, 8)

    def step(to):
        nonlocal at
        by = to[0] - at[0], to[1] - at[1]
        at = to
        return by

    def line(to):
        if to != at:
            by = step(to)
            n = size(*by)
            out.put(0b11, 2), out.put(n - 2, 4), out.put(1, 1), out.put(by[0], n), out.put(by[1], n)

    for kind, points in pen.value:
        points = [p and place(p) for p in points]
        if kind == "moveTo":
            at = start = points[0]
            n = size(*at)
            out.put(1, 6), out.put(n, 5), out.put(at[0], n), out.put(at[1], n)
        elif kind == "lineTo":
            line(points[0])
        elif kind == "qCurveTo":
            assert points[-1] is not None
            for i, control in enumerate(points[:-1]):
                last = i + 2 == len(points)
                to = points[-1] if last else tuple((a + b) // 2 for a, b in zip(control, points[i + 1]))
                numbers = [*step(control), *step(to)]
                n = size(*numbers)
                out.put(0b10, 2), out.put(n - 2, 4)
                for number in numbers:
                    out.put(number, n)
        else:
            line(start)
    out.put(0, 6)
    return out.done()


def tag(number, name, font, across=1.0, space=0.0):
    removeOverlaps(font)
    font.flavor = None
    held = io.BytesIO()
    font.save(held)
    face = hb.Face(held.getvalue())
    shaper = hb.Font(face)
    unit = EM / font["head"].unitsPerEm
    cmap, glyphs = font.getBestCmap(), font.getGlyphSet()
    characters = sorted(c for c in CHARACTERS if ord(c) in cmap)

    def width(text):
        buffer = hb.Buffer()
        buffer.add_str(text)
        buffer.guess_segment_properties()
        hb.shape(shaper, buffer, {"liga": False, "kern": True})
        return sum(p.x_advance for p in buffer.glyph_positions) * unit * across

    place = lambda p: (round(p[0] * unit * across), round(-p[1] * unit))
    shapes = [shape(glyphs, cmap[ord(c)], place) for c in characters]
    advances = {c: width(c) for c in characters}
    pairs = []
    for a in characters[1:]:
        for b in characters[1:]:
            by = round(width(a + b) - advances[a] - advances[b])
            if abs(by) >= EM * 0.008:
                pairs.append(struct.pack("<HHh", ord(a), ord(b), by))
    advances[" "] += space * EM
    count, offsets = len(characters), []
    at = 4 * (count + 1)
    for s in shapes:
        offsets.append(at)
        at += len(s)
    name = name.encode()
    body = struct.pack("<HBBB", number, 0x80 | 0x08 | 0x04, 0, len(name)) + name + struct.pack("<H", count)
    body += b"".join(struct.pack("<I", o) for o in offsets + [at]) + b"".join(shapes)
    body += b"".join(struct.pack("<H", ord(c)) for c in characters) + bytes(6)
    body += b"".join(struct.pack("<h", round(advances[c])) for c in characters) + bytes(count)
    body += struct.pack("<H", len(pairs)) + b"".join(pairs)
    print(name, count, len(pairs), len(body))
    return struct.pack("<HI", 75 << 6 | 63, len(body)) + body


def bolder(font, by):
    """Every outline of `font` grown by `by` units of 1000 in all, evenly."""
    for name in set(font.getBestCmap().values()):
        path = pathops.Path()
        glyphs = font.getGlyphSet()
        glyphs[name].draw(path.getPen(glyphSet=glyphs))
        if not list(path.segments):
            continue
        path.simplify(fix_winding=True)
        edge = pathops.Path(path)
        edge.stroke(by * font["head"].unitsPerEm / 1000, pathops.LineCap.BUTT_CAP, pathops.LineJoin.MITER_JOIN, 4)
        edge.convertConicsToQuads()
        grown = pathops.op(path, edge, pathops.PathOp.UNION, fix_winding=True)
        pen = TTGlyphPen(None)
        grown.draw(pen)
        font["glyf"][name] = pen.glyph()
        font["glyf"][name].recalcBounds(font["glyf"])
        font["hmtx"][name] = font["hmtx"][name][0], font["glyf"][name].xMin
    return font


narrow, round_, out = sys.argv[1:]
weight = lambda w: instancer.instantiateVariableFont(TTFont(round_), {"wght": w})
tags = tag(1, "Barlow Condensed SemiBold", bolder(TTFont(narrow), 14), 0.9, 0.03)
tags += tag(2, "Albert Sans", weight(430)) + tag(3, "Albert Sans ExtraBold", weight(800))
tags += tag(4, "Barlow Condensed Bold", bolder(TTFont(narrow), 36), 1.04, -0.02)
body = bytes([0, 0, 24, 1, 0]) + tags + bytes(2)
open(out, "wb").write(b"GFX\x0b" + struct.pack("<I", len(body) + 8) + body)
