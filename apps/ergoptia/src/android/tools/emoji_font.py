# apps/ergoptia/src/android/tools/emoji_font.py
"""Read and write color fonts of emojis, for make-emoji-fonts.mjs.

    python emoji_font.py extract <folder> <sequences> <font>...   the drawing of each sequence, as PNG
    python emoji_font.py assemble <folder> <font> <name> <license>
    python emoji_font.py complete <font> <font>   copies a font, with the pairs Android asks for
    python emoji_font.py coverage <sequences> <font>...           how many are drawn whole, for each font

A sequence is a line of code points in hexadecimal, joined by « - », without the variation
selector: `1f469-200d-1f680`. A file is named the same way.

The fonts hold bitmaps (CBDT), the one form every Android the keyboard accepts can draw:
COLR version 1 asks for Android 13. It needs the Python packages fonttools 4.69.1 and
uharfbuzz 0.57.0.
"""

from pathlib import Path
import sys

from fontTools.fontBuilder import FontBuilder
from fontTools.ttLib import TTFont, newTable
from fontTools.ttLib.tables import C_B_D_T_ as cbdt
from fontTools.ttLib.tables import E_B_L_C_ as eblc
from fontTools.ttLib.tables.BitmapGlyphMetrics import SmallGlyphMetrics
import uharfbuzz as hb

# The measures of Noto Color Emoji, so that a line keeps its height whatever the style.
UNITS, ADVANCE, ASCENT, DESCENT = 2048, 2550, 1900, -500
# How high the middle of a drawing stands above the line, in em.
MIDDLE = 0.34
DRAWN, JOINER, SPACE = 0xFE0F, 0x200D, 0x20


def code_points(name: str) -> tuple[int, ...]:
    """Return the code points a name says."""
    return tuple(int(point, 16) for point in name.split("-"))


def shaped(font: hb.Font, text: str) -> int | None:
    """Return the glyph a text becomes, or None when it stays several or is unknown."""
    buffer = hb.Buffer()
    buffer.add_str(text)
    buffer.guess_segment_properties()
    hb.shape(font, buffer)
    glyphs = [
        info.codepoint
        for info, place in zip(buffer.glyph_infos, buffer.glyph_positions)
        if place.x_advance > 0
    ]
    return glyphs[0] if len(glyphs) == 1 and glyphs[0] != 0 else None


def opened(path: str) -> hb.Font:
    """Return a font ready to shape."""
    return hb.Font(hb.Face(hb.Blob.from_file_path(path)))


def bitmaps(font: TTFont) -> dict[str, bytes]:
    """Return the largest drawing of each glyph that has one."""
    if "sbix" in font:
        # Apple's own table may hold other forms; Google's fonts hold PNG only.
        strike = max(
            (s for s in font["sbix"].strikes.values()), key=lambda s: (len(s.glyphs), s.ppem)
        )
        return {name: glyph.imageData for name, glyph in strike.glyphs.items() if glyph.imageData}
    data = font["CBDT"].strikeData[0]
    return {name: glyph.imageData for name, glyph in data.items()}


def extract(folder: str, sequences: str, *fonts: str) -> None:
    """Write the drawing of each sequence the fonts have."""
    out = Path(folder)
    names = Path(sequences).read_text(encoding="utf8").split()
    for path in fonts:
        font = TTFont(path)
        order, images, shape = font.getGlyphOrder(), bitmaps(font), opened(path)
        for name in names:
            glyph = shaped(shape, "".join(map(chr, code_points(name))))
            image = images.get(order[glyph]) if glyph is not None else None
            if image:
                (out / f"{name}.png").write_bytes(image)


def coverage(sequences: str, *fonts: str) -> None:
    """Print how many of the sequences each font draws whole."""
    texts = [
        "".join(map(chr, code_points(name)))
        for name in Path(sequences).read_text(encoding="utf8").split()
    ]
    for path in fonts:
        font = opened(path)
        print(sum(shaped(font, text) is not None for text in texts))


def glyph_name(points: tuple[int, ...]) -> str:
    """Return the name of a glyph, which the font does not keep."""
    return "u" + "_".join(f"{point:X}" for point in points)


def joins(images: dict[tuple[int, ...], bytes], singles: list[int]) -> str:
    """Return the rules that make one drawing of several code points."""
    selector = glyph_name((DRAWN,))
    # The sign that asks for the drawing goes first: a sequence is then found with it or without.
    forms = [
        f"sub {glyph_name((point,))} {selector} by {glyph_name((point,))};"
        for point in singles
        if point not in (DRAWN, JOINER, SPACE)
    ]
    whole = [
        f"sub {' '.join(glyph_name((point,)) for point in points)} by {glyph_name(points)};"
        for points in sorted(images, key=len, reverse=True)
        if len(points) > 1
    ]
    lookups = [("forms", forms), ("whole", whole)]
    body = "\n".join(
        f"lookup {name} {{\n{chr(10).join(rules)}\n}} {name};" for name, rules in lookups
    )
    return f"languagesystem DFLT dflt;\nfeature ccmp {{\n{body}\n}} ccmp;"


def line_metrics(ppem: int, side: int) -> eblc.SbitLineMetrics:
    """Return the measures of a line of bitmaps."""
    metrics = eblc.SbitLineMetrics()
    for name in (
        "caretSlopeNumerator caretSlopeDenominator caretOffset minOriginSB "
        "minAdvanceSB maxBeforeBL minAfterBL pad1 pad2"
    ).split():
        setattr(metrics, name, 0)
    metrics.ascender = round(ASCENT * ppem / UNITS)
    metrics.descender = round(DESCENT * ppem / UNITS)
    metrics.widthMax = side
    return metrics


def add_bitmaps(font: TTFont, drawn: dict[str, bytes], side: int) -> None:
    """Add the tables that hold the drawings, all squares of one size."""
    ppem = round(side * UNITS / ADVANCE)
    ids = font.getReverseGlyphMap()
    names = sorted(drawn, key=ids.get)
    strike = eblc.Strike()
    size = strike.bitmapSizeTable
    size.ppemX = size.ppemY = ppem
    size.bitDepth, size.flags, size.colorRef = 32, 1, 0
    size.hori = line_metrics(ppem, side)
    size.vert = line_metrics(ppem, side)
    size.startGlyphIndex, size.endGlyphIndex = ids[names[0]], ids[names[-1]]
    # One index for each run of glyphs that follow each other.
    runs: list[list[str]] = []
    for name in names:
        if not runs or ids[name] != ids[runs[-1][-1]] + 1:
            runs.append([])
        runs[-1].append(name)
    for run in runs:
        index = eblc.eblc_index_sub_table_1(b"", font)
        index.names, index.indexFormat, index.imageFormat = run, 1, 17
        index.firstGlyphIndex, index.lastGlyphIndex = ids[run[0]], ids[run[-1]]
        strike.indexSubTables.append(index)
    data = {}
    for name in names:
        bitmap = cbdt.cbdt_bitmap_format_17(b"", font)
        metrics = SmallGlyphMetrics()
        metrics.height = metrics.width = metrics.Advance = side
        metrics.BearingX, metrics.BearingY = 0, round(MIDDLE * ppem + side / 2)
        bitmap.metrics, bitmap.imageData = metrics, drawn[name]
        data[name] = bitmap
    font["CBDT"], font["CBLC"] = newTable("CBDT"), newTable("CBLC")
    font["CBDT"].version = font["CBLC"].version = 3.0
    font["CBDT"].strikeData, font["CBLC"].strikes = [data], [strike]


def assemble(folder: str, target: str, name: str, license_text: str) -> None:
    """Write one font from the PNG of a folder."""
    images = {
        code_points(path.stem): path.read_bytes() for path in sorted(Path(folder).glob("*.png"))
    }
    side = int.from_bytes(next(iter(images.values()))[16:20], "big")
    singles = sorted({point for points in images for point in points} | {DRAWN, JOINER, SPACE})
    joined = [points for points in images if len(points) > 1]
    order = [".notdef", *(glyph_name((p,)) for p in singles), *map(glyph_name, joined)]
    builder = FontBuilder(UNITS, isTTF=True)
    builder.setupGlyphOrder(order)
    # Android gives an emoji followed by the sign to a font that says it knows both together.
    builder.setupCharacterMap(
        {point: glyph_name((point,)) for point in singles},
        uvs=[(point, DRAWN, None) for point in singles if point not in (DRAWN, JOINER, SPACE)],
    )
    silent = {glyph_name((DRAWN,)), glyph_name((JOINER,))}
    builder.setupHorizontalMetrics({g: (0 if g in silent else ADVANCE, 0) for g in order})
    builder.setupHorizontalHeader(ascent=ASCENT, descent=DESCENT)
    builder.setupNameTable(
        {"familyName": name, "styleName": "Regular", "licenseDescription": license_text}
    )
    builder.setupOS2(
        sTypoAscender=ASCENT,
        sTypoDescender=DESCENT,
        sTypoLineGap=0,
        usWinAscent=ASCENT,
        usWinDescent=-DESCENT,
        fsType=0,
    )
    builder.setupPost(keepGlyphNames=False)
    builder.addOpenTypeFeatures(joins(images, singles))
    font = builder.font
    add_bitmaps(font, {glyph_name(points): image for points, image in images.items()}, side)
    # The same drawings give the same bytes, whenever it is made.
    font.recalcTimestamp = False
    font["head"].created = font["head"].modified = 0
    font.save(target)


def complete(source: str, target: str) -> None:
    """Copy a font; one that says no pair with the sign says them all, or Android would not use it there."""
    font = TTFont(source)
    pairs = next((t for t in font["cmap"].tables if t.format == 14), None)
    if pairs is None or pairs.uvsDict:
        Path(target).write_bytes(Path(source).read_bytes())
        return
    pairs.uvsDict = {
        DRAWN: [(p, None) for p in font.getBestCmap() if p not in (DRAWN, JOINER, SPACE)]
    }
    font.recalcTimestamp = False
    font.save(target)


COMMANDS = {
    "extract": extract,
    "assemble": assemble,
    "complete": complete,
    "coverage": coverage,
}

if __name__ == "__main__":
    command, *arguments = sys.argv[1:]
    COMMANDS[command](*arguments)
