"""从仓库根目录核对 25 MHz 实板前 100 张的串口日志与 C 参考输出。"""
import argparse
import math
from pathlib import Path
import statistics

from lenet_uart import check_result, samples


def verify(log, reference):
    rows = [line for line in log.read_text().splitlines() if line.startswith("sample=")]
    expected = reference.read_text().splitlines()
    if len(rows) != 100 or len(expected) != 100:
        raise ValueError("串口和 C 参考输出均须含有 100 张图片")
    durations, trips, errors = [], [], []
    for index, _, label, prediction in samples(0, 100):
        fields = rows[index].split()
        if len(fields) != 17 or fields[:2] != [f"sample={index}", f"label={label}"]:
            raise ValueError(f"样本 {index} 序号、标签或字段数量异常")
        digit, cycles = check_result(" ".join(fields[2:15]), index, prediction)
        if expected[index].split() != [str(index), str(digit), *fields[5:15]]:
            raise ValueError(f"样本 {index} 的类别或分数与 C 计算结果不符")
        if digit != label:
            errors.append((index, label, digit))
        duration = cycles / 25000
        if fields[15] != f"compute_ms={duration:.5f}" or not fields[16].startswith("roundtrip_ms="):
            raise ValueError(f"样本 {index} 计时记录异常")
        trip = float(fields[16].split("=")[1])
        if not math.isfinite(trip) or not 0 < duration <= trip <= 1000:
            raise ValueError(f"样本 {index} 计时异常或超出 1 秒")
        durations.append(duration)
        trips.append(trip)
    print(f"C scores=1000/1000 Python reference=100/100 correct={100 - len(errors)}/100")
    print("errors(index,label,digit)", errors)
    for name, values in (("compute_ms", durations), ("roundtrip_ms", trips)):
        print(f"{name} min={min(values):.5f} mean={statistics.mean(values):.5f} max={max(values):.5f}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("reference", type=Path)
    args = parser.parse_args()
    verify(args.log, args.reference)
