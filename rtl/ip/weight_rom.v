// Synchronous ROM. Run simulation from sim/ and synthesis from gowin_prj/.
// layer 0..4 selects conv1, conv2, fc1, fc2, fc3. Addresses are element indices.
module weight_rom (
    input wire clk, input wire rd_en, input wire [2:0] layer,
    input wire [14:0] weight_addr, input wire [6:0] param_addr,
    output reg signed [7:0] weight,
    output reg signed [31:0] bias, multiplier,
    output reg [5:0] shift
);
    reg [7:0] conv1_weight [0:149];
    initial $readmemh("../data/weights/int8/conv1_weight.mem", conv1_weight);
    reg [31:0] conv1_bias [0:5];
    initial $readmemh("../data/weights/int8/conv1_bias.mem", conv1_bias);
    reg [31:0] conv1_multiplier [0:5];
    initial $readmemh("../data/weights/int8/conv1_multiplier.mem", conv1_multiplier);
    reg [31:0] conv1_shift [0:5];
    initial $readmemh("../data/weights/int8/conv1_shift.mem", conv1_shift);
    reg [7:0] conv2_weight [0:2399];
    initial $readmemh("../data/weights/int8/conv2_weight.mem", conv2_weight);
    reg [31:0] conv2_bias [0:15];
    initial $readmemh("../data/weights/int8/conv2_bias.mem", conv2_bias);
    reg [31:0] conv2_multiplier [0:15];
    initial $readmemh("../data/weights/int8/conv2_multiplier.mem", conv2_multiplier);
    reg [31:0] conv2_shift [0:15];
    initial $readmemh("../data/weights/int8/conv2_shift.mem", conv2_shift);
    reg [7:0] fc1_weight [0:30719];
    initial $readmemh("../data/weights/int8/fc1_weight.mem", fc1_weight);
    reg [31:0] fc1_bias [0:119];
    initial $readmemh("../data/weights/int8/fc1_bias.mem", fc1_bias);
    reg [31:0] fc1_multiplier [0:119];
    initial $readmemh("../data/weights/int8/fc1_multiplier.mem", fc1_multiplier);
    reg [31:0] fc1_shift [0:119];
    initial $readmemh("../data/weights/int8/fc1_shift.mem", fc1_shift);
    reg [7:0] fc2_weight [0:10079];
    initial $readmemh("../data/weights/int8/fc2_weight.mem", fc2_weight);
    reg [31:0] fc2_bias [0:83];
    initial $readmemh("../data/weights/int8/fc2_bias.mem", fc2_bias);
    reg [31:0] fc2_multiplier [0:83];
    initial $readmemh("../data/weights/int8/fc2_multiplier.mem", fc2_multiplier);
    reg [31:0] fc2_shift [0:83];
    initial $readmemh("../data/weights/int8/fc2_shift.mem", fc2_shift);
    reg [7:0] fc3_weight [0:839];
    initial $readmemh("../data/weights/int8/fc3_weight.mem", fc3_weight);
    reg [31:0] fc3_bias [0:9];
    initial $readmemh("../data/weights/int8/fc3_bias.mem", fc3_bias);
    reg [31:0] fc3_multiplier [0:9];
    initial $readmemh("../data/weights/int8/fc3_multiplier.mem", fc3_multiplier);
    reg [31:0] fc3_shift [0:9];
    initial $readmemh("../data/weights/int8/fc3_shift.mem", fc3_shift);
    always @(posedge clk) if (rd_en) begin
        case (layer)
            3'd0: begin
                weight <= conv1_weight[weight_addr];
                bias <= conv1_bias[param_addr];
                multiplier <= conv1_multiplier[param_addr];
                shift <= conv1_shift[param_addr];
            end
            3'd1: begin
                weight <= conv2_weight[weight_addr];
                bias <= conv2_bias[param_addr];
                multiplier <= conv2_multiplier[param_addr];
                shift <= conv2_shift[param_addr];
            end
            3'd2: begin
                weight <= fc1_weight[weight_addr];
                bias <= fc1_bias[param_addr];
                multiplier <= fc1_multiplier[param_addr];
                shift <= fc1_shift[param_addr];
            end
            3'd3: begin
                weight <= fc2_weight[weight_addr];
                bias <= fc2_bias[param_addr];
                multiplier <= fc2_multiplier[param_addr];
                shift <= fc2_shift[param_addr];
            end
            3'd4: begin
                weight <= fc3_weight[weight_addr];
                bias <= fc3_bias[param_addr];
                multiplier <= fc3_multiplier[param_addr];
                shift <= fc3_shift[param_addr];
            end
            default: begin weight <= 0; bias <= 0; multiplier <= 0; shift <= 0; end
        endcase
    end
endmodule
