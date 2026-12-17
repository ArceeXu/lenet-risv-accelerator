//============================================================================
// conv1_par.v  --  LeNet 第一层卷积，6 路并行（2b 版本）
//
// 与 conv1_serial 功能完全等价、接口完全相同，区别只在速度和面积：
//   串行版：1 个乘法器，每拍 1 个 MAC，86,400 拍
//   并行版：6 个乘法器，每拍 6 个 MAC，14,400 拍（6 倍）
//
// 为什么能并行：conv1 的 6 个输出通道用的是【同一组输入像素、不同的权重】，
// 所以一次读出像素，就能同时喂给 6 个乘法器，输入不需要重复读。
//
// 数据流：
//   读一个像素 px -> 同时乘 6 个通道的权重 -> 6 个累加器同时累加
//   核内 25 个位置算完后 -> 6 个通道同时重定标 -> 一次写 6 个输出
//============================================================================
`timescale 1ns/1ps

module conv1_par (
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
    localparam OC    = 6;

    // ---------------- 片内存储 ----------------
    reg signed [7:0]  in_mem [0:783];
    reg signed [7:0]  w_mem  [0:149];
    reg signed [31:0] b_mem  [0:5];
    reg signed [31:0] m_mem  [0:5];
    reg        [7:0]  s_mem  [0:5];
    reg signed [7:0]  o_mem  [0:3455];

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

    reg [1:0] state;
    reg [4:0] oh;
    reg [4:0] ow;
    reg [4:0] k;
    reg signed [31:0] acc [0:5];

    wire [4:0] kh = k / 5;
    wire [4:0] kw = k % 5;

    wire [31:0] in_idx  = (oh + kh) * IN_H + (ow + kw);
    wire [31:0] out_base = oh * 24 + ow;

    wire signed [7:0] px = in_mem[in_idx[9:0]];

    // ---------------- 6 个 MAC 并行 ----------------
    wire signed [31:0] p       [0:5];
    wire signed [31:0] acc_next[0:5];

    genvar gi;
    generate
        for (gi = 0; gi < 6; gi = gi + 1) begin : MAC
            assign p[gi]        = px * w_mem[gi * 25 + k];
            assign acc_next[gi] = acc[gi] + p[gi];
        end
    endgenerate

    // ---------------- 6 路重定标并行 ----------------
    wire [7:0] y [0:5];

    generate
        for (gi = 0; gi < 6; gi = gi + 1) begin : REQ
            wire signed [63:0] acc64  = {{32{acc_next[gi][31]}}, acc_next[gi]};
            wire signed [63:0] mult64 = {{32{m_mem[gi][31]}}, m_mem[gi]};
            wire signed [63:0] prod   = acc64 * mult64;

            // 与 C 版 lenet_requantize 逐位一致：绝对值 -> 加半 -> 逻辑右移 -> 恢复符号
            wire        [63:0] mag  = prod[63] ? (~prod + 64'd1) : prod;
            wire        [63:0] mag2 = mag + (64'd1 << (s_mem[gi] - 8'd1));
            wire        [63:0] magq = (s_mem[gi] == 8'd0) ? mag : (mag2 >> s_mem[gi]);
            wire signed [63:0] q    = prod[63] ? -$signed(magq) : $signed(magq);

            wire signed [7:0]  y_sat  = (q > 64'sd127)  ? 8'sd127 :
                                        (q < -64'sd127) ? -8'sd127 : q[7:0];
            assign y[gi] = y_sat[7] ? 8'd0 : y_sat;   // ReLU
        end
    endgenerate

    // ---------------- 主状态机 ----------------
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done  <= 1'b0;
            oh    <= 5'd0;
            ow    <= 5'd0;
            k     <= 5'd0;
            for (i = 0; i < 6; i = i + 1)
                acc[i] <= 32'sd0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (start) begin
                        done <= 1'b0;
                        oh   <= 5'd0;
                        ow   <= 5'd0;
                        k    <= 5'd0;
                        for (i = 0; i < 6; i = i + 1)
                            acc[i] <= b_mem[i];
                        state <= S_RUN;
                    end
                end

                S_RUN: begin
                    if (k == 5'd24) begin
                        // 6 个通道同时算完，一次写 6 个输出
                        for (i = 0; i < 6; i = i + 1)
                            o_mem[i * 576 + out_base] <= y[i];
                        k <= 5'd0;

                        if (ow == 5'd23) begin
                            ow <= 5'd0;
                            if (oh == 5'd23) begin
                                state <= S_DONE;
                            end else begin
                                oh <= oh + 5'd1;
                                for (i = 0; i < 6; i = i + 1)
                                    acc[i] <= b_mem[i];
                            end
                        end else begin
                            ow <= ow + 5'd1;
                            for (i = 0; i < 6; i = i + 1)
                                acc[i] <= b_mem[i];
                        end
                    end else begin
                        k <= k + 5'd1;
                        for (i = 0; i < 6; i = i + 1)
                            acc[i] <= acc_next[i];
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
