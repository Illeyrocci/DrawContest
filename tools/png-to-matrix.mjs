/**
 * Квадратный PNG → JSON-матрица size×size (по умолчанию 64×64).
 *
 * Одинаково для любой стороны картинки:
 * 1. PNG читается как есть (серый, RGB, палитра, альфа, 1–16 бит, Adam7).
 * 2. Прозрачность кладётся на белый фон: так выглядит картинка на белом.
 * 3. Если стороны разные — из центра вырезается квадрат, без растягивания.
 * 4. Квадрат делится на size×size клеток. Границы: floor(i * src / size).
 *    Каждый исходный пиксель попадает ровно в одну клетку.
 *    Если картинка меньше сетки и клетка пустая — берётся ближайший пиксель.
 * 5. Цвет клетки — среднее RGB по пикселям клетки, каналы 0–255.
 *
 * Ячейка — [r, g, b], верхняя строка JSON — верх картинки.
 *
 *   node tools/png-to-matrix.mjs <in.png> <out.json> --animal лиса [--preview out.png]
 */

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const PNG_SIG = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
const ADAM7 = [
  [0, 0, 8, 8],
  [4, 0, 8, 8],
  [0, 4, 4, 8],
  [2, 0, 4, 4],
  [0, 2, 2, 4],
  [1, 0, 2, 2],
  [0, 1, 1, 2],
];

const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 255] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function channelsOf(colorType) {
  switch (colorType) {
    case 0: return 1;
    case 2: return 3;
    case 3: return 1;
    case 4: return 2;
    case 6: return 4;
    default: throw new Error(`неподдерживаемый color type ${colorType}`);
  }
}

function paeth(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

function unfilter(scanlines, height, stride, bpp) {
  const out = Buffer.alloc(height * stride);
  let src = 0;
  for (let y = 0; y < height; y++) {
    const filter = scanlines[src++];
    const row = y * stride;
    const prior = row - stride;
    for (let x = 0; x < stride; x++) {
      const left = x >= bpp ? out[row + x - bpp] : 0;
      const up = y > 0 ? out[prior + x] : 0;
      const ul = y > 0 && x >= bpp ? out[prior + x - bpp] : 0;
      const v = scanlines[src++];
      let value;
      switch (filter) {
        case 0: value = v; break;
        case 1: value = v + left; break;
        case 2: value = v + up; break;
        case 3: value = v + Math.floor((left + up) / 2); break;
        case 4: value = v + paeth(left, up, ul); break;
        default: throw new Error(`неизвестный фильтр PNG ${filter}`);
      }
      out[row + x] = value & 255;
    }
  }
  if (src !== scanlines.length) throw new Error("длина строки PNG не сошлась");
  return out;
}

function rawSample(row, pixel, channel, depth, colorType) {
  const channels = channelsOf(colorType);
  if (depth === 16) {
    const o = (pixel * channels + channel) * 2;
    return (row[o] << 8) | row[o + 1];
  }
  if (depth === 8) return row[pixel * channels + channel];
  const start = pixel * depth;
  const shift = 8 - (start & 7) - depth;
  return (row[start >> 3] >> shift) & ((1 << depth) - 1);
}

function scaleTo8(sample, depth) {
  if (depth === 8) return sample;
  if (depth === 16) return Math.round(sample * 255 / 65535);
  return Math.round(sample * 255 / ((1 << depth) - 1));
}

function u16(buf, offset) {
  return (buf[offset] << 8) | buf[offset + 1];
}

function pixelAt(row, px, colorType, depth, palette, trns) {
  if (colorType === 3) {
    const idx = rawSample(row, px, 0, depth, colorType);
    const p = idx * 3;
    if (p + 2 >= palette.length) throw new Error(`индекс палитры ${idx} вне PLTE`);
    const alpha = trns && idx < trns.length ? trns[idx] : 255;
    return [palette[p], palette[p + 1], palette[p + 2], alpha];
  }
  if (colorType === 0) {
    const sample = rawSample(row, px, 0, depth, colorType);
    const value = scaleTo8(sample, depth);
    const alpha = trns && sample === u16(trns, 0) ? 0 : 255;
    return [value, value, value, alpha];
  }
  if (colorType === 4) {
    const gray = scaleTo8(rawSample(row, px, 0, depth, colorType), depth);
    const alpha = scaleTo8(rawSample(row, px, 1, depth, colorType), depth);
    return [gray, gray, gray, alpha];
  }
  if (colorType === 2) {
    const rs = rawSample(row, px, 0, depth, colorType);
    const gs = rawSample(row, px, 1, depth, colorType);
    const bs = rawSample(row, px, 2, depth, colorType);
    let alpha = 255;
    if (trns && rs === u16(trns, 0) && gs === u16(trns, 2) && bs === u16(trns, 4)) alpha = 0;
    return [scaleTo8(rs, depth), scaleTo8(gs, depth), scaleTo8(bs, depth), alpha];
  }
  return [
    scaleTo8(rawSample(row, px, 0, depth, colorType), depth),
    scaleTo8(rawSample(row, px, 1, depth, colorType), depth),
    scaleTo8(rawSample(row, px, 2, depth, colorType), depth),
    scaleTo8(rawSample(row, px, 3, depth, colorType), depth),
  ];
}

function passSpan(limit, origin, step) {
  if (limit <= origin) return 0;
  return Math.ceil((limit - origin) / step);
}

export function decodePng(buf) {
  if (!buf.subarray(0, 8).equals(PNG_SIG)) throw new Error("это не PNG");
  const idat = [];
  let width = 0;
  let height = 0;
  let depth = 0;
  let colorType = 0;
  let interlace = 0;
  let palette = null;
  let trns = null;
  let sawHeader = false;

  let offset = 8;
  while (offset < buf.length) {
    const length = buf.readUInt32BE(offset);
    const type = buf.subarray(offset + 4, offset + 8).toString("ascii");
    const dataStart = offset + 8;
    const dataEnd = dataStart + length;
    const crcGot = buf.readUInt32BE(dataEnd) >>> 0;
    const crcExpect = crc32(buf.subarray(offset + 4, dataEnd));
    if (crcGot !== crcExpect) throw new Error(`CRC чанка ${type} не сходится`);
    const data = buf.subarray(dataStart, dataEnd);

    if (type === "IHDR") {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      depth = data[8];
      colorType = data[9];
      if (data[10] !== 0 || data[11] !== 0) throw new Error("PNG со сжатием или фильтром не из спецификации");
      interlace = data[12];
      if (![1, 2, 4, 8, 16].includes(depth)) throw new Error(`глубина ${depth} не поддерживается`);
      if (colorType === 3 && depth === 16) throw new Error("палитра не бывает 16-битной");
      if ((colorType === 2 || colorType === 4 || colorType === 6) && depth < 8) {
        throw new Error("RGB/альфа с глубиной меньше 8 в PNG не бывает");
      }
      sawHeader = true;
    } else if (type === "PLTE") {
      palette = Buffer.from(data);
    } else if (type === "tRNS") {
      trns = Buffer.from(data);
    } else if (type === "IDAT") {
      idat.push(data);
    } else if (type === "IEND") {
      break;
    }
    offset = dataEnd + 4;
  }

  if (!sawHeader) throw new Error("в PNG нет IHDR");
  if (colorType === 3 && !palette) throw new Error("в PNG нет палитры");
  const inflated = zlib.inflateSync(Buffer.concat(idat));
  const rgba = Buffer.alloc(width * height * 4, 0);
  const passes = interlace === 0 ? [[0, 0, 1, 1]] : ADAM7;
  if (interlace !== 0 && interlace !== 1) throw new Error(`interlace ${interlace}`);
  const bits = channelsOf(colorType) * depth;
  const filterBpp = Math.max(1, Math.floor(bits / 8));
  let cursor = 0;

  for (const [x0, y0, dx, dy] of passes) {
    const passWidth = passSpan(width, x0, dx);
    const passHeight = passSpan(height, y0, dy);
    if (passWidth === 0 || passHeight === 0) continue;
    const stride = Math.ceil(passWidth * bits / 8);
    const need = passHeight * (stride + 1);
    const raw = unfilter(inflated.subarray(cursor, cursor + need), passHeight, stride, filterBpp);
    cursor += need;
    for (let py = 0; py < passHeight; py++) {
      const row = raw.subarray(py * stride, (py + 1) * stride);
      for (let px = 0; px < passWidth; px++) {
        const [r, g, b, a] = pixelAt(row, px, colorType, depth, palette, trns);
        const x = x0 + px * dx;
        const y = y0 + py * dy;
        const i = (y * width + x) * 4;
        rgba[i] = r;
        rgba[i + 1] = g;
        rgba[i + 2] = b;
        rgba[i + 3] = a;
      }
    }
  }
  if (cursor !== inflated.length) {
    throw new Error(`после декодирования осталось ${inflated.length - cursor} байт`);
  }
  return { width, height, rgba };
}

function centerSquare(rgba, width, height) {
  if (width === height) return { rgba, width, height };
  const side = Math.min(width, height);
  const xOff = Math.floor((width - side) / 2);
  const yOff = Math.floor((height - side) / 2);
  const out = Buffer.alloc(side * side * 4);
  for (let y = 0; y < side; y++) {
    const src = ((y + yOff) * width + xOff) * 4;
    rgba.copy(out, y * side * 4, src, src + side * 4);
  }
  return { rgba: out, width: side, height: side };
}

/**
 * @param {Buffer} rgba straight RGBA
 * @param {[number, number, number]} background цвет под прозрачностью
 */
export function toMatrix(rgba, width, height, size, background) {
  const cells = [];
  const [br, bg, bb] = background;
  for (let row = 0; row < size; row++) {
    let y0 = Math.floor(row * height / size);
    let y1 = Math.floor((row + 1) * height / size);
    if (y1 <= y0) {
      y0 = Math.min(height - 1, Math.floor((row + 0.5) * height / size));
      y1 = y0 + 1;
    }
    const line = [];
    for (let col = 0; col < size; col++) {
      let x0 = Math.floor(col * width / size);
      let x1 = Math.floor((col + 1) * width / size);
      if (x1 <= x0) {
        x0 = Math.min(width - 1, Math.floor((col + 0.5) * width / size));
        x1 = x0 + 1;
      }
      let sr = 0;
      let sg = 0;
      let sb = 0;
      const count = (x1 - x0) * (y1 - y0);
      for (let y = y0; y < y1; y++) {
        let i = (y * width + x0) * 4;
        for (let x = x0; x < x1; x++) {
          const a = rgba[i + 3];
          const inv = 255 - a;
          sr += rgba[i] * a + br * inv;
          sg += rgba[i + 1] * a + bg * inv;
          sb += rgba[i + 2] * a + bb * inv;
          i += 4;
        }
      }
      line.push([
        Math.round(sr / (255 * count)),
        Math.round(sg / (255 * count)),
        Math.round(sb / (255 * count)),
      ]);
    }
    cells.push(line);
  }
  return cells;
}

export function formatMatrix(animal, size, cells) {
  const rows = cells.map((row) => {
    const body = row.map((c) => `[${c[0]},${c[1]},${c[2]}]`).join(",");
    return `    [${body}]`;
  });
  return `{\n  "animal": ${JSON.stringify(animal)},\n  "size": ${size},\n  "cells": [\n${rows.join(",\n")}\n  ]\n}\n`;
}

function chunk(type, data) {
  const body = Buffer.concat([Buffer.from(type, "ascii"), data]);
  const out = Buffer.alloc(12 + data.length);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(crc32(body), 8 + data.length);
  return out;
}

export function encodePng(rgba, width, height) {
  const raw = Buffer.alloc(height * (1 + width * 4));
  for (let y = 0; y < height; y++) {
    const dest = y * (1 + width * 4);
    raw[dest] = 0;
    rgba.copy(raw, dest + 1, y * width * 4, (y + 1) * width * 4);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const png = Buffer.concat([
    PNG_SIG,
    chunk("IHDR", ihdr),
    chunk("IDAT", zlib.deflateSync(raw)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
  return png;
}

function scaleNearest(rgba, width, height, factor) {
  const outW = width * factor;
  const outH = height * factor;
  const out = Buffer.alloc(outW * outH * 4);
  for (let y = 0; y < outH; y++) {
    const sy = Math.floor(y / factor);
    for (let x = 0; x < outW; x++) {
      const sx = Math.floor(x / factor);
      const s = (sy * width + sx) * 4;
      const d = (y * outW + x) * 4;
      out[d] = rgba[s];
      out[d + 1] = rgba[s + 1];
      out[d + 2] = rgba[s + 2];
      out[d + 3] = 255;
    }
  }
  return { rgba: out, width: outW, height: outH };
}

export function matrixToRgba(cells) {
  const size = cells.length;
  const rgba = Buffer.alloc(size * size * 4);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const i = (y * size + x) * 4;
      rgba[i] = cells[y][x][0];
      rgba[i + 1] = cells[y][x][1];
      rgba[i + 2] = cells[y][x][2];
      rgba[i + 3] = 255;
    }
  }
  return rgba;
}

function parseBg(text) {
  const parts = text.split(",").map((part) => Number(part.trim()));
  if (parts.length !== 3 || parts.some((n) => !Number.isInteger(n) || n < 0 || n > 255)) {
    throw new Error("--bg ждёт три числа 0–255 через запятую, например 255,255,255");
  }
  return parts;
}

function usage() {
  return "node tools/png-to-matrix.mjs <in.png> <out.json> --animal <имя> [--size 64] [--bg 255,255,255] [--preview <out.png>]";
}

export function convertFile({ input, output, animal, size = 64, background = [255, 255, 255], preview = null }) {
  const decoded = decodePng(fs.readFileSync(input));
  const square = centerSquare(decoded.rgba, decoded.width, decoded.height);
  const cells = toMatrix(square.rgba, square.width, square.height, size, background);
  fs.mkdirSync(path.dirname(output), { recursive: true });
  fs.writeFileSync(output, formatMatrix(animal, size, cells), "utf8");
  if (preview) {
    const scaled = scaleNearest(matrixToRgba(cells), size, size, 8);
    fs.mkdirSync(path.dirname(preview), { recursive: true });
    fs.writeFileSync(preview, encodePng(scaled.rgba, scaled.width, scaled.height));
  }
  return {
    sourceWidth: decoded.width,
    sourceHeight: decoded.height,
    square: square.width,
    size,
    output,
  };
}

function main() {
  const args = process.argv.slice(2);
  if (args.includes("--help") || args.length === 0) {
    console.log(usage());
    process.exit(args.includes("--help") ? 0 : 1);
  }
  const positional = [];
  let animal = null;
  let size = 64;
  let background = [255, 255, 255];
  let preview = null;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === "--animal") animal = args[++i];
    else if (arg === "--size") size = Number(args[++i]);
    else if (arg === "--bg") background = parseBg(args[++i]);
    else if (arg === "--preview") preview = args[++i];
    else if (arg.startsWith("--")) throw new Error(`неизвестный аргумент ${arg}`);
    else positional.push(arg);
  }
  if (positional.length !== 2) throw new Error(usage());
  if (!animal) animal = path.basename(positional[0], path.extname(positional[0]));
  if (!Number.isInteger(size) || size < 1 || size > 512) throw new Error("--size должен быть целым от 1 до 512");
  const info = convertFile({
    input: positional[0],
    output: positional[1],
    animal,
    size,
    background,
    preview,
  });
  console.log(`${info.sourceWidth}x${info.sourceHeight} → квадрат ${info.square} → сетка ${info.size} → ${info.output}`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, "$1"))) {
  try {
    main();
  } catch (error) {
    console.error(error instanceof Error ? error.message : error);
    process.exit(1);
  }
}
