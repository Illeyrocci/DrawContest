"""Generate original flat palette assets in Warcraft's BLP1 format."""
from pathlib import Path
import struct
from PIL import Image

ROOT = Path(__file__).resolve().parents[2] / "imports" / "PaletteUI"
ROOT.mkdir(parents=True, exist_ok=True)
LEVELS = 12

def write_blp(name, image, transparent=False):
    # BLP1 paletted format, mip 0, BGRA palette + index plane.
    p = image.convert("RGB").quantize(colors=256, dither=Image.Dither.NONE)
    palette = p.getpalette()
    palette += [0] * (768 - len(palette))
    table = bytearray()
    for i in range(256):
        r, g, b = palette[3*i:3*i+3]
        table += bytes((b, g, r, 0 if transparent else 255))
    pixels = p.tobytes()
    if transparent:
        pixels += bytes(len(pixels))
    header = struct.pack("<4s6I", b"BLP1", 1, 8 if transparent else 0,
                         image.width, image.height, 4 if transparent else 5, 1)
    header += struct.pack("<16I", 1180, *([0]*15))
    header += struct.pack("<16I", len(pixels), *([0]*15))
    data = header + table + pixels
    (ROOT / (name + ".blp")).write_bytes(data)

def solid(name, rgb, transparent=False):
    write_blp(name, Image.new("RGB", (32, 32), rgb), transparent)

for name, color in {
    "panel": (247, 249, 252), "border": (192, 201, 214),
    "header": (229, 237, 248), "white": (255, 255, 255),
    "accent": (39, 104, 207), "neutral": (234, 239, 246),
    "empty": (225, 230, 238), "dark": (31, 41, 55),
}.items():
    solid(name, color)
solid("transparent", (0, 0, 0), True)

# Match paletteHue in Wurst: 72 selectable, evenly spaced saturated hues.
def hue(index):
    sector, step = divmod(index, 12)
    f = (step * 255 + 6) // 12
    return ((255, f, 0), (255-f, 255, 0), (0, 255, f),
            (0, 255-f, 255), (f, 0, 255), (255, 0, 255-f))[sector]

hue_strip = Image.new("RGB", (512, 32))
hue_strip.putdata([hue(x*72//512) for y in range(32) for x in range(512)])
write_blp("hue", hue_strip)

basic = [
    0xffffff, 0xe0e0e0, 0xaaaaaa, 0x777777, 0x444444, 0x252525, 0x101010, 0x000000,
    0xffa4a4, 0xef5757, 0xb42828, 0x7b3232, 0xffce9a, 0xf69444, 0xbd6425, 0x794518,
    0xffff85, 0xd2b432, 0x9c9d36, 0xb9f48c, 0x67cf60, 0x28823c, 0x17604d, 0x183719,
    0xb1ffff, 0x6de1ef, 0x2896aa, 0x2850b4, 0x7461d1, 0x9c4ac4, 0xe767b3, 0x72254d
]
for i, c in enumerate(basic):
    solid("basic" + str(i), (c >> 16, (c >> 8) & 255, c & 255))
for r in range(LEVELS):
    for g in range(LEVELS):
        for b in range(LEVELS):
            solid("c" + str(r*LEVELS*LEVELS + g*LEVELS + b),
                  tuple(round(v*255/(LEVELS-1)) for v in (r,g,b)))
print("Generated", len(list(ROOT.glob("*.blp"))), "BLP1 assets")
# Decode samples using an independent implementation.
for name, rgb in [("panel", (247,249,252)), ("basic9", (239,87,87)), ("c0",(0,0,0)), ("c1727",(255,255,255))]:
    with Image.open(ROOT/(name+".blp")) as image:
        assert image.convert("RGB").getpixel((0,0)) == rgb, name
with Image.open(ROOT/"hue.blp") as image:
    assert image.size == (512,32)
    for i in range(72):
        assert image.convert("RGB").getpixel((int((i+0.5)*512/72),16)) == hue(i), i
