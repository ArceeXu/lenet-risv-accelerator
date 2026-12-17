module bench_top(input clk, input rst_n, output tx);
    wire [31:0] gpio_out;
    wire [31:0] gpio_in = 32'hffff_ffff;
    assign tx = gpio_out[17];
    e203_soc_demo uut (
        .clk_in              (clk),

        .tck                 (1'b0),
        .tms                 (1'b1),
        .tdi                 (1'b1),
        .tdo                 (),

        .gpio_in             (gpio_in),
        .gpio_out            (gpio_out),
        .qspi_in             (4'hf),
        .qspi_out            (),
        .qspi_sck            (),
        .qspi_cs             (),

        .erstn               (rst_n),

        .dbgmode0_n          (1'b1),
        .dbgmode1_n          (1'b1),
        .dbgmode3_n          (1'b1),

        .bootrom_n           (1'b0),

        .aon_pmu_dwakeup_n   (1'b1),
        .aon_pmu_padrst      (),
        .aon_pmu_vddpaden    ()
    );
endmodule
