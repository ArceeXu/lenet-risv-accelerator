# Tang Mega 138K 31002 · Device B

## 构建独立工程

先阅读[系统联调说明](../docs/system_integration.md)，在仓库根目录选择支持 GW5AST-138B 的高云版本。

```bash
export GOWIN_HOME="$HOME/dev-tools/gowin_1.9.11.03/IDE"
bash gowin_prj/build.sh uart 25
```

`build.sh` 重建固件，在临时副本中对 `rtl/ip/weight_rom.v` 应用 [weight_rom.patch](weight_rom.patch)。原写法在本机综合时报错 IF0008，FC1 权重被映射成 262144 个四输入查找表，超出器件容量。适配后每层权重表独立同步读，寄存层号后选择输出，保持一拍延迟和原接口。[参数打包脚本](pack_params.py)在构建副本中把每个通道的 32 位偏置、32 位乘数和 6 位移位值拼成 70 位同步读取。不同层占用不同的行，保留原始数值、算子接口和仓库镜像。后续修改权重接口时需由存储模块负责人复核补丁。原始源码仍可用于常规仿真。

## 卷积偏置的板级适配

构建脚本在临时副本中应用 [conv_bias.patch](conv_bias.patch)。每个卷积通道先把 16 位有符号乘积符号扩展到 32 位并累加，在送入量化模块前加一次该通道的偏置。原始写法在累加第一个乘积时加入偏置。两者的整数结果、写回时序和接口相同，综合后的电路结构有差异。

在 138K 上使用固定样本 0000 对照两种写法。原写法的独立诊断电路使用 16 个 `MULTADDALU12X12` 乘加单元，第一次卷积激活后的最大值为 4。调整后高云用独立乘法器和加法逻辑实现累加，最大值恢复到 93，最后十个分数与参考值一致。该对照只能说明本工程两种实现的行为差异，尚未定位到具体器件或工具缺陷。

原始 `rtl/ip/conv.v` 保留。要复现板级方案，请使用上方构建入口或 `bash sim/run_boot_icb.sh uart --board-25`。查看波形时，量化前包含偏置的值在 `conv.quant.accumulator`，`conv.acc` 保存各通道的乘积之和。

## 选择时钟并验收时序

时钟参数指处理器主频。两个方案都从 V22 接收 50 MHz。省略频率时沿用原工程 50 MHz。脚本将频率记录在构建目录的 `clock_mhz` 文件中。

- `bash gowin_prj/build.sh uart 50` 保留处理器主频 50 MHz，供复核时序。早期 50 MHz 工程在高云 1.9.11.03 Education 布线后给出的最高频率为 32.608 MHz，建立时间违例 4218 处，保持时间违例 11 处。最差建立裕量为 −10.668 ns，从 E203 取指寄存器到数据存储器使能端。报告还提示低频时钟未定义和时钟使用通用布线资源。请勿下载这版位流。
- `bash gowin_prj/build.sh uart 25` 在构建副本中另应用 [clock25.patch](clock25.patch)，对板载时钟二分频。同步调整低频实时时钟、串口分频及超时常量。先让时钟运行 16384 个处理器周期，再复位 16384 个周期，随后释放。用 `bash sim/run_boot_icb.sh uart --board-25` 在没有外部按键的条件下检查板级串口收发。普通 `uart` 仿真使用原始权重存储器和 50 MHz。

[check_timing.py](check_timing.py) 读取 `impl/pnr/lenet_31002.tr`，检查约束周期、建立与保持时间违例数，以及复位恢复和移除路径的负裕量。数据必须在采样沿之前和之后分别保持足够长的时间，两个方向都要通过。构建失败时先看 `build.log` 和报告，生成 `.fs` 文件本身无法证明时序通过。低频时钟网名可能随综合优化改变，修改时需复查时钟汇总及跨时钟路径。

## 25 MHz 卷积偏置调整版构建记录

2026-12-18 使用高云 1.9.11.03 Education 对 GW5AST-LV138PG484AC1/I0、Device B 布局布线。主时钟下降沿寄存低频输出，避免把计数器反馈同时作为时钟。实时时钟平均为 32768 Hz，按最短周期 30480 ns 约束，首个上升沿相对于处理器时钟偏移 20 ns。

| 项目 | 布线后报告 |
|---|---|
| 处理器目标频率 / 报告最高频率 | 25 MHz / 25.276 MHz |
| 建立 / 保持时间违例 | 0 / 0 |
| 最小建立 / 保持裕量 | 0.437 ns / 0.253 ns |
| 逻辑 / 寄存器 | 13942 / 6349 |
| 块存储器（BSRAM）/ 数字信号处理单元（DSP） | 68 / 18 |

报告仍有 PR1014 警告，输入时钟 `sys_clk_d` 使用通用布线。工具未给出输入时钟域的最高频率，表中频率仅对应 `soc_clk`。本次实板结果见[联调记录](../docs/system_integration.md#实板联调记录)。编译时序通过无法代替实板验收。不要把处理器主频按 50 MHz 换算。

## 查看构建副本

在脚本给出的构建目录内进入 `gowin_prj/`，打开 `lenet_31002.gprj`，顶层为 `lenet_31002`。仅加载同名 CST 和 SDC。根目录的 `tang_mega_138K_pins.cst` 保留作查表用，其中默认启用的 V14 适用于 31004 及以后版本，不能与板级 CST 一起加载。

| 端口      | 管脚 | 连接               |
| --------- | ---- | ------------------ |
| sys_clk   | V22  | 50 MHz 主时钟      |
| sys_rst_n | AA13 | 低有效复位         |
| rxp       | Y14  | GPIO16，UART0 接收 |
| txp       | U15  | GPIO17，UART0 发送 |

板级顶层连接 E203、时钟、复位及串口（UART0）。片内总线（ICB）第 5 路接入 `lenet_icb_reg.v`，基址为 `0x10014000`，其中 `0x10014004` 保留回读练习功能。两层卷积、池化、全连接及存储器已连接。综合前应检查指令紧耦合存储器（ITCM）镜像，仓库中的旧串口示例镜像与新固件不同。参见[构建与验收说明](../firmware/lenet/README.md)。

## LeNet 算子源码

`lenet_31002.gprj` 已收录 `rtl/ip/` 下的 activation.v、pool.v、fc.v、conv.v 和 ops.v。器件为 GW5AST-LV138PG484AC1/I0 B，系统时钟为 50 MHz。算子模块使用片内存储器接口，不分配板级引脚。

## 接口

复位 rst_n 低有效。在 busy 为低时给 start 一个周期，保持 op 及对应的存储器选择到 done。完成后 done 拉高一周期。每次只执行一层。

| op | 输入      | 输出      | 激活           |
| -- | --------- | --------- | -------------- |
| 0  | 6×24×24 | 6×12×12 | 输入已做 ReLU  |
| 1  | 16×8×8  | 16×4×4  | 输入已做 ReLU  |
| 2  | 256       | 120       | ReLU           |
| 3  | 120       | 84        | ReLU           |
| 4  | 84        | 10        | 保留有符号分数 |
| 5  | 1×28×28 | 6×24×24 | Conv1 + ReLU |
| 6  | 6×12×12 | 16×8×8 | Conv2 + ReLU |

- rd_en 有效的上升沿按 rd_addr 读取特征，下一周期返回 rd_data。全连接同时按 weight_addr 读取 OI 权重，按 param_addr 读取 bias、multiplier、shift。读使能为低时保持输出。所有地址均为层内元素下标。
- wr_en 有效的上升沿把 wr_data 写入目标缓冲区的 wr_addr。源与目标分开。Pool2 的 CHW 连续输出即 FC1 输入。
- conv.v 已实例化 lenet_activation。写回地址为 12 位，按通道和空间位置寻址。完整网络在根目录运行 `bash sim/run_boot_icb.sh full`，详见[卷积验证说明](../docs/conv_evidence/README.md)。
- E203 固件逐层启动 `lenet_ops`，硬件保持完成状态供处理器轮询。在仓库根目录运行 `bash sim/run_boot_icb.sh layers` 可复现联合仿真。

## 独立仿真

在项目根目录的 Bash 终端手动执行以下命令。测试台对每层单独加载参考输入，检查写回地址、数值和输出数量。无需固件或高云原语库。

```bash
out=$(mktemp -d /tmp/lenet_ops.XXXXXXXX)
mkdir "$out/sim"
ln -s "$PWD/data" "$out/data"
iverilog -g2012 -s tb_lenet_ops -o "$out/sim/ops" sim/tb_lenet_ops.sv rtl/ip/{activation,pool,fc,conv,ops}.v &&
    (cd "$out/sim" && vvp ops +wave)
```

成功时应打印 `PASS: 10 samples x 5 layers`。去掉 +wave 可关闭波形输出。

## 固件边界

software 保存 PC 测试入口与可复用的纯 C 运算。firmware/lenet/src 放 E203 的 main.c、ICB 驱动、串口与计时逻辑。按需在固件构建清单中直接引用 software 下的运算源文件。不要链接 test_lenet.c 或 evaluate_lenet.c，两者均包含 main。fc_int8.c 依赖 conv_int8.c 中的 lenet_requantize。

当前 ITCM 和 DTCM 各 16 KiB，链接脚本将 .rodata 放到 DTCM。完整 C 模型需先扩容并调整只读参数布局，或分层加载。Debug 里已有的 ram.hex 属于旧示例，不能作为 LeNet 固件验证依据。
