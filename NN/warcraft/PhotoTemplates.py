"""Prepare only the built-in pictures. The player's files never enter the map."""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "_build" / "photo480"


def literal(data):
    return '"' + "".join("\\%03d" % b for b in data) + '"'


def generate():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    paths = sorted(p for p in (ROOT / "imports/Photo").iterdir()
                   if p.is_file() and p.suffix.lower() == ".tga")
    if not paths:
        raise ValueError("No standard photos in imports/Photo")
    with (ROOT / "_build/photo-samples.lua").open("w", encoding="ascii", newline="\n") as out:
        out.write("PHOTO_SAMPLES={}\n")
        for path in paths:
            with Image.open(path, formats=["TGA"]) as tga:
                rgba = tga.convert("RGBA")
                rgb = Image.new("RGB", rgba.size, "white")
                rgb.paste(rgba, mask=rgba.getchannel("A"))
            shown = rgb.resize((480, 480), Image.Resampling.LANCZOS)
            shown.save(OUTPUT / path.name, format="TGA")
            # Average 8x8 pixels of the displayed texture, rounding once.
            pixels = shown.tobytes()
            ref = bytearray()
            for y in range(0, 480, 8):
                for x in range(0, 480, 8):
                    start = (y * 480 + x) * 3
                    for c in range(3):
                        total = sum(sum(pixels[p:p+24:3]) for p in range(
                            start+c, start+c+8*1440, 1440))
                        ref.append((total+32)//64)
            key = literal(("Photo\\" + path.name).encode("ascii").lower())
            out.write(f"PHOTO_SAMPLES[{key}]={literal(ref)}\n")
    print(f"Prepared {len(paths)} standard textures (480x480) and 60x60 references")


if __name__ == "__main__":
    generate()
