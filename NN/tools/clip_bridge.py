"""Development-only PyTorch implementation of the portable Java model and binary format."""
from collections import deque
import json
import math
import re
import struct

import numpy as np
from PIL import Image
import torch
from torch import nn
from torch.nn import functional as F

ORIGINAL = 0x50495831
AFFINE = 0x50495832
VISION_FLOATS = 87849216
DIMENSION = 512
MEAN = np.array([0.48145466, 0.4578275, 0.40821073], dtype=np.float32)
STD = np.array([0.26862954, 0.26130258, 0.27577711], dtype=np.float32)
EDGES = [i for i in range(3600) if i < 60 or i >= 3540 or i % 60 in (0, 59)]


class Dense(nn.Module):
    def __init__(self, inputs, outputs, bias=True):
        super().__init__()
        self.weight = nn.Parameter(torch.empty(inputs, outputs))
        self.bias = nn.Parameter(torch.empty(outputs)) if bias else None

    def forward(self, inputs):
        result = inputs @ self.weight
        if self.bias is not None:
            result = result + self.bias
        return result


class Norm(nn.Module):
    def __init__(self, width):
        super().__init__()
        self.weight = nn.Parameter(torch.empty(width))
        self.bias = nn.Parameter(torch.empty(width))

    def forward(self, inputs):
        return F.layer_norm(inputs, (self.weight.numel(),), self.weight, self.bias, eps=1e-5)


class Block(nn.Module):
    def __init__(self, width):
        super().__init__()
        self.width = width
        self.ln1 = Norm(width)
        self.qkv = Dense(width, 3 * width)
        self.output = Dense(width, width)
        self.ln2 = Norm(width)
        self.fc1 = Dense(width, 4 * width)
        self.fc2 = Dense(4 * width, width)

    def forward(self, inputs, causal=False):
        batch, length, width = inputs.shape
        packed = self.qkv(self.ln1(inputs)).reshape(batch, length, 3, width // 64, 64)
        q, k, v = packed.permute(2, 0, 3, 1, 4).unbind(0)
        attention = F.scaled_dot_product_attention(q, k, v, is_causal=causal)
        attention = attention.transpose(1, 2).reshape(batch, length, width)
        inputs = inputs + self.output(attention)
        hidden = self.fc1(self.ln2(inputs))
        hidden = hidden * torch.sigmoid(1.702 * hidden)
        return inputs + self.fc2(hidden)

    def java_parameters(self):
        for module in (self.ln1, self.qkv, self.output, self.ln2, self.fc1, self.fc2):
            yield module.weight
            yield module.bias


class Vision(nn.Module):
    def __init__(self):
        super().__init__()
        self.cls = nn.Parameter(torch.empty(768))
        self.position = nn.Parameter(torch.empty(50, 768))
        self.patch = Dense(3072, 768, bias=False)
        self.before = Norm(768)
        self.blocks = nn.ModuleList(Block(768) for _ in range(12))
        self.after = Norm(768)
        self.projection = Dense(768, DIMENSION, bias=False)

    def forward(self, images):
        batch = images.shape[0]
        # Flatten each 32x32 patch in channel, row, column order, matching Java.
        tiles = images.unfold(2, 32, 32).unfold(3, 32, 32)
        tiles = tiles.permute(0, 2, 3, 1, 4, 5).reshape(batch, 49, 3072)
        tokens = self.patch(tiles)
        cls = self.cls.reshape(1, 1, 768).expand(batch, 1, 768)
        tokens = self.before(torch.cat((cls, tokens), dim=1) + self.position)
        for block in self.blocks:
            tokens = block(tokens)
        return F.normalize(self.projection(self.after(tokens[:, 0])).float(), dim=-1)

    def java_parameters(self):
        yield self.cls
        yield self.position
        yield self.patch.weight
        yield self.before.weight
        yield self.before.bias
        for block in self.blocks:
            yield from block.java_parameters()
        yield self.after.weight
        yield self.after.bias
        yield self.projection.weight


def load_deployed(path):
    model = Vision()
    with path.open("rb") as stream, torch.no_grad():
        magic = struct.unpack(">I", stream.read(4))[0]
        if magic not in (ORIGINAL, AFFINE):
            raise ValueError("Unknown portable model format")
        count = 0
        for parameter in model.java_parameters():
            raw = np.fromfile(stream, dtype=">u2", count=parameter.numel())
            if raw.size != parameter.numel():
                raise EOFError("Truncated encoder")
            values = (raw.astype(np.uint32) << 16).view(np.float32)
            parameter.copy_(torch.from_numpy(values).reshape(parameter.shape))
            count += parameter.numel()
        if count != VISION_FLOATS:
            raise AssertionError(f"Encoder layout changed: {count}")
        classes = struct.unpack(">H", stream.read(2))[0]
        names, vectors, biases = [], [], []
        for _ in range(classes):
            size = struct.unpack(">H", stream.read(2))[0]
            names.append(stream.read(size).decode("utf-8"))
            vector = np.fromfile(stream, dtype=">f4", count=DIMENSION).astype(np.float32)
            if vector.size != DIMENSION:
                raise EOFError("Truncated class vector")
            vectors.append(vector)
            biases.append(struct.unpack(">f", stream.read(4))[0] if magic == AFFINE else 0)
        if stream.read(1):
            raise ValueError("Trailing model bytes")
    return model, names, torch.from_numpy(np.stack(vectors)), torch.tensor(biases, dtype=torch.float32)


def subject_crop(image):
    image = np.asarray(image.convert("RGB"), dtype=np.uint32)
    if image.shape != (60, 60, 3):
        raise ValueError(f"Expected RGB 60x60, got {image.shape}")
    packed = (image[:, :, 0] << 16) | (image[:, :, 1] << 8) | image[:, :, 2]
    flat = packed.reshape(-1)
    frequencies = {}
    best, canvas = 0, 0
    for index in EDGES:
        color = int(flat[index])
        frequencies[color] = frequencies.get(color, 0) + 1
        if frequencies[color] > best:
            best, canvas = frequencies[color], color
    background = np.zeros(3600, dtype=bool)
    if best >= 80:
        queue = deque()
        for index in EDGES:
            if flat[index] == canvas:
                queue.append(index)
                background[index] = True
        while queue:
            index = queue.popleft()
            for adjacent in (
                index - 1 if index % 60 else -1,
                index + 1 if index % 60 != 59 else -1,
                index - 60 if index >= 60 else -1,
                index + 60 if index < 3540 else -1,
            ):
                if adjacent >= 0 and not background[adjacent] and flat[adjacent] == canvas:
                    background[adjacent] = True
                    queue.append(adjacent)
    foreground = np.flatnonzero(~background)
    if foreground.size == 0:
        return None
    ys, xs = foreground // 60, foreground % 60
    x0, x1, y0, y1 = int(xs.min()), int(xs.max()), int(ys.min()), int(ys.max())
    side = max(x1 - x0 + 1, y1 - y0 + 1)
    size = min(60, max(6, (side * 6 + 4) // 5)) if side < 49 else 60
    left = max(0, min(60 - size, (x0 + x1 + 1 - size) // 2))
    top = max(0, min(60 - size, (y0 + y1 + 1 - size) // 2))
    return image[top:top + size, left:left + size].astype(np.float32)


def prepare_image(image):
    crop = subject_crop(image)
    if crop is None:
        return torch.zeros(3, 224, 224), True
    tensor = torch.from_numpy(crop).permute(2, 0, 1).unsqueeze(0)
    tensor = F.interpolate(tensor, size=(224, 224), mode="bilinear", align_corners=False)[0] / 255
    tensor = (tensor - torch.from_numpy(MEAN)[:, None, None]) / torch.from_numpy(STD)[:, None, None]
    return tensor, False


class SafeTensors:
    def __init__(self, path):
        self.path = path
        with path.open("rb") as stream:
            length = struct.unpack("<Q", stream.read(8))[0]
            if length > 2_000_000:
                raise ValueError("Unexpected checkpoint header size")
            self.header = json.loads(stream.read(length))
        self.offset = 8 + length

    def read(self, name):
        spec = self.header[name]
        if spec["dtype"] != "F32":
            raise ValueError(f"Unexpected dtype for {name}")
        values = np.memmap(self.path, mode="r", dtype="<f4",
                           offset=self.offset + spec["data_offsets"][0], shape=tuple(spec["shape"]))
        return torch.from_numpy(values.copy())


class Text(nn.Module):
    def __init__(self, source):
        super().__init__()
        self.embedding = nn.Embedding(49408, 512)
        self.position = nn.Parameter(torch.empty(77, 512))
        self.blocks = nn.ModuleList(Block(512) for _ in range(12))
        self.norm = Norm(512)
        self.projection = Dense(512, 512, bias=False)
        with torch.no_grad():
            self.embedding.weight.copy_(source.read("token_embedding.weight"))
            self.position.copy_(source.read("positional_embedding"))
            for index, block in enumerate(self.blocks):
                prefix = f"transformer.resblocks.{index}."
                for module, key in (
                    (block.ln1, "ln_1."), (block.qkv, "attn.in_proj_"),
                    (block.output, "attn.out_proj."), (block.ln2, "ln_2."),
                    (block.fc1, "mlp.c_fc."), (block.fc2, "mlp.c_proj."),
                ):
                    weight = source.read(prefix + key + "weight")
                    if isinstance(module, Dense):
                        weight = weight.T
                    module.weight.copy_(weight)
                    module.bias.copy_(source.read(prefix + key + "bias"))
            self.norm.weight.copy_(source.read("ln_final.weight"))
            self.norm.bias.copy_(source.read("ln_final.bias"))
            self.projection.weight.copy_(source.read("text_projection"))

    def forward(self, ids, lengths):
        tokens = self.embedding(ids) + self.position[:ids.shape[1]]
        for block in self.blocks:
            tokens = block(tokens, causal=True)
        final = tokens[torch.arange(ids.shape[0], device=ids.device), lengths - 1]
        return F.normalize(self.projection(self.norm(final)).float(), dim=-1)


class Tokenizer:
    def __init__(self, path):
        self.tokens = {}
        for value in range(33, 127):
            self.tokens[chr(value)] = value - 33
            self.tokens[chr(value) + "</w>"] = value - 33 + 256
        self.merges = {}
        for line in path.read_text(encoding="utf-8").splitlines():
            if not line or "#version" in line:
                continue
            token_id = 512 + len(self.merges)
            if token_id == 49406:
                break
            self.merges[line] = token_id
            self.tokens[line.replace(" ", "")] = token_id
        if len(self.merges) != 49406 - 512:
            raise ValueError("Incomplete BPE merge table")

    def encode(self, phrase):
        ids = [49406]
        for word in re.findall(r"[a-z]+|[0-9]|[^a-z0-9\s]+", phrase):
            pieces = [char + ("</w>" if index == len(word) - 1 else "") for index, char in enumerate(word)]
            while len(pieces) > 1:
                pairs = [self.merges.get(pieces[i - 1] + " " + pieces[i], math.inf)
                         for i in range(1, len(pieces))]
                rank = min(pairs)
                if not math.isfinite(rank):
                    break
                selected = pairs.index(rank)
                left, right = pieces[selected:selected + 2]
                merged, index = [], 0
                while index < len(pieces):
                    if index + 1 < len(pieces) and pieces[index] == left and pieces[index + 1] == right:
                        merged.append(left + right)
                        index += 2
                    else:
                        merged.append(pieces[index])
                        index += 1
                pieces = merged
            ids.extend(self.tokens[piece] for piece in pieces)
        ids.append(49407)
        if len(ids) > 77:
            raise ValueError(f"Prompt too long: {phrase}")
        return ids


def export_model(path, encoder, names, vectors, biases):
    temporary = path.with_suffix(".tmp")
    if len(names) != len(set(names)) or not 800 <= len(names) < 65536:
        raise ValueError("Expected at least 800 unique canonical categories")
    if vectors.shape != (len(names), DIMENSION) or biases.shape != (len(names),):
        raise ValueError("Head dimensions do not match the vocabulary")
    if not torch.isfinite(vectors).all() or not torch.isfinite(biases).all():
        raise ValueError("Nonfinite class weights or biases")
    with temporary.open("wb") as stream:
        stream.write(struct.pack(">I", AFFINE))
        written = 0
        for parameter in encoder.java_parameters():
            values = parameter.detach().float().cpu().numpy().reshape(-1)
            if not np.isfinite(values).all():
                raise ValueError("Nonfinite vision weights")
            bits = values.view(np.uint32)
            rounded = (bits + np.uint32(0x7fff) + ((bits >> 16) & 1)) >> 16
            stream.write(rounded.astype(">u2").tobytes())
            written += values.size
        if written != VISION_FLOATS:
            raise AssertionError("Unexpected exported encoder layout")
        stream.write(struct.pack(">H", len(names)))
        for name, vector, bias in zip(names, vectors, biases):
            encoded = name.encode("ascii")
            if name != name.lower():
                raise ValueError(f"Expected lowercase label: {name}")
            stream.write(struct.pack(">H", len(encoded)))
            stream.write(encoded)
            stream.write(vector.detach().float().cpu().numpy().astype(">f4").tobytes())
            stream.write(struct.pack(">f", float(bias)))
    if temporary.stat().st_size > 300_000_000:
        raise ValueError("Model exceeds the deployed file budget")
    temporary.replace(path)
