# E203 LeNet 小组开发与交接规范

本文件适用于整个仓库。开发助手应先阅读与任务有关的模块说明，使用简体中文沟通。以下步骤不依赖额外技能或个人会话记录。

## 协作边界

- 修改前用 `git status -sb`、`git diff` 和 `git diff --cached` 区分已有改动与本次任务。保留组员的未提交工作，不擅自覆盖、回退、暂存或清理。
- 按[课程要求](03_lenet_acc.pdf)，小组成员负责主要原理分析、性能分析、核心硬件设计和模块级功能验证。助手可协助讲解、审查、排错和整理资料。记录提示词、所用技能、引导过程及生成代码的人工验收结果，未验收的内容标为待验收。
- 提交、推送、创建合并请求和合并均须在用户明确授权的范围内执行。获准创建合并请求不代表获准合并。

## 项目结构

本项目为 E203 RISC-V 处理器开发 LeNet 手写数字识别加速器。

- `python/` 负责训练、量化和导出。`software/` 提供电脑端 C 整数推理与测试。
- `data/weights/int8/` 保存 8 位整数权重和量化规则，`data/test_vectors/int8/` 保存逐层参考值，`results/` 保存实验记录。
- `rtl/core/` 包含 E203 和外设总线，`rtl/ip/` 包含算子、存储器和测试寄存器，`rtl/board/` 包含板级顶层。
- `firmware/lenet/src/` 是处理器固件目录。`sim/` 和 `tb/` 存放仿真脚本与测试台，`tools/` 提供测速、串口和结果核对工具。`gowin_prj/` 存放 Tang Mega 138K 31002 的高云工程与约束。

## 构建与测试

在 Ubuntu 的 Bash 中进入仓库根目录，按改动范围选择验证。优先使用临时目录，保留已有镜像、波形和实验记录。仅改文档时核对命令、路径、链接和数据来源即可。

### C 推理

编译逐层测试，检查 10 张图片的 80 个检查点。成功时打印 `All full-network INT8 layer checks passed.`。全量评估入口 `evaluate_lenet.c` 有独立的 `main`，应单独编译。

```bash
out=$(mktemp -d)
gcc -std=c99 -O2 -Wall -Wextra -Werror \
    software/{conv_int8,pool_int8,fc_int8,lenet_int8,test_lenet}.c \
    -o "$out/test_lenet" && "$out/test_lenet"
```

### 算子仿真

用 Icarus Verilog 检查两层池化和三层全连接。从 `sim/` 运行，确保测试台能找到 `../data/`。预期输出为 `PASS: 10 samples x 5 layers`。

```bash
out=$(mktemp -d)
iverilog -g2012 -s tb_lenet_ops -o "$out/ops" \
    sim/tb_lenet_ops.sv rtl/ip/{activation,conv,pool,fc,ops}.v &&
    (cd sim && vvp "$out/ops")
```

### 系统与板级验证

- 启动和片内总线（ICB）检查用 `bash sim/run_boot_icb.sh`，确认日志包含 `LENET_BOOT_01`、`ICB_PASS` 和 `commands=5 responses=5`。该模式只检查启动和基本读写。
- 算子或调度改动用 `bash sim/run_boot_icb.sh full`，确认 `PASS: FULL=7` 和七层逐项检查均通过。串口改动用 `bash sim/run_boot_icb.sh uart`。依赖、测速与完整判据见[系统联调说明](docs/system_integration.md)。
- 板级或时钟改动按[高云工程说明](gowin_prj/README.md)用 `bash gowin_prj/build.sh` 构建并检查布线后时序。构建和实板下载分开执行。

## 编码与接口约定

- 新增 C、Python 和 Verilog 代码用 4 个空格缩进，修改已有文件时沿用周围格式。Makefile 命令行使用制表符。
- 文件名和标识符用英文，变量和函数用 `snake_case`，常量用 `UPPER_SNAKE_CASE`，注释用中文。新增算子测试台沿用 `tb_<模块名>.sv`。
- 变更接口前与模块负责人确认地址、位宽和读写时序。新增硬件源文件时同步更新仿真清单和高云工程。未经确认，保留现有权重和量化规则。

## 提交和推送前的项目收尾

每次准备提交时完成以下检查。推送前对照目标分支检查本次全部改动，包括已在本地提交的内容。已检查且未再变化的内容可沿用结论。**本次改动造成的过期说明须在推送前修正，暂时无法核实的结论须明确标为待验证。**

1. **找全受影响的说明。** 根据差异提取改动前的命令、文件名、接口名、频率、周期数和性能数字。用 `git grep -n -F -e '旧值' -- '*.md'` 逐项搜索，并检查新增文档、脚本和测试断言。按下表核对相关文件，未受影响的内容保持原样。
2. **就地修正过期内容。** 以当前代码、配置和对应版本的实测记录为准。直接替换失效步骤、错误链接、过期结论和已完成的待办。同一操作保留一份详细说明，其他位置链接到它。保留历史实验原始记录并标注适用版本，避免读者把旧结果当作当前结果。
3. **核实结果并交接。** 检查命令的执行目录、依赖、输入、预期输出和相对链接。区分软件测试、仿真、综合、布线后时序和实板结果。缺少新证据时标明待复测项、原因和复现方法。将剩余问题、下一步和通过条件写入对应的现有文档，无需另建每次会话的总结文件。
4. **核对提交范围。** 用 `git status -sb`、`git diff --check` 检查工作区。暂存后用 `git diff --cached` 和 `git diff --cached --check` 复核实际提交，确保必要的文档和源码一起提交，排除个人配置、凭据、临时日志、构建副本和波形。保留用于验收的实验记录。

| 本次改动 | 重点核对 |
|---|---|
| 目录、构建或测试入口 | [README](README.md)、本文件、相关脚本和示例命令 |
| 寄存器、固件、串口或调度顺序 | [固件说明](firmware/lenet/README.md)、[系统联调说明](docs/system_integration.md)、主机工具和测试台 |
| 卷积、池化或全连接 | [卷积实验](docs/conv_lab.md)、[池化交接](docs/pool_handoff.md)、写回数量和周期断言。周期变化时先独立推算并核对波形，再更新期望值，保留检查 |
| 速度、准确率或验收状态 | [README](README.md)、[分层计时表](docs/system_integration.md#在-e203-上比较周期数)、[验收清单](docs/acceptance.md)。标明样本数和计时范围，分别列出启动到返回与含传输加速比 |
| 板型、时钟、引脚或工程源文件 | [高云工程说明](gowin_prj/README.md)、工程清单、约束、固件时钟和串口工具参数 |

推送前确认分支和目标仓库。提交摘要写明模块和改动。合并请求或交接回复中说明改动范围、同步过的文档、验证命令与结果、未验证项和下一步。文档无需修改时简述依据。有关联议题时附链接，时序变更附关键波形或可复现的查看方法。
