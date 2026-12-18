"""Build a canonical union of the explicitly selected object datasets."""
import argparse
import csv
import json
from pathlib import Path
import zipfile

from object_taxonomy import canonical, check_breeds
from prepare_corpus import database, export_taxonomy


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--downloads", type=Path, default=Path.home() / "Downloads")
    parser.add_argument("--output", type=Path, default=Path("build/corpus-v2"))
    args = parser.parse_args()
    check_breeds()
    with database(args.output / "catalog.sqlite") as db:
        # Reapply reviewed taxonomy changes consistently to images and labels.
        for ident, label in list(db.execute("SELECT id,canonical FROM categories")):
            db.execute("UPDATE categories SET canonical=? WHERE id=?", (canonical(label), ident))
        for label, in list(db.execute("SELECT DISTINCT label FROM samples")):
            db.execute("UPDATE samples SET label=? WHERE label=?", (canonical(label), label))
        db.commit()
        export_taxonomy(db, args.output, Path("expanded/classes.txt"))
    names = set((args.output / "classes.txt").read_text().splitlines())
    mapping = []
    for domain in ("clipart", "quickdraw", "sketch"):
        archive = args.downloads / (domain + ".zip")
        if not archive.exists():
            continue
        with zipfile.ZipFile(archive) as stream:
            categories = sorted({name.split("/")[1] for name in stream.namelist()
                                 if len(name.split("/")) == 3 and name.lower().endswith((".jpg", ".png"))})
        for label in categories:
            target = canonical(label)
            names.add(target)
            mapping.append([domain, label, target])
    (args.output / "classes.txt").write_text("\n".join(sorted(names)) + "\n", encoding="utf-8")
    with (args.output / "domainnet-map.tsv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["domain", "original_category", "canonical_object"])
        writer.writerows(mapping)
    print(f"Canonical full vocabulary: {len(names)} object classes; dog breeds share dog")


if __name__ == "__main__":
    main()
