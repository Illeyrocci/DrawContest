"""Use Stanford Dogs' 120 breed groups as examples of the single dog category."""
import argparse
from collections import Counter
import csv
import hashlib
import io
import json
from pathlib import Path
import tarfile
import xml.etree.ElementTree as ET

from PIL import Image
from prepare_corpus import HEADER, photo60, sha256_file


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--images", type=Path, default=Path.home() / "Downloads/images.tar")
    parser.add_argument("--annotations", type=Path, default=Path.home() / "Downloads/annotation.tar")
    parser.add_argument("--output", type=Path, default=Path("build/dogs-v2"))
    args = parser.parse_args()
    boxes = {}
    with tarfile.open(args.annotations) as archive:
        for member in archive:
            if not member.isfile():
                continue
            root = ET.fromstring(archive.extractfile(member).read())
            candidates = []
            for obj in root.findall("object"):
                box = obj.find("bndbox")
                if box is None:
                    continue
                x, y, right, bottom = [int(box.findtext(key)) for key in ("xmin", "ymin", "xmax", "ymax")]
                candidates.append((x, y, right - x, bottom - y))
            if candidates:
                boxes[Path(member.name).stem] = max(candidates, key=lambda box: box[2]*box[3])
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "images").mkdir(exist_ok=True)
    counts, exclusions, seen, rows = Counter(), Counter(), set(), []
    caps = {"train": 40, "dev": 10, "test": 20}
    with tarfile.open(args.images) as archive:
        members = [member for member in archive if member.isfile() and member.name.lower().endswith(".jpg")]
        members.sort(key=lambda member: hashlib.sha256(member.name.encode()).digest())
        for member in members:
            name = Path(member.name).stem
            breed = Path(member.name).parent.name
            if all(counts[breed, split] >= cap for split, cap in caps.items()):
                continue
            data = archive.extractfile(member).read()
            original = hashlib.sha256(data).hexdigest()
            bucket = int(original[:8], 16) % 100
            split = "train" if bucket < 70 else "dev" if bucket < 85 else "test"
            if counts[breed, split] >= caps[split]:
                continue
            if original in seen:
                exclusions["duplicate_content"] += 1
                continue
            if name not in boxes:
                exclusions["missing_box"] += 1
                continue
            with Image.open(io.BytesIO(data)) as image:
                bitmap = photo60(image.convert("RGB"), boxes[name], [])
            if bitmap is None:
                exclusions["tiny_subject"] += 1
                continue
            seen.add(original)
            relative = "images/" + name + ".png"
            temporary = (args.output / relative).with_suffix(".tmp")
            bitmap.save(temporary, format="PNG")
            temporary.replace(args.output / relative)
            rows.append([split, "stanford-dogs", "dog-" + original, original, "dog", "?", relative,
                         "largest-dog-box-square-direct-rgb60-area-v1"])
            counts[breed, split] += 1
            if len(rows) % 1000 == 0:
                print(f"Dogs: {len(rows)} photos, {len({breed for breed, split in counts})} breeds -> dog", flush=True)
    for split in caps:
        with (args.output / ("dogs-" + split + ".tsv")).open("w", newline="", encoding="utf-8") as stream:
            writer = csv.writer(stream, delimiter="\t")
            writer.writerow(HEADER)
            writer.writerows(row for row in rows if row[0] == split)
    with (args.output / "breed-coverage.tsv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["original_breed", "broad_object", "split", "examples"])
        writer.writerows((breed, "dog", split, count) for (breed, split), count in sorted(counts.items()))
    (args.output / "provenance.json").write_text(json.dumps({
        "images_sha256": sha256_file(args.images), "annotations_sha256": sha256_file(args.annotations),
        "source": "https://vision.stanford.edu/aditya86/ImageNetDogs/", "rows": len(rows),
        "split_policy": "custom original-content-sha256-mod100-70/15/15, capped per breed",
        "exclusions": dict(exclusions), "object_categories": ["dog"], "redistribute_images": False,
        "terms": "Stanford Dogs / ImageNet research dataset; source images not included in release",
    }, indent=2) + "\n")
    print(f"Prepared {len(rows)} photos across {len({breed for breed, split in counts})} breeds; one dog output class", flush=True)


if __name__ == "__main__":
    main()
