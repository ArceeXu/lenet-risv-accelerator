// One synchronous feature read per tap, shared by all output lanes.
// Cache the single-port ROM once per launch. Drain through one activation pipe.
module lenet_conv(
    input clk, rst_n, start, second,
    output busy, output reg done,
    output rd_en, output [11:0] rd_addr, input signed [7:0] rd_data,
    output [14:0] weight_addr, output [6:0] param_addr,
    input signed [7:0] weight_data, input signed [31:0] bias, multiplier,
    input [5:0] shift,
    output wr_en, output [11:0] wr_addr, output signed [7:0] wr_data
);
    localparam IDLE=0, LOAD=1, FLUSH=2, READ=3, LAST=4, SEND=5, DRAIN=6;
    reg [2:0] state;
    reg [7:0] tap, delayed_tap;
    reg [3:0] lane, delayed_lane, dst;
    reg [4:0] x,y;
    reg [9:0] pos;
    reg [11:0] index;
    reg valid;
    wire [3:0] final_lane = second ? 15 : 5;
    wire [7:0] final_tap = second ? 149 : 24;
    wire [4:0] edge_x = second ? 7 : 23;
    wire [9:0] area = second ? 64 : 576;
    assign busy = state != IDLE;
    assign rd_en = state == LOAD || state == READ;
    assign rd_addr = state != READ ? 0 :
        (tap/25)*144 + (y+(tap%25)/5)*(second ? 12 : 28) + x + tap%5;
    assign weight_addr = state == LOAD ? index : 0;
    assign param_addr = lane;
    assign wr_addr = dst * area + pos;

    reg signed [31:0] b[0:15], m[0:15], acc[0:15];
    reg [5:0] s[0:15];
    genvar g;
    generate for(g=0;g<16;g=g+1) begin: mac
        reg signed [7:0] weights[0:149], w;
        wire signed [15:0] product = w * rd_data;
        wire signed [31:0] term = {{16{product[15]}},product};
        always @(posedge clk) begin
            if(valid && (state==LOAD || state==FLUSH) && delayed_lane==g) begin
                weights[delayed_tap] <= weight_data;
                b[g] <= bias;
                m[g] <= multiplier;
                s[g] <= shift;
            end
            if(state==READ) w <= weights[tap];
            if(valid && (state==READ || state==LAST) && g<=final_lane)
                acc[g] <= delayed_tap==0 ? term : acc[g] + term;
        end
    end endgenerate
    // 累加完毕后再按通道加入偏置，保留原有的写回时序。
    wire signed [31:0] biased_sum = acc[lane] + b[lane];
    lenet_activation quant(clk,rst_n,state==SEND,biased_sum,m[lane],s[lane],
                           1'b1,wr_en,wr_data);

    always @(posedge clk or negedge rst_n)
        if(!rst_n) begin
            state<=IDLE; done<=0; valid<=0;
            lane<=0; tap<=0; dst<=0; pos<=0; index<=0; x<=0; y<=0;
        end else begin
            done<=0;
            valid<=rd_en;
            delayed_tap<=tap;
            delayed_lane<=lane;
            case(state)
                IDLE: if(start) begin
                    state<=LOAD; index<=0; tap<=0; lane<=0;
                    pos<=0; x<=0; y<=0; dst<=0;
                end
                LOAD: begin
                    index<=index+1;
                    if(tap==final_tap) begin
                        tap<=0;
                        if(lane==final_lane) begin state<=FLUSH; lane<=0; end
                        else lane<=lane+1;
                    end else tap<=tap+1;
                end
                FLUSH: state<=READ;
                READ: if(tap==final_tap) begin tap<=0; state<=LAST; end
                      else tap<=tap+1;
                LAST: state<=SEND;
                SEND: if(lane==final_lane) begin lane<=0; state<=DRAIN; end
                      else lane<=lane+1;
                default: state<=DRAIN;
            endcase
            if(wr_en) begin
                if(dst==final_lane) begin
                    dst<=0; pos<=pos+1;
                    if(pos==area-1) begin state<=IDLE; done<=1; end
                    else begin
                        state<=READ;
                        if(x==edge_x) begin x<=0; y<=y+1; end
                        else x<=x+1;
                    end
                end else dst<=dst+1;
            end
        end
endmodule
