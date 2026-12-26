"""Draws the app icon: two singers' colors, split like the results, and a star.
Writes icons/ultrastardx.ico, icons/ultrastardx-icon_*.png and the window icon. Needs only Python."""
import math, struct, zlib, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
BLUE, CORAL, WHITE = (0x1f, 0x5b, 0xff), (0xff, 0x5f, 0x38), (255, 255, 255)


def star(x, y, r, inner):
    """signed distance to a star with five points"""
    k1, k2 = (0.809016994375, -0.587785252292), (-0.809016994375, -0.587785252292)
    x, y = abs(x), -y
    for k in (k1, k2):
        d = 2 * max(k[0] * x + k[1] * y, 0)
        x, y = x - d * k[0], y - d * k[1]
    x, y = abs(x), y - r
    bx, by = inner * -k1[1], inner * k1[0] - 1
    h = min(max((x * bx + y * by) / (bx * bx + by * by), 0), r)
    return math.hypot(x - bx * h, y - by * h) * (1 if y * bx - x * by > 0 else -1)


def square(x, y, half, radius):
    dx, dy = abs(x) - half + radius, abs(y) - half + radius
    return math.hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - radius


def draw(size):
    """RGBA rows, coordinates from -1 to 1"""
    px = 2 / size
    small = size <= 32
    rows = []
    for j in range(size):
        row = []
        for i in range(size):
            x, y = (i + 0.5) * px - 1, (j + 0.5) * px - 1
            cover = lambda d: min(max(0.5 - d / px, 0), 1)
            a = cover(square(x, y, 1 if small else 0.96, 0.42))
            left = cover(x + 0.16 * y)  # leans like the line on the results screen
            s = cover(star(x, y + 0.02, 0.66 if small else 0.60, 0.5) - 0.06)
            c = [CORAL[n] + (BLUE[n] - CORAL[n]) * left for n in range(3)]
            row += [round(c[n] + (WHITE[n] - c[n]) * s) for n in range(3)] + [round(a * 255)]
        rows.append(row)
    return rows


def png(rows):
    size = len(rows)
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    data = b''.join(b'\0' + bytes(r) for r in rows)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(data, 9)) + chunk(b'IEND', b''))


def bmp(rows):
    size = len(rows)
    head = struct.pack('<IiiHHIIiiII', 40, size, size * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    body = b''.join(bytes(v for i in range(size) for v in (r[i*4+2], r[i*4+1], r[i*4], r[i*4+3])) for r in reversed(rows))
    return head + body + b'\0' * (((size + 31) // 32) * 4 * size)


sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
images = {s: draw(s) for s in sizes + [512]}
blobs = [png(images[s]) if s == 256 else bmp(images[s]) for s in sizes]
ico, pos = struct.pack('<HHH', 0, 1, len(sizes)), 6 + 16 * len(sizes)
for s, b in zip(sizes, blobs):
    ico += struct.pack('<BBBBHHII', s % 256, s % 256, 0, 0, 1, 32, len(b), pos)
    pos += len(b)
(ROOT / 'icons/ultrastardx.ico').write_bytes(ico + b''.join(blobs))
for s in (32, 256, 512):
    (ROOT / f'icons/ultrastardx-icon_{s}.png').write_bytes(png(images[s]))
(ROOT / 'game/resources/icons/star.png').write_bytes(png([
    [v for i in range(512) for v in (255, 255, 255, round(255 * min(max(0.5 - (star((i + 0.5) / 256 - 1, (j + 0.5) / 256 - 1 + 0.04, 0.86, 0.5) - 0.08) * 256, 0), 1)))]
    for j in range(512)]))
(ROOT / 'game/resources/icons/ultrastardx-icon.png').write_bytes(png(images[256]))
