"""从仓库的 MNIST 测试集取图，生成仿真帧或通过 UART 逐张收发。"""
import argparse
import binascii
from pathlib import Path
import struct
import time

DATA = Path(__file__).resolve().parents[1] / "data"
PIXELS = 28 * 28
QUANTIZE = bytes((p * 127 + 127) // 255 for p in range(256))


def frame(image):
    if len(image) != PIXELS:
        raise ValueError("需要 784 个灰度像素")
    pixels = image.translate(QUANTIZE)
    crc = binascii.crc_hqx(pixels, 0xffff)
    return b"\xa5\x5a" + pixels + struct.pack(">H", crc)


def samples(start, count):
    root = DATA / "raw/MNIST/raw"
    with (root / "t10k-images-idx3-ubyte").open("rb") as images:
        labels = (root / "t10k-labels-idx1-ubyte").read_bytes()
        predictions = (DATA / "c_eval/python_int8_predictions.bin").read_bytes()
        if (images.read(16) != struct.pack(">4I", 2051, 10000, 28, 28)
                or labels[:8] != struct.pack(">2I", 2049, 10000)
                or len(labels) != 10008 or len(predictions) != 10000):
            raise ValueError("测试集格式或样本数量异常")
        images.seek(start * PIXELS, 1)
        for index in range(start, start + count):
            yield index, frame(images.read(PIXELS)), labels[index + 8], predictions[index]


def check_result(line, index, expected):
    parts = line.split()
    if len(parts) != 13 or parts[0] != "RESULT":
        raise ValueError(f"样本 {index} 回复格式错误 {line!r}")
    digit, cycles, *scores = map(int, parts[1:])
    if not 0 < cycles < 2**31 or any(abs(score) > 127 for score in scores):
        raise ValueError(f"样本 {index} 计数或分数越界")
    if digit != scores.index(max(scores)) or digit != expected:
        raise ValueError(f"样本 {index} 分类与最高分或 Python 预测 {expected} 不符")
    if index < 10:
        ref = DATA / "test_vectors/int8" / f"sample_{index:04}" / "fc3.mem"
        if scores != list(struct.unpack("10b", bytes.fromhex(ref.read_text()))):
            raise ValueError(f"样本 {index} 逐项分数错误")
    return digit, cycles


def read_reply(port):
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        raw = port.readline()
        if not raw.endswith(b"\n"):
            continue
        line = raw.strip().decode("ascii")
        if line and line not in ("LENET_BOOT_01", "ICB_PASS", "READY"):
            return line
    raise TimeoutError("串口等待超时，请核对固件模式、复位和串口")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--port", help="实际串口，如 /dev/ttyUSB1 或 COM5")
    parser.add_argument("--baud", type=int, default=115200,
                        help="主机串口速率，默认 115200。本次 31002 调试器使用 460800")
    group.add_argument("--frames", type=Path, help="生成连续的二进制帧")
    group.add_argument("--check-log", type=Path, help="核对板级仿真日志")
    parser.add_argument("--clock-mhz", type=int, choices=(25, 50), default=25,
                        help="处理器的实际时钟，须与所下载的固件和位流一致")
    parser.add_argument("--start", type=int, default=0)
    parser.add_argument("--count", type=int, default=1)
    args = parser.parse_args()
    if args.baud <= 0:
        parser.error("主机串口速率必须为正数")
    if args.start < 0 or args.count < 1 or args.start + args.count > 10000:
        parser.error("样本范围须在 0 至 9999 之间")
    cycles_per_ms = args.clock_mhz * 1000
    items = samples(args.start, args.count)
    if args.frames:
        with args.frames.open("wb") as stream:
            for _, packet, _, _ in items:
                stream.write(packet)
        return
    port = None
    if args.port:
        import serial
        port = serial.Serial(args.port, args.baud, timeout=0.5, write_timeout=2)
    else:
        lines = args.check_log.read_text().splitlines()
        replies = [s for s in lines if s.startswith(("RESULT", "ERR"))]
        if len(replies) != args.count + 1 or replies[0] != "ERR CRC" or "READY" not in lines:
            raise ValueError("未验证错误帧拒绝或返回数量错误")
    correct = 0
    max_cycles = 0
    max_roundtrip = 0.0
    try:
        if port:
            time.sleep(0.3)
            port.reset_input_buffer()
        for i, (index, packet, label, expected) in enumerate(items):
            if port:
                begin = time.monotonic()
                if port.write(packet) != len(packet):
                    raise IOError("串口写入不完整")
                line = read_reply(port)
                roundtrip = (time.monotonic() - begin) * 1000
                max_roundtrip = max(max_roundtrip, roundtrip)
            else:
                line = replies[i + 1]
            digit, cycles = check_result(line, index, expected)
            correct += digit == label
            max_cycles = max(max_cycles, cycles)
            timing = f" roundtrip_ms={roundtrip:.3f}" if port else ""
            print(f"sample={index} label={label} {line} compute_ms={cycles / cycles_per_ms:.5f}{timing}", flush=True)
    finally:
        if port:
            port.close()
    print(f"max_compute_ms={max_cycles / cycles_per_ms:.5f}")
    if port:
        print(f"max_roundtrip_ms={max_roundtrip:.3f}")
    print(f"PASS reference={args.count}/{args.count} correct={correct}/{args.count}")


if __name__ == "__main__":
    main()
