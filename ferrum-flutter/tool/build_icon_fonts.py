#!/usr/bin/env python3
"""Tạo ba bộ icon của app (hạt pixel, hai lớp kính, khối đặc) thành font.

Các icon hay dùng được vẽ tay trong icon_shapes.json, phần còn lại suy ra từ
Material Icons. Chạy lại khi code dùng thêm một Icons.* mới:

    pip install fonttools skia-pathops pillow
    python3 tool/build_icon_fonts.py <thư mục Flutter SDK>
"""

import json
import re
import sys
from pathlib import Path

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import SVGPath
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

APP = Path(__file__).resolve().parent.parent
SDK = Path(sys.argv[1]).expanduser()
MATERIAL = SDK / "bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf"
UPEM = 960
UNIT = UPEM / 24
GRID = 12

# Bản viền mang nghĩa "chưa bật", tô đặc thì mất nghĩa.
KEEP_OUTLINE = {
    "favorite_border_rounded",
    "push_pin_outlined",
    "circle_outlined",
    "check_circle_outline_rounded",
}


def used_icons():
    names = set()
    for file in (APP / "lib").rglob("*.dart"):
        names |= set(re.findall(r"\bIcons\.([a-z][a-z0-9_]*)", file.read_text()))
    table = (SDK / "packages/flutter/lib/src/material/icons.dart").read_text()
    codes = {
        name: int(code, 16)
        for name, code in re.findall(
            r"static const IconData (\w+) = IconData\((0x[0-9a-f]+)", table
        )
    }
    return sorted(name for name in names if name in codes), codes


def variant(name, codes, suffix):
    base = re.sub(r"_(rounded|outlined|sharp)$", "", name)
    bases = [base, re.sub(r"_(outline|border|none)$", "", base)]
    for item in bases[::-1]:
        if item + suffix in codes:
            return item + suffix
    return name


def simplified(path):
    path.convertConicsToQuads()
    path.simplify(fix_winding=True, keep_starting_points=False)
    return path


def svg_path(data, stroke=None):
    """Đường vẽ trong ô 24x24 của SVG, đổi sang tọa độ font."""
    path = pathops.Path()
    source = SVGPath.fromstring(
        f'<svg xmlns="http://www.w3.org/2000/svg">{data}</svg>'.encode()
    )
    source.draw(path.getPen())
    if stroke:
        width, round_ends = stroke
        cap = pathops.LineCap.ROUND_CAP if round_ends else pathops.LineCap.BUTT_CAP
        join = (
            pathops.LineJoin.ROUND_JOIN if round_ends else pathops.LineJoin.MITER_JOIN
        )
        path.stroke(width, cap, join, 4)
    else:
        path.fillType = pathops.FillType.EVEN_ODD
    simplified(path)
    flipped = pathops.Path()
    path.draw(TransformPen(flipped.getPen(), (UNIT, 0, 0, -UNIT, 0, UPEM)))
    return simplified(flipped)


def pixel_path(rows):
    path = pathops.Path()
    pen = path.getPen()
    size = UPEM / GRID
    for y, row in enumerate(rows):
        for x, cell in enumerate(row):
            if cell != "#":
                continue
            left, top = x * size, UPEM - y * size
            pen.moveTo((left, top))
            pen.lineTo((left + size, top))
            pen.lineTo((left + size, top - size))
            pen.lineTo((left, top - size))
            pen.closePath()
    return simplified(path)


def outlined_rows(rows):
    grid = [row.ljust(GRID, ".") for row in rows]

    def filled(x, y):
        return 0 <= x < GRID and 0 <= y < GRID and grid[y][x] == "#"

    return [
        "".join(
            "#"
            if filled(x, y)
            and not all(
                filled(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))
            )
            else "."
            for x in range(GRID)
        )
        for y in range(GRID)
    ]


def thickened(path):
    """Icon chỉ có nét thì đậm nét lên cho cùng chất với các khối đặc."""
    edge = pathops.Path(path)
    edge.stroke(
        0.9 * UNIT, pathops.LineCap.BUTT_CAP, pathops.LineJoin.MITER_JOIN, 4
    )
    simplified(edge)
    edge.draw(path.getPen())
    path.fillType = pathops.FillType.WINDING
    return simplified(path)


class Material:
    def __init__(self):
        font = TTFont(MATERIAL)
        self.glyphs = font.getGlyphSet()
        self.cmap = font.getBestCmap()
        self.scale = UPEM / font["head"].unitsPerEm
        self.image_font = ImageFont.truetype(str(MATERIAL), 480)

    def path(self, code):
        path = pathops.Path()
        pen = TransformPen(path.getPen(), (self.scale, 0, 0, self.scale, 0, 0))
        self.glyphs[self.cmap[code]].draw(pen)
        return simplified(path)

    def rows(self, code):
        """Chiếu hình xuống lưới hạt, bỏ lề trống quanh icon."""
        image = Image.new("L", (480, 480))
        ImageDraw.Draw(image).text((0, 0), chr(code), fill=255, font=self.image_font)
        small = image.crop((40, 40, 440, 440)).resize((GRID, GRID), Image.BOX)
        return [
            "".join("#" if small.getpixel((x, y)) >= 108 else "." for x in range(GRID))
            for y in range(GRID)
        ]


def write_font(family, paths):
    glyphs, cmap, metrics = {}, {}, {}
    empty = TTGlyphPen(None).glyph()
    glyphs[".notdef"] = empty
    metrics[".notdef"] = (UPEM, 0)
    for code, path in sorted(paths.items()):
        pen = TTGlyphPen(None)
        path.draw(Cu2QuPen(pen, max_err=1, all_quadratic=True))
        name = f"u{code:05X}"
        glyph = pen.glyph()
        glyphs[name], cmap[code] = glyph, name
        glyph.recalcBounds(None)
        metrics[name] = (UPEM, getattr(glyph, "xMin", 0))
    builder = FontBuilder(UPEM, isTTF=True)
    builder.setupGlyphOrder(list(glyphs))
    builder.setupCharacterMap(cmap)
    builder.setupGlyf(glyphs)
    builder.setupHorizontalMetrics(metrics)
    builder.setupHorizontalHeader(ascent=UPEM, descent=0)
    builder.setupNameTable({"familyName": family, "styleName": "Regular"})
    builder.setupOS2(sTypoAscender=UPEM, sTypoDescender=0, usWinAscent=UPEM)
    builder.setupPost(keepGlyphNames=False)
    builder.save(APP / f"assets/fonts/{family}.ttf")


def main():
    shapes = json.loads((Path(__file__).parent / "icon_shapes.json").read_text())
    drawn = {name: shape for shape in shapes for name in shape["icons"]}
    names, codes = used_icons()
    material = Material()
    pixel, line, fill, solid = {}, {}, {}, {}
    for name in names:
        code = codes[name]
        shape = drawn.get(name)
        if shape:
            pixel[code] = pixel_path(shape["pixel"])
            line[code] = svg_path(shape["line"], stroke=(1.7, True))
            if shape.get("dots"):
                line[code] = svg_path(shape["dots"])
            if shape.get("fill"):
                fill[code] = svg_path(shape["fill"])
            solid[code] = (
                svg_path(shape["solid"])
                if shape.get("solid")
                else svg_path(shape["line"], stroke=(3.3, False))
            )
            continue
        if name == "favorite_border_rounded":
            heart = drawn["favorite_rounded"]
            pixel[code] = pixel_path(outlined_rows(heart["pixel"]))
            line[code] = svg_path(heart["line"], stroke=(1.7, True))
            solid[code] = svg_path(heart["line"], stroke=(2.8, False))
            continue
        thin = codes[name if "_outline_" in name else variant(name, codes, "_outlined")]
        thick = thin if name in KEEP_OUTLINE else codes[variant(name, codes, "_rounded")]
        solid[code] = material.path(thick)
        line[code] = material.path(thin)
        pixel[code] = pixel_path(material.rows(thick))
        if abs(material.path(thick).area) > abs(line[code].area) * 1.15:
            fill[code] = material.path(thick)
        elif thick != thin or name not in KEEP_OUTLINE:
            solid[code] = thickened(solid[code])
    write_font("SpyIconsPixel", pixel)
    write_font("SpyIconsGlass", line)
    write_font("SpyIconsGlassFill", fill)
    write_font("SpyIconsSolid", solid)

    listing = "".join(f"  0x{code:x},\n" for code in sorted(solid))
    layered = "".join(f"  0x{code:x},\n" for code in sorted(fill))
    (APP / "lib/widgets/spy_icon_codes.dart").write_text(
        "// Tạo tự động bởi tool/build_icon_fonts.py, không sửa tay.\n\n"
        "/// Mã các icon có trong ba bộ icon của app.\n"
        f"const Set<int> kSpyIconCodes = {{\n{listing}}};\n\n"
        "/// Các icon có thêm lớp nền mờ trong bộ hai lớp kính.\n"
        f"const Set<int> kSpyIconFills = {{\n{layered}}};\n"
    )


if __name__ == "__main__":
    main()
