#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
python3 ../gowin_prj/pack_params.py
mkdir -p ../build
iverilog -g2012 -s tb -o ../build/conv ../rtl/ip/*.v ../tb/tb_conv_icb.sv
vvp ../build/conv | tee ../build/conv.log
test "$(grep -c '^PASS' ../build/conv.log)" = 20
