#!/usr/bin/env bash
# 固件和仿真在同一份临时源码快照下构建，不带入团队仓库中的旧镜像。
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-boot} in
    boot) flags=-DLENET_BOOT_ONLY; checks=(+check); expected='PASS: LENET_BOOT_01 ICB_PASS commands=5 responses=5 ' ;;
    bench) flags=-DLENET_BENCH ;;
    full) flags=-DLENET_FULL; checks=(+check +full); expected="PASS: FULL=7" ;;
    layers) flags=; checks=(+check +layers); expected='PASS: FC3 and Pool2-FC1-FC2-FC3' ;;
    *) echo "Usage: bash sim/run_boot_icb.sh [boot|layers|full|bench]" >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/lenet_boot_icb.XXXXXXXX")
echo "构建目录 $work"
mkdir -p "$work/sim"
cp --parents tools/lenet_inputs.py data/weights/int8/*.mem \
    data/test_vectors/int8/sample_0000/{input,pool1,relu2,pool2,relu3,relu4,fc3}.mem "$work/"
cp -R rtl "$work/"
cp sim/{sys_tb_top.sv,check_boot_icb.svh,check_layers.svh,sim_sys_tb.sh} "$work/sim/"
cp -R --parents firmware/lenet/src tools/makehex64/makehex64.py "$work/"
find firmware/lenet/Debug -type f \( -name makefile -o -name '*.mk' \) \
    -exec cp --parents -t "$work" {} +

cp -R software "$work/"
cp data/weights/int8/conv*.h "$work/data/weights/int8/"
cp sim/{bench_top.v,bench.cpp,compile_bench.sh} "$work/sim/"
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

cd "$work/sim"
if [[ ${1:-} == bench ]]; then
    bash compile_bench.sh >compile.log 2>&1 || { tail -20 compile.log; exit 1; }
    obj_dir/Vbench_top 2>uart_model.log | tee bench.log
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
