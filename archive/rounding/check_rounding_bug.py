#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
对比两种重定标写法在真实数据上的差异，判断 bug 在 conv1 里是否可见。
纯标准库实现，不需要 numpy。
"""
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
W = os.path.join(ROOT, "data", "weights", "int8")
S = os.path.join(ROOT, "data", "test_vectors", "int8", "sample_0000")

IN_H, OUT_W, K, OC = 28, 24, 5, 6


def read_mem(path, bits):
    vals = []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            v = int(line, 16)
            if v >= (1 << (bits - 1)):
                v -= (1 << bits)
            vals.append(v)
    return vals


def req_old(acc, m, s):
    """原错误写法：负数先减半再算术右移"""
    p = acc * m
    half = 1 << (s - 1)
    p2 = p + half if p >= 0 else p - half
    q = p2 >> s                      # Python 的 >> 对负数是向下取整
    return max(-127, min(127, q))


def req_new(acc, m, s):
    """C 版写法：绝对值 -> 加半 -> 逻辑右移 -> 恢复符号"""
    p = acc * m
    mag = abs(p)
    if s > 0:
        mag = (mag + (1 << (s - 1))) >> s
    q = -mag if p < 0 else mag
    return max(-127, min(127, q))


def relu(v):
    return 0 if v < 0 else v


def main():
    inp = read_mem(os.path.join(S, "input.mem"), 8)
    w = read_mem(os.path.join(W, "conv1_weight.mem"), 8)
    b = read_mem(os.path.join(W, "conv1_bias.mem"), 32)
    m = read_mem(os.path.join(W, "conv1_multiplier.mem"), 32)
    s = read_mem(os.path.join(W, "conv1_shift.mem"), 32)
    ref = read_mem(os.path.join(S, "relu1.mem"), 8)

    print("输入 %d, 权重 %d, 偏置 %d, relu1 参考 %d" % (len(inp), len(w), len(b), len(ref)))
    print("multiplier = %s" % m)
    print("shift      = %s" % s)

    diff_raw = 0      # 重定标后、ReLU 前的差异
    diff_relu = 0     # ReLU 之后的差异
    mismatch_ref = 0  # 与仓库 relu1.mem 的差异
    examples = []

    idx = 0
    for oc in range(OC):
        for oh in range(OUT_W):
            for ow in range(OUT_W):
                acc = b[oc]
                for kh in range(K):
                    for kw in range(K):
                        px = inp[(oh + kh) * IN_H + (ow + kw)]
                        acc += px * w[oc * K * K + kh * K + kw]

                old = req_old(acc, m[oc], s[oc])
                new = req_new(acc, m[oc], s[oc])

                if old != new:
                    diff_raw += 1
                    if len(examples) < 5:
                        examples.append((idx, oc, oh, ow, acc, old, new))
                if relu(old) != relu(new):
                    diff_relu += 1
                if relu(new) != ref[idx]:
                    mismatch_ref += 1
                idx += 1

    print()
    print("重定标结果不同（ReLU 前）: %d / %d" % (diff_raw, idx))
    print("ReLU 之后输出不同          : %d / %d" % (diff_relu, idx))
    print("新版与仓库 relu1.mem 不一致 : %d / %d" % (mismatch_ref, idx))
    if examples:
        print()
        print("差异样例（idx, ch, h, w, acc, 旧, 新）:")
        for e in examples:
            print("  ", e)


if __name__ == "__main__":
    main()
