#!/bin/bash
set -eu
cd "$(dirname "$0")"
files=$(tail -n +5 sim_sys_tb.sh | tr -d '\\')
verilator --cc --exe --top-module bench_top -Wno-fatal -I../rtl/core bench_top.v ../rtl/board/lenet_31002.v $files bench.cpp
make -C obj_dir -f Vbench_top.mk -j4
