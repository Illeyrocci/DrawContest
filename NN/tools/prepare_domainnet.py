"""Prepare immutable RGB60 DomainNet subsets with content-disjoint custom splits.

These are explicitly custom splits, not DomainNet's published benchmark splits.
Only dataset images are read; no download or training dependency is used here.
"""
import argparse
from collections import Counter
import csv
import hashlib
import io
import json
from pathlib import Path
import re
import zipfile

from PIL import Image
from object_taxonomy import canonical
from prepare_corpus import HEADER, sha256_file, iter_local_zip


class ImageArchive:
    def __init__(self, path):
        self.path = path
        self.complete = zipfile.is_zipfile(path)
        self.consumed = 0

    def __enter__(self):
        self.zip = zipfile.ZipFile(self.path) if self.complete else None
        return self

    def __exit__(self, *unused):
        if self.zip:
            self.zip.close()

    def entries(self):
        if self.zip:
            names = [name for name in self.zip.namelist()
                     if name.lower().endswith((".png", ".jpg", ".jpeg")) and len(name.split("/")) == 3]
            names.sort(key=lambda name: hashlib.sha256(name.encode()).digest())
            for name in names:
                yield name, lambda name=name: self.zip.read(name)
        else:
            for name, data, end in iter_local_zip(self.path, 0):
                self.consumed = end
                if name.lower().endswith((".png", ".jpg", ".jpeg")) and len(name.split("/")) == 3:
                    yield name, lambda data=data: data

    def fingerprint(self):
        if self.complete:
            return sha256_file(self.path)
        digest = hashlib.sha256()
        remaining = self.consumed
        with self.path.open("rb") as stream:
            while remaining:
                data = stream.read(min(remaining, 1024*1024))
                if not data:
                    raise EOFError("Downloaded prefix changed during import")
                digest.update(data)
                remaining -= len(data)
        return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--domain", choices=["clipart", "quickdraw", "sketch", "real", "painting", "infograph"])
    parser.add_argument("--output", type=Path, default=Path("build/domainnet-v2"))
    parser.add_argument("--train", type=int, default=80)
    parser.add_argument("--dev", type=int, default=12)
    parser.add_argument("--test", type=int, default=20)
    parser.add_argument("--exclude", type=Path, default=Path("build/quickdraw-large"))
    args = parser.parse_args()
    domain = args.domain or args.archive.stem
    if domain not in {"clipart", "quickdraw", "sketch", "real", "painting", "infograph"}:
        parser.error("Expected an original DomainNet archive filename")
    excluded_ids = set()
    for manifest in args.exclude.glob("*.tsv"):
        with manifest.open(encoding="utf-8-sig", newline="") as stream:
            for row in csv.DictReader(stream, delimiter="\t"):
                if row.get("source") == "quickdraw":
                    found = re.search(r"-(\d+)\.png$", row.get("image", ""))
                    if found:
                        excluded_ids.add(found[1])
    args.output.mkdir(parents=True, exist_ok=True)
    image_dir = args.output / "images"
    image_dir.mkdir(exist_ok=True)
    counts, excluded, seen, labels, rows = Counter(), Counter(), {}, set(), []
    limits = {"train": args.train, "dev": args.dev, "test": args.test}
    with ImageArchive(args.archive) as archive:
        for name, read_image in archive.entries():
            _, category, filename = name.split("/")
            label = canonical(category)
            labels.add(label)
            if domain == "quickdraw" and Path(filename).stem in excluded_ids:
                excluded["previous_quickdraw_original"] += 1
                continue
            if all(counts[label, split] >= cap for split, cap in limits.items()):
                continue
            data = read_image()
            original = hashlib.sha256(data).hexdigest()
            bucket = int(original[:8], 16) % 100
            split = "train" if bucket < 70 else "dev" if bucket < 85 else "test"
            if counts[label, split] >= limits[split]:
                continue
            if original in seen:
                excluded["duplicate_content"] += 1
                continue
            with Image.open(io.BytesIO(data)) as image:
                image = image.convert("RGBA")
                canvas = Image.new("RGBA", image.size, "white")
                canvas.alpha_composite(image)
                canvas = canvas.convert("RGB")
                # Full original bitmap -> 60x60, with no intermediate resampling.
                bitmap = canvas.resize((60, 60), Image.Resampling.BOX)
            if bitmap.getextrema() == ((255, 255),) * 3 or all(low == high for low, high in bitmap.getextrema()):
                excluded["blank"] += 1
                continue
            seen[original] = label
            relative = "images/" + domain + "-" + original + ".png"
            target = args.output / relative
            temporary = target.with_suffix(".tmp")
            bitmap.save(temporary, format="PNG")
            temporary.replace(target)
            rows.append([split, "domainnet-" + domain, "content-" + original, original,
                         label, "?", relative, "direct-full-rgb60-area-v1"])
            counts[label, split] += 1
            if len(rows) % 5000 == 0:
                print(f"{domain}: {len(rows)} bitmaps", flush=True)
    for split in limits:
        target = args.output / (domain + "-" + split + ".tsv")
        with target.with_suffix(".tmp").open("w", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream, delimiter="\t")
            writer.writerow(HEADER)
            writer.writerows(row for row in rows if row[0] == split)
        target.with_suffix(".tmp").replace(target)
    report = {"archive": str(args.archive.resolve()), "sha256": archive.fingerprint(),
              "complete_archive": archive.complete, "complete_prefix_bytes": archive.consumed,
              "domain": domain, "split_policy": "original-content-sha256-mod100-70/15/15-custom",
              "categories": sorted(labels), "rows": len(rows), "exclusions": dict(excluded),
              "counts": {label: {split: counts[label, split] for split in limits} for label in sorted(labels)},
              "terms": "https://ai.bu.edu/DomainNet/#Fair-Use-Notice",
              "redistribute_images": False}
    (args.output / (domain + "-provenance.json")).write_text(json.dumps(report, indent=2) + "\n")
    print(f"{domain}: {len(rows)} direct RGB60 bitmaps across {len(labels)} categories", flush=True)


if __name__ == "__main__":
    main()
