#!/usr/bin/env bash
# 固件和仿真在同一份临时源码快照下构建，不带入团队仓库中的旧镜像。
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-boot}
build_only=0
board=0
for option in "${@:2}"; do
    case "$option" in
        --build-only) build_only=1 ;;
        --board-25|--board-50) board=${option#--board-} ;;
        *) echo "未知选项 $option" >&2; exit 2 ;;
    esac
done
if (( board && !build_only )) && [[ $mode != uart && $mode != bench ]]; then
    echo "板级仿真请选择 uart 或 bench。其他模式只支持 --build-only。" >&2
    exit 2
fi
case "$mode" in
    boot) flags=-DLENET_BOOT_ONLY; checks=(+check); expected='PASS: LENET_BOOT_01 ICB_PASS commands=5 responses=5 ' ;;
    uart) flags=-DLENET_UART ;;
    bench) flags=-DLENET_BENCH ;;
    full) flags=-DLENET_FULL; checks=(+check +full); expected="PASS: FULL=7" ;;
    layers) flags=; checks=(+check +layers); expected='PASS: FC3 and Pool2-FC1-FC2-FC3' ;;
    *) echo "Usage: bash sim/run_boot_icb.sh [boot|layers|full|bench|uart] [--board-25|--board-50] [--build-only]" >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/lenet_boot_icb.XXXXXXXX")
echo "构建目录 $work"
mkdir -p "$work/sim"
cp --parents tools/lenet_inputs.py data/weights/int8/*.mem \
    data/test_vectors/int8/sample_0000/{input,relu1,pool1,relu2,pool2,relu3,relu4,fc3}.mem "$work/"
cp -R rtl "$work/"
mkdir -p "$work/gowin_prj"
cp gowin_prj/{lenet_31002.gprj,lenet_31002.cst,lenet_31002.sdc,build.tcl,pack_params.py,weight_rom.patch,conv_bias.patch,clock25.patch,check_timing.py} "$work/gowin_prj/"
if [[ $mode == uart && $build_only == 0 ]]; then
    cp -R data/c_eval "$work/data/"
    cp --parents data/test_vectors/int8/sample_0001/fc3.mem "$work/"
fi
cp sim/{sys_tb_top.sv,check_boot_icb.svh,check_full.svh,check_layers.svh,sim_sys_tb.sh} "$work/sim/"
cp -R --parents firmware/lenet/src tools/makehex64/makehex64.py "$work/"
find firmware/lenet/Debug -type f \( -name makefile -o -name '*.mk' \) \
    -exec cp --parents -t "$work" {} +

cp -R software "$work/"
cp tools/{lenet_uart,check_conv_wave}.py "$work/tools/"
cp data/weights/int8/conv*.h "$work/data/weights/int8/"
cp sim/{bench_top.v,bench.cpp,compile_bench.sh} "$work/sim/"
cd "$work"
if (( board )); then
    patch --batch -F0 -p1 < gowin_prj/weight_rom.patch
    patch --batch -F0 -p1 < gowin_prj/conv_bias.patch
    python3 gowin_prj/pack_params.py
    if (( board == 25 )); then
        patch --batch -F0 -p1 < gowin_prj/clock25.patch
    fi
else
    board=50
fi
echo "$board" > clock_mhz
cd "$work/firmware/lenet/Debug"
make all CPPFLAGS="$flags" > "$work/build.log" 2>&1 || { tail -30 "$work/build.log"; exit 1; }
riscv-none-elf-size lenet.elf
riscv-none-elf-objdump -d lenet.elf > "$work/lenet.dis"
python3 - <<'PY'
from pathlib import Path

data = Path("lenet.bin").read_bytes()
rows = Path("ram.hex").read_text().splitlines()
if not 0 < len(data) <= 16384 or len(rows) != 2048 or any(len(row) != 16 for row in rows):
    raise SystemExit("固件或存储器镜像大小异常")
image = b"".join(bytes.fromhex(row)[::-1] for row in rows)
if image != data.ljust(16384, bytes(1)):
    raise SystemExit("镜像字节与本次构建的程序不一致")
print(f"镜像校验通过，程序 {len(data)} 字节，镜像 {len(rows)} 行")
PY
sha256sum ../src/main.c lenet_inputs.h lenet.elf lenet.bin ram.hex > "$work/images.sha256"

echo "$mode" > "$work/firmware_mode"
if (( build_only )); then
    exit 0
fi
cd "$work/sim"
if [[ $mode == bench || $mode == uart ]]; then
    bash compile_bench.sh >compile.log 2>&1 || { tail -20 compile.log; exit 1; }
    reset_args=()
    if (( board == 25 )); then reset_args=(--cold-start); fi
    if [[ $mode == uart ]]; then
        python3 ../tools/lenet_uart.py --count 2 --frames packets.bin
        obj_dir/Vbench_top packets.bin "${reset_args[@]}" 2>uart_model.log | tee uart.log
        python3 ../tools/lenet_uart.py --clock-mhz "$board" --count 2 --check-log uart.log
        exit 0
    fi
    obj_dir/Vbench_top "${reset_args[@]}" 2>uart_model.log | tee bench.log
    grep -q BENCH_OK bench.log
    exit
fi
sh sim_sys_tb.sh
echo "系统仿真中，波形位于 $work/sim/waveout.vcd"
# 串口模型向标准错误逐字符写出队列内容，和引脚解码结果分开保存。
if ! vvp -i waveout "${checks[@]}" 2>uart_model.log | tee run.log; then
    cat uart_model.log >&2
    exit 1
fi
grep -q "^$expected" run.log
if [[ $mode == full ]]; then
    python3 ../tools/check_conv_wave.py --full waveout.vcd | tee layers.log
fi
