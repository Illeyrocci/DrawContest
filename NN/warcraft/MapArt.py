# The lobby preview and the in-game minimap are both war3mapMap.blp.
# The loading screen is the standard imported model plus FullScreen.blp.
import struct
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parents[2]
build = root / "_build"
preview_src = root / "Kimg_ai-2026121820621.png"
loading_src = root / "Kimg_ai-2026121820936.png"
screen_model = Path(__file__).resolve().parent / "LoadingScreen.mdx"


def blp1_palette(image):
    # Same BLP1 layout as the palette icons the game already displays.
    # JPEG-compressed BLP is decoded by Warcraft as stripes.
    indexed = image.convert("RGB").quantize(colors=256, dither=Image.Dither.FLOYDSTEINBERG)
    palette = indexed.getpalette() or []
    palette += [0] * (768 - len(palette))
    table = bytearray()
    for i in range(256):
        red, green, blue = palette[3 * i:3 * i + 3]
        table += bytes((blue, green, red, 255))
    pixels = indexed.tobytes()
    header = struct.pack("<4s6I", b"BLP1", 1, 0, image.width, image.height, 5, 0)
    header += struct.pack("<16I", 1180, *([0] * 15))
    header += struct.pack("<16I", len(pixels), *([0] * 15))
    if len(header) + len(table) != 1180:
        raise SystemExit("BLP palette is not at the mip offset Warcraft expects")
    return header + table + pixels


def widescreen_model():
    # The stock quad is 0.8 by 0.6, the old 4:3 screen. A 16:9 monitor then
    # shows it at about 70% of the width. Stretch the quad across 16:9.
    data = bytearray(screen_model.read_bytes())
    start = data.find(b"VRTX")
    if start < 0 or struct.unpack_from("<I", data, start + 4)[0] != 4:
        raise SystemExit("LoadingScreen.mdx has no four-vertex quad")
    base = start + 8
    right = struct.pack("<f", 0.9333333)
    left = struct.pack("<f", -0.1333333)
    data[base:base + 4] = right
    data[base + 12:base + 16] = right
    data[base + 24:base + 28] = left
    data[base + 36:base + 40] = left
    return bytes(data)


def main():
    build.mkdir(exist_ok=True)
    outputs = [build / "war3mapMap.blp", build / "FullScreen.blp", build / "LoadingScreen.mdx"]
    if not preview_src.is_file() or not loading_src.is_file():
        if all(path.is_file() for path in outputs):
            print("Kept existing preview and loading screen")
            return
        raise SystemExit("Map art sources are missing and no prepared BLP files exist")
    preview = Image.open(preview_src).convert("RGB")
    if preview.size[0] != preview.size[1]:
        raise SystemExit(f"Preview must be square, got {preview.size}")
    wide = Image.open(loading_src).convert("RGB")
    screen = wide.resize((1024, 512), Image.Resampling.LANCZOS)
    (build / "war3mapMap.blp").write_bytes(blp1_palette(preview.resize((256, 256), Image.Resampling.LANCZOS)))
    (build / "FullScreen.blp").write_bytes(blp1_palette(screen))
    (build / "LoadingScreen.mdx").write_bytes(widescreen_model())
    print("Prepared preview minimap and 16:9 loading screen")


if __name__ == "__main__":
    main()
