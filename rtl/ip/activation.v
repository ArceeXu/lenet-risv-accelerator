// Same arithmetic as lenet_requantize. multiplier >= 0, shift = 0..62.
// Three registered stages, one request per cycle. No output backpressure.
module lenet_activation (
    input clk, input rst_n, input in_valid,
    input signed [31:0] accumulator, multiplier,
    input [5:0] shift, input relu,
    output reg out_valid, output reg signed [7:0] value
);
    reg signed [63:0] product;
    reg [5:0] amount;
    reg v1, v2, clamp1, clamp2, negative;
    reg [63:0] rounded;
    wire [63:0] magnitude = product[63] ? -product : product;
    wire [63:0] half_step = (64'd1 << amount) >> 1;
    wire signed [7:0] clipped = rounded > 127 ? 8'sd127 : rounded[7:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            v1 <= 0;
            v2 <= 0;
            out_valid <= 0;
        end else begin
            v1 <= in_valid;
            v2 <= v1;
            out_valid <= v2;
        end
    end

    always @(posedge clk) begin
        product <= accumulator * multiplier;
        amount <= shift;
        clamp1 <= relu;
        negative <= product[63];
        clamp2 <= clamp1;
        rounded <= (magnitude + half_step) >> amount;
        if (negative && clamp2) value <= 0;
        else if (negative) value <= -clipped;
        else value <= clipped;
    end
endmodule
