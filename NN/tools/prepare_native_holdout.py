"""Lock a new artist's physical-object pixel icons before evaluating any candidate.

Selection uses filename semantics only: named physical objects, body parts,
weather, and familiar fantasy objects. Application actions, logos, characters,
abstract signs, flags, file/folder UI assets and sizing controls are excluded.
Choose one revision/resolution per object to avoid counting recolors repeatedly.
"""
import argparse
import csv
import hashlib
import io
import json
from pathlib import Path
import zipfile

from PIL import Image, ImageDraw
from object_taxonomy import canonical
from prepare_corpus import HEADER, sha256_file

# This mapping is fixed before model predictions are inspected.
OBJECTS = {
    "alarmclock32": "alarm clock", "ant32": "ant",
    "bananas32": "banana", "battery32": "battery", "bin16": "trash can",
    "birthday32": "cake", "bluepill32": "pill", "brush32": "paintbrush",
    "calc32": "calculator", "calendar32": "calendar", "carrot32": "carrot",
    "cassette32": "cassette", "cdrom16": "compact disc",
    "cell-phone32": "smartphone", "cherries32": "cherry", "cigarette32": "cigarette",
    "clock32": "clock", "cloudy32": "cloud", "coffee16-v2": "coffee",
    "coin16": "coin", "coke32": "soda can", "comb32": "comb",
    "computer16": "computer", "cpu32": "microchip",
    "dices32": "dice", "earth16": "earth",
    "eye16": "eye", "film32": "film", "flower32": "flower", "gem32": "gemstone",
    "ghost32": "ghost", "golf32": "golf course", "guitar32": "guitar",
    "gun32": "pistol", "handbook16": "book", "hard-disk16": "hard drive",
    "headphones16-v2": "headphones", "heart32": "heart", "home16": "house",
    "hotdog32": "hot dog", "joypad16": "gamepad", "joystick16": "joystick",
    "katana32": "sword", "key16": "key", "keyboard16": "keyboard",
    "lemon32": "lemon", "letter32": "letter", "lightbulb16": "lightbulb",
    "lock16": "padlock", "lollipop32": "lollipop", "mask32": "mask",
    "microphone16": "microphone", "mouse16": "computer mouse", "notepad16": "notebook",
    "old-tree32": "tree", "onion16": "onion", "orange32": "orange",
    "paint-bucket16": "bucket", "palette32": "palette", "pencil32": "pencil",
    "pendrive32": "usb flash drive", "phone16": "telephone", "pingpong16": "table tennis paddle",
    "potion-red32": "potion", "printer32": "printer", "rainy32": "rain cloud",
    "rubber16": "eraser", "ruler16": "ruler", "screwdriver16": "screwdriver",
    "speaker16": "speaker", "sponge32": "sponge", "spray16": "spray bottle",
    "stamp16": "rubber stamp", "star-yellow32": "star", "stormy32": "thunderstorm",
    "sunny32": "sun", "thermometer32": "thermometer", "tnt32": "dynamite",
    "traffic-lights32": "traffic light", "transmitter16": "radio tower",
    "umbrella32": "umbrella", "wheel32": "steering wheel", "wine32": "wine glass",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--output", type=Path, default=Path("build/native-holdout-v2"))
    args = parser.parse_args()
    lock = args.output / "lock.json"
    if lock.exists():
        raise ValueError("Holdout is already locked; do not silently rewrite it")
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "images").mkdir(exist_ok=True)
    rows, previews = [], []
    with zipfile.ZipFile(args.archive) as archive:
        by_stem = {Path(name).stem: name for name in archive.namelist() if "/png/" in name and name.endswith(".png")}
        for stem, label in sorted(OBJECTS.items()):
            data = archive.read(by_stem[stem])
            original = hashlib.sha256(data).hexdigest()
            with Image.open(io.BytesIO(data)) as image:
                image = image.convert("RGBA")
                canvas = Image.new("RGBA", image.size, "white")
                canvas.alpha_composite(image)
                bitmap = canvas.convert("RGB").resize((60, 60), Image.Resampling.NEAREST)
            relative = "images/" + stem + ".png"
            bitmap.save(args.output / relative)
            rows.append(["test", "telex-icons", "artist-telex-operator", original,
                         canonical(label), "?", relative, "full-rgb60-nearest-v1"])
            previews.append((stem, canonical(label), bitmap))
    manifest = args.output / "native-test.tsv"
    with manifest.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(HEADER)
        writer.writerows(rows)
    # Annotation review sheet, never passed to training.
    sheet = Image.new("RGB", (800, ((len(previews) + 7) // 8) * 100), "#dddddd")
    draw = ImageDraw.Draw(sheet)
    for index, (stem, label, bitmap) in enumerate(previews):
        x, y = index % 8 * 100, index // 8 * 100
        sheet.paste(bitmap, (x + 20, y))
        draw.text((x + 3, y + 62), stem[:17], fill="black")
        draw.text((x + 3, y + 78), label[:17], fill="black")
    sheet.save(args.output / "annotation-review.png")
    lock.write_text(json.dumps({"archive_sha256": sha256_file(args.archive),
        "manifest_sha256": sha256_file(manifest), "examples": len(rows),
        "selection": __doc__, "source": "https://tstamborski.itch.io/pixel-art-icons",
        "license": "CC0", "artist": "Telex Operator / tstamborski",
        "training_prohibited_for_this_experiment": True}, indent=2) + "\n")
    print(f"Locked {len(rows)} fresh artist-held-out object icons")


if __name__ == "__main__":
    main()
