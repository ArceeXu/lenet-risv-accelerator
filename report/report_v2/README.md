# 报告v2

本目录可独立编译。请保留完整目录结构，以 report_v2.tex 为主文件，使用包含中文支持和 Fandol 字体的完整 TeX Live，编译器选择 XeLaTeX。

在本目录打开终端，运行以下命令。

    latexmk -xelatex -interaction=nonstopmode -halt-on-error report_v2.tex

没有 latexmk 时可连续运行三次 xelatex report_v2.tex，直到目录、页码与交叉引用稳定。使用 Overleaf 时上传本目录全部内容，选择 XeLaTeX。

生成的 report_v2.pdf 位于本目录，不会改动上一级目录中的已发布 PDF。

figures/ 包含校徽与波形，t60.png 至 t62.png 是第六章计时图。第一章交互结构图和卷积模块示意图使用 TikZ 在主文件中绘制。模板文件与授权说明一并保留。
