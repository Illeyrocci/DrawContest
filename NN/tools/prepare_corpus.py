"""Index public image annotations and convert complete photo instances directly to RGB 60x60."""
import argparse
import csv
import hashlib
import io
import json
import math
from pathlib import Path
import sqlite3
import struct
import sys
import zipfile
import zlib

from object_taxonomy import canonical, check_breeds

HEADER = ["split", "source", "group", "original_sha256", "object", "tint", "image", "transform"]
TRANSFORM = "lvis-polygon-square-rgb60-area-v1"


class JsonStream:
    def __init__(self, stream):
        self.stream = stream
        self.buffer = ""
        self.offset = 0
        self.eof = False
        self.decoder = json.JSONDecoder()

    def fill(self):
        self.buffer = self.buffer[self.offset:]
        self.offset = 0
        chunk = self.stream.read(65536)
        self.eof = not chunk
        self.buffer += chunk

    def peek(self):
        while True:
            while self.offset < len(self.buffer) and self.buffer[self.offset].isspace():
                self.offset += 1
            if self.offset < len(self.buffer):
                return self.buffer[self.offset]
            if self.eof:
                raise EOFError("Unexpected end of JSON")
            self.fill()

    def expect(self, char):
        if self.peek() != char:
            raise ValueError(f"Expected {char!r} in annotation JSON")
        self.offset += 1

    def value(self):
        self.peek()
        while True:
            try:
                result, self.offset = self.decoder.raw_decode(self.buffer, self.offset)
                return result
            except json.JSONDecodeError:
                if self.eof:
                    raise
                self.fill()
                if len(self.buffer) > 64 * 1024 * 1024:
                    raise ValueError("Unexpectedly large individual JSON value")

    def arrays(self):
        self.expect("{")
        while self.peek() != "}":
            key = self.value()
            self.expect(":")
            if self.peek() == "[":
                self.expect("[")
                while self.peek() != "]":
                    yield key, self.value()
                    if self.peek() != "]":
                        self.expect(",")
                self.expect("]")
            else:
                self.value()
            if self.peek() != "}":
                self.expect(",")
        self.expect("}")


def database(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(path)
    db.execute("PRAGMA journal_mode=WAL")
    db.executescript("""
        CREATE TABLE IF NOT EXISTS categories (
            id INTEGER PRIMARY KEY, name TEXT NOT NULL, canonical TEXT NOT NULL, metadata TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS images (
            id INTEGER PRIMARY KEY, name TEXT NOT NULL, width INTEGER, height INTEGER, split TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS annotations (
            source TEXT NOT NULL, id INTEGER NOT NULL, image_id INTEGER NOT NULL,
            category_id INTEGER NOT NULL, bbox TEXT NOT NULL, mask BLOB,
            PRIMARY KEY(source,id)
        );
        CREATE TABLE IF NOT EXISTS imports (
            source TEXT PRIMARY KEY, sha256 TEXT NOT NULL, complete INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS samples (
            source TEXT NOT NULL, id INTEGER NOT NULL, split TEXT NOT NULL,
            image_id INTEGER NOT NULL, original TEXT NOT NULL, label TEXT NOT NULL, path TEXT NOT NULL,
            PRIMARY KEY(source,id)
        );
        CREATE TABLE IF NOT EXISTS scan_offsets (
            source TEXT PRIMARY KEY, offset INTEGER NOT NULL
        );
    """)
    return db


def sha256_file(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def index_lvis(path, split, db):
    source = "lvis-" + split
    checksum = sha256_file(path)
    previous = db.execute("SELECT sha256,complete FROM imports WHERE source=?", (source,)).fetchone()
    if previous:
        if previous[0] != checksum:
            raise ValueError(f"Input changed for {source}")
        if previous[1]:
            print(f"{source} already indexed", flush=True)
            return
    db.execute("INSERT OR REPLACE INTO imports VALUES(?,?,0)", (source, checksum))
    db.commit()
    counts = {}
    with zipfile.ZipFile(path) as archive:
        members = [name for name in archive.namelist() if name.endswith(".json")]
        if len(members) != 1:
            raise ValueError("Expected one annotation JSON file")
        with archive.open(members[0]) as binary, io.TextIOWrapper(binary, encoding="utf-8") as text:
            for kind, item in JsonStream(text).arrays():
                counts[kind] = counts.get(kind, 0) + 1
                if kind == "categories":
                    label = canonical(item["synonyms"][0], dataset="lvis")
                    db.execute("INSERT OR REPLACE INTO categories VALUES(?,?,?,?)",
                               (item["id"], item["name"], label, json.dumps(item)))
                elif kind == "images":
                    filename = item.get("file_name") or item["coco_url"].rsplit("/", 1)[-1]
                    old = db.execute("SELECT split FROM images WHERE id=?", (item["id"],)).fetchone()
                    if old and old[0] != split:
                        raise ValueError(f"Image ID {item['id']} crosses LVIS splits")
                    db.execute("INSERT OR REPLACE INTO images VALUES(?,?,?,?,?)",
                               (item["id"], Path(filename).name, item["width"], item["height"], split))
                elif kind == "annotations":
                    mask = zlib.compress(json.dumps(item.get("segmentation", [])).encode("utf-8"))
                    db.execute("INSERT OR REPLACE INTO annotations VALUES(?,?,?,?,?,?)",
                               (source, item["id"], item["image_id"], item["category_id"],
                                json.dumps(item["bbox"]), mask))
                if sum(counts.values()) % 10000 == 0:
                    db.commit()
                if sum(counts.values()) % 100000 == 0:
                    print(source, counts, flush=True)
    db.execute("UPDATE imports SET complete=1 WHERE source=?", (source,))
    db.commit()
    db.execute("CREATE INDEX IF NOT EXISTS annotation_images ON annotations(image_id)")
    db.execute("CREATE INDEX IF NOT EXISTS sample_labels ON samples(label,split)")
    db.commit()
    print(source, counts, flush=True)


def export_taxonomy(db, output, legacy):
    check_breeds()
    output.mkdir(parents=True, exist_ok=True)
    originals = legacy.read_text(encoding="utf-8").splitlines()
    aliases = {canonical(label): label for label in originals}
    labels = set(aliases)
    mapping = []
    for category_id, source_name, label, metadata in db.execute(
        "SELECT id,name,canonical,metadata FROM categories ORDER BY id"
    ):
        labels.add(label)
        mapping.append([category_id, source_name, label, json.loads(metadata)["synset"]])
    with (output / "lvis-map.tsv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["source_category_id", "source_name", "canonical_object", "synset"])
        writer.writerows(mapping)
    (output / "classes.txt").write_text("\n".join(sorted(labels)) + "\n", encoding="utf-8")
    physical = len({row[2] for row in mapping})
    if physical < 800:
        raise ValueError(f"Only {physical} canonical LVIS object categories")
    print(f"{physical} canonical LVIS object categories, {len(labels)} labels including the retained vocabulary", flush=True)


def iter_local_zip(path, start):
    """Read CRC-verified members from a completed ZIP or its growing download prefix."""
    with path.open("rb") as stream:
        stream.seek(0, 2)
        available = stream.tell()
        stream.seek(start)
        while True:
            offset = stream.tell()
            if offset + 30 > available:
                return
            header = stream.read(30)
            if len(header) < 30:
                return
            if header[:4] in {b"PK\x01\x02", b"PK\x05\x06"}:
                return
            fields = struct.unpack("<4s5H3L2H", header)
            if fields[0] != b"PK\x03\x04":
                raise ValueError(f"Invalid ZIP header at {offset} in {path}")
            _, version, flags, method, time, date, crc, compressed, size, name_size, extra_size = fields
            if flags & 1:
                raise ValueError("Encrypted ZIP input")
            if flags & 8:
                raise ValueError("Streaming ZIP descriptors require a completed archive")
            name = stream.read(name_size)
            extra = stream.read(extra_size)
            if len(name) != name_size or len(extra) != extra_size:
                return
            if compressed == 0xffffffff or size == 0xffffffff:
                cursor = 0
                while cursor + 4 <= len(extra):
                    tag, length = struct.unpack_from("<HH", extra, cursor)
                    value = extra[cursor + 4:cursor + 4 + length]
                    if tag == 1:
                        position = 0
                        if size == 0xffffffff:
                            size = struct.unpack_from("<Q", value, position)[0]
                            position += 8
                        if compressed == 0xffffffff:
                            compressed = struct.unpack_from("<Q", value, position)[0]
                    cursor += 4 + length
            if compressed > 32 * 1024 * 1024 or size > 64 * 1024 * 1024:
                raise ValueError("Unexpectedly large image ZIP entry")
            if stream.tell() + compressed > available:
                return
            payload = stream.read(compressed)
            if len(payload) != compressed:
                return
            if method == 8:
                payload = zlib.decompress(payload, -15)
            elif method != 0:
                raise ValueError(f"Unsupported ZIP method {method}")
            if len(payload) != size or (zlib.crc32(payload) & 0xffffffff) != crc:
                raise ValueError(f"ZIP checksum mismatch for {name!r}")
            yield name.decode("utf-8"), payload, stream.tell()


def iter_archive(path, start):
    if not zipfile.is_zipfile(path):
        yield from iter_local_zip(path, start)
        return
    with zipfile.ZipFile(path) as archive:
        members = archive.infolist()
        for index, member in enumerate(members):
            if member.header_offset < start:
                continue
            end = members[index + 1].header_offset if index + 1 < len(members) else path.stat().st_size
            if member.file_size > 64 * 1024 * 1024:
                raise ValueError("Unexpectedly large individual image")
            yield member.filename, archive.read(member), end


def photo60(encoded, bbox, polygons):
    from PIL import Image, ImageDraw
    image = encoded if isinstance(encoded, Image.Image) else Image.open(io.BytesIO(encoded)).convert("RGB")
    x, y, width, height = bbox
    if width < 8 or height < 8:
        return None
    side = max(1, math.ceil(max(width, height)))
    left = math.floor(x + width / 2 - side / 2)
    top = math.floor(y + height / 2 - side / 2)
    square = Image.new("RGB", (side, side), "white")
    clipped = image.crop((max(0, left), max(0, top), min(image.width, left + side), min(image.height, top + side)))
    square.paste(clipped, (max(0, -left), max(0, -top)))
    if polygons and isinstance(polygons, list):
        mask = Image.new("L", (side, side))
        draw = ImageDraw.Draw(mask)
        for polygon in polygons:
            if len(polygon) >= 6:
                points = [(polygon[i] - left, polygon[i + 1] - top) for i in range(0, len(polygon), 2)]
                draw.polygon(points, fill=255)
        square = Image.composite(square, Image.new("RGB", square.size, "white"), mask)
    return square.resize((60, 60), Image.Resampling.BOX)


def scan_coco(path, source, db, output, per_class):
    output.mkdir(parents=True, exist_ok=True)
    images = output / "images"
    images.mkdir(exist_ok=True)
    previous = db.execute("SELECT offset FROM scan_offsets WHERE source=?", (source,)).fetchone()
    offset = previous[0] if previous else 0
    counts = dict(db.execute("SELECT label,COUNT(*) FROM samples WHERE split='train' GROUP BY label"))
    added = 0
    scanned = 0
    for name, encoded, end in iter_archive(path, offset):
        if not name.lower().endswith(".jpg"):
            continue
        image_id = int(Path(name).stem)
        info = db.execute("SELECT split FROM images WHERE id=?", (image_id,)).fetchone()
        if info:
            from PIL import Image
            original = hashlib.sha256(encoded).hexdigest()
            decoded = None
            split = "train" if info[0] == "train" else (
                "dev" if int(hashlib.sha256(str(image_id).encode()).hexdigest()[:8], 16) % 2 else "test"
            )
            for ann_source, ann_id, label, bbox, mask in db.execute(
                "SELECT a.source,a.id,c.canonical,a.bbox,a.mask FROM annotations a "
                "JOIN categories c ON a.category_id=c.id WHERE a.image_id=?", (image_id,)
            ):
                if split == "train" and counts.get(label, 0) >= per_class:
                    continue
                if db.execute("SELECT 1 FROM samples WHERE source=? AND id=?", (ann_source, ann_id)).fetchone():
                    continue
                if decoded is None:
                    decoded = Image.open(io.BytesIO(encoded)).convert("RGB")
                rendered = photo60(decoded, json.loads(bbox), json.loads(zlib.decompress(mask)))
                if rendered is None:
                    continue
                relative = f"images/{ann_source}-{ann_id}.png"
                destination = output / relative
                temporary = destination.with_suffix(".tmp")
                rendered.save(temporary, format="PNG")
                temporary.replace(destination)
                # Every instance of the same full photo receives the same split and image group.
                db.execute("INSERT INTO samples VALUES(?,?,?,?,?,?,?)",
                           (ann_source, ann_id, split, image_id, original, label, relative))
                if split == "train":
                    counts[label] = counts.get(label, 0) + 1
                added += 1
        db.execute("INSERT OR REPLACE INTO scan_offsets VALUES(?,?)", (source, end))
        scanned += 1
        if scanned % 250 == 0:
            db.commit()
            print(f"Scanned {scanned} photos, added {added} crops, {len(counts)} trained categories", flush=True)
    db.commit()
    print(f"Current complete prefix: {scanned} photos, {added} new crops", flush=True)


def export_manifests(db, output):
    output.mkdir(parents=True, exist_ok=True)
    for split in ("train", "dev", "test"):
        with (output / f"lvis-{split}.tsv").open("w", newline="", encoding="utf-8") as stream:
            writer = csv.writer(stream, delimiter="\t")
            writer.writerow(HEADER)
            for source, ann_id, image_id, original, label, path in db.execute(
                "SELECT source,id,image_id,original,label,path FROM samples WHERE split=? ORDER BY source,id", (split,)
            ):
                writer.writerow([split, "lvis", "coco-image-" + str(image_id), original, label, "?", path, TRANSFORM])
    counts = list(db.execute(
        "SELECT c.canonical,COUNT(DISTINCT CASE WHEN s.split='train' THEN s.image_id END),"
        "COUNT(DISTINCT CASE WHEN s.split='dev' THEN s.image_id END),"
        "COUNT(DISTINCT CASE WHEN s.split='test' THEN s.image_id END) "
        "FROM categories c LEFT JOIN samples s ON s.label=c.canonical GROUP BY c.canonical ORDER BY c.canonical"
    ))
    with (output / "photo-coverage.tsv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream, delimiter="\t")
        writer.writerow(["object", "train_originals", "dev_originals", "test_originals"])
        writer.writerows(counts)
    print(f"Photo category coverage: {sum(row[1] > 0 for row in counts)}/{len(counts)}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["index", "taxonomy", "scan", "export"])
    parser.add_argument("--db", type=Path, default=Path("build/corpus-v2/catalog.sqlite"))
    parser.add_argument("--input", type=Path)
    parser.add_argument("--split", choices=["train", "val"])
    parser.add_argument("--source", default="coco-train2017")
    parser.add_argument("--output", type=Path, default=Path("build/corpus-v2"))
    parser.add_argument("--legacy", type=Path, default=Path("expanded/classes.txt"))
    parser.add_argument("--per-class", type=int, default=100)
    args = parser.parse_args()
    with database(args.db) as db:
        if args.command == "index":
            if args.split is None:
                parser.error("index requires --split")
            index_lvis(args.input, args.split, db)
        elif args.command == "taxonomy":
            export_taxonomy(db, args.output, args.legacy)
        elif args.command == "scan":
            scan_coco(args.input, args.source, db, args.output, args.per_class)
            export_manifests(db, args.output)
        else:
            export_manifests(db, args.output)


if __name__ == "__main__":
    main()
