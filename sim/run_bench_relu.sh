#!/usr/bin/env bash
# 独立诊断镜像。所有替换都只在本次新建的工程副本中进行。
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
mode=${1:-sim}
[[ $mode == sim || $mode == board ]] || exit 2
log=$(mktemp)
bash sim/run_boot_icb.sh bench --build-only > "$log" || { cat "$log"; exit 1; }
work=$(sed -n '1s/^构建目录 //p' "$log")
test -n "$work" && test -f "$work/firmware_mode" || exit 1
echo "构建目录 $work"
grep -q '^    wire p_busy' rtl/ip/ops.v
sed '/^    wire p_busy/,$d' rtl/ip/ops.v > "$work/rtl/ip/ops.v"
cat sim/relu/stream.vh >> "$work/rtl/ip/ops.v"
cp sim/relu/bench.h "$work/firmware/lenet/src/bench.h"
sed -i '/int a = measure(0)/,+1c\        run_relu_benchmark();' "$work/firmware/lenet/src/main.c"
grep -q 'run_relu_benchmark()' "$work/firmware/lenet/src/main.c"
cd "$work"
echo relu-only > firmware_mode
cd firmware/lenet/Debug
make -W ../src/main.c all CPPFLAGS=-DLENET_BENCH > "$work/build.log" 2>&1 || { tail -30 "$work/build.log"; exit 1; }
python3 - <<'PY'
from pathlib import Path

binary = Path("lenet.bin").read_bytes()
rows = Path("ram.hex").read_text().splitlines()
image = b"".join(bytes.fromhex(row)[::-1] for row in rows)
if not 0 < len(binary) <= 16384 or len(rows) != 2048 or image != binary.ljust(16384, b"\0"):
    raise SystemExit("ReLU 镜像校验失败")
PY
riscv-none-elf-objdump -d lenet.elf > "$work/lenet.dis"
sha256sum ../src/main.c ../src/bench.h lenet.elf lenet.bin ram.hex > "$work/images.sha256"
cd "$work"
if [[ $mode == board ]]; then
    cd gowin_prj
    # 仅诊断版选用布局算法 1，默认布局曾在时钟分频路径产生保持时间违例。
    sed -i '/^run all/i set_option -place_option 1' build.tcl
    export PATH="${GOWIN_HOME:?}/bin:$PATH"
    export LD_LIBRARY_PATH="$GOWIN_HOME/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    gw_sh build.tcl > build.log 2>&1 || { tail -15 build.log; exit 1; }
    python3 check_timing.py impl/pnr/lenet_31002.tr 25
    sha256sum impl/pnr/lenet_31002.fs
else
    iverilog -g2012 -s tb_activation -o activation "$root/sim/relu/tb_activation.sv" rtl/ip/activation.v
    vvp activation | tee activation.log
    cd sim
    bash compile_bench.sh >compile.log 2>&1 || { tail -20 compile.log; exit 1; }
    obj_dir/Vbench_top --relu 2>uart_model.log | tee relu.log
    # 上电自测和五次请求必须分别给出有效计数和逐项核对通过标志。
    awk '
        /^RELU / {
            if (pending || NF != 6 || $2 != 1024 || $6 != 1028 ||
                $3 !~ /^[1-9][0-9]*$/ || $4 !~ /^[1-9][0-9]*$/ ||
                $5 !~ /^[1-9][0-9]*$/ || $4 < $6 || $5 < $4) exit 1
            pending = 1
        }
        /^BENCH_OK$/ {
            if (!pending) exit 1
            pending = 0
            runs++
        }
        END { if (runs != 6 || pending) exit 1 }
    ' relu.log
fi
