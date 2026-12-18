"""Freeze manifests after removing cross-split duplicates from train/development.

Final test images remain in the denominator. If any training original shares a
60x60 RGB bitmap, original hash, or declared group with test/development, every
instance of that training original is removed. No inference scores are read.
"""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
from pathlib import Path

from PIL import Image
from object_taxonomy import canonical
from prepare_corpus import HEADER, sha256_file

RANK = {"train": 0, "dev": 1, "test": 2}


def bitmap_identity(filename):
    path = Path(filename)
    with Image.open(path) as image:
        if image.size != (60, 60):
            raise ValueError(f"Non-60x60 corpus bitmap: {path}")
        rgb = image.convert("RGB")
        pixels = rgb.tobytes()
        blank = all(low == high for low, high in rgb.getextrema())
    return hashlib.sha256(pixels).hexdigest(), blank


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifests", nargs="+", type=Path)
    parser.add_argument("--output", type=Path, default=Path("build/audited-v2"))
    args = parser.parse_args()
    rows, keys = [], defaultdict(list)
    for manifest in args.manifests:
        with manifest.open(encoding="utf-8-sig", newline="") as stream:
            for row in csv.DictReader(stream, delimiter="\t"):
                path = (manifest.parent / row["image"]).absolute()
                row["image"] = str(path)
                row["object"] = canonical(row["object"])
                rows.append(row)
    with ThreadPoolExecutor(max_workers=8) as workers:
        for first in range(0, len(rows), 4096):
            batch = rows[first:first + 4096]
            identities = workers.map(bitmap_identity, [row["image"] for row in batch])
            for offset, (pixel_hash, blank) in enumerate(identities):
                index = first + offset
                row = rows[index]
                row["_blank"] = blank
                for key in ("group:" + row["group"], "original:" + row["original_sha256"],
                            "pixels:" + pixel_hash):
                    keys[key].append(index)
            print(f"Audited {first + len(batch)}/{len(rows)} RGB bitmaps", flush=True)
    rejected = set()
    collisions = []
    for key, indices in keys.items():
        splits = {rows[index]["split"] for index in indices}
        if len(splits) <= 1:
            continue
        highest = max(RANK[split] for split in splits)
        collisions.append({"key": key, "splits": sorted(splits), "instances": len(indices)})
        for index in indices:
            row = rows[index]
            if RANK[row["split"]] < highest:
                rejected.add((row["source"], row["original_sha256"]))
    # Removing whole originals can only remove, never introduce, leakage.
    retained, discarded = [], Counter()
    for row in rows:
        if row["split"] != "test" and (row["source"], row["original_sha256"]) in rejected:
            discarded[row["split"] + ":overlap"] += 1
        elif row["split"] == "train" and row["_blank"]:
            discarded["train:blank"] += 1
        else:
            retained.append(row)
    args.output.mkdir(parents=True, exist_ok=True)
    coverage = {}
    for split in RANK:
        selected = [row for row in retained if row["split"] == split]
        with (args.output / (split + ".tsv")).open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, delimiter="\t", fieldnames=HEADER, extrasaction="ignore")
            writer.writeheader()
            writer.writerows(selected)
        counts = Counter(row["object"] for row in selected)
        coverage[split] = {"examples": len(selected), "object_categories": len(counts),
                           "counts": dict(sorted(counts.items())),
                           "sources": dict(Counter(row["source"] for row in selected)),
                           "blank_bitmaps": sum(row["_blank"] for row in selected)}
    photo_counts = Counter(row["object"] for row in retained if row["split"] == "train" and row["source"] == "lvis")
    report = {"inputs": {str(path): sha256_file(path) for path in args.manifests},
              "discarded": dict(discarded), "collisions": collisions, "coverage": coverage,
              "actual_photo_categories": len(photo_counts),
              "photo_categories_at_least_n_samples": {str(n): sum(count >= n for count in photo_counts.values())
                                                       for n in (1, 2, 5, 10, 20, 50, 100)}}
    (args.output / "audit.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if len(photo_counts) < 800:
        raise ValueError(f"Only {len(photo_counts)} photo categories remain after duplicate audit")
    print(f"Frozen {len(retained)} bitmaps; {len(photo_counts)} actual photo categories; "
          f"removed {dict(discarded)}", flush=True)


if __name__ == "__main__":
    main()
