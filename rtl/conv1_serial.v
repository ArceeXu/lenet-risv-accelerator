//============================================================================
// conv1_serial.v  --  LeNet 第一层卷积，串行实现（2a 版本）
//
// 功能：1x28x28 INT8 输入 -> 6x24x24 INT8 输出（5x5 卷积，步长 1，无 padding）
//       含偏置、逐通道重定标、ReLU
//
// 性能：一个乘法器，每个时钟算 1 个乘加
//       6 * 24 * 24 * 25 = 86,400 个 MAC -> 86,400 拍
//
// 接口：
//   ld_*  加载端口，上电时把输入/权重/偏置/参数写进片内存储
//         ld_sel: 1=输入 2=权重 3=偏置 4=multiplier 5=shift
//   rd_*  结果读端口，组合读
//   start 启动脉冲；done 完成后拉高并保持，直到下一次 start
//============================================================================
`timescale 1ns/1ps

module conv1_serial (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    output reg         done,

    input  wire        ld_we,
    input  wire [2:0]  ld_sel,
    input  wire [12:0] ld_addr,
    input  wire [31:0] ld_data,

    input  wire [11:0] rd_addr,
    output wire [7:0]  rd_data
);

    localparam IN_H  = 28;
    localparam OUT_W = 24;
    localparam K     = 5;
    localparam OC    = 6;

    // ---------------- 片内存储 ----------------
    reg signed [7:0]  in_mem [0:783];    // 1x28x28
    reg signed [7:0]  w_mem  [0:149];    // 6x1x5x5
    reg signed [31:0] b_mem  [0:5];
    reg signed [31:0] m_mem  [0:5];
    reg        [7:0]  s_mem  [0:5];
    reg signed [7:0]  o_mem  [0:3455];   // 6x24x24

    assign rd_data = o_mem[rd_addr];

    always @(posedge clk) begin
        if (ld_we) begin
            case (ld_sel)
                3'd1: in_mem[ld_addr[9:0]]  <= ld_data[7:0];
                3'd2: w_mem [ld_addr[7:0]]  <= ld_data[7:0];
                3'd3: b_mem [ld_addr[2:0]]  <= ld_data;
                3'd4: m_mem [ld_addr[2:0]]  <= ld_data;
                3'd5: s_mem [ld_addr[2:0]]  <= ld_data[7:0];
                default: ;
            endcase
        end
    end

    // ---------------- 状态与计数器 ----------------
    localparam S_IDLE = 2'd0;
    localparam S_RUN  = 2'd1;
    localparam S_DONE = 2'd2;

    reg [1:0]  state;
    reg [2:0]  oc;
    reg [4:0]  oh;
    reg [4:0]  ow;
    reg [4:0]  k;              // 0..24，卷积核内的位置
    reg signed [31:0] acc;

    // ---------------- 组合：取数 + 乘加 ----------------
    wire [4:0] kh = k / 5;
    wire [4:0] kw = k % 5;

    wire [31:0] in_idx = (oh + kh) * IN_H + (ow + kw);
    wire [31:0] w_idx  = oc * 25 + k;
    wire [31:0] o_idx  = oc * 576 + oh * 24 + ow;

    wire signed [7:0]  px = in_mem [in_idx[9:0]];
    wire signed [7:0]  wt = w_mem  [w_idx[7:0]];
    wire signed [31:0] p  = px * wt;
    wire signed [31:0] acc_next = acc + p;

    // ---------------- 组合：重定标 ----------------
    // 必须与 C 版 lenet_requantize 逐位一致：
    //   取绝对值 -> 加半个单位 -> 逻辑右移 -> 恢复符号
    //   （shift == 0 时不舍入）
    wire signed [31:0] mult  = m_mem[oc];
    wire        [7:0]  sh    = s_mem[oc];

    wire signed [63:0] acc64  = {{32{acc_next[31]}}, acc_next};
    wire signed [63:0] mult64 = {{32{mult[31]}}, mult};
    wire signed [63:0] prod   = acc64 * mult64;

    wire        [63:0] mag  = prod[63] ? (~prod + 64'd1) : prod;
    wire        [63:0] mag2 = mag + (64'd1 << (sh - 8'd1));
    wire        [63:0] magq = (sh == 8'd0) ? mag : (mag2 >> sh);
    wire signed [63:0] q    = prod[63] ? -$signed(magq) : $signed(magq);

    wire signed [7:0] y_sat;
    assign y_sat = (q > 64'sd127)  ? 8'sd127  :
                   (q < -64'sd127) ? -8'sd127 : q[7:0];

    // ReLU：负数清 0
    wire [7:0] y = y_sat[7] ? 8'd0 : y_sat;

    // ---------------- 主状态机 ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done  <= 1'b0;
            oc    <= 3'd0;
            oh    <= 5'd0;
            ow    <= 5'd0;
            k     <= 5'd0;
            acc   <= 32'sd0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (start) begin
                        done  <= 1'b0;
                        oc    <= 3'd0;
                        oh    <= 5'd0;
                        ow    <= 5'd0;
                        k     <= 5'd0;
                        acc   <= b_mem[0];
                        state <= S_RUN;
                    end
                end

                S_RUN: begin
                    if (k == 5'd24) begin
                        // 一个输出点算完：写结果，进到下一个输出点
                        o_mem[o_idx[11:0]] <= y;
                        k <= 5'd0;

                        if (ow == 5'd23) begin
                            ow <= 5'd0;
                            if (oh == 5'd23) begin
                                oh <= 5'd0;
                                if (oc == 3'd5) begin
                                    state <= S_DONE;
                                end else begin
                                    oc  <= oc + 3'd1;
                                    acc <= b_mem[oc + 3'd1];
                                end
                            end else begin
                                oh  <= oh + 5'd1;
                                acc <= b_mem[oc];
                            end
                        end else begin
                            ow  <= ow + 5'd1;
                            acc <= b_mem[oc];
                        end
                    end else begin
                        k   <= k + 5'd1;
                        acc <= acc_next;
                    end
                end

                S_DONE: begin
                    done  <= 1'b1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
