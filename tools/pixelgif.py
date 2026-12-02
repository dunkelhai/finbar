"""Tiny, dependency-free helpers to read PNGs and write transparent animated GIFs.

Only the Python standard library is used, so the tools run on any Mac with
python3 (no Pillow, no ImageMagick).

Images are lists of rows; each pixel is an (r, g, b, a) tuple.
"""

import struct
import zlib

Pixel = tuple  # (r, g, b, a)


# --------------------------------------------------------------------- PNG ---

def read_png(path):
    """Returns (width, height, rows) for 8/16-bit PNGs (gray, RGB, palette, with or without alpha)."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path}: not a PNG file")
    pos = 8
    idat = bytearray()
    palette = []
    trns = b""
    width = height = depth = color_type = interlace = None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            width, height, depth, color_type, _, _, interlace = struct.unpack(">IIBBBBB", body)
        elif kind == b"PLTE":
            palette = [tuple(body[i:i + 3]) for i in range(0, len(body), 3)]
        elif kind == b"tRNS":
            trns = body
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
    if width is None:
        raise ValueError(f"{path}: missing IHDR")
    if interlace:
        raise ValueError(f"{path}: interlaced PNGs are not supported; re-export without interlacing")
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(color_type)
    if channels is None:
        raise ValueError(f"{path}: unsupported PNG color type {color_type}")
    if depth not in (1, 2, 4, 8, 16) or (depth < 8 and color_type not in (0, 3)):
        raise ValueError(f"{path}: unsupported bit depth {depth}")

    raw = zlib.decompress(bytes(idat))
    bits_per_pixel = channels * depth
    stride = (width * bits_per_pixel + 7) // 8
    bpp = max(1, bits_per_pixel // 8)
    rows_bytes = []
    prev = bytearray(stride)
    i = 0
    for _ in range(height):
        filter_type = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if filter_type == 1:
                line[x] = (line[x] + a) & 0xFF
            elif filter_type == 2:
                line[x] = (line[x] + b) & 0xFF
            elif filter_type == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 0xFF
            elif filter_type == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pred) & 0xFF
        rows_bytes.append(line)
        prev = line

    def samples(line):
        if depth == 8:
            return list(line)
        if depth == 16:
            return [line[k] for k in range(0, len(line), 2)]  # keep the high byte
        out = []
        mask = (1 << depth) - 1
        for byte in line:
            for shift in range(8 - depth, -1, -depth):
                out.append((byte >> shift) & mask)
        return out

    rows = []
    for line in rows_bytes:
        s = samples(line)
        row = []
        for x in range(width):
            if color_type == 0:
                v = s[x] if depth >= 8 else s[x] * 255 // ((1 << depth) - 1)
                row.append((v, v, v, 255))
            elif color_type == 2:
                row.append((s[3 * x], s[3 * x + 1], s[3 * x + 2], 255))
            elif color_type == 3:
                idx = s[x]
                r, g, b = palette[idx] if idx < len(palette) else (0, 0, 0)
                alpha = trns[idx] if idx < len(trns) else 255
                row.append((r, g, b, alpha))
            elif color_type == 4:
                row.append((s[2 * x], s[2 * x], s[2 * x], s[2 * x + 1]))
            else:
                row.append((s[4 * x], s[4 * x + 1], s[4 * x + 2], s[4 * x + 3]))
        rows.append(row)
    return width, height, rows


# --------------------------------------------------------------------- GIF ---

TRANSPARENT = (0, 0, 0, 0)


def _lzw(indices, min_code_size):
    clear = 1 << min_code_size
    end = clear + 1
    size = min_code_size + 1
    next_code = end + 1
    table = {}
    out = bytearray()
    acc = 0
    nbits = 0

    def emit(code):
        nonlocal acc, nbits
        acc |= code << nbits
        nbits += size
        while nbits >= 8:
            out.append(acc & 0xFF)
            acc >>= 8
            nbits -= 8

    emit(clear)
    prefix = indices[0]
    for k in indices[1:]:
        key = (prefix, k)
        if key in table:
            prefix = table[key]
            continue
        emit(prefix)
        if next_code < 4096:
            table[key] = next_code
            if next_code == (1 << size) and size < 12:
                size += 1
            next_code += 1
        else:
            emit(clear)
            table.clear()
            size = min_code_size + 1
            next_code = end + 1
        prefix = k
    emit(prefix)
    emit(end)
    if nbits:
        out.append(acc & 0xFF)
    return bytes(out)


def _quantize(frames):
    """Builds one palette (max 255 colors + transparent) for all frames."""
    shift = 0
    while True:
        colors = {}
        for frame in frames:
            for row in frame:
                for r, g, b, a in row:
                    if a >= 128:
                        key = (r >> shift << shift, g >> shift << shift, b >> shift << shift)
                        colors.setdefault(key, len(colors))
        if len(colors) <= 255:
            return shift, colors
        shift += 1


def write_gif(path, frames, delays, loop=True):
    """Writes frames (same size, RGBA rows) as an animated GIF with transparency.

    Pixels with alpha < 128 become transparent. Each delay is in seconds.
    """
    if not frames:
        raise ValueError("no frames")
    height = len(frames[0])
    width = len(frames[0][0])
    shift, colors = _quantize(frames)
    palette = [(0, 0, 0)] + sorted(colors, key=colors.get)
    index_of = {c: i + 1 for i, c in enumerate(sorted(colors, key=colors.get))}
    bits = max(2, (len(palette) - 1).bit_length())
    table_size = 1 << bits
    palette += [(0, 0, 0)] * (table_size - len(palette))

    out = bytearray(b"GIF89a")
    out += struct.pack("<HHBBB", width, height, 0x80 | ((bits - 1) << 4) | (bits - 1), 0, 0)
    for r, g, b in palette:
        out += bytes((r, g, b))
    if loop:
        out += b"\x21\xff\x0bNETSCAPE2.0\x03\x01\x00\x00\x00"
    for frame, delay in zip(frames, delays):
        centis = max(2, int(round(delay * 100)))
        # Graphic control: dispose to background (2), transparent index 0.
        out += b"\x21\xf9\x04" + bytes((0x09,)) + struct.pack("<H", centis) + b"\x00\x00"
        out += b"\x2c" + struct.pack("<HHHHB", 0, 0, width, height, 0)
        indices = []
        for row in frame:
            for r, g, b, a in row:
                if a < 128:
                    indices.append(0)
                else:
                    indices.append(index_of[(r >> shift << shift, g >> shift << shift, b >> shift << shift)])
        out.append(bits)
        data = _lzw(indices, bits)
        for i in range(0, len(data), 255):
            chunk = data[i:i + 255]
            out.append(len(chunk))
            out += chunk
        out.append(0)
    out.append(0x3B)
    with open(path, "wb") as f:
        f.write(out)


def write_png(path, rows):
    """Writes RGBA rows as a PNG (no filtering, fine for small images)."""
    height = len(rows)
    width = len(rows[0])
    raw = bytearray()
    for row in rows:
        raw.append(0)
        for p in row:
            raw += bytes(p)

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


# ----------------------------------------------------------------- helpers ---

def blank(width, height):
    return [[TRANSPARENT] * width for _ in range(height)]


def scale(rows, factor):
    """Nearest-neighbor integer upscale."""
    if factor == 1:
        return rows
    out = []
    for row in rows:
        wide = [p for p in row for _ in range(factor)]
        for _ in range(factor):
            out.append(list(wide))
    return out


def crop(rows, x, y, w, h):
    return [list(r[x:x + w]) for r in rows[y:y + h]]


def is_empty(rows):
    return all(p[3] < 128 for row in rows for p in row)


def hex_color(value):
    value = value.lstrip("#")
    return (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16), 255)
