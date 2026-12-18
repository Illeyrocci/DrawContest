"""Development trainer. Exported models run through PixelArt.java without Python or PyTorch."""
import argparse
from collections import Counter, defaultdict
from contextlib import nullcontext
import csv
import hashlib
import io
import json
import math
from pathlib import Path
import random
import sqlite3
import struct
import time

import numpy as np
from PIL import Image
import torch
from torch import nn
from torch.utils.data import DataLoader, Dataset, WeightedRandomSampler

from clip_bridge import DIMENSION, SafeTensors, Text, Tokenizer, VISION_FLOATS
from clip_bridge import export_model, load_deployed, prepare_image
from object_taxonomy import canonical

PREPROCESS = "java-subject60-bilinear224-v1"


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def encoder_sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        stream.read(4)
        remaining = VISION_FLOATS * 2
        while remaining:
            block = stream.read(min(remaining, 1024 * 1024))
            if not block:
                raise EOFError("Truncated encoder")
            digest.update(block)
            remaining -= len(block)
    return digest.hexdigest()


def read_manifest(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    if not rows:
        raise ValueError(f"Empty manifest: {path}")
    for row in rows:
        row["object"] = canonical(row["object"])
        row["image_absolute"] = str((path.parent / row["image"]).absolute())
        if row["split"] not in {"train", "dev", "test"}:
            raise ValueError(f"Invalid split in {path}")
    return rows


def check_splits(groups):
    assignments = {}
    for rows in groups:
        for row in rows:
            for kind in ("group", "original_sha256"):
                key = kind + ":" + row[kind]
                previous = assignments.setdefault(key, row["split"])
                if previous != row["split"]:
                    raise ValueError(f"Cross-split leakage for {key}")


def choose_device(request):
    if request == "auto":
        return torch.device("cuda" if torch.cuda.is_available() else "cpu")
    if request == "cuda" and not torch.cuda.is_available():
        raise RuntimeError("CUDA is unavailable in this development interpreter")
    return torch.device(request)


class ImageRows(Dataset):
    def __init__(self, rows, indices):
        self.rows = rows
        self.indices = indices

    def __len__(self):
        return len(self.indices)

    def __getitem__(self, index):
        row_index = self.indices[index]
        row = self.rows[row_index]
        with Image.open(row["image_absolute"]) as image:
            tensor, blank = prepare_image(image)
        return row_index, tensor, blank


def parity(args, device):
    encoder, _, _, _ = load_deployed(args.model)
    encoder = encoder.to(device).eval()
    lowest = 1.0
    largest_error = 0.0
    with args.golden.open("rb") as stream, torch.inference_mode():
        count = struct.unpack(">I", stream.read(4))[0]
        for _ in range(count):
            length = struct.unpack(">H", stream.read(2))[0]
            path = stream.read(length).decode("utf-8")
            expected = np.fromfile(stream, dtype=">f4", count=DIMENSION).astype(np.float32)
            with Image.open(path) as image:
                tensor, blank = prepare_image(image)
            if blank:
                raise ValueError("Blank parity fixture")
            actual = encoder(tensor.unsqueeze(0).to(device))[0].cpu().numpy()
            similarity = float(np.dot(expected, actual) / (np.linalg.norm(expected) * np.linalg.norm(actual)))
            lowest = min(lowest, similarity)
            largest_error = max(largest_error, float(np.max(np.abs(expected - actual))))
    print(f"Java parity: {count} images, lowest cosine {lowest:.9f}, max absolute error {largest_error:.9g}", flush=True)
    if lowest < 0.99999:
        raise AssertionError("Development encoder differs from Java")


def text_vectors(args, device):
    names = args.classes.read_text(encoding="utf-8").splitlines()
    _, old_names, old_vectors, _ = load_deployed(args.model)
    by_name = defaultdict(list)
    for name, vector in zip(old_names, old_vectors):
        by_name[canonical(name)].append(vector)
    if args.previous_text and args.previous_text.exists():
        previous = np.load(args.previous_text)
        reused = defaultdict(list)
        for name, vector in zip(previous["names"].tolist(), previous["vectors"]):
            reused[canonical(name)].append(torch.from_numpy(vector.copy()))
        for name, values in reused.items():
            if name not in by_name:
                by_name[name] = values
    vectors = torch.empty(len(names), DIMENSION)
    missing = []
    for index, name in enumerate(names):
        if name in by_name:
            vectors[index] = torch.stack(by_name[name]).mean(0)
        else:
            missing.append((index, name))
    if missing:
        teacher = Text(SafeTensors(args.checkpoint)).to(device).eval()
        tokenizer = Tokenizer(args.merges)
        if tokenizer.encode("a photo of a cat.") != [49406, 320, 1125, 539, 320, 2368, 269, 49407]:
            raise AssertionError("BPE tokenizer differs from Java")
        mean = torch.from_numpy(np.fromfile(args.mean, dtype=">f4").astype(np.float32))
        for first in range(0, len(missing), 16):
            selected = missing[first:first + 16]
            encoded, owners = [], []
            for index, name in selected:
                phrase = name.replace("(", "").replace(")", "")
                article = "an " if phrase[0] in "aeiou" else "a "
                for prompt in (
                    "pixel art of " + article + phrase + ".",
                    "a simple drawing of " + article + phrase + ".",
                    "a photo of " + article + phrase + ".",
                    "a black and white icon of " + article + phrase + ".",
                    "a cartoon " + phrase + ".",
                    "a sketch of " + article + phrase + ".",
                ):
                    encoded.append(tokenizer.encode(prompt))
                    owners.append(index)
            lengths = torch.tensor([len(ids) for ids in encoded], dtype=torch.long, device=device)
            ids = torch.zeros(len(encoded), int(lengths.max()), dtype=torch.long, device=device)
            for index, tokens in enumerate(encoded):
                ids[index, :len(tokens)] = torch.tensor(tokens, device=device)
            with torch.inference_mode():
                features = teacher(ids, lengths).cpu()
            for index, name in selected:
                combined = features[[i for i, owner in enumerate(owners) if owner == index]].sum(0)
                combined = combined / combined.norm()
                vectors[index] = combined - 0.32 * torch.dot(combined, mean) * mean
            print(f"Text categories {first + len(selected)}/{len(missing)}", flush=True)
        del teacher
    args.output.parent.mkdir(parents=True, exist_ok=True)
    np.savez(args.output, names=np.array(names), vectors=vectors.numpy(),
             biases=np.zeros(len(names), dtype=np.float32))
    print(f"Prepared {len(names)} canonical text vectors", flush=True)


def embed(args, device):
    rows = read_manifest(args.manifest)
    encoder, _, _, _ = load_deployed(args.model)
    encoder = encoder.to(device).eval()
    encoder.requires_grad_(False)
    amp = args.amp and device.type == "cuda"
    identity = encoder_sha256(args.model) + ":" + PREPROCESS + (":amp" if amp else ":float32")
    args.cache.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(args.cache)
    connection.execute("PRAGMA journal_mode=WAL")
    connection.execute("CREATE TABLE IF NOT EXISTS vectors (key TEXT PRIMARY KEY, value BLOB NOT NULL)")
    args.output.mkdir(parents=True, exist_ok=True)
    temporary = args.output / "features.tmp.npy"
    features = np.lib.format.open_memmap(temporary, mode="w+", dtype=np.float32, shape=(len(rows), DIMENSION))
    missing, keys = [], []
    for index, row in enumerate(rows):
        image_hash = sha256(Path(row["image_absolute"]))
        key = hashlib.sha256("\n".join(
            (identity, row["original_sha256"], row["transform"], image_hash)
        ).encode()).hexdigest()
        keys.append(key)
        cached = connection.execute("SELECT value FROM vectors WHERE key=?", (key,)).fetchone()
        if cached:
            features[index] = np.frombuffer(cached[0], dtype=np.float32)
        else:
            missing.append(index)
    print(f"Embedding {len(rows)} images on {device}; {len(rows) - len(missing)} cache hits", flush=True)
    loader = DataLoader(ImageRows(rows, missing), batch_size=args.batch_size, num_workers=args.workers,
                        pin_memory=device.type == "cuda", persistent_workers=args.workers > 0)
    context = torch.autocast("cuda", dtype=torch.float16) if amp else nullcontext()
    started = time.monotonic()
    done = 0
    with torch.inference_mode(), context:
        for indices, images, blanks in loader:
            computed = encoder(images.to(device, non_blocking=True)).float().cpu().numpy()
            computed[blanks.numpy()] = 0
            updates = []
            for index, vector in zip(indices.tolist(), computed):
                features[index] = vector
                updates.append((keys[index], vector.astype(np.float32).tobytes()))
            connection.executemany("INSERT OR REPLACE INTO vectors VALUES(?,?)", updates)
            connection.commit()
            done += len(indices)
            if done % (args.batch_size * 8) == 0 or done == len(missing):
                elapsed = time.monotonic() - started
                print(f"Encoded {done}/{len(missing)}, {done / max(elapsed, .001):.1f} images/s", flush=True)
    features.flush()
    del features
    temporary.replace(args.output / "features.npy")
    with (args.output / "rows.tsv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, delimiter="\t", fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    (args.output / "metadata.json").write_text(json.dumps({
        "encoder": identity, "rows": len(rows), "manifest_sha256": sha256(args.manifest),
        "source": str(args.manifest.resolve()),
    }, indent=2) + "\n", encoding="utf-8")
    connection.close()


def load_features(directories, split):
    matrices, rows, identities = [], [], set()
    for directory in directories:
        metadata = json.loads((directory / "metadata.json").read_text())
        identities.add(metadata["encoder"])
        with (directory / "rows.tsv").open(encoding="utf-8", newline="") as stream:
            current = list(csv.DictReader(stream, delimiter="\t"))
        for row in current:
            row["object"] = canonical(row["object"])
        if any(row["split"] != split for row in current):
            raise ValueError(f"Unexpected {split} split in {directory}")
        matrix = np.load(directory / "features.npy", mmap_mode="r")
        if matrix.shape != (len(current), DIMENSION):
            raise ValueError(f"Feature dimensions changed in {directory}")
        matrices.append(matrix)
        rows.extend(current)
    if len(identities) != 1:
        raise ValueError("Mixed encoder/precision versions in feature inputs")
    return np.concatenate(matrices), rows, identities.pop()


def evaluate_head(head, features, rows, names, device, output=None):
    correct = 0
    exact_labels = 0
    by_source = defaultdict(lambda: [0, 0])
    by_class = defaultdict(lambda: [0, 0])
    predictions = []
    with torch.inference_mode():
        for first in range(0, len(rows), 512):
            batch = torch.from_numpy(features[first:first + 512].copy()).to(device)
            winners = head(batch).argmax(1).cpu().tolist()
            for index, winner in enumerate(winners):
                row = rows[first + index]
                raw_prediction = names[winner] if np.linalg.norm(features[first + index]) else "blank"
                prediction = canonical(raw_prediction)
                hit = prediction == row["object"]
                correct += hit
                exact_labels += raw_prediction == row["object"]
                by_source[row["source"]][0] += hit
                by_source[row["source"]][1] += 1
                by_class[row["object"]][0] += hit
                by_class[row["object"]][1] += 1
                predictions.append({**row, "predicted_object": prediction, "raw_output_object": raw_prediction})
    summary = {
        "correct": correct, "total": len(rows), "accuracy": correct / len(rows),
        "exact_output_label_correct": exact_labels,
        "label_policy": "shared reviewed object_taxonomy.canonical; raw outputs retained in prediction TSV",
        "macro_recall": sum(hit / total for hit, total in by_class.values()) / len(by_class),
        "source_mean": sum(hit / total for hit, total in by_source.values()) / len(by_source),
        "sources": dict(by_source), "classes": dict(by_class),
    }
    if output:
        output.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
        with output.with_suffix(".tsv").open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, delimiter="\t", fieldnames=list(predictions[0]))
            writer.writeheader()
            writer.writerows(predictions)
    return summary


def fit(args, device):
    train_x, train_rows, identity = load_features(args.train, "train")
    dev_x, dev_rows, dev_identity = load_features(args.dev, "dev")
    if identity != dev_identity:
        raise ValueError("Training and development encoder versions differ")
    check_splits([train_rows, dev_rows])
    usable = np.isfinite(train_x).all(axis=1) & (np.linalg.norm(train_x, axis=1) > 0)
    removed = int((~usable).sum())
    if removed:
        train_x = train_x[usable]
        train_rows = [row for row, keep in zip(train_rows, usable) if keep]
        print(f"Excluded {removed} blank/nonfinite training bitmaps", flush=True)
    initial = np.load(args.initial)
    names = initial["names"].tolist()
    class_ids = {name: index for index, name in enumerate(names)}
    observed = Counter(row["object"] for row in train_rows)
    if args.vocabulary == "trained":
        anatomy = set("eye|ear|nose|mouth|lips|tongue|tooth|teeth|brain|anatomical heart|lungs|bone|foot|leg|arm|hand|fist|mustache|beard|hair|ass|dick|breasts|vulva|intestines|liver|kidney|stomach|skeleton|spine|rib cage|skull|head|bald head|neck|shoulder|elbow|knee|torso|finger|fingernail".split("|"))
        keep = [index for index, name in enumerate(names) if name in observed or name in anatomy]
        vectors, biases = initial["vectors"][keep], initial["biases"][keep]
        names = [names[index] for index in keep]
        initial = {"vectors": vectors, "biases": biases}
        class_ids = {name: index for index, name in enumerate(names)}
    absent = set(observed) - set(names)
    if absent:
        raise ValueError(f"Training categories missing from the catalog: {sorted(absent)}")
    physical = {row["object"] for row in train_rows if row["source"] == "lvis"}
    if len(physical) < 800:
        raise ValueError(f"Only {len(physical)} canonical photo categories have real training examples")
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "training-coverage.json").write_text(json.dumps({
        "training_examples": len(train_rows), "photo_categories": len(physical),
        "categories": dict(sorted(observed.items())), "blank_or_nonfinite_exclusions": removed,
        "encoder": identity,
    }, indent=2) + "\n", encoding="utf-8")
    head = nn.Linear(DIMENSION, len(names)).to(device)
    with torch.no_grad():
        head.weight.copy_(torch.from_numpy(initial["vectors"]).to(device))
        head.bias.copy_(torch.from_numpy(initial["biases"]).to(device))
    labels = torch.tensor([class_ids[row["object"]] for row in train_rows], dtype=torch.long)
    samples = torch.from_numpy(train_x)
    frequency = torch.tensor([observed[row["object"]] for row in train_rows], dtype=torch.float64)
    source_counts = Counter(row["source"] for row in train_rows)
    weights = torch.tensor([1 / math.sqrt(source_counts[row["source"]]) for row in train_rows], dtype=torch.float64)
    weights /= frequency.sqrt()
    sampler = WeightedRandomSampler(weights, num_samples=len(train_rows), replacement=True)
    loader = DataLoader(torch.utils.data.TensorDataset(samples, labels), batch_size=args.batch_size, sampler=sampler)
    optimizer = torch.optim.AdamW(head.parameters(), lr=args.learning_rate, weight_decay=0.01)
    baseline = evaluate_head(head, dev_x, dev_rows, names, device, args.output / "baseline-dev.json")
    print(f"Baseline development {baseline['correct']}/{baseline['total']}, source mean {baseline['source_mean']:.4f}", flush=True)
    best = -1.0
    for epoch in range(args.epochs):
        head.train()
        loss_sum = 0.0
        for batch, target in loader:
            batch, target = batch.to(device), target.to(device)
            optimizer.zero_grad(set_to_none=True)
            loss = nn.functional.cross_entropy(30 * head(batch), target)
            loss.backward()
            optimizer.step()
            loss_sum += float(loss.detach())
        head.eval()
        result = evaluate_head(head, dev_x, dev_rows, names, device)
        score = result["source_mean"]
        print(f"Epoch {epoch + 1}: loss {loss_sum / len(loader):.4f}, "
              f"object {result['correct']}/{result['total']}, source mean {score:.4f}", flush=True)
        if score > best:
            best = score
            state = {key: value.detach().cpu() for key, value in head.state_dict().items()}
            torch.save({"head": state, "names": names, "encoder": identity, "epoch": epoch + 1},
                       args.output / "head.pt")
            evaluate_head(head, dev_x, dev_rows, names, device, args.output / "selected-dev.json")
    selected = torch.load(args.output / "head.pt", map_location="cpu", weights_only=True)
    encoder, _, _, _ = load_deployed(args.model)
    export_model(args.output / "pixelart.bin", encoder, names,
                 selected["head"]["weight"], selected["head"]["bias"])
    (args.output / "classes.txt").write_text("\n".join(names) + "\n", encoding="utf-8")
    print(f"Retained head with development source mean {best:.4f}", flush=True)


def evaluate(args, device):
    expected_split = args.evaluation_split
    features, rows, identity = load_features(args.features, expected_split)
    if args.sources:
        keep = np.array([row["source"] in args.sources for row in rows], dtype=bool)
        features = features[keep]
        rows = [row for row, selected in zip(rows, keep) if selected]
        if not rows:
            raise ValueError("No evaluation examples match --sources")
    encoder_identity = encoder_sha256(args.model) + ":" + PREPROCESS + ":float32"
    if identity != encoder_identity:
        raise ValueError("Evaluation features do not match the exported model encoder")
    _, names, vectors, biases = load_deployed(args.model)
    head = nn.Linear(DIMENSION, len(names)).to(device)
    with torch.no_grad():
        head.weight.copy_(vectors.to(device))
        head.bias.copy_(biases.to(device))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    summary = evaluate_head(head, features, rows, names, device, args.output)
    summary["output_categories"] = len(names)
    summary["covered_examples"] = sum(row["object"] in names for row in rows)
    summary["model_sha256"] = sha256(args.model)
    summary["encoder"] = identity
    args.output.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"{expected_split}: {summary['correct']}/{summary['total']} = "
          f"{100*summary['accuracy']:.2f}%, macro {100*summary['macro_recall']:.2f}%, "
          f"coverage {summary['covered_examples']}/{summary['total']}, {len(names)} output categories", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["parity", "text", "embed", "fit", "evaluate"])
    parser.add_argument("--model", type=Path, default=Path("expanded/pixelart.bin"))
    parser.add_argument("--device", choices=["auto", "cpu", "cuda"], default="auto")
    parser.add_argument("--threads", type=int, default=8)
    parser.add_argument("--golden", type=Path, default=Path("build/bridge-golden.bin"))
    parser.add_argument("--classes", type=Path, default=Path("build/corpus-v2/classes.txt"))
    parser.add_argument("--checkpoint", type=Path, default=Path("open_clip_model.safetensors"))
    parser.add_argument("--merges", type=Path, default=Path("merges.txt"))
    parser.add_argument("--mean", type=Path, default=Path("tools/mean.dat"))
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--cache", type=Path, default=Path("build/v2-feature-cache.sqlite"))
    parser.add_argument("--output", type=Path, default=Path("build/v2-candidate"))
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--amp", action="store_true")
    parser.add_argument("--train", type=Path, nargs="+")
    parser.add_argument("--dev", type=Path, nargs="+")
    parser.add_argument("--initial", type=Path, default=Path("build/corpus-v2/text-vectors.npz"))
    parser.add_argument("--previous-text", type=Path)
    parser.add_argument("--features", type=Path, nargs="+")
    parser.add_argument("--evaluation-split", choices=["dev", "test"], default="test")
    parser.add_argument("--sources", nargs="+")
    parser.add_argument("--epochs", type=int, default=20)
    parser.add_argument("--vocabulary", choices=["full", "trained"], default="full")
    parser.add_argument("--learning-rate", type=float, default=0.0005)
    args = parser.parse_args()
    torch.set_num_threads(args.threads)
    torch.manual_seed(20261215)
    random.seed(20261215)
    np.random.seed(20261215)
    device = choose_device(args.device)
    if args.command == "parity":
        parity(args, device)
    elif args.command == "text":
        text_vectors(args, device)
    elif args.command == "embed":
        if args.manifest is None:
            parser.error("embed requires --manifest")
        embed(args, device)
    elif args.command == "fit":
        if not args.train or not args.dev:
            parser.error("fit requires --train and --dev feature directories")
        fit(args, device)
    else:
        if not args.features:
            parser.error("evaluate requires --features directories")
        evaluate(args, device)


if __name__ == "__main__":
    main()
