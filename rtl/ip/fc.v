// layer 0/1/2 = FC1/FC2/FC3. Addresses are relative to the layer.
// Feature, weight and per-neuron parameter RAMs have one cycle read latency.
module lenet_fc (
    input clk, input rst_n, input start, input [1:0] layer,
    output busy, output reg done,
    output rd_en, output reg [7:0] feature_addr, output reg [14:0] weight_addr,
    output reg [6:0] neuron,
    input signed [7:0] feature_data, weight_data,
    input signed [31:0] bias, multiplier, input [5:0] shift,
    output wr_en, output signed [7:0] wr_data
);
    localparam IDLE=0, FETCH=1, MAC=2, SCALE=3, WAIT_OUT=4;
    reg [2:0] state;
    reg [7:0] last_feature;
    reg [6:0] last_neuron;
    reg relu;
    reg signed [31:0] acc;
    wire signed [15:0] term = feature_data * weight_data;
    assign busy = state != IDLE;
    assign rd_en = state == FETCH;
    lenet_activation activation (
        .clk(clk), .rst_n(rst_n), .in_valid(state == SCALE),
        .accumulator(acc), .multiplier(multiplier), .shift(shift),
        .relu(relu), .out_valid(wr_en), .value(wr_data)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            done <= 0;
            neuron <= 0;
            feature_addr <= 0;
            weight_addr <= 0;
        end else begin
            done <= 0;
            case (state)
                IDLE: if (start && layer != 3) begin
                    last_feature <= layer == 0 ? 255 : layer == 1 ? 119 : 83;
                    last_neuron <= layer == 0 ? 119 : layer == 1 ? 83 : 9;
                    relu <= layer != 2;
                    neuron <= 0;
                    feature_addr <= 0;
                    weight_addr <= 0;
                    state <= FETCH;
                end
                FETCH: state <= MAC;
                MAC: begin
                    if (feature_addr == 0) acc <= bias + term;
                    else acc <= acc + term;
                    weight_addr <= weight_addr + 1'b1;
                    if (feature_addr == last_feature) state <= SCALE;
                    else begin
                        feature_addr <= feature_addr + 1'b1;
                        state <= FETCH;
                    end
                end
                SCALE: state <= WAIT_OUT;
                WAIT_OUT: if (wr_en) begin
                    if (neuron == last_neuron) begin
                        done <= 1;
                        state <= IDLE;
                    end else begin
                        neuron <= neuron + 1'b1;
                        feature_addr <= 0;
                        state <= FETCH;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
