#!/usr/bin/env bash
# conv1 回归测试：串行版 + 6 路并行版，跑仓库里全部 10 张样本
# 从仓库根目录运行：  ./sim/run_conv1.sh
set -u
cd "$(dirname "$0")/.."
mkdir -p results/conv_validation /tmp/lenet_build
FAIL=0
SAMPLES="0000 0001 0002 0003 0004 0005 0006 0007 0008 0009"

build () {  # $1=名字 $2=rtl $3=额外宏
    iverilog -g2005 $3 -o /tmp/lenet_build/$1.vvp "$2" tb/tb_conv1.v
}

run_sample () {  # $1=名字 $2=样本号
    vvp /tmp/lenet_build/$1.vvp \
        +IN=data/test_vectors/int8/sample_$2/input.mem \
        +EXP=data/test_vectors/int8/sample_$2/relu1.mem
}

echo "############ 串行版 conv1_serial ############"
build conv1_serial rtl/conv1_serial.v ""  || exit 1
for s in $SAMPLES; do
    printf "sample_%s  " $s
    run_sample conv1_serial $s | grep -E "PASS|FAIL" || FAIL=1
done

echo
echo "############ 并行版 conv1_par (6 路) ############"
build conv1_par rtl/conv1_par.v "-DUSE_PAR" || exit 1
for s in $SAMPLES; do
    printf "sample_%s  " $s
    run_sample conv1_par $s | grep -E "PASS|FAIL" || FAIL=1
done

echo
echo "############ 周期数与波形（sample_0000）############"
iverilog -g2005 -DUSE_PAR -DDUMP -o /tmp/lenet_build/par_dump.vvp rtl/conv1_par.v tb/tb_conv1.v
vvp /tmp/lenet_build/par_dump.vvp \
    +IN=data/test_vectors/int8/sample_0000/input.mem \
    +EXP=data/test_vectors/int8/sample_0000/relu1.mem | tee results/conv_validation/conv1_par_report.txt
[ -f conv1.vcd ] && mv conv1.vcd results/conv_validation/conv1_par.vcd

iverilog -g2005 -o /tmp/lenet_build/ser_dump.vvp rtl/conv1_serial.v tb/tb_conv1.v
vvp /tmp/lenet_build/ser_dump.vvp \
    +IN=data/test_vectors/int8/sample_0000/input.mem \
    +EXP=data/test_vectors/int8/sample_0000/relu1.mem | tee results/conv_validation/conv1_serial_report.txt

SER=$(grep -o '[0-9]\+' results/conv_validation/conv1_serial_report.txt | tail -1)
PAR=$(grep -o '[0-9]\+' results/conv_validation/conv1_par_report.txt | tail -1)
echo
if [ -n "${SER:-}" ] && [ -n "${PAR:-}" ] && [ "$PAR" -gt 0 ]; then
    echo "串行 ${SER} 拍 / 并行 ${PAR} 拍 = $(awk "BEGIN{printf \"%.2f\", $SER/$PAR}") 倍"
fi
ls -lh results/conv_validation/*.vcd 2>/dev/null

exit $FAIL
