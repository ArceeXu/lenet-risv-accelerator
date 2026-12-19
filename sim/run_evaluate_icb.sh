#!/usr/bin/env bash
# 仿真产物只写入新目录，模型和输入路径按 sim/ 解析。
set -euo pipefail
cd "$(dirname "$0")/.."
count=${1:-10000}
[[ $count =~ ^[1-9][0-9]{0,4}$ && $count -le 10000 ]] || exit 2
out=$(mktemp -d "${TMPDIR:-/tmp}/lenet_eval.XXXXXXXX")
echo "构建目录 $out"
(cd data/c_eval && python3 - <<'PY'
import hashlib
import json
from pathlib import Path
for name, digest in json.loads(Path("manifest.json").read_text())["files_sha256"].items():
    if hashlib.sha256(Path(name).read_bytes()).hexdigest() != digest:
        raise SystemExit(f"数据文件校验失败 {name}")
PY
)
python3 gowin_prj/pack_params.py
cd sim
verilator --cc --exe --top-module lenet_icb_reg -Wno-fatal --Mdir "$out/obj" \
    ../rtl/ip/*.v "$PWD/evaluate_icb.cpp" > "$out/compile.log" 2>&1 || { tail -20 "$out/compile.log"; exit 1; }
make -C "$out/obj" -f Vlenet_icb_reg.mk -j2 >> "$out/compile.log" 2>&1 || { tail -20 "$out/compile.log"; exit 1; }
"$out/obj/Vlenet_icb_reg" "$count" | tee "$out/evaluation.log"
