"""在临时工程中分块编译 E203 软件基准，汇总逐项比对通过的周期数。"""
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys

# 层名、输入文件、输入元素、输出元素、单个镜像计算的输出数量。
LAYERS = [
    ("pool1", "relu1", 3456, 864, 864),
    ("pool2", "relu2", 1024, 256, 256),
    ("fc1", "pool2", 256, 120, 20),
    ("fc2", "relu3", 120, 84, 42),
    ("fc3", "relu4", 84, 10, 10),
]


def values(path, size, bits):
    data = path.read_text().split()
    if len(data) != size or any(len(word) != bits // 4 for word in data):
        raise ValueError(f"输入数据维度不符 {path}")
    return [int.from_bytes(bytes.fromhex(word), "big", signed=True) for word in data]


def array(name, bits, data):
    rows = [", ".join(map(str, data[i:i+16])) for i in range(0, len(data), 16)]
    return f"static const int{bits}_t {name}[] = {{\n    " + ",\n    ".join(rows) + "\n};"


def tile(root, op, first):
    name, source, inputs, outputs, rows = LAYERS[op]
    sample = root / "data/test_vectors/int8/sample_0000"
    lines = [f"#define OP_CODE {op}", f"#define FIRST_ROW {first}",
             f"#define OUTPUTS {outputs}", f"#define ROWS {rows}",
             array("features", 8, values(sample / f"{source}.mem", inputs, 8))]
    if op < 2:
        lines += [f"#define CHANNELS {6 if op == 0 else 16}",
                  f"#define WIDTH {24 if op == 0 else 8}"]
    else:
        for key, symbol in (("weight", "weights"), ("bias", "biases"),
                            ("multiplier", "multipliers"), ("shift", "shifts")):
            stride, bits = (inputs, 8) if key == "weight" else (1, 32)
            path = root / "data/weights/int8" / f"{name}_{key}.mem"
            data = values(path, outputs * stride, bits)
            lines.append(array(symbol, bits, data[first * stride:(first + rows) * stride]))
    return "\n".join(lines) + "\n"


def measure(root, op, first):
    debug = root / "firmware/lenet/Debug"
    sim = root / "sim"
    record = root / f"{LAYERS[op][0]}_{first:03d}"
    record.mkdir()
    (debug / "bench_tile.h").write_text(tile(root, op, first))
    with (record / "build.log").open("w") as log:
        subprocess.run(["make", "-W", "../src/main.c", "all", "CPPFLAGS=-DLENET_BENCH_OPS"],
                       cwd=debug, stdout=log, stderr=subprocess.STDOUT, check=True)
    binary = (debug / "lenet.bin").read_bytes()
    rows_hex = (debug / "ram.hex").read_text().splitlines()
    if (len(rows_hex) != 2048 or not 0 < len(binary) <= 16384 or
            b"".join(bytes.fromhex(s)[::-1] for s in rows_hex) != binary.ljust(16384, b"\0")):
        raise ValueError(f"镜像校验失败 {record}")
    with (record / "SHA256SUMS").open("w") as hashes:
        for name in ("ram.hex", "lenet.bin", "lenet.elf", "bench_tile.h"):
            shutil.copy2(debug / name, record)
            print(hashlib.sha256((record / name).read_bytes()).hexdigest(), name, file=hashes)
    with (record / "uart.log").open("w") as out, (record / "model.log").open("w") as err:
        subprocess.run(["obj_dir/Vbench_top"], cwd=sim, stdout=out, stderr=err, check=True)
    lines = (record / "uart.log").read_text().splitlines()
    timing = [s for s in lines if s.startswith("TIME ")]
    if len(timing) != 1 or "BENCH_OK" not in lines:
        raise ValueError(f"无有效计时结果 {record}")
    layer, start, rows, sw, kernel, total, busy = map(int, timing[0].split()[1:])
    if (layer, start, rows) != (op, first, LAYERS[op][4]) or not 0 < busy <= kernel <= total or sw <= 0:
        raise ValueError(timing[0])
    print(timing[0], flush=True)
    return sw, kernel, total, busy


def main(root):
    if root.resolve() == Path(__file__).resolve().parents[1] or not (root / "firmware_mode").exists():
        raise ValueError("请使用 sim/run_bench_ops.sh 创建的临时构建副本")
    (root / "firmware_mode").write_text("bench-ops\n")
    for op, (name, _, _, outputs, rows) in enumerate(LAYERS):
        # 每块覆盖不同的软件输出，选择硬件重复测量中的最大周期，保留所有原始记录。
        parts = [measure(root, op, start) for start in range(0, outputs, rows)]
        sw = sum(part[0] for part in parts)
        kernel, total, busy = (max(part[i] for part in parts) for i in (1, 2, 3))
        print(f"{name} outputs={outputs} sw_sum={sw} kernel={kernel} total={total} busy={busy} "
              f"kernel_ratio={sw/kernel:.3f} total_ratio={sw/total:.3f}", flush=True)
    print("PASS: compared 1334 outputs")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
