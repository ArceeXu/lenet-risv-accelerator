// Tang Mega 138K 31002, Device B. UART0 on GPIO16 (RX) and GPIO17 (TX).
module lenet_31002 (
    input  wire sys_clk,
    input  wire sys_rst_n,
    input  wire rxp,
    output wire txp
);
    wire [31:0] gpio_out;
    wire [31:0] gpio_in = {15'h7fff, rxp, 16'hffff};
    assign txp = gpio_out[17];

    e203_soc_demo soc (
        .clk_in(sys_clk), .erstn(sys_rst_n),
        .gpio_in(gpio_in), .gpio_out(gpio_out),
        .tck(1'b0), .tms(1'b1), .tdi(1'b1), .tdo(),
        .qspi_in(4'hf), .qspi_out(), .qspi_sck(), .qspi_cs(),
        .dbgmode0_n(1'b1), .dbgmode1_n(1'b1), .dbgmode3_n(1'b1),
        .bootrom_n(1'b0), .aon_pmu_dwakeup_n(1'b1),
        .aon_pmu_padrst(), .aon_pmu_vddpaden()
    );
endmodule
