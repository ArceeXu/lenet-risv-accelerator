# 历史实验归档

以下实验保留早期设计与排错过程。当前整网使用 [统一卷积模块](../rtl/ip/conv.v)，性能数据见[系统联调说明](../docs/system_integration.md)。以下命令从仓库根目录运行。

## 第一层卷积的串行与并行实现

[实验说明](conv1/conv1_verification.md)记录了两种电路在相同输入上的对比。安装 Icarus Verilog 后执行以下命令，检查两种实现各 10 张图片。报告和波形写入 `results/conv_validation/`。

```bash
bash archive/conv1/run_conv1.sh
```

可选的 [gen_vectors.py](conv1/gen_vectors.py) 默认生成合成数据，传入 `--real` 时用 NumPy 读取仓库的整数权重和样本。输出保存在 `archive/conv1/vectors/`。

## 负数舍入排查

比较两种舍入规则在第一张图片上的结果，分别统计激活前后的差异，并将修正后的输出与参考文件逐项对照。

```bash
python3 archive/rounding/check_rounding_bug.py
```
