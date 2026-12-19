// Tang Mega 138K 31002, Device B. UART0 on GPIO16 (RX) and GPIO17 (TX).
module lenet_31002 (
    input  wire sys_clk,
    input  wire sys_rst_n,
    input  wire rxp,
    output wire txp
);
    // 保留 50 MHz 板载输入。二分频时钟在复位期间也持续运行。
    reg soc_clk = 1'b0;
    always @(posedge sys_clk) soc_clk <= ~soc_clk;

    // 配置后先运行低频时钟，再给 E203 一次复位脉冲，确保常开域看到复位边沿。
    // 第 16384 至 32767 拍复位，随后计数停止。按键松开后重复该过程。
    reg [1:0] reset_sync = 0;
    reg [15:0] reset_count = 0;
    always @(posedge soc_clk or negedge sys_rst_n) begin
        if (!sys_rst_n)
            reset_sync <= 0;
        else
            reset_sync <= {reset_sync[0], 1'b1};
    end
    always @(posedge soc_clk) begin
        if (!reset_sync[1])
            reset_count <= 0;
        else if (!reset_count[15])
            reset_count <= reset_count + 1'b1;
    end
    wire soc_reset_n = reset_sync[1] && !reset_count[14];

    wire [31:0] gpio_out;
    wire [31:0] gpio_in = {15'h7fff, rxp, 16'hffff};
    assign txp = !reset_count[15] || gpio_out[17];

    e203_soc_demo soc (
        .clk_in(soc_clk), .erstn(soc_reset_n),
        .gpio_in(gpio_in), .gpio_out(gpio_out),
        .tck(1'b0), .tms(1'b1), .tdi(1'b1), .tdo(),
        .qspi_in(4'hf), .qspi_out(), .qspi_sck(), .qspi_cs(),
        .dbgmode0_n(1'b1), .dbgmode1_n(1'b1), .dbgmode3_n(1'b1),
        .bootrom_n(1'b0), .aon_pmu_dwakeup_n(1'b1),
        .aon_pmu_padrst(), .aon_pmu_vddpaden()
    );
endmodule
