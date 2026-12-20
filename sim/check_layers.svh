// 仅旁观 E203 的总线和存储端口，不向被测系统注入输入或中间结果。
reg [7:0] relu4 [0:83], relu2 [0:1023], pool2 [0:255];
reg [7:0] relu3 [0:119], fc3 [0:9];
integer op_order [0:4], lengths [0:4], clocks [0:4];
integer layer = 0, outputs = 0, uploads = 0, downloads = 0, timings = 0;
integer requests = 0, replies = 0;
reg running = 0, check_data = 0, score_read = 0;
reg [31:0] expected_reply;
reg [7:0] reference_byte;
time launch_time;
initial if ($test$plusargs("layers")) begin
    $readmemh("../data/test_vectors/int8/sample_0000/relu2.mem", relu2);
    $readmemh("../data/test_vectors/int8/sample_0000/pool2.mem", pool2);
    $readmemh("../data/test_vectors/int8/sample_0000/relu3.mem", relu3);
    $readmemh("../data/test_vectors/int8/sample_0000/relu4.mem", relu4);
    $readmemh("../data/test_vectors/int8/sample_0000/fc3.mem", fc3);
    op_order[0] = 4; op_order[1] = 1; op_order[2] = 2; op_order[3] = 3; op_order[4] = 4;
    lengths[0] = 10; lengths[1] = 256; lengths[2] = 120; lengths[3] = 84; lengths[4] = 10;
    clocks[0] = 1720; clocks[1] = 1280; clocks[2] = 61920; clocks[3] = 20496; clocks[4] = 1720;
end

always @(posedge clk) if ($test$plusargs("layers") && soc_reset_n) begin
    if (`REG_PORT.accept) begin
        if (requests != replies || cmd_addr[31:12] !== 20'h10014)
            $fatal(1, "ICB ordering or address error");
        requests = requests + 1;
        check_data = 0;
        score_read = 0;
        if (`REG_PORT.host_read) begin
            // 先读回 84 个输入，再分别从区 1 和区 0 读取十个分数。
            if (downloads < 84) begin
                if (layer != 0 || `REG_PORT.bank !== 0 || `REG_PORT.data_addr !== downloads)
                    $fatal(1, "Bad input readback address");
                reference_byte = relu4[downloads];
            end else begin
                if (downloads >= 104 || layer != (downloads < 94 ? 1 : 5) ||
                    `REG_PORT.bank !== (downloads < 94) ||
                    `REG_PORT.data_addr !== (downloads - 84) % 10)
                    $fatal(1, "Bad score read address");
                score_read = 1;
                reference_byte = fc3[(downloads - 84) % 10];
            end
            expected_reply = {{24{reference_byte[7]}}, reference_byte};
            check_data = 1;
            downloads = downloads + 1;
        end
        if (`REG_PORT.cmd_read && `REG_PORT.cmd_addr == 12'h020) begin
            if (timings >= 5 || layer != timings + 1) $fatal(1, "Unexpected cycle read");
            expected_reply = clocks[timings];
            check_data = 1;
            timings = timings + 1;
        end
    end
    if (`REG_PORT.rsp_valid && `REG_PORT.rsp_ready) begin
        if (replies >= requests || `REG_PORT.rsp_err !== 0 ||
            (check_data && (`REG_PORT.rsp_rdata !== expected_reply || ^expected_reply === 1'bx)))
            $fatal(1, "ICB response %0d got %h expected %h", replies, `REG_PORT.rsp_rdata, expected_reply);
        if (score_read)
            $display("Score bank=%0d index=%0d value=%0d", `REG_PORT.bank, (downloads-85)%10, $signed(`REG_PORT.rsp_rdata));
        replies = replies + 1;
    end
    if (`REG_PORT.error_latched !== 0) $fatal(1, "Unexpected peripheral error");
    if (`REG_PORT.start) begin
        if (running || layer >= 5 || timings != layer ||
            uploads != (layer == 0 ? 84 : 1108) || downloads != (layer == 0 ? 84 : 94))
            $fatal(1, "Bad launch sequence at layer %0d", layer);
        running = 1;
        outputs = 0;
        launch_time = $time;
    end
    if (running && (`REG_PORT.op !== op_order[layer] ||
                    `REG_PORT.bank !== (layer == 2 || layer == 4)))
        $fatal(1, "Operation or source bank mismatch");
    if (`REG_PORT.ram_wr_en) begin
        if (running) begin
            case (layer)
                1: reference_byte = pool2[outputs];
                2: reference_byte = relu3[outputs];
                3: reference_byte = relu4[outputs];
                default: reference_byte = fc3[outputs];
            endcase
            if (outputs >= lengths[layer] || `REG_PORT.wr_en !== 1 ||
                `REG_PORT.ram_wr_bank !== !`REG_PORT.bank || `REG_PORT.ram_wr_addr !== outputs)
                $fatal(1, "Bad output address at layer %0d index %0d", layer, outputs);
            outputs = outputs + 1;
        end else begin
            if (layer != (uploads < 84 ? 0 : 1) || uploads >= 1108 ||
                `REG_PORT.ram_wr_bank !== 0 || `REG_PORT.ram_wr_addr !== (uploads < 84 ? uploads : uploads-84))
                $fatal(1, "Unexpected host write %0d", uploads);
            reference_byte = uploads < 84 ? relu4[uploads] : relu2[uploads-84];
            uploads = uploads + 1;
        end
        if (^reference_byte === 1'bx || `REG_PORT.ram_wr_data !== reference_byte)
            $fatal(1, "RAM layer %0d index %0d got %h expected %h",
                   layer, `REG_PORT.ram_wr_addr, `REG_PORT.ram_wr_data, reference_byte);
    end
    if (`REG_PORT.done) begin
        if (!running || outputs != lengths[layer] || `REG_PORT.cycle_count !== clocks[layer] ||
            $time - launch_time != (clocks[layer] + 1) * CLK_PERIOD_NS)
            $fatal(1, "Unexpected completion layer=%0d writes=%0d cycles=%0d", layer, outputs, `REG_PORT.cycle_count);
        $display("Layer %0d op=%0d bank=%b->%b writes=%0d cycles=%0d start_ns=%0t",
                 layer, `REG_PORT.op, `REG_PORT.bank, !`REG_PORT.bank, outputs, `REG_PORT.cycle_count, launch_time);
        running = 0;
        layer = layer + 1;
    end
end
