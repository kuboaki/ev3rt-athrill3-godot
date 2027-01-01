"""Athrill3が保存した液晶の画像（PGM）を、3倍のPNGにする。"""
import struct
import sys
import zlib

SCALE = 3


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


for name in sys.argv[1:]:
    data = open(name, "rb").read()
    _, size, _, pixels = data.split(b"\n", 3)
    width, height = size.split()
    width, height = int(width), int(height)
    rows = b""
    for y in range(height):
        row = b"".join(bytes([p]) * SCALE for p in pixels[y * width:(y + 1) * width])
        rows += (b"\0" + row) * SCALE
    head = struct.pack(">IIBBBBB", width * SCALE, height * SCALE, 8, 0, 0, 0, 0)
    with open(name[:-4] + ".png", "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
