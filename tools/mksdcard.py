"""アプリを1つ入れたSDカードのイメージ（4 GB、FAT32）を作る。

使い方: python3 mksdcard.py アプリ イメージ
EV3RTのローダーが読む /ev3rt/apps/APP に置く。イメージは疎なファイルなので、
ディスクはほとんど使わない。
"""
import struct
import sys

SECTOR = 512
TOTAL = 4 * 1024**3 // SECTOR
START = 2048                # パーティションの先頭
PER_CLUSTER = 64
RESERVED = 32
SIZE = TOTAL - START
FAT_SECTORS = (SIZE // PER_CLUSTER + 2) * 4 // SECTOR + 1
DATA = START + RESERVED + 2 * FAT_SECTORS
CLUSTER = PER_CLUSTER * SECTOR
END = 0x0FFFFFFF


def entry(name, attribute, cluster, size=0):
    return struct.pack("<11sBBBHHHHHHHI", name, attribute, 0, 0, 0, 0x21, 0x21,
                       cluster >> 16, 0, 0x21, cluster & 0xFFFF, size)


def main(app, image):
    with open(app, "rb") as f:
        data = f.read()
    count = max(1, -(-len(data) // CLUSTER))
    # クラスタ2: ルート、3: /ev3rt、4: /ev3rt/apps、5以降: アプリ
    fat = [0x0FFFFFF8, END, END, END, END] + [6 + i for i in range(count - 1)] + [END]
    folder = 0x10
    clusters = {
        2: entry(b"EV3RT      ", folder, 3),
        3: entry(b".          ", folder, 3) + entry(b"..         ", folder, 0)
           + entry(b"APPS       ", folder, 4),
        4: entry(b".          ", folder, 4) + entry(b"..         ", folder, 3)
           + entry(b"APP        ", 0x20, 5, len(data)),
        5: data,
    }
    boot = struct.pack("<3s8sHBHBHHBHHHIIIHHIHH12sBBBI11s8s",
                       b"\xeb\x58\x90", b"MSDOS5.0", SECTOR, PER_CLUSTER, RESERVED, 2, 0, 0,
                       0xF8, 0, 63, 255, START, SIZE, FAT_SECTORS, 0, 0, 2, 1, 6, bytes(12),
                       0x80, 0, 0x29, 0x20261231, b"NO NAME    ", b"FAT32   ")
    boot = boot.ljust(510, b"\0") + b"\x55\xaa"
    info = (b"RRaA" + bytes(480) + b"rrAa" + struct.pack("<II", 0xFFFFFFFF, 0xFFFFFFFF)
            + bytes(12) + b"\0\0\x55\xaa")
    mbr = bytes(446) + struct.pack("<B3sB3sII", 0, b"\xfe\xff\xff", 0x0C, b"\xfe\xff\xff",
                                   START, SIZE) + bytes(48) + b"\x55\xaa"
    with open(image, "wb") as f:
        f.truncate(TOTAL * SECTOR)

        def put(sector, body):
            f.seek(sector * SECTOR)
            f.write(body)

        put(0, mbr)
        for base in (START, START + 6):
            put(base, boot)
            put(base + 1, info)
        table = struct.pack(f"<{len(fat)}I", *fat)
        put(START + RESERVED, table)
        put(START + RESERVED + FAT_SECTORS, table)
        for number, body in clusters.items():
            put(DATA + (number - 2) * PER_CLUSTER, body)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
