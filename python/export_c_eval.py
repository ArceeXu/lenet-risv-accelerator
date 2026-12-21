"""校验共享的 MNIST 测试集，导出整数预测和文件摘要。"""

import csv
import gzip
import hashlib
import json
from pathlib import Path
import struct


ROOT = Path(__file__).resolve().parents[1]


def read_idx(path):
    if path.exists():
        return path.read_bytes()
    with gzip.open(path.with_suffix(".gz"), "rb") as stream:
        return stream.read()


def main():
    raw = ROOT / "data" / "raw" / "MNIST" / "raw"
    image_path = raw / "t10k-images-idx3-ubyte"
    label_path = raw / "t10k-labels-idx1-ubyte"
    images = read_idx(image_path)
    labels = read_idx(label_path)
    if len(images) != 16 + 10000 * 784 or struct.unpack(">IIII", images[:16]) != (2051, 10000, 28, 28):
        raise ValueError("Expected 10000 MNIST test images of size 28x28")
    if len(labels) != 8 + 10000 or struct.unpack(">II", labels[:8]) != (2049, 10000):
        raise ValueError("Expected 10000 MNIST test labels")
    report = ROOT / "results" / "quantization" / "prediction_comparison.csv"
    with report.open(newline="", encoding="utf-8-sig") as stream:
        rows = list(csv.DictReader(stream))
    if len(rows) != 10000:
        raise ValueError("Run python/quantize.py --test-samples 10000 first")
    predictions = bytearray()
    for index, row in enumerate(rows):
        label = labels[8 + index]
        prediction = int(row["int8_prediction"])
        if int(row["index"]) != index or int(row["label"]) != label:
            raise ValueError(f"Python report index/label mismatch at {index}")
        if not 0 <= label <= 9 or not 0 <= prediction <= 9:
            raise ValueError(f"Invalid class at {index}")
        predictions.append(prediction)
    output = ROOT / "data" / "c_eval"
    output.mkdir(parents=True, exist_ok=True)
    # 校验完成后，才将仅有压缩版本的原始文件解压到共享目录。
    for path, contents in ((image_path, images), (label_path, labels)):
        if not path.exists():
            path.write_bytes(contents)
    prediction_path = output / "python_int8_predictions.bin"
    prediction_path.write_bytes(predictions)
    artifacts = (image_path, label_path, prediction_path)
    manifest = {
        "samples": 10000,
        "python_prediction_source": report.relative_to(ROOT).as_posix(),
        "python_report_sha256": hashlib.sha256(report.read_bytes()).hexdigest(),
        "files_sha256": {
            path.relative_to(ROOT).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in artifacts
        },
        "note": "Predictions reuse the existing Python INT8 evaluation; no inference is rerun.",
    }
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Verified MNIST and exported 10000 Python INT8 predictions to {output}")


if __name__ == "__main__":
    main()
