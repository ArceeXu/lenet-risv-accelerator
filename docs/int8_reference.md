# LeNet 整数推理与模型重建

[返回项目首页](../README.md) · [逐层检查](#逐层检查) · [全量评估](#全量评估) · [更新模型](#更新模型) · [量化规则](#量化规则) · [C 接口与内存](#c-接口与内存)

Python 负责训练模型、量化权重并生成参考结果。电脑端 C 程序使用同一组 8 位整数（INT8）参数独立推理，供硬件实现逐项对照。标签和 Python 预测只用于评估。

仓库已包含测试数据和模型参数。验证现有 C 实现只需 GCC。以下命令均在 Ubuntu 的 Bash 中从仓库根目录执行，两个测试程序各有一个 `main`，应分别编译。

## 逐层检查

修改计算代码后，先用 [10 张图片的逐层参考值](../data/test_vectors/int8/)定位第一处差异。

```bash
out=$(mktemp -d)
gcc -std=c99 -O2 -Wall -Wextra -Werror \
    software/{conv_int8,pool_int8,fc_int8,lenet_int8,test_lenet}.c \
    -o "$out/test_lenet" && "$out/test_lenet"
```

每张图片检查 `relu1`、`pool1`、`relu2`、`pool2`、`flatten`、`relu3`、`relu4`、`fc3`。前一层的实际输出会送入下一层。80 个检查点全部通过时，最后输出 `All full-network INT8 layer checks passed.`。

只检查第一张可运行 `"$out/test_lenet" 1`。需要保留本次输出时，可在同一终端执行以下命令，与[已有日志](../results/c_validation/lenet_int8_10samples.log)对照。

```bash
set -o pipefail
"$out/test_lenet" 2>&1 | tee "$out/lenet_int8_10samples.log"
```

## 全量评估

[评估程序](../software/evaluate_lenet.c)从 `data/raw/MNIST/raw/` 读取 MNIST 测试图片和标签，从 `data/c_eval/` 读取 Python 预测，并写入 `results/c_validation/`。下面在临时目录运行，避免覆盖仓库中的报告。

```bash
out=$(mktemp -d)
mkdir -p "$out/results/c_validation"
ln -s "$PWD/data" "$out/data"
gcc -std=c99 -O2 -Wall -Wextra -Werror \
    software/{conv_int8,pool_int8,fc_int8,lenet_int8,evaluate_lenet}.c \
    -o "$out/evaluate_lenet" && (cd "$out" && ./evaluate_lenet)
```

在 `$out/results/c_validation/` 中查看 `full_test_metrics.json` 和 `full_test_predictions.csv`。当前模型的[评估记录](../results/c_validation/full_test_metrics.json)给出两项结果。

- **准确率 98.86%**。10,000 张测试图片中，C 预测与真实标签相符的有 9,886 张。
- **预测一致率 100%**。C 与 Python INT8 对每张图片的预测都相同，包括分类错误的图片。

程序退出码 `0` 表示预测全部一致，`2` 表示评估完成但存在预测差异，`1` 表示读取、计算或写入失败，报告可能不完整。

## 更新模型

| 变更 | 从哪一步开始 |
|---|---|
| 只修改 C 代码 | 重新编译，执行逐层检查和全量评估 |
| 只需恢复 C 评估输入 | 用已有的完整 Python 预测执行第 3 步 |
| 修改量化规则或参数 | 从第 2 步开始，再重新编译和验证 C |
| 重新训练 | 从第 1 步开始，更新所有参考数据 |
| 修改网络结构 | 同步调整 C 和硬件的尺寸、缓冲区与调度，重新验证整条流程 |

以下脚本会更新仓库内对应的数据和结果。训练和量化环境需要 PyTorch、torchvision、NumPy、matplotlib 和 tqdm。仅第 3 步使用 Python 标准库即可。

### 1. 训练和评估浮点模型

[MNIST 原始数据](../data/raw/MNIST/raw/)已随仓库提供，缺失时才需运行 `python3 python/download_mnist.py`。网络结构见 [model.py](../python/model.py)。

```bash
python3 python/train.py
python3 python/evaluate.py
```

训练生成 [32 位浮点模型（FP32）](../data/checkpoints/lenet_fp32.pth)，评估结果保存在 [results/accuracy/](../results/accuracy/)。如需用 NumPy 对照 PyTorch 的浮点计算，可依次运行 `python3 python/export_weights.py` 和 `python3 python/conv_reference.py`。浮点参数仅用于原理验证。

### 2. 量化并生成完整预测

```bash
python3 python/quantize.py --test-samples 10000
```

默认只评估 100 张，生成完整测试集的预测时需显式指定 10,000 张。默认用 512 张训练图片校准并导出 10 张测试图片的逐层参考值，可用 `--calibration-samples` 和 `--export-vectors` 调整。

[量化参数目录](../data/weights/int8/)中的 `.h` 编译进 C 程序，`.mem` 供硬件仿真和构建使用，`.npy` 供 Python 读取。更换参数后需重新编译 C 程序，并重新构建对应的硬件工程。

### 3. 导出 C 评估数据

```bash
python3 python/export_c_eval.py
```

脚本核对原始 MNIST 文件和[完整预测表](../results/quantization/prediction_comparison.csv)的顺序、标签与数量，导出预测和[文件校验值](../data/c_eval/manifest.json)。清单中的路径均以仓库根目录为起点。若只有 gzip 压缩版，脚本会在原目录解压。C、外设仿真和串口工具共用原始测试集，无需复制图片和标签。权重变化后先完成第 2 步。

### 按需生成浮点对照数据

仓库保留模型、浮点 NumPy 权重、测试清单和汇总报告。以下输出仅在本地生成，Git 忽略这些路径。

| 脚本 | 可以重新生成的文件 |
|---|---|
| `evaluate.py` | `data/test_vectors/sample_*/` 下的样本及 `fp32_intermediates/` 下的逐层输出 |
| `quantize.py` | INT8 样本目录中的 `*_fp32.npy` 对照值 |
| `export_weights.py` | `data/weights/fp32/` 下的 C 头文件、存储器初始化文件及文本权重 |
| `conv_reference.py` | `results/conv_reference/intermediates/` 下的浮点计算结果 |

## 量化规则

量化用整数和缩放系数近似表示实数。例如，缩放系数为 0.01 时，整数 12 表示约 0.12。模型使用对称量化，零点为 0。权重按输出通道设置缩放系数，激活值按张量设置。具体参数见[量化清单](../data/weights/int8/quantization_manifest.json)。

| 计算阶段 | Python、C 和硬件需要对齐的规则 |
|---|---|
| 输入 | 将 0～255 的像素按整数除法 `(pixel * 127 + 127) / 255` 映射到 0～127 |
| 卷积 | 5×5 卷积核，步长 1，无填充，不翻转卷积核 |
| 权重和偏置 | 权重为 INT8，偏置为 32 位整数（INT32），偏置尺度为输入尺度乘权重尺度。参数量化遇到恰好一半时取偶数 |
| 重新量化 | 各输出通道用 `累加值 × multiplier / 2^shift` 换算，`shift` 为 0～62。取最近整数，恰好一半时远离零，再限制到输出范围 |
| 激活与池化 | 线性整流函数（ReLU）输出 0～127。2×2 最大池化只选最大值，保持原尺度 |
| 分类 | 末层保留 −127～127 的有符号分数。十个分数尺度相同，取最高分对应的类别，并列时取下标最小者。分数不表示概率 |

数据按 C 数组顺序连续存放。特征图依次为通道、高、宽（CHW），卷积权重依次为输出通道、输入通道、高、宽（OIHW），全连接权重依次为输出、输入（OI）。

```text
输入 1×28×28
  → 卷积 1 + ReLU  6×24×24  → 池化 1  6×12×12
  → 卷积 2 + ReLU 16×8×8    → 池化 2 16×4×4
  → 展平 256 → 全连接 1 + ReLU 120 → 全连接 2 + ReLU 84 → 全连接 3 10
```

### 为什么中间结果需要更宽的整数

第二层卷积的每个输出累加 150 个乘积。即使不计偏置，乘积和的绝对值上界也可达到 `150 × 127 × 127 = 2,419,350`。C 参考程序用 64 位整数（INT64）累加，结束后检查结果是否在 INT32 范围内。重新量化时也用 INT64 保存乘积，避免乘法溢出。

硬件使用较窄的累加器时，还要检查每一步的部分和是否越界。扩大中间位宽可以避免溢出，无法恢复输入和权重量化时损失的精度。

## C 接口与内存

[头文件](../software/lenet_int8.h)定义 `lenet_predict` 接口，[网络实现](../software/lenet_int8.c)负责调度[卷积](../software/conv_int8.c)、[池化](../software/pool_int8.c)和[全连接](../software/fc_int8.c)。调用者提供输入、工作区、输出分数数组和接收类别的整数指针。

| 数据 | 占用 | 用法 |
|---|---:|---|
| 输入 | 784 字节 | 已量化的 28×28 图片 |
| 工作区 `lenet_workspace` | 6,912 字节 | 两块各 3,456 字节的特征缓冲区，展平时直接复用原数据 |
| 输出分数 | 10 字节 | 每类一个 INT8 分数，预测类别另存 |
| 只读参数 | 47,022 字节 | 44,190 字节权重，加上 236 组偏置、乘数和移位量，每组 12 字节 |

这些数字按 C 数据类型计算，不含对齐、栈、程序代码或测试文件缓冲。只读参数的实际位置由链接脚本决定。

- 输入、工作区和输出互不重叠。池化和全连接不支持原地操作，并发调用各用独立工作区。
- 逐层观察回调同步执行，特征缓冲区会被复用。需要长期保存时应复制数据。无需观察时将 `observer` 和 `context` 设为 `NULL`。
- 卷积接口最多支持 6 个输入通道、16 个输出通道和 28×28 的输入。卷积和全连接的 `accumulators` 可保存重新量化前的累加值，传入 `NULL` 时跳过保存。
- `lenet_predict` 返回 `0` 表示成功，`-1` 表示参数无效，`-2` 表示累加越界，`-3` 表示观察回调失败。失败时应丢弃输出。
