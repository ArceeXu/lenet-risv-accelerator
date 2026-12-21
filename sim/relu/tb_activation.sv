`timescale 1ns/1ps
module tb_activation;
    localparam COUNT = 1024;
    reg clk = 0, rst_n = 0, in_valid = 0;
    reg signed [31:0] accumulator;
    wire out_valid;
    wire signed [7:0] value;
    integer sent, expected, received = 0, cycles = 0;
    always #20 clk = ~clk;
    lenet_activation dut (
        .clk(clk), .rst_n(rst_n), .in_valid(in_valid),
        .accumulator(accumulator), .multiplier(32'sd1), .shift(6'd0),
        .relu(1'b1), .out_valid(out_valid), .value(value)
    );
    initial begin
        $dumpfile("relu.vcd");
        $dumpvars(0, tb_activation);
        repeat (3) @(negedge clk);
        rst_n = 1;
        // 上升沿采样，下降沿检查更新后的寄存器，首尾拍都计入。
        for (sent = 0; sent < COUNT + 4; sent = sent + 1) begin
            in_valid = sent < COUNT;
            accumulator = ((sent * 73 + 19) & 255) - 128;
            @(negedge clk);
            if (out_valid !== (sent >= 2 && sent < COUNT + 2))
                $fatal(1, "valid at %d", sent);
            if (out_valid) begin
                expected = ((received * 73 + 19) & 255) - 128;
                if (expected < 0) expected = 0;
                if (value !== expected[7:0]) $fatal(1, "output %d", received);
                received = received + 1;
                cycles = sent + 1;
            end
        end
        if (received != COUNT || cycles != COUNT + 2) $fatal(1, "count");
        $display("PASS ReLU outputs=%0d cycles=%0d", received, cycles);
        $finish;
    end
endmodule
