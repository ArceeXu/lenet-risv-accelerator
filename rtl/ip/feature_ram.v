// Two 3456-byte feature banks. Synchronous read, one-cycle latency.
// Same-bank same-address simultaneous read/write has unspecified read data.
module feature_ram (
    input wire clk,
    input wire rd_en, input wire rd_bank, input wire [11:0] rd_addr,
    output wire signed [7:0] rd_data,
    input wire wr_en, input wire wr_bank, input wire [11:0] wr_addr,
    input wire signed [7:0] wr_data
);
    reg signed [7:0] bank0 [0:3455];
    reg signed [7:0] bank1 [0:3455];
    reg signed [7:0] data0, data1;
    reg selected_bank;
    always @(posedge clk) begin
        if (wr_en && !wr_bank) bank0[wr_addr] <= wr_data;
        if (wr_en && wr_bank)  bank1[wr_addr] <= wr_data;
        if (rd_en) begin
            if (!rd_bank) data0 <= bank0[rd_addr];
            if (rd_bank)  data1 <= bank1[rd_addr];
            selected_bank <= rd_bank;
        end
    end
    assign rd_data = selected_bank ? data1 : data0;
endmodule
