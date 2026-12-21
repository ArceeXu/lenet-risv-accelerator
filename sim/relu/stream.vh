    // 仅用于独立测速。对片内存储器连续发出 1024 次读请求。
    localparam COUNT = 1024;
    reg running, finished, valid;
    reg [11:0] reads, writes;
    assign busy = running;
    assign done = finished;
    assign rd_en = running && reads < COUNT;
    assign rd_addr = reads;
    assign wr_addr = writes;
    assign weight_addr = 0;
    assign param_addr = 0;
    lenet_activation activation (
        .clk(clk), .rst_n(rst_n), .in_valid(valid),
        .accumulator({{24{rd_data[7]}},rd_data}),
        .multiplier(32'sd1), .shift(6'd0), .relu(1'b1),
        .out_valid(wr_en), .value(wr_data)
    );
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            running <= 0;
            finished <= 0;
            valid <= 0;
            reads <= 0;
            writes <= 0;
        end else begin
            finished <= 0;
            valid <= rd_en;
            if (start && !running) begin
                running <= 1;
                reads <= 0;
                writes <= 0;
            end
            if (rd_en) reads <= reads + 1'b1;
            if (wr_en) begin
                writes <= writes + 1'b1;
                if (writes == COUNT-1) begin
                    running <= 0;
                    finished <= 1;
                end
            end
        end
    end
endmodule
