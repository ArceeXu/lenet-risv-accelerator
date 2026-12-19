"""将每个通道的偏置、乘数和移位合并到一行，便于综合成同步块存储器。"""
from pathlib import Path


# 仅在新建的构建副本中运行，原始模型数据保留在仓库。
data = Path(__file__).resolve().parent.parent / "data/weights/int8"
rows = [0] * 256
for name, start, count in (("conv1", 216, 6), ("conv2", 240, 16), ("fc1", 0, 120),
                            ("fc2", 128, 84), ("fc3", 224, 10)):
    columns = []
    for field in ("bias", "multiplier", "shift"):
        values = (data / f"{name}_{field}.mem").read_text().split()
        if len(values) != count:
            raise ValueError(name)
        columns.append([int(v, 16) for v in values])
    for index, (bias, multiplier, shift) in enumerate(zip(*columns)):
        if bias >= 2**32 or multiplier >= 2**31 or shift > 62:
            raise ValueError(name)
        rows[start + index] = (bias << 38) | (multiplier << 6) | shift
with (data / "params.mem").open("x") as output:
    output.writelines(f"{row:018X}\n" for row in rows)
