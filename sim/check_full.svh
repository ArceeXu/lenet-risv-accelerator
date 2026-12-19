// 完整网络的输入来自固件。只在总线接收命令和响应时检查实际传输的字节。
reg [7:0] image_ref [0:783], score_ref [0:9];
integer full_commands = 0, full_responses = 0, image_count = 0, score_count = 0;
reg reading_score = 0;
initial if ($test$plusargs("full")) begin
    $readmemh("../data/test_vectors/int8/sample_0000/input.mem", image_ref);
    $readmemh("../data/test_vectors/int8/sample_0000/fc3.mem", score_ref);
end

always @(posedge clk) if ($test$plusargs("full") && soc_reset_n) begin
    if (`REG_PORT.accept) begin
        if (full_commands != full_responses || cmd_addr[31:12] !== 20'h10014)
            $fatal(1, "Invalid ICB command");
        full_commands = full_commands + 1;
        reading_score = `REG_PORT.host_read;
        if (`REG_PORT.host_write) begin
            if (image_count >= 784 || `REG_PORT.bank !== 0 ||
                `REG_PORT.data_addr !== image_count ||
                `REG_PORT.cmd_wdata[7:0] !== image_ref[image_count])
                $fatal(1, "Invalid upload at %0d", image_count);
            image_count = image_count + 1;
        end
        if (reading_score && (score_count >= 10 || `REG_PORT.bank !== 1 ||
                              `REG_PORT.data_addr !== score_count))
            $fatal(1, "Wrong score address");
    end
    if (`REG_PORT.rsp_valid && `REG_PORT.rsp_ready) begin
        if (full_responses >= full_commands || `REG_PORT.rsp_err !== 0)
            $fatal(1, "Invalid ICB response");
        full_responses = full_responses + 1;
        if (reading_score) begin
            if (^score_ref[score_count] === 1'bx ||
                `REG_PORT.rsp_rdata !== {{24{score_ref[score_count][7]}}, score_ref[score_count]})
                $fatal(1, "Mismatch at score %0d", score_count);
            score_count = score_count + 1;
        end
    end
    if (`REG_PORT.error_latched !== 0)
        $fatal(1, "Unexpected accelerator error");
end
