"""将图像和中间特征转为固件输入。只接受逐行保存的十六进制字节。"""
from pathlib import Path
import sys


def array(path, count):
    values = path.read_text(encoding="ascii").split()
    if len(values) != count or any(len(v) != 2 or not all(
            c in "0123456789abcdefABCDEF" for c in v) for v in values):
        raise ValueError(f"{path} 需要 {count} 个十六进制字节")
    rows = ["    " + ", ".join("0x" + v for v in values[i:i+16]) + ","
            for i in range(0, count, 16)]
    return f"static const uint8_t {path.stem}_input[] = {{\n" + "\n".join(rows) + "\n};\n"


if __name__ == "__main__":
    sample, header = map(Path, sys.argv[1:])
    header.write_text(array(sample / "pool1.mem", 864) + array(sample / "input.mem", 784) + array(sample / "relu4.mem", 84) +
                      array(sample / "relu2.mem", 1024), encoding="ascii")
