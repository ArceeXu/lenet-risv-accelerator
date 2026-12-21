# 基于 E203 的 LeNet 手写数字识别加速器

电脑通过串口发送一张 28×28 的灰度图，开发板返回预测数字、0～9 各类别的分数和计算周期数。Hummingbird E203 RISC-V 处理器运行 C 固件，负责收发数据和调度。FPGA 上的加速器用 8 位整数（INT8）完成 LeNet 推理。

在 **Tang Mega 138K Dock 31002（Device B）** 上，处理器和加速器以 25 MHz 运行。实测 MNIST 测试集前 100 张图片，**正确识别 99 张，单张计算用时 5.24 ms**。计入串口收发后，平均每张往返用时 87.60 ms。

[快速开始](#快速开始) · [系统工作原理](#系统工作原理) · [识别结果](#识别结果) · [各层加速结果](#各层加速结果) · [源码与文档](#源码与文档)

## 快速开始

仓库已包含数据集、量化权重和参考结果。Python、C、仿真和串口工具共用[原始 MNIST 测试集](data/raw/MNIST/raw/)。首次运行可以直接仿真，无需开发板或重新训练模型。

在 Ubuntu 下准备好 RISC-V 交叉编译工具链（`riscv-none-elf-`）、Make、Python 3 和 Icarus Verilog。按[环境说明](docs/system_integration.md#复现环境)检查工具后，在仓库根目录执行以下命令。

```bash
bash sim/run_boot_icb.sh full
```

这条命令会编译固件，让 E203 识别第一张测试图片。看到 **`PASS: FULL=7`** 和七层逐项检查的 `PASS`，说明分类结果和各层写回数据都符合预期。

### 按需继续验证

| 想检查什么 | 从仓库根目录运行 | 预期结果 |
|---|---|---|
| [电脑端 C 推理](docs/int8_reference.md#逐层检查) | 按说明用 GCC 编译并运行 `test_lenet` | 10 张图片的 80 个检查点全部通过 |
| [串口收发与错误恢复](docs/system_integration.md#先验证整网) | `bash sim/run_boot_icb.sh uart` | 拒绝错误帧后，依次识别出 7 和 2 |
| [完整测试集的硬件外设仿真](docs/system_integration.md#先验证整网) | `bash sim/run_evaluate_icb.sh 10000` | 10,000 张预测全部与 Python INT8 一致 |
| [独立激活函数测试](docs/relu_benchmark.md#复测步骤) | `bash sim/run_bench_relu.sh sim` | 上电自测一次，再响应五次请求 |

表中的三项硬件仿真还需要 Verilator 和 g++。上板时，先按[高云工程说明](gowin_prj/README.md)构建 25 MHz 位流，再按[串口操作步骤](docs/system_integration.md#串口协议与实板验收)发送图片。构建脚本会生成配套固件，仓库中的旧 `ram.hex` 仅供历史参考。

## 系统工作原理

E203 通过片内总线（ICB）写入 784 字节的图像数据，依次启动七层运算。加速器在两块片内缓冲区之间交替读写，上一层的输出直接作为下一层的输入。

```text
28×28 灰度图
  ↓
卷积 1 + ReLU → 最大池化 1     输出 6×12×12
  ↓
卷积 2 + ReLU → 最大池化 2     输出 16×4×4，展平为 256 个值
  ↓
全连接 1 + ReLU → 全连接 2 + ReLU → 全连接 3
  ↓
10 个分类分数 → E203 选出最高分对应的数字
```

线性整流函数（ReLU）把负数置零，在卷积和前两层全连接写回结果时完成。最后一层保留有符号分数，便于直接比较大小。

## 识别结果

准确率按 MNIST 真实标签计算。为了检查各实现是否一致，另将每张图片的预测与 Python INT8 模型对照。

| 验证环境 | 测试图片 | 分类正确 | 准确率 |
|---|---:|---:|---:|
| [Python 浮点模型（FP32）](results/accuracy/evaluation_metrics.json) | 10,000 | 9,891 | 98.91% |
| [Python 量化模型（INT8）](results/quantization/quantization_metrics.json) | 10,000 | 9,886 | 98.86% |
| [电脑端 C 整数推理](results/c_validation/full_test_metrics.json) | 10,000 | 9,886 | 98.86% |
| [硬件外设仿真](results/relu_pool_20261220/icb_eval.log) | 10,000 | 9,886 | 98.86% |
| [开发板实测](results/relu_pool_20261220/uart_100.log) | 前 100 | 99 | 99.00% |

- **全量验证**用 Verilator 直接驱动加速器外设，跳过处理器和串口。外设仿真和 C 推理的 10,000 个预测都与 Python INT8 一致。
- **实板验证**覆盖处理器、加速器和串口。100 个预测全部与 Python INT8 一致，1,000 个分数全部与 C 一致。唯一错分的是下标 62 的图片，真实数字为 9，模型预测为 5。详见[实板核对记录](results/relu_pool_20261220/check.log)。

## 各层加速结果

加速比等于 E203 执行同一项 C 运算的周期数除以硬件路径周期数。**启动到返回**包括配置、启动、等待和读取计数。**含传输**还计入处理器写入该层输入、读回该层输出的时间，不含串口收发。

| 算子 | 启动到返回 | 含传输 | 课程目标 |
|---|---:|---:|---:|
| 卷积 Conv1 | 144.791× | 50.338× | ≥10× |
| 最大池化 Pool1 | 6.122× | 0.667× | ≥5× |
| 卷积 Conv2 | 358.949× | 157.517× | ≥10× |
| 最大池化 Pool2 | 6.441× | 0.712× | ≥5× |
| 全连接 FC1 | 14.583× | 13.880× | ≥10× |
| 全连接 FC2 | 14.658× | 13.525× | ≥10× |
| 全连接 FC3 | 14.544× | 10.754× | ≥10× |
| 独立 ReLU | 10.475× | 0.577× | ≥5× |

**计入数据搬运后，卷积和全连接仍达到课程目标。** 两层池化和独立 ReLU 从启动到返回均超过 5 倍，逐层搬运数据后均慢于 C。七层数据来自[样本 0000 的 E203 仿真](docs/system_integration.md#在-e203-上比较周期数)，另用[五轮实板测试](docs/relu_benchmark.md)测量独立 ReLU，每轮 1,024 项。实板每张图片计算用时 **5.23756 ms (130,939 周期)**。

## 源码与文档

| 任务 | 源码 | 说明 |
|---|---|---|
| 训练、量化与软件验证 | [Python 模型](python/) · [C 推理](software/) · [数据与权重](data/) | [验证步骤、量化规则与 C 接口](docs/int8_reference.md) |
| 查看硬件算子 | [卷积](rtl/ip/conv.v) · [池化](rtl/ip/pool.v) · [全连接](rtl/ip/fc.v) · [激活](rtl/ip/activation.v) | [卷积实验](docs/conv_evidence/README.md) · [池化优化](docs/pool_handoff.md) · [ReLU 测速](docs/relu_benchmark.md) |
| 跟踪处理器调度 | [E203](rtl/core/) · [固件](firmware/lenet/src/main.c) · [总线寄存器](rtl/ip/lenet_icb_reg.v) | [固件与寄存器说明](firmware/lenet/README.md) |
| 联合仿真与上板 | [仿真](sim/) · [板级顶层](rtl/board/) · [主机工具](tools/) | [系统联调](docs/system_integration.md) · [时钟、引脚与构建](gowin_prj/README.md) |

[历史实验归档](archive/README.md) · [课程要求](03_lenet_acc.pdf) · [验收清单与演示前复核项](docs/acceptance.md) · [本版测试记录](results/relu_pool_20261220/)
