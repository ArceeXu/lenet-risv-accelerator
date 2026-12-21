# E203 控制 LeNet 加速器

目标板为 Tang Mega 138K 31002、Device B，输入时钟为 50 MHz，实板串口版处理器主频为 25 MHz。E203 使用片内总线（Internal Chip Bus，ICB）向加速器写入特征，逐层启动运算并读回结果。固件在处理器上比较十个有符号分数，通过通用异步收发器（UART）发送预测数字。完整网络支持内嵌图片和串口收图。

## 固件选择

在仓库根目录执行 `bash sim/run_boot_icb.sh 模式`，将“模式”换成下表的英文名称。加上 `--build-only` 可以只构建固件。交叉编译所需工具、串口协议、分块基准与高云构建见[系统联调说明](../../docs/system_integration.md)。

| 模式 | 用途 | 检查结果 |
|---|---|---|
| `boot`（默认） | 复位、串口、单寄存器 | `ICB_PASS` |
| `layers` | 单测第三层全连接，再从第二次池化连续执行 | `FC3=7` 和 `CHAIN=7` |
| `full` | 内嵌量化图片，从第一次卷积启动 | `FULL=7`，随后检查七层波形 |
| `uart` | 通过串口接收图片，支持重复推理 | `READY`、校验错误提示和两行 `RESULT` |
| `bench` | 在 E203 上运行卷积软件及硬件计时 | `BENCH_OK` |

完整网络从存储区 0 写入 784 个元素，按操作码 `5 → 0 → 6 → 1 → 2 → 3 → 4` 顺序启动。两层卷积都完成重新量化与线性整流激活（ReLU）。卷积按位置依次写出各输出通道，检查数据时按实际地址索引。七层后从区 1 读回十个分数。操作码和权重存储器层号的对应关系见 [lenet_icb_reg.v](../../rtl/ip/lenet_icb_reg.v)。

[独立 ReLU 测速](../../docs/relu_benchmark.md)仅在临时工程中使用诊断固件和专用测试电路，不能通过正式串口固件单独调用。

## 从中间特征复现池化与全连接

在 Ubuntu 的仓库根目录运行。需要 Bash、GNU Make、Python 3、Icarus Verilog、`vvp` 和 `riscv-none-elf-` 交叉工具链。

```bash
bash sim/run_boot_icb.sh layers
```

脚本第一行给出独立构建目录。它复制源码、构建规则、权重和样本，在新目录重建固件、逐字节校验 16 KiB 镜像，再编译和运行处理器系统。仿真通常需要几分钟。成功时退出码为 0，末行以 `PASS: FC3 and Pool2-FC1-FC2-FC3 UART=7,7` 开头，命令和响应数相等。判定包含启动标记、寄存器回读、输入、逐层写回、计数、分数和串口引脚解码。出现 `FATAL` 或仿真时间超过 12 ms 要看首个出错位置。

在同一个终端中执行下面的命令，按提示粘贴构建目录的绝对路径。

```bash
read -r -p "构建目录 " work
cat "$work/sim/run.log"
cat "$work/sim/uart_model.log"
(cd "$work/firmware/lenet/Debug" && sha256sum -c "$work/images.sha256")
gtkwave "$work/sim/waveout.vcd" sim/lenet_layers.gtkw
```

`run.log` 记录测试台检查结果。`uart_model.log` 是串口模型接受的字符，供排错。测试台另外从 GPIO17 引脚按 115200 波特、8 个数据位、无校验、1 个停止位逐帧解码，底层每次换行后补一个回车。预期文本如下。

```text
LENET_BOOT_01
ICB_PASS
FC3=7
CHAIN=7
```

只排查启动问题时，在仓库根目录执行 `bash sim/run_boot_icb.sh`。脚本传入 `-DLENET_BOOT_ONLY`，只运行启动和单寄存器练习，5 ms 内应出现 `PASS: LENET_BOOT_01 ICB_PASS commands=5 responses=5`，并显示非零时间计数器。

## 两次实验如何传数据

五拍版 Pool2 的 1280 拍计数与整网波形统计一致，`layers` 周期断言通过。独立 FC3 和连续执行均返回 7，十个分数一致。详见[池化交接记录](../../docs/pool_handoff.md)。

阅读 [main.c](src/main.c) 中的 `run_demo`、`classify` 和 `run_layer`。[输入生成工具](../../tools/lenet_inputs.py) 将 `data/test_vectors/int8/sample_0000/` 中的 `input.mem`、`pool1.mem`、`relu4.mem` 和 `relu2.mem` 转成字节数组，写入构建目录的 `lenet_inputs.h`。其中 `layers` 模式用最后两组数据，两次实验都从区 0 装入输入。权重从独立的只读存储器（ROM）读取。下表列出每次启动和对应参考文件。

| 实验 | 操作码 | 层 | 读区 → 写区 | 输出个数 | 校验文件 | 忙碌周期 |
|---|---|---|---|---:|---|---:|
| 84 个输入 | 4 | 第三层全连接 FC3 | 0 → 1 | 10 | `fc3.mem` | 1720 |
| 1024 个输入 | 1 | 第二次最大池化 Pool2 | 0 → 1 | 256 | `pool2.mem` | 1280 |
| 连续执行 | 2 | 第一层全连接 FC1 | 1 → 0 | 120 | `relu3.mem` | 61920 |
| 连续执行 | 3 | 第二层全连接 FC2 | 0 → 1 | 84 | `relu4.mem` | 20496 |
| 连续执行 | 4 | 第三层全连接 FC3 | 1 → 0 | 10 | `fc3.mem` | 1720 |

第一次启动前，处理器先读回全部 84 个输入。第二次实验中，Pool2 输出按通道、行、列连续排列，FC1 可直接按下标读取。每层完成后，固件用 `bank ^= 1u` 交换存储区用途。处理器不复制中间结果。[测试台](../../sim/check_layers.svh) 只观察总线和写端口，逐项核对地址、数据和数量。

两次的十个分数都应为 `-29 -4 -8 2 -9 -45 -96 48 -21 -9`。最大值 48 位于下标 7。固件把结果保存在 `scores[0]`、`scores[1]`，每层计数保存在 `layer_cycles[实验编号][操作码]`。串口发送类别，测试台在 `run.log` 中打印总线读回的分数。忙碌周期只覆盖算子计算，比较软硬件性能时还要另用统一计时基准。

## 片内总线寄存器

[外设](../../rtl/ip/lenet_icb_reg.v) 由 `rtl/core/e203_subsys_perips.v` 第 5 路选择。基址为 `0x10014000`，每项按 32 位对齐访问。固件定义在 [platform.h](src/bsp/hbird-e200/env/platform.h)。

| 偏移 | 名称 | 方向 | 作用 |
|---|---|---|---|
| `0x00` | CONTROL | 写 | 写 1 启动并清旧完成位，写 2 清完成和错误位 |
| `0x04` | SCRATCH | 读写 | 原有的 32 位回读寄存器 |
| `0x08` | STATUS | 读 | 位 0 忙碌，位 1 完成，位 2 错误 |
| `0x0C` | OP | 读写 | 0、1 分别选择两次池化，2 至 4 选择三层全连接，5、6 选择两层卷积 |
| `0x10` | BANK | 读写 | 空闲时处理器访问该区，启动后算子从该区读取并写到另一区 |
| `0x14` | DATA_ADDR | 读写 | 区内元素下标 0 至 3455 |
| `0x18` | DATA_WRITE | 写 | 低 8 位写入一个特征值，地址加一 |
| `0x1C` | DATA_READ | 读 | 读一个特征值并将符号扩展至 32 位，地址加一 |
| `0x20` | CYCLES | 读 | 启动时归零，每个算子忙碌周期加一，完成后保持 |

时钟上升沿同时满足 `cmd_valid` 和 `cmd_ready` 时接收命令。特征存储器（RAM）同步读需要一拍，`read_pending` 期间禁止接收新命令。响应保持到 `rsp_valid` 和 `rsp_ready` 同时有效。每次写都需要四个字节使能位全为 1。未定义偏移、读写方向错误和部分写入返回 `rsp_err`。

运算期间禁止更改操作码、存储区、下标、访问特征或再次启动。违规命令会置错误位，非法参数也会置错。访问最后一个元素后地址停在 3456，继续访问将置错。发生错误应等待空闲，写 2 清状态，重新配置后再启动。硬件复位清寄存器，特征存储器需重新装入有效输入。

## 波形检查顺序

打开上面的 GTKWave 视图，先缩放至完整时间范围，再按日志中的 `start_ns` 定位各层。波形时间单位为纳秒，25 MHz 下每拍为 40 ns。

1. 找到第一次 `start`。确认仅高一拍，`op=4`、`bank=0`。放大 `rd_en`，检查下一拍的 `rd_data`。观察最后一次 `ram_wr_en`，地址为 9，随后 `done` 出现一个周期，`done_latched` 保持到软件清除或再次启动。
2. 找到 `host_read`。看 `read_pending` 后的 `rsp_rdata`。第一个得分应为 `0xFFFFFFE3`，有符号十进制为 -29。
3. 在 Pool2 至 FC3 的四次启动之间，确认 `host_write` 一直为低，各层写区正好是下一层读区。最后一次读取得分时 `bank=0`。

## 手动重建

以下操作只在上面创建的临时副本中执行，会更新副本内的波形。切换固件模式时用 `-B` 强制重编，避免复用上一次的目标文件。

```bash
(cd "$work/firmware/lenet/Debug" && make -B all &&
    riscv-none-elf-objdump -d lenet.elf | grep -A32 '<classify>:')
(cd "$work/sim" && sh sim_sys_tb.sh && vvp waveout +check +layers 2>uart_model.log)
```

`vvp` 从 `sim/` 解析 `../firmware/lenet/Debug/ram.hex` 和 `../data/weights/int8/`。仓库内历史镜像仍是旧串口示例。高云综合前要在独立工程副本中更新镜像并确认权重初始化路径。

## 附录 · 启动问题排查

1. `rtl/core/e203_clk_unit.v` 在低频实时时钟首次上升后置位时钟就绪信号。`e203_soc_demo.v` 随后延迟释放内部复位。低频计时电路由此能在复位期间得到时钟沿。
2. `rtl/core/sirv_mrom.v` 将处理器引导至 `0x80000000`。`src/bsp/hbird-e200/env/start.S` 设置栈和数据段后进入 `src/main.c`。
3. `main` 调用 `_init()`。通用异步收发器（UART）0 按 `board.h` 中的处理器主频配置为 115200 波特。固件与处理器仿真均使用 25 MHz。主频测量函数仍可单独调用，启动时不再等待自动测频。改变时钟时需要同步修改板级常量、时钟约束与测试台。
4. `puts` 通过 `stubs/write.c` 把启动标记送入发送队列。随后处理器可以访问寄存器，此时串口可能还在发送第一行。底层每次换行后补一个回车。
5. `env/platform.h` 的 `LENET_SCRATCH` 使用 `volatile uint32_t`。在反汇编中找 `lw` 和 `sw`，分别对应 32 位读取和写入。程序只在三次读取都正确时打印 `ICB_PASS`，失败时打印 `ICB_FAIL`。

- 先看约 320–400 µs。确认低频时钟先出现上升沿，随后内部复位释放，`mtime_low` 从零开始递增。
- 按日志中的 `ICB cmd` 时间定位五次命令。测试台时间单位为 ns。对每一笔分别检查命令接收沿和响应接收沿。读命令的写数据无需判断。
- 检查 `uart_tx` 的第一个下降沿。字母 `L` 为 `0x4C`，从低起始位后开始，按低位优先读取八位，依次为 `0 0 1 1 0 0 1 0`。每位约 8.68 µs，最后为高停止位。

启动和外设练习参考课程的 `e203_hello_world` 和 `e203_peripheral_example`。本次接口连接、固件、仿真辅助和文档使用了生成式人工智能。小组需独立复现、审查设计与波形，记录采纳范围，完成课程要求的核心设计、模块验证和性能分析。
