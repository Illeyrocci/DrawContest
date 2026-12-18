"""Convert Oxford-IIIT breed-annotated photos to the broad cat/dog categories."""
import argparse
from collections import Counter
import csv
import hashlib
import io
import json
from pathlib import Path
import tarfile

from PIL import Image
import numpy as np
from prepare_corpus import HEADER, photo60, sha256_file


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--images", type=Path, default=Path.home() / "Downloads/images.tar.gz")
    parser.add_argument("--annotations", type=Path, default=Path.home() / "Downloads/annotations.tar.gz")
    parser.add_argument("--output", type=Path, default=Path("build/pets-v2"))
    args = parser.parse_args()
    masks, metadata, tests = {}, {}, set()
    with tarfile.open(args.annotations, "r:gz") as archive:
        for line in archive.extractfile("annotations/list.txt").read().decode().splitlines():
            if not line or line.startswith("#"):
                continue
            name, class_id, species, breed_id = line.split()
            metadata[name] = ("cat" if species == "1" else "dog", name.rsplit("_", 1)[0])
        tests = {line.split()[0] for line in archive.extractfile("annotations/test.txt").read().decode().splitlines()}
        for member in archive:
            if member.name.startswith("annotations/trimaps/") and member.name.endswith(".png"):
                masks[Path(member.name).stem] = archive.extractfile(member).read()
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "images").mkdir(exist_ok=True)
    rows, breeds, seen, exclusions = [], Counter(), set(), Counter()
    with tarfile.open(args.images, "r|gz") as archive:
        for member in archive:
            if not member.name.lower().endswith(".jpg") or Path(member.name).stem not in metadata:
                continue
            name = Path(member.name).stem
            label, breed = metadata[name]
            data = archive.extractfile(member).read()
            original = hashlib.sha256(data).hexdigest()
            if original in seen:
                exclusions["duplicate_content"] += 1
                continue
            seen.add(original)
            split = "test" if name in tests else ("dev" if int(original[:8], 16) % 5 == 0 else "train")
            with Image.open(io.BytesIO(data)) as source, Image.open(io.BytesIO(masks[name])) as trimap:
                source = source.convert("RGB")
                if trimap.size != source.size:
                    raise ValueError(f"Pet trimap dimensions differ: {name}")
                mask = Image.fromarray(np.where(np.asarray(trimap) == 2, 0, 255).astype(np.uint8))
                box = mask.getbbox()
                if box is None:
                    exclusions["empty_mask"] += 1
                    continue
                source = Image.composite(source, Image.new("RGB", source.size, "white"), mask)
                bitmap = photo60(source, [box[0], box[1], box[2]-box[0], box[3]-box[1]], [])
            if bitmap is None:
                exclusions["tiny_subject"] += 1
                continue
            relative = "images/" + name + ".png"
            temporary = (args.output / relative).with_suffix(".tmp")
            bitmap.save(temporary, format="PNG")
            temporary.replace(args.output / relative)
            rows.append([split, "oxford-pets", "pet-" + original, original, label, "?", relative,
                         "official-trimap-square-direct-rgb60-area-v1"])
            breeds[breed, label, split] += 1
            if len(rows) % 1000 == 0:
                print(f"Pets: {len(rows)} direct RGB60 bitmaps", flush=True)
    for split in ("train", "dev", "test"):
        with (args.output / ("pets-" + split + ".tsv")).open("w", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream, delimiter="\t")
            writer.writerow(HEADER)
            writer.writerows(row for row in rows if row[0] == split)
    with (args.output / "breed-coverage.tsv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["original_breed", "broad_object", "split", "examples"])
        writer.writerows((*key, value) for key, value in sorted(breeds.items()))
    (args.output / "provenance.json").write_text(json.dumps({
        "images_sha256": sha256_file(args.images), "annotations_sha256": sha256_file(args.annotations),
        "source": "https://www.robots.ox.ac.uk/~vgg/data/pets/", "license": "CC-BY-SA-4.0",
        "split_policy": "official test; content-hash 20% of official trainval for development",
        "rows": len(rows), "exclusions": dict(exclusions), "redistribute_images": False,
    }, indent=2) + "\n")
    print(f"Prepared {len(rows)} cat/dog photos with breed-level coverage", flush=True)


if __name__ == "__main__":
    main()
