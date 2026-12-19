# 卷积模块变更与验证

2026-12-17 在 WSL 复核。对比基线为团队主线 `82bee24`。卷积计算、寄存器和波形读法见[卷积模块说明](../conv_lab.md)。

本页保留该次仿真的结论。后续的高云构建和 138K 实测见 [2026-12-18 验收记录](../acceptance.md)。

## 变更范围

原有系统可以从中间特征开始运行池化和全连接。完整网络模式从样本 0000 的 784 个量化输入字节开始，按下表顺序由 E203 发出七次启动命令。两组特征 RAM 交替读写，每层完成后切换输入区。

|操作号|硬件运算|输入区 → 输出区|写回字节|
|---|---|---|---:|
|5|Conv1 + ReLU|0 → 1|3456|
|0|Pool1|1 → 0|864|
|6|Conv2 + ReLU|0 → 1|1024|
|1|Pool2|1 → 0|256|
|2|FC1 + ReLU|0 → 1|120|
|3|FC2 + ReLU|1 → 0|84|
|4|FC3|0 → 1|10|

- [conv.v](../../rtl/ip/conv.v) 复用一套控制器，Conv1 启用 6 路，Conv2 启用 16 路。启动时缓存逐通道权重，计算时广播同一输入，各路分别乘加。共享激活流水线按通道串行写回。早期独立 Conv1 实验位于 rtl/conv1_serial.v 与 rtl/conv1_par.v。
- [ops.v](../../rtl/ip/ops.v) 和 [lenet_icb_reg.v](../../rtl/ip/lenet_icb_reg.v) 增加操作号 5、6，并映射到 ROM 层号 0、1。保留原有 0–4 的含义。写地址由 10 位扩成 12 位以覆盖 Conv1，外部测试平台也需接收完整 12 位。原有池化、全连接、激活、RAM 和 ROM 的模块源码沿用主线。
- [main.c](../../firmware/lenet/src/main.c) 的 full 模式执行完整网络并输出最高分的类别。[bench.h](../../firmware/lenet/src/bench.h) 用 E203 的 mcycle 比较 C 和硬件结果。[bench.cpp](../../sim/bench.cpp) 通过串口引脚解码固件输出。构建入口会生成独立固件，仓库内已有的 ram.hex 可能对应其他模式。
- [tb_conv_icb.sv](../../tb/tb_conv_icb.sv) 逐点检查累加与最终写回。[check_conv_torch.py](../../tools/check_conv_torch.py) 使用同一批整数参数，以 PyTorch 双精度卷积复核。两者均对照已导出的整数参考文件。
- [check_conv_wave.py](../../tools/check_conv_wave.py) 从本项目 Icarus 生成的 VCD 读取上升沿前的信号，检查操作顺序、存储区、重复写、写回值、写回数量与计时。当前独立卷积测试台的周期为 20 ns，系统仿真的周期为 40 ns。两种 VCD 的时间单位分别为 ps 和 ns。

## 在仓库根目录复跑

需要 Bash、Python 3、PyTorch、GCC、Icarus Verilog、make、g++、Verilator 和 riscv-none-elf 工具链。测试使用 PyTorch 2.11.0 CPU、Verilator 4.038 和 xPack 13.3。将交叉工具链加入 PATH。完整仿真耗时与主机有关。

```bash
set -eo pipefail
mkdir -p build
python3 tools/check_conv_torch.py
gcc -std=c99 -O2 -Wall -Wextra -Werror software/{conv_int8,pool_int8,fc_int8,lenet_int8,test_lenet}.c -o build/test_lenet
build/test_lenet
bash sim/run_conv.sh
python3 tools/check_conv_wave.py
(cd sim && iverilog -g2012 -s tb_lenet_ops -o ../build/ops ../rtl/ip/*.v tb_lenet_ops.sv && vvp ../build/ops)
bash sim/run_boot_icb.sh boot
bash sim/run_boot_icb.sh layers
bash sim/run_boot_icb.sh full | tee build/full.log
work=$(sed -n '1s/^构建目录 //p' build/full.log)
python3 tools/check_conv_wave.py --full "$work/sim/waveout.vcd"
bash sim/run_boot_icb.sh bench
```

打开 `gtkwave build/conv.vcd sim/conv.gtkw` 查看样本 0000。波形中 start 拉高后，下一个上升沿接受命令。done 拉高后，下一个上升沿由寄存器接口采样，因此起止信号的跳变时间与采样时间略有差异。可对照[波形检查记录](wave.log)。

## 计时结果和适用范围

|样本 0000|C 周期|启动至返回|含传输周期|IP 忙周期|含传输加速|按 50 MHz 折算 C / 硬件|
|---|---:|---:|---:|---:|---:|---|
|Conv1|2947664|20358|58557|20311|50.34×|58.95328 / 1.17114 ms|
|Conv2|4780480|13318|30349|13281|157.52×|95.60960 / 0.60698 ms|

硬件总耗时包含输入写入、配置、等待和全部读回。两层合计 7728144 / 88906 = 86.92×，分别独立测量，排除串口打印和结果比较。计数来自 E203 RTL 仿真，毫秒为换算值。板上资源、时序收敛、真实 UART 和实板耗时待验证。单样本测速和整网分类不能推断整个数据集的性能。

[卷积逐点日志](conv.log) · [系统 UART 日志](full.log) · [E203 测速日志](bench.log) · [回归汇总](regression.log)
