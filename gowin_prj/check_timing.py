"""核查高云文本报告中的时钟、建立和保持时间，防止误用时序失败的位流。"""
import argparse
from pathlib import Path
import re


def check(report, mhz):
    clocks = {"sys_clk": 20.0}
    if mhz == 25:
        clocks.update(soc_clk=40.0, rtc_clk=30480.0)
    for name, period in clocks.items():
        match = re.search(rf"^\s*\d+\s+{name}\s+\w+\s+([\d.]+)\s", report, re.M)
        if not match or float(match[1]) != period:
            raise ValueError(f"未找到 {name} 的 {period} ns 时钟约束")
    counts = []
    for kind in ("Setup", "Hold"):
        match = re.search(rf"<Numbers of {kind} Violated Endpoints>:\s*(\d+)", report)
        if not match:
            raise ValueError(f"缺少 {kind} 时序统计")
        counts.append(int(match[1]))
    print(f"Setup violations={counts[0]} Hold violations={counts[1]}")
    if any(counts):
        raise ValueError("存在时序违例，请勿使用该位流")
    for kind in ("Setup", "Hold", "Recovery", "Removal"):
        table = re.search(rf"^3\.1\.\d {kind} Paths Table\n(.*?)(?:\n\n|\Z)", report, re.M | re.S)
        if not table:
            raise ValueError(f"缺少 {kind} 路径表")
        if re.search(r"^\s*\d+\s+-[\d.]+\s+", table[1], re.M):
            raise ValueError(f"{kind} 存在负裕量，请勿使用该位流")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("mhz", type=int, choices=(25, 50))
    args = parser.parse_args()
    try:
        check(args.report.read_text(), args.mhz)
    except ValueError as exc:
        raise SystemExit(str(exc))
