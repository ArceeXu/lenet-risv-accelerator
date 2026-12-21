> 早期独立 Conv1 实验。此处周期仅比较两种 RTL，不能代替 E203 硬件计时。两层集成实验见 [conv_lab.md](../../docs/conv_lab.md)。

# conv1 硬件实现与验证记录

> 对应要求：硬件实现 LeNet 卷积层，结果与 PyTorch `Conv2d` 等效，并提供仿真验证。
> 状态：conv1（第一层）功能已通过仿真验证；conv2 待做。

## 1. 文件

| 文件 | 说明 |
|---|---|
| `archive/conv1/conv1_serial.v` | 串行实现：1 个乘法器，每拍 1 个 MAC |
| `archive/conv1/conv1_par.v` | 6 路并行：6 个乘法器，每拍 6 个 MAC |
| `archive/conv1/tb_conv1.v` | 自检测试台，两个实现共用（端口相同） |
| `archive/conv1/run_conv1.sh` | 一键回归：10 张样本 × 2 个实现 |
| `archive/conv1/gen_vectors.py` | 生成合成向量（自测用）或导出真实数据的参考结果 |

两个实现的**端口完全相同**，所以同一份 testbench 无需修改即可测两者——换实现不换测试。

## 2. 计算规则（与 `software/conv_int8.c` 逐位一致）

```
输入 1×28×28 INT8
→ 6 个 5×5 卷积核，步长 1，无 padding，不翻转核
→ 累加（含 INT32 偏置）
→ 重定标：取 |acc×multiplier| → 加 2^(shift-1) → 逻辑右移 → 恢复符号 → 饱和到 −127..127
→ ReLU：负数清 0
→ 输出 6×24×24 INT8，CHW 顺序
```

## 3. 验证结果（真实权重 + 仓库 test_vectors）

运行 `bash archive/conv1/run_conv1.sh`，10 张样本全部通过：

| 样本 | 串行版 | 并行版 |
|---|---|---|
| sample_0000 ~ sample_0009 | 3456/3456 一致 | 3456/3456 一致 |

比对的参照是仓库里的 `data/test_vectors/int8/sample_XXXX/relu1.mem`，
即 C 版算出的 conv1 + ReLU 结果（该结果已与 Python INT8 一致）。

**两个版本的输出完全相同**，说明并行化没有改变数值——这是"加速不能以牺牲正确性为代价"的证据。

## 4. 周期数与加速

| 实现 | 乘法器 | 计算周期数 | 相对串行 |
|---|---|---|---|
| `conv1_serial` | 1 | 86,401 | 1.00× |
| `conv1_par` | 6 | 14,401 | **6.00×** |

周期数由测试台统计 start 到 done 之间的时钟个数（对应题目要求的"硬件定时器"基准）。
理论上限为 `6×24×24×25 / 6 = 14,400`，实测 14,401（多 1 拍为状态机收尾），符合预期。

## 5. 排错记录：重定标舍入规则（重要）

**现象**：用合成数据自测时两个实现都 PASS，但那是"自己和自己一致"，不能证明与 C 一致。

**原因**：最初的实现写成

```verilog
prod2 = prod[63] ? (prod - half) : (prod + half);
q     = prod2 >>> shift;
```

而 C 版 `lenet_requantize` 是

```c
magnitude = |product|;
magnitude = (magnitude + (1 << (shift-1))) >> shift;   // 先取绝对值再加半
rounded   = product < 0 ? -magnitude : magnitude;
```

两者在 `|product|` 恰好是 `2^shift` 整数倍时结果不同：
例如 `product = -4, shift = 1`，C 得 **−2**，原实现得 **−3**（多减了 1）。

**修正**：RTL 改为与 C 完全相同的"绝对值 → 加半 → 逻辑右移 → 恢复符号"，
`shift == 0` 时不做舍入。

**教训**：定点运算的舍入规则必须和参考实现**逐位对照**，
"看起来差不多"会在这个项目里直接表现为逐层比对失败。

## 6. 如何复现

```bash
# 从仓库根目录运行
bash archive/conv1/run_conv1.sh                     # 10 张样本 × 2 个实现

# 看波形
gtkwave results/conv_validation/conv1_par.vcd
```

波形建议截三段：复位 + start 脉冲、某个输出通道的完整累加过程、done 拉高时刻。

## 7. 当时的待办（历史记录）

- [ ] conv2（6 输入通道 × 16 输出通道），结构同 conv1，多一层 `ic` 循环
- [ ] 累加器位宽分析：conv2 每点累加 150 个乘积，需证明部分和不越界
- [ ] 接 ICB：把 `ld_*` / `rd_*` 换成总线读写 + 寄存器映射
- [ ] RISC-V C 版周期数测量，计算 conv1 的实际加速比
