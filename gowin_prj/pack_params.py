"""将每个通道的偏置、乘数和移位合并到一行，便于综合成同步块存储器。"""
from pathlib import Path
from tempfile import NamedTemporaryFile


# 只读各层原始参数，生成硬件统一读取的参数表。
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
target = data / "params.mem"
contents = "".join(f"{row:018X}\n" for row in rows).encode("ascii")
# 允许重复运行和并发仿真，避免读到写入一半的参数表。
if not target.exists() or target.read_bytes() != contents:
    with NamedTemporaryFile(dir=data, delete=False) as output:
        output.write(contents)
    Path(output.name).replace(target)
