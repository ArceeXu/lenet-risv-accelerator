//============================================================================
// tb_conv1.v  --  conv1 自检测试台
//
// 作用：把输入/权重/偏置/参数灌进 DUT，启动，等 done，读回 3456 个输出，
//       和 Python 参考结果逐个比对，打印 PASS/FAIL，并把报告写进文件。
//
// 用法：
//   串行版： iverilog -o sim.vvp archive/conv1/conv1_serial.v archive/conv1/tb_conv1.v && vvp sim.vvp
//   并行版： iverilog -DUSE_PAR -o sim_par.vvp archive/conv1/conv1_par.v archive/conv1/tb_conv1.v && vvp sim_par.vvp
//
// 两个 DUT 的端口完全相同，所以同一个 testbench 可以测两个版本——这正是
// "接口先冻结" 的好处：换实现不用换测试。
//============================================================================
`timescale 1ns/1ps

module tb_conv1;

    reg clk = 0;
    always #5 clk = ~clk;          // 周期 10ns = 100MHz

    reg        rst_n   = 0;
    reg        start   = 0;
    reg        ld_we   = 0;
    reg [2:0]  ld_sel  = 0;
    reg [12:0] ld_addr = 0;
    reg [31:0] ld_data = 0;
    reg [11:0] rd_addr = 0;
    wire [7:0] rd_data;
    wire       done;

`ifdef USE_PAR
    conv1_par dut (
`else
    conv1_serial dut (
`endif
        .clk(clk), .rst_n(rst_n), .start(start), .done(done),
        .ld_we(ld_we), .ld_sel(ld_sel), .ld_addr(ld_addr), .ld_data(ld_data),
        .rd_addr(rd_addr), .rd_data(rd_data)
    );

    // ---------------- 测试向量 ----------------
    reg [7:0]  in_v  [0:783];
    reg [7:0]  w_v   [0:149];
    reg [31:0] b_v   [0:5];
    reg [31:0] m_v   [0:5];
    reg [31:0] s_v   [0:5];    // shift 在仓库 .mem 里是 8 位十六进制，用 32 位承接避免截断告警
    reg [7:0]  exp_v [0:3455];
    reg [7:0]  got_v [0:3455];

    integer i, errors, first_err, f;

    // ---------------- 周期计数器（这就是"硬件定时器"的证据）----------------
    integer cyc;
    reg     counting = 0;
    always @(posedge clk) begin
        if (start)        begin cyc <= 0;  counting <= 1; end
        else if (done)    begin            counting <= 0; end
        else if (counting) cyc <= cyc + 1;
    end

    // ---------------- 波形导出（编译时加 -DDUMP 才生成）----------------
`ifdef DUMP
    initial begin
        $dumpfile("conv1.vcd");
        $dumpvars(0, tb_conv1.dut);
    end
`endif

    // ---------------- 超时保护 ----------------
    initial begin
        #20000000;   // 20ms，远大于串行版需要的 0.87ms
        $display("[TIMEOUT] done 一直没有拉高，仿真中止");
        $finish;
    end

    // ---------------- 数据文件路径 ----------------
    // 默认读仓库里的真实数据（从仓库根目录运行仿真）
    // 加 -DUSE_SYNTH 则读 archive/conv1/gen_vectors.py 生成的合成数据
    // 运行时可用 +IN= +EXP= 覆盖，便于一次编译跑多张图
`ifdef USE_SYNTH
    `define P_IN  "archive/conv1/vectors/input.mem"
    `define P_W   "archive/conv1/vectors/conv1_weight.mem"
    `define P_B   "archive/conv1/vectors/conv1_bias.mem"
    `define P_M   "archive/conv1/vectors/conv1_multiplier.mem"
    `define P_S   "archive/conv1/vectors/conv1_shift.mem"
    `define P_EXP "archive/conv1/vectors/conv1_expected.mem"
`else
    `define P_IN  "data/test_vectors/int8/sample_0000/input.mem"
    `define P_W   "data/weights/int8/conv1_weight.mem"
    `define P_B   "data/weights/int8/conv1_bias.mem"
    `define P_M   "data/weights/int8/conv1_multiplier.mem"
    `define P_S   "data/weights/int8/conv1_shift.mem"
    `define P_EXP "data/test_vectors/int8/sample_0000/relu1.mem"
`endif

    reg [8*256-1:0] f_in, f_w, f_b, f_m, f_s, f_exp;

    // ---------------- 主流程 ----------------
    initial begin
        errors    = 0;
        first_err = -1;

        if (!$value$plusargs("IN=%s",  f_in))  f_in  = `P_IN;
        if (!$value$plusargs("W=%s",   f_w))   f_w   = `P_W;
        if (!$value$plusargs("B=%s",   f_b))   f_b   = `P_B;
        if (!$value$plusargs("M=%s",   f_m))   f_m   = `P_M;
        if (!$value$plusargs("S=%s",   f_s))   f_s   = `P_S;
        if (!$value$plusargs("EXP=%s", f_exp)) f_exp = `P_EXP;

        $readmemh(f_in,  in_v);
        $readmemh(f_w,   w_v);
        $readmemh(f_b,   b_v);
        $readmemh(f_m,   m_v);
        $readmemh(f_s,   s_v);
        $readmemh(f_exp, exp_v);

        // 复位
        rst_n = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        // ---- 灌数据 ----
        // 输入 784 个
        @(negedge clk); ld_we = 1; ld_sel = 3'd1;
        for (i = 0; i < 784; i = i + 1) begin
            ld_addr = i; ld_data = {24'd0, in_v[i]};
            @(negedge clk);
        end
        // 权重 150 个
        ld_sel = 3'd2;
        for (i = 0; i < 150; i = i + 1) begin
            ld_addr = i; ld_data = {24'd0, w_v[i]};
            @(negedge clk);
        end
        // 偏置 6 个
        ld_sel = 3'd3;
        for (i = 0; i < 6; i = i + 1) begin
            ld_addr = i; ld_data = b_v[i];
            @(negedge clk);
        end
        // multiplier 6 个
        ld_sel = 3'd4;
        for (i = 0; i < 6; i = i + 1) begin
            ld_addr = i; ld_data = m_v[i];
            @(negedge clk);
        end
        // shift 6 个
        ld_sel = 3'd5;
        for (i = 0; i < 6; i = i + 1) begin
            ld_addr = i; ld_data = s_v[i];
            @(negedge clk);
        end
        @(negedge clk); ld_we = 0;

        // ---- 启动 ----
        $display("开始计算 ...");
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
        wait (done);
        @(negedge clk);

        // ---- 读回结果 ----
        for (i = 0; i < 3456; i = i + 1) begin
            rd_addr = i;
            #1;
            got_v[i] = rd_data;
        end

        // ---- 比对 ----
        for (i = 0; i < 3456; i = i + 1) begin
            if (got_v[i] !== exp_v[i]) begin
                errors = errors + 1;
                if (errors <= 8)
                    $display("  [不一致] idx=%0d  ch=%0d h=%0d w=%0d  期望=%0d 实际=%0d",
                             i, i / 576, (i % 576) / 24, i % 24,
                             $signed(exp_v[i]), $signed(got_v[i]));
                if (first_err < 0) first_err = i;
            end
        end

        // ---- 报告 ----
        f = $fopen("results/conv1_sim.txt", "w");
        if (errors == 0) begin
            $display("[PASS] conv1: 3456/3456 一致, cycles=%0d", cyc);
            $fdisplay(f, "PASS");
            $fdisplay(f, "一致数 = 3456 / 3456");
        end else begin
            $display("[FAIL] conv1: %0d/3456 不一致, 第一个 idx=%0d, cycles=%0d",
                     errors, first_err, cyc);
            $fdisplay(f, "FAIL");
            $fdisplay(f, "不一致数 = %0d / 3456, 第一个 idx = %0d", errors, first_err);
        end
`ifdef USE_PAR
        $display("实现 = 6 路并行 (conv1_par)");
        $fdisplay(f, "实现 = 6 路并行 (conv1_par)");
`else
        $display("实现 = 串行 (conv1_serial)");
        $fdisplay(f, "实现 = 串行 (conv1_serial)");
`endif
        $display("计算周期数 = %0d", cyc);
        $fdisplay(f, "计算周期数 = %0d", cyc);
        $fclose(f);

        $finish;
    end

endmodule
