#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成 conv1 的测试向量，并算出 Python 参考结果（golden）。

用法：
    python3 archive/conv1/gen_vectors.py            # 生成合成数据（随机，用于自测 RTL 逻辑）
    python3 archive/conv1/gen_vectors.py --real     # 用仓库里真实的 .npy 数据（需要 numpy）

输出到 archive/conv1/vectors/ 目录，格式与仓库 data/weights/int8/*.mem 一致：
    权重/激活/输出：每行 2 位十六进制（INT8 补码）
    偏置/乘数：每行 8 位十六进制（INT32 补码）
    shift：每行 2 位十六进制
"""
import os
import sys
import random

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vectors")

IN_H = 28          # 输入 28x28
OUT_W = 24         # 输出 24x24（5x5 卷积，无 padding，步长 1）
K = 5              # 卷积核 5x5
OC = 6             # 输出通道 6
IC = 1             # 输入通道 1

N_IN = IN_H * IN_H          # 784
N_W = OC * IC * K * K       # 150
N_OUT = OC * OUT_W * OUT_W  # 3456


def s8(v):
    """把整数转成 INT8 补码的两位十六进制。"""
    return "%02x" % (v & 0xFF)


def s32(v):
    """把整数转成 INT32 补码的八位十六进制。"""
    return "%08x" % (v & 0xFFFFFFFF)


def requant(acc, multiplier, shift):
    """
    与 C 版 lenet_requantize 逐位一致：
      取绝对值 -> 加半个单位 -> 逻辑右移 -> 恢复符号 -> 饱和到 -127..127
    """
    p = acc * multiplier
    mag = abs(p)
    if shift > 0:
        mag = (mag + (1 << (shift - 1))) >> shift
    q = -mag if p < 0 else mag
    if q > 127:
        q = 127
    if q < -127:
        q = -127
    return q


def conv1_reference(inp, w, b, mult, shift, with_relu=True):
    """Python 参考实现，逐层完全按整数规则算，输出 6x24x24（CHW 顺序）。"""
    out = []
    for oc in range(OC):
        for oh in range(OUT_W):
            for ow in range(OUT_W):
                acc = b[oc]
                for kh in range(K):
                    for kw in range(K):
                        px = inp[(oh + kh) * IN_H + (ow + kw)]
                        wt = w[oc * K * K + kh * K + kw]
                        acc += px * wt
                y = requant(acc, mult[oc], shift[oc])
                if with_relu and y < 0:
                    y = 0
                out.append(y)
    return out


def write_mem(path, values, fmt):
    with open(path, "w", encoding="ascii", newline="\n") as f:
        for v in values:
            f.write(fmt(v) + "\n")
    print("  写出 %-28s %d 行" % (os.path.basename(path), len(values)))


def gen_synthetic(seed=2026):
    random.seed(seed)
    inp = [random.randint(-127, 127) for _ in range(N_IN)]
    w = [random.randint(-127, 127) for _ in range(N_W)]
    b = [random.randint(-200000, 200000) for _ in range(OC)]
    mult = [random.randint(1 << 28, (1 << 30) - 1) for _ in range(OC)]
    shift = [random.randint(26, 30) for _ in range(OC)]
    return inp, w, b, mult, shift


def gen_real(repo_root):
    """从仓库的 .npy 读真实数据。"""
    import numpy as np

    base = os.path.join(repo_root, "data", "weights", "int8")
    w = np.load(os.path.join(base, "conv1_weight.npy")).astype("int64").reshape(-1).tolist()
    b = np.load(os.path.join(base, "conv1_bias.npy")).astype("int64").reshape(-1).tolist()
    mult = np.load(os.path.join(base, "conv1_multiplier.npy")).astype("int64").reshape(-1).tolist()
    shift = np.load(os.path.join(base, "conv1_shift.npy")).astype("int64").reshape(-1).tolist()

    sample = os.path.join(repo_root, "data", "test_vectors", "int8", "sample_0000")
    cand = [f for f in os.listdir(sample) if f.endswith(".npy")]
    print("  样本目录里的文件：%s" % ", ".join(sorted(cand)))
    inp = np.load(os.path.join(sample, "input.npy")).astype("int64").reshape(-1).tolist()
    return inp, w, b, mult, shift, sample


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    real = "--real" in sys.argv
    repo_root = None
    sample_dir = None

    if real:
        repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
        print("从仓库读真实数据：%s" % repo_root)
        inp, w, b, mult, shift, sample_dir = gen_real(repo_root)
    else:
        print("生成合成数据（随机 INT8）")
        inp, w, b, mult, shift = gen_synthetic()

    assert len(inp) == N_IN, "输入长度应为 %d，实际 %d" % (N_IN, len(inp))
    assert len(w) == N_W, "权重长度应为 %d，实际 %d" % (N_W, len(w))

    print("  mult = %s" % mult)
    print("  shift = %s" % shift)

    out = conv1_reference(inp, w, b, mult, shift)

    print("写出到 %s" % os.path.abspath(OUT_DIR))
    write_mem(os.path.join(OUT_DIR, "input.mem"), inp, s8)
    write_mem(os.path.join(OUT_DIR, "conv1_weight.mem"), w, s8)
    write_mem(os.path.join(OUT_DIR, "conv1_bias.mem"), b, s32)
    write_mem(os.path.join(OUT_DIR, "conv1_multiplier.mem"), mult, s32)
    write_mem(os.path.join(OUT_DIR, "conv1_shift.mem"), shift, s8)

    # 若仓库里有该样本的 conv1/relu1 期望输出，顺便核对一下我们的 Python 参考是否和仓库一致
    if real and sample_dir:
        import numpy as np
        for name in ("conv1.npy", "relu1.npy"):
            p = os.path.join(sample_dir, name)
            if os.path.exists(p):
                ref = np.load(p).astype("int64").reshape(-1).tolist()
                same = sum(1 for a, c in zip(out, ref) if a == c)
                print("  与仓库 %s 对比：%d/%d 一致" % (name, same, len(ref)))

    write_mem(os.path.join(OUT_DIR, "conv1_expected.mem"), out, s8)
    print("完成。")


if __name__ == "__main__":
    main()
