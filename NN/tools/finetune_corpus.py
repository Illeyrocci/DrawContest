"""Fine-tune the last portable vision blocks; export the same Java PIX2 format."""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path
import random
import shutil
import time

import numpy as np
from PIL import Image, ImageOps
import torch
from torch import nn
from torch.utils.data import DataLoader, Dataset, WeightedRandomSampler

from clip_bridge import DIMENSION, export_model, load_deployed, prepare_image
from train_corpus import check_splits, read_manifest, evaluate_head


class Bitmaps(Dataset):
    def __init__(self, rows, class_ids=None, augment=False):
        self.rows, self.class_ids, self.augment = rows, class_ids, augment

    def __len__(self):
        return len(self.rows)

    def __getitem__(self, index):
        row = self.rows[index]
        with Image.open(row["image_absolute"]) as image:
            image = image.convert("RGB")
            if self.augment and random.random() < .5:
                image = ImageOps.mirror(image)
            tensor, blank = prepare_image(image)
        target = self.class_ids[row["object"]] if self.class_ids else index
        return tensor, target, blank


def validate(encoder, head, rows, names, device, batch_size, workers, output=None):
    loader = DataLoader(Bitmaps(rows), batch_size=batch_size, num_workers=workers, pin_memory=True)
    features = np.zeros((len(rows), DIMENSION), dtype=np.float32)
    encoder.eval()
    head.eval()
    with torch.inference_mode(), torch.autocast("cuda", dtype=torch.float16):
        for images, indices, blanks in loader:
            computed = encoder(images.to(device, non_blocking=True)).float().cpu().numpy()
            computed[blanks.numpy()] = 0
            features[indices.numpy()] = computed
    return evaluate_head(head, features, rows, names, device, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=Path("expanded/pixelart.bin"))
    parser.add_argument("--head", type=Path, required=True)
    parser.add_argument("--train", type=Path, nargs="+", required=True)
    parser.add_argument("--dev", type=Path, nargs="+", required=True)
    parser.add_argument("--output", type=Path, default=Path("build/v2-finetuned"))
    parser.add_argument("--epochs", type=int, default=3)
    parser.add_argument("--blocks", type=int, default=2)
    parser.add_argument("--batch-size", type=int, default=24)
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--accumulate", type=int, default=4)
    parser.add_argument("--learning-rate", type=float, default=0.000005)
    parser.add_argument("--per-source-class", type=int, default=50)
    args = parser.parse_args()
    if not torch.cuda.is_available():
        raise RuntimeError("Fine-tuning requires the local CUDA development interpreter")
    if not 1 <= args.blocks <= 12:
        parser.error("--blocks must be between 1 and 12")
    torch.set_num_threads(4)
    torch.manual_seed(20261215)
    np.random.seed(20261215)
    random.seed(20261215)
    device = torch.device("cuda")
    train_rows = [row for path in args.train for row in read_manifest(path)]
    dev_rows = [row for path in args.dev for row in read_manifest(path)]
    if any(row["split"] != "train" for row in train_rows) or any(row["split"] != "dev" for row in dev_rows):
        raise ValueError("Unexpected train/dev split")
    check_splits([train_rows, dev_rows])
    # Deterministic caps avoid letting common photographed objects dominate.
    train_rows.sort(key=lambda row: hashlib.sha256((row["original_sha256"] + row["image"]).encode()).digest())
    count = Counter()
    retained = []
    for row in train_rows:
        key = row["source"], row["object"]
        if count[key] < args.per_source_class:
            retained.append(row)
            count[key] += 1
    train_rows = retained
    photos = {row["object"] for row in train_rows if row["source"] == "lvis"}
    if len(photos) < 800:
        raise ValueError(f"Only {len(photos)} real photo categories")
    encoder, _, _, _ = load_deployed(args.model)
    encoder.requires_grad_(False)
    for block in encoder.blocks[-args.blocks:]:
        block.requires_grad_(True)
    encoder.after.requires_grad_(True)
    encoder.projection.requires_grad_(True)
    encoder.to(device)
    checkpoint = torch.load(args.head, map_location="cpu", weights_only=True)
    names = checkpoint["names"]
    ids = {name: index for index, name in enumerate(names)}
    if set(row["object"] for row in train_rows) - ids.keys():
        raise ValueError("Training label absent from the head")
    head = nn.Linear(DIMENSION, len(names)).to(device)
    head.load_state_dict(checkpoint["head"])
    original_head = head.weight.detach().clone()
    source_counts = Counter(row["source"] for row in train_rows)
    frequencies = Counter(row["object"] for row in train_rows)
    weights = torch.tensor([1 / (source_counts[row["source"]] * frequencies[row["object"]]) ** .5
                            for row in train_rows], dtype=torch.float64)
    sampler = WeightedRandomSampler(weights, len(train_rows), replacement=True)
    loader = DataLoader(Bitmaps(train_rows, ids, True), batch_size=args.batch_size,
                        sampler=sampler, num_workers=args.workers, pin_memory=True)
    optimizer = torch.optim.AdamW([
        {"params": [p for p in encoder.parameters() if p.requires_grad], "lr": args.learning_rate},
        {"params": head.parameters(), "lr": args.learning_rate * 10},
    ], weight_decay=.01)
    scaler = torch.amp.GradScaler("cuda")
    args.output.mkdir(parents=True, exist_ok=True)
    baseline = validate(encoder, head, dev_rows, names, device, args.batch_size, args.workers,
                        args.output / "baseline-dev.json")
    best = baseline["source_mean"]
    # Preserve the baseline checkpoint as a valid fallback before any update.
    torch.save({"vision": encoder.state_dict(), "head": head.state_dict(), "names": names, "epoch": 0},
               args.output / "selected.pt")
    print(f"Fine-tuning {len(train_rows)} bitmaps, {len(photos)} photo categories, "
          f"{args.blocks} vision blocks; baseline source mean {best:.4f}", flush=True)
    for epoch in range(args.epochs):
        encoder.train()
        head.train()
        optimizer.zero_grad(set_to_none=True)
        total_loss = 0.
        started = time.monotonic()
        for index, (images, targets, blanks) in enumerate(loader):
            usable = ~blanks
            images, targets = images[usable].to(device), targets[usable].to(device)
            if not len(images):
                continue
            with torch.autocast("cuda", dtype=torch.float16):
                logits = head(encoder(images)).float()
                loss = nn.functional.cross_entropy(30 * logits, targets, label_smoothing=.03)
                loss = loss + .1 * (head.weight - original_head).square().mean()
            scaler.scale(loss / args.accumulate).backward()
            total_loss += float(loss.detach())
            if (index + 1) % args.accumulate == 0 or index + 1 == len(loader):
                scaler.unscale_(optimizer)
                nn.utils.clip_grad_norm_([p for group in optimizer.param_groups for p in group["params"]], 1.)
                scaler.step(optimizer)
                scaler.update()
                optimizer.zero_grad(set_to_none=True)
            if (index + 1) % 100 == 0:
                print(f"Epoch {epoch+1} batch {index+1}/{len(loader)}, "
                      f"loss {total_loss/(index+1):.4f}, {time.monotonic()-started:.0f}s", flush=True)
        result = validate(encoder, head, dev_rows, names, device, args.batch_size, args.workers,
                          args.output / "latest-dev.json")
        print(f"Epoch {epoch+1} dev {result['correct']}/{result['total']}, "
              f"source mean {result['source_mean']:.4f}", flush=True)
        if result["source_mean"] > best:
            best = result["source_mean"]
            torch.save({"vision": encoder.state_dict(), "head": head.state_dict(), "names": names,
                        "epoch": epoch + 1}, args.output / "selected.pt")
            for suffix in (".json", ".tsv"):
                shutil.copyfile(args.output / ("latest-dev" + suffix), args.output / ("selected-dev" + suffix))
    selected = torch.load(args.output / "selected.pt", map_location="cpu", weights_only=True)
    encoder.cpu().load_state_dict(selected["vision"])
    export_model(args.output / "pixelart.bin", encoder, names,
                 selected["head"]["weight"].cpu(), selected["head"]["bias"].cpu())
    (args.output / "classes.txt").write_text("\n".join(names) + "\n", encoding="utf-8")
    print(f"Exported selected epoch {selected['epoch']}, source mean {best:.4f}", flush=True)


if __name__ == "__main__":
    main()
