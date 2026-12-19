// Synchronous ROM. Run simulation from sim/ and synthesis from gowin_prj/.
// layer 0..4 selects conv1, conv2, fc1, fc2, fc3. Addresses are element indices.
module weight_rom (
    input wire clk, input wire rd_en, input wire [2:0] layer,
    input wire [14:0] weight_addr, input wire [6:0] param_addr,
    output wire signed [7:0] weight,
    output reg signed [31:0] bias, multiplier,
    output reg [5:0] shift
);
    reg [7:0] conv1_weight [0:149] /* synthesis syn_romstyle="block_rom" */;
    initial $readmemh("../data/weights/int8/conv1_weight.mem", conv1_weight);
    reg [7:0] conv2_weight [0:2399] /* synthesis syn_romstyle="block_rom" */;
    initial $readmemh("../data/weights/int8/conv2_weight.mem", conv2_weight);
    reg [7:0] fc1_weight [0:30719] /* synthesis syn_romstyle="block_rom" */;
    initial $readmemh("../data/weights/int8/fc1_weight.mem", fc1_weight);
    reg [7:0] fc2_weight [0:10079] /* synthesis syn_romstyle="block_rom" */;
    initial $readmemh("../data/weights/int8/fc2_weight.mem", fc2_weight);
    reg [7:0] fc3_weight [0:839] /* synthesis syn_romstyle="block_rom" */;
    initial $readmemh("../data/weights/int8/fc3_weight.mem", fc3_weight);
    // 各层权重独立同步读，延迟一拍的层号选通对应输出，便于推断块存储器。
    reg [2:0] selected;
    always @(posedge clk) if (rd_en) selected <= layer;
    reg [7:0] conv1_q;
    always @(posedge clk) if (rd_en && layer == 0) conv1_q <= conv1_weight[weight_addr];
    reg [7:0] conv2_q;
    always @(posedge clk) if (rd_en && layer == 1) conv2_q <= conv2_weight[weight_addr];
    reg [7:0] fc1_q;
    always @(posedge clk) if (rd_en && layer == 2) fc1_q <= fc1_weight[weight_addr];
    reg [7:0] fc2_q;
    always @(posedge clk) if (rd_en && layer == 3) fc2_q <= fc2_weight[weight_addr];
    reg [7:0] fc3_q;
    always @(posedge clk) if (rd_en && layer == 4) fc3_q <= fc3_weight[weight_addr];
    assign weight = selected == 0 ? conv1_q :
                    selected == 1 ? conv2_q :
                    selected == 2 ? fc1_q :
                    selected == 3 ? fc2_q :
                    selected == 4 ? fc3_q : 8'b0;
    // 参数地址按层分段，各通道一次同步读出偏置、乘数和移位值。
    wire [7:0] row = layer == 0 ? {5'b11011, param_addr[2:0]} :
                     layer == 1 ? {4'b1111, param_addr[3:0]} :
                     layer == 2 ? {1'b0, param_addr} :
                     layer == 3 ? {1'b1, param_addr} :
                                  {4'b1110, param_addr[3:0]};
    reg [69:0] params [0:255] /* synthesis syn_romstyle="block_rom" */;
    initial $readmemh("../data/weights/int8/params.mem", params);
    always @(posedge clk) if (rd_en)
        {bias, multiplier, shift} <= params[row];
endmodule
