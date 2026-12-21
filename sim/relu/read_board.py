"""逐次请求五轮 ReLU 测速，核对计数和输出检查标志。"""
import argparse
import time

import serial


def read_results(port):
    rows = []
    for _ in range(5):
        if port.write(b"R") != 1:
            raise IOError("测速请求未发出")
        deadline = time.monotonic() + 3
        pending = None
        while time.monotonic() < deadline:
            line = port.readline().strip()
            if not line:
                continue
            if line.startswith(b"RELU ") and pending is None:
                count, sw, kernel, total, busy = map(int, line.split()[1:])
                if count != 1024 or busy != count + 4 or not 0 < busy <= kernel <= total or sw <= 0:
                    raise ValueError(line)
                pending = (count, sw, kernel, total, busy)
            elif line == b"BENCH_OK" and pending:
                print("RELU", *pending, "BENCH_OK", flush=True)
                rows.append(pending)
                break
            else:
                raise ValueError(f"意外回复 {line!r}")
        else:
            raise TimeoutError(f"第 {len(rows) + 1} 轮未收到完整结果")
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", required=True)
    parser.add_argument("--baud", type=int, default=115200)
    args = parser.parse_args()
    with serial.Serial(args.port, args.baud, timeout=0.25, write_timeout=1, exclusive=True) as uart:
        time.sleep(0.3)
        uart.reset_input_buffer()
        rows = read_results(uart)
    for index, name in enumerate(("kernel", "total", "busy"), 2):
        ratio = min(row[1] / row[index] for row in rows)
        print(f"min_{name}_ratio={ratio:.4f}")
