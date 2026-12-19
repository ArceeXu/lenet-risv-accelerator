#!/usr/bin/env bash
# 每次新建临时目录。不同权重块只替换固件，复用编译好的 E203 系统模型。
set -euo pipefail
cd "$(dirname "$0")/.."
log=$(mktemp)
bash sim/run_boot_icb.sh layers --build-only | tee "$log"
dir=$(sed -n '1s/^构建目录 //p' "$log")
# 初始镜像只用于建立完整目录，各分块的镜像及摘要在独立子目录下。
mkdir "$dir/initial"
mv "$dir"/{images.sha256,lenet.dis,build.log} "$dir/initial/"
(cd "$dir/sim" && bash compile_bench.sh >compile.log 2>&1) || { tail -20 "$dir/sim/compile.log"; exit 1; }
python3 tools/bench_ops.py "$dir" | tee "$dir/bench_ops.log"
