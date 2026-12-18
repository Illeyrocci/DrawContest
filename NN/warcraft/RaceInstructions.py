"""Render the six fixed instructions without the engine's TextTag wrapping."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(__file__).with_name("RaceInstructions.txt")
import json
translations=json.loads(SOURCE.with_name("Instructions.json").read_text(encoding="utf8"))
translations["ru"]=SOURCE.read_text(encoding="utf-8").splitlines()
assert set(translations)==set("en ru es it de ko fr".split())
for lang,lines in translations.items():
    OUTPUT = ROOT / "imports" / "RaceUI" / f"Instructions_{lang}.tga"
    if lang!="ru":
        lines=["- "+line for line in lines]
    assert len(lines) == 6 and all(line.startswith("- ") for line in lines)

    width, height = 2048, 1024
    image = Image.new("RGBA", (width, height))
    draw = ImageDraw.Draw(image)
    font_path = Path("C:/Windows/Fonts") / ("malgunbd.ttf" if lang=="ko" else "segoeuib.ttf")
    margin = 40
    for size in range(64, 15, -1):
        font = ImageFont.truetype(str(font_path), size)
        if max(draw.textlength(line, font=font) for line in lines) <= width - 2 * margin - 8:
            break
    else:
        raise ValueError("Instructions do not fit texture")

    for i, line in enumerate(lines):
        y = 90 + i * 166
        box = draw.textbbox((margin, y), line, font=font, anchor="lm", stroke_width=3)
        assert 0 < box[0] < box[2] < width and 0 < box[1] < box[3] < height
        draw.text((margin, y), line, font=font, anchor="lm", fill=(255,255,255,255),
                  stroke_width=3, stroke_fill=(12,12,12,255))

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    image.resize((2048,512),Image.Resampling.LANCZOS).save(OUTPUT)
    print(f"Rendered {len(lines)} single-line instructions at {size}px: {OUTPUT.name}")
