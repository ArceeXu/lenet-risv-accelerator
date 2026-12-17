// op: 0 pool1, 1 pool2, 2 fc1, 3 fc2, 4 fc3, 5 conv1, 6 conv2.
// Memory data must be registered on rd_en. Output writes are unconditional.
module lenet_ops (
    input clk, input rst_n, input start, input [2:0] op,
    output busy, output done,
    output rd_en, output [11:0] rd_addr, input signed [7:0] rd_data,
    output [14:0] weight_addr, output [6:0] param_addr,
    input signed [7:0] weight_data, input signed [31:0] bias, multiplier,
    input [5:0] shift,
    output wr_en, output [11:0] wr_addr, output signed [7:0] wr_data
);
    wire p_busy, p_done, p_read, p_write;
    wire f_busy, f_done, f_read, f_write;
    wire [11:0] p_src;
    wire [7:0] f_src;
    wire [9:0] p_dst;
    wire signed [7:0] p_data, f_data;
    wire [1:0] fc_layer = op - 3'd2;

    wire c_busy,c_done,c_read,c_write;
    wire [11:0] c_src,c_dst;
    wire [14:0] c_weight,f_weight;
    wire [6:0] c_param,f_param;
    wire signed [7:0] c_data;
    assign busy = p_busy || f_busy || c_busy;
    assign done = p_done || f_done || c_done;
    assign rd_en = p_read || f_read || c_read;
    assign rd_addr = c_busy ? c_src : p_busy ? p_src : {4'b0, f_src};
    assign wr_en = p_write || f_write || c_write;
    assign wr_addr = c_busy ? c_dst : p_busy ? {2'b0,p_dst} : {5'b0,f_param};
    assign wr_data = c_busy ? c_data : p_busy ? p_data : f_data;
    assign weight_addr = c_busy ? c_weight : f_weight;
    assign param_addr = c_busy ? c_param : f_param;

    lenet_conv conv(clk,rst_n,start && !busy && (op==5 || op==6),op==6,
        c_busy,c_done,c_read,c_src,rd_data,c_weight,c_param,weight_data,
        bias,multiplier,shift,c_write,c_dst,c_data);

    lenet_pool pool (
        .clk(clk), .rst_n(rst_n), .start(start && !busy && op < 2),
        .pool2(op[0]), .busy(p_busy), .done(p_done),
        .rd_en(p_read), .rd_addr(p_src), .rd_data(rd_data),
        .wr_en(p_write), .wr_addr(p_dst), .wr_data(p_data)
    );
    lenet_fc fc (
        .clk(clk), .rst_n(rst_n), .start(start && !busy && op >= 2 && op <= 4),
        .layer(fc_layer), .busy(f_busy), .done(f_done),
        .rd_en(f_read), .feature_addr(f_src), .weight_addr(f_weight),
        .neuron(f_param), .feature_data(rd_data), .weight_data(weight_data),
        .bias(bias), .multiplier(multiplier), .shift(shift),
        .wr_en(f_write), .wr_data(f_data)
    );
endmodule
