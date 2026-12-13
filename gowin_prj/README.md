# Tang Mega 138K 31002 · Device B

## Lenet高云工程

打开 `lenet_31002.gprj`，顶层为 `lenet_31002`。仅加载同名 CST 和 SDC。根目录的 `tang_mega_138K_pins.cst` 保留作查表用，其中默认启用的 V14 适用于 31004 及以后版本，不能与板级 CST 一起加载。

| 端口      | 管脚 | 连接               |
| --------- | ---- | ------------------ |
| sys_clk   | V22  | 50 MHz 主时钟      |
| sys_rst_n | AA13 | 低有效复位         |
| rxp       | Y14  | GPIO16，UART0 接收 |
| txp       | U15  | GPIO17，UART0 发送 |

这个工程只连接 E203、时钟、复位及 UART0。板端要使用与当前固件匹配的 ITCM 初始化文件，并在固件中启用 UART0 的 GPIO 复用。LeNet 算子尚未接入 SoC 总线。

## LeNet 算子源码

`lenet_31002.gprj` 已收录 `rtl/ip/` 下的 activation.v、pool.v、fc.v 和 ops.v。器件为 GW5AST-LV138PG484AC1/I0 B，系统时钟为 50 MHz。算子模块使用片内存储器接口，不分配板级引脚。

## 接口

复位 rst_n 低有效。在 busy 为低时给 start 一个周期，保持 op 及对应的存储器选择到 done。完成后 done 拉高一周期。每次只执行一层。

| op | 输入      | 输出      | 激活           |
| -- | --------- | --------- | -------------- |
| 0  | 6×24×24 | 6×12×12 | 输入已做 ReLU  |
| 1  | 16×8×8  | 16×4×4  | 输入已做 ReLU  |
| 2  | 256       | 120       | ReLU           |
| 3  | 120       | 84        | ReLU           |
| 4  | 84        | 10        | 保留有符号分数 |

- rd_en 有效的上升沿按 rd_addr 读取特征，下一周期返回 rd_data。全连接同时按 weight_addr 读取 OI 权重，按 param_addr 读取 bias、multiplier、shift。读使能为低时保持输出。所有地址均为层内元素下标。
- wr_en 有效的上升沿把 wr_data 写入目标缓冲区的 wr_addr。源与目标分开。Pool2 的 CHW 连续输出即 FC1 输入。
- 卷积输出可独立实例化 lenet_activation，按输出通道提供参数，relu 接 1。连续输入时用 out_valid 接收每个有效输出。
- 当前没有卷积、ICB 寄存器、板级存储器或 UART 控制器接到此顶层。整机需要单独的 SoC 顶层与 138K 引脚约束。

## 独立仿真

在项目根目录的 Bash 终端手动执行以下命令。测试台对每层单独加载参考输入，检查写回地址、数值和输出数量。无需固件或高云原语库。

```bash
cd sim
iverilog -g2012 -s tb_lenet_ops -o lenet_ops.out tb_lenet_ops.sv ../rtl/ip/activation.v ../rtl/ip/pool.v ../rtl/ip/fc.v ../rtl/ip/ops.v
vvp lenet_ops.out +wave
```

成功时应打印 `PASS: 10 samples x 5 layers`。去掉 +wave 可关闭波形输出。

## 固件边界

software 保存 PC 测试入口与可复用的纯 C 运算。firmware/lenet/src 放 E203 的 main.c、ICB 驱动、串口与计时逻辑。按需在固件构建清单中直接引用 software 下的运算源文件。不要链接 test_lenet.c 或 evaluate_lenet.c，两者均包含 main。fc_int8.c 依赖 conv_int8.c 中的 lenet_requantize。

当前 ITCM 和 DTCM 各 16 KiB，链接脚本将 .rodata 放到 DTCM。完整 C 模型需先扩容并调整只读参数布局，或分层加载。Debug 里已有的 ram.hex 属于旧示例，不能作为 LeNet 固件验证依据。
