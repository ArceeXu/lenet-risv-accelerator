#!/usr/bin/env bash
# 在全新副本中替换固件和存储器推断方式，保留团队的源文件及旧镜像。
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-uart}
mhz=${2:-50}
if [[ $# -gt 2 || ( $mhz != 25 && $mhz != 50 ) ]]; then
    echo "Usage: bash gowin_prj/build.sh [uart|full|boot|layers|bench] [25|50]" >&2
    exit 2
fi
log=$(mktemp)
echo "固件构建日志 $log"
bash sim/run_boot_icb.sh "$mode" "--board-$mhz" --build-only | tee "$log"
dir=$(sed -n '1s/^构建目录 //p' "$log")
cd "${dir:?}"
cd gowin_prj
if [[ -n ${GOWIN_HOME:-} ]]; then
    export PATH="$GOWIN_HOME/bin:$PATH"
    export LD_LIBRARY_PATH="$GOWIN_HOME/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
gw_sh build.tcl > build.log 2>&1 || { tail -15 build.log; exit 1; }
test -s impl/pnr/lenet_31002.fs
echo "报告 $PWD/impl/pnr/lenet_31002.tr"
python3 check_timing.py impl/pnr/lenet_31002.tr "$mhz"
echo "位流 $PWD/impl/pnr/lenet_31002.fs"
echo "请检查 impl/pnr 中的时序报告及 build.log，再由小组确认下载。"
