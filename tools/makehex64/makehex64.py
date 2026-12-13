#!/usr/bin/env python3
#
# This is free and unencumbered software released into the public domain.
#
# Anyone is free to copy, modify, publish, use, compile, sell, or
# distribute this software, either in source code form or as a compiled
# binary, for any purpose, commercial or non-commercial, and by any
# means.

import argparse
from pathlib import Path

ITCM_BYTES = 16 * 1024


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path, default=Path("ram.hex"))
    args = parser.parse_args()
    data = args.binary.read_bytes()
    if not 0 < len(data) <= ITCM_BYTES:
        parser.error(f"程序大小 {len(data)} 字节，允许范围 1 到 {ITCM_BYTES}")

    # 先补齐最后一个字和未使用的存储空间，再按小端字节序生成 64 位字。
    image = data.ljust(ITCM_BYTES, b"\0")
    with args.output.open("w", encoding="ascii", newline="\n") as output:
        for offset in range(0, ITCM_BYTES, 8):
            word = int.from_bytes(image[offset:offset + 8], "little")
            output.write(f"{word:016x}\n")


if __name__ == "__main__":
    main()
