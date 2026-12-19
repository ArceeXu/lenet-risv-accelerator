# 从独立构建副本运行，按器件名和封装选择 31002 的 B 版器件。
cd [file dirname [file normalize [info script]]]
set_device -name GW5AST-138B GW5AST-LV138PG484AC1/I0
set_option -output_base_name lenet_31002
set_option -top_module lenet_31002
set_option -include_path [file normalize ../rtl/core]
set_option -verilog_std sysv2017
set_option -bit_incl_bsram_init 1
set_option -gen_text_timing_rpt 1
set fh [open lenet_31002.gprj r]
while {[gets $fh line] >= 0} {
    if {[regexp {<File path="([^"]+)".*enable="1"} $line -> path]} {
        add_file [file normalize $path]
    }
}
close $fh
run all
