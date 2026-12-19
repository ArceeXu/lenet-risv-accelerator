// +check 时核对一次读复位值和两次写后读。处理器写命令也必须收到响应。
integer commands = 0;
integer responses = 0;
reg [31:0] expected_data;
always @(posedge clk) begin
    if ($test$plusargs("check") && soc_reset_n) begin
        if ((commands < 5 || !($test$plusargs("layers") || $test$plusargs("full"))) && `REG_PORT.cmd_valid && `REG_PORT.cmd_ready) begin
            if (commands != responses || commands >= 5 ||
                cmd_addr !== 32'h10014004 || `REG_PORT.cmd_read !== !commands[0])
                $fatal(1, "Unexpected command %0d at %h", commands, cmd_addr);
            case (commands)
                0: expected_data = 0;
                1, 2: expected_data = 32'h12345678;
                3, 4: expected_data = 32'ha5c35a3c;
            endcase
            if (commands[0] && (`REG_PORT.cmd_wmask !== 4'hf ||
                                `REG_PORT.cmd_wdata !== expected_data))
                $fatal(1, "Unexpected write data or mask");
            $display("ICB cmd %0d t=%0t read=%b addr=%h wdata=%h mask=%h",
                     commands, $time, `REG_PORT.cmd_read, cmd_addr,
                     `REG_PORT.cmd_wdata, `REG_PORT.cmd_wmask);
            commands = commands + 1;
        end
        if ((responses < 5 || !($test$plusargs("layers") || $test$plusargs("full"))) && `REG_PORT.rsp_valid && `REG_PORT.rsp_ready) begin
            if (responses >= commands || `REG_PORT.rsp_err !== 1'b0 ||
                (!responses[0] && `REG_PORT.rsp_rdata !== expected_data))
                $fatal(1, "Unexpected response %0d data=%h", responses, `REG_PORT.rsp_rdata);
            $display("ICB rsp %0d t=%0t rdata=%h", responses, $time, `REG_PORT.rsp_rdata);
            responses = responses + 1;
        end
    end
end

// 从引脚采样 115200 波特、8 个数据位、无校验、1 个停止位。低位先发。
localparam integer BIT_NS = 8681;
string expected_uart;
reg [7:0] rx_byte;
integer pos, bit_index;
initial if ($test$plusargs("check")) begin
    expected_uart = {"LENET_BOOT_01", 8'h0a, 8'h0d, "ICB_PASS", 8'h0a, 8'h0d};
    if ($test$plusargs("layers"))
        expected_uart = {expected_uart, "FC3=7", 8'h0a, 8'h0d, "CHAIN=7", 8'h0a, 8'h0d};
    if ($test$plusargs("full")) expected_uart = {expected_uart,"FULL=7",8'h0a,8'h0d};
    wait (soc_reset_n === 1'b1);
    wait (uart_tx === 1'b1);
    for (pos = 0; pos < expected_uart.len(); pos = pos + 1) begin
        @(negedge uart_tx);
        #(BIT_NS/2);
        if (uart_tx !== 0) $fatal(1, "Invalid start bit");
        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            #(BIT_NS);
            rx_byte[bit_index] = uart_tx;
        end
        #(BIT_NS);
        if (uart_tx !== 1 || rx_byte !== expected_uart[pos])
            $fatal(1, "UART byte %0d got %h expected %h", pos, rx_byte, expected_uart[pos]);
        if (pos == 14) $display("UART decoded LENET_BOOT_01");
    end
    if (commands != 5 || responses != 5 || (^mtime_low === 1'bx) || mtime_low == 0)
        $fatal(1, "Check transactions and timer");
    if ($test$plusargs("full")) begin
        if (full_commands != full_responses || image_count != 784 || score_count != 10 ||
            `REG_PORT.status !== 0)
            $fatal(1, "Incomplete network transfer");
        $display("PASS: FULL=7 commands=%0d responses=%0d inputs=%0d scores=%0d",
                 full_commands, full_responses, image_count, score_count);
    end else if ($test$plusargs("layers")) begin
        if (layer != 5 || running || timings != 5 || downloads != 104 ||
            uploads != 1108 || requests != replies || `REG_PORT.status !== 0)
            $fatal(1, "Incomplete layer sequence");
        $display("PASS: FC3 and Pool2-FC1-FC2-FC3 UART=7,7 commands=%0d responses=%0d", requests, replies);
    end else
        $display("PASS: LENET_BOOT_01 ICB_PASS commands=%0d responses=%0d mtime=%0d",
             commands, responses, mtime_low);
    $finish;
end
