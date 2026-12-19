// 直接使用目标板顶层，串口收发均经过实际 GPIO 映射。
module bench_top(input clk, input rst_n, input rx, output tx);
    lenet_31002 board (.sys_clk(clk), .sys_rst_n(rst_n), .rxp(rx), .txp(tx));
endmodule
