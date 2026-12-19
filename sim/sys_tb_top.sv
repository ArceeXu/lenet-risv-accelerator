
`timescale 1ns/1ns
`define USING_IVERILOG

module sys_tb_top();

  // 直接驱动二分频后的处理器时钟，板级分频与上电复位由 bench_top 验证。
  localparam integer CLK_PERIOD_NS = 40;
  reg clk = 0;
  reg rst_n;
  // GPIO16 为串口接收端，空闲时保持高电平。GPIO17 为串口发送端。
  reg [31:0] gpio_in = 32'hffff_ffff;
  wire [31:0] gpio_out;
  wire uart_tx = gpio_out[17];
  wire soc_reset_n = uut.reset_n;
  wire rtc_clk = uut.lfextclk;

  `define MAIN uut.e203_soc_ins.u_e203_subsys_top.u_e203_subsys_main
  `define REG_PORT `MAIN.u_e203_subsys_perips.u_lenet_icb_reg
  wire [31:0] mtime_low = `MAIN.u_e203_subsys_clint.u_sirv_clint_top.u_sirv_clint.time_0;
  wire [31:0] cmd_addr = `MAIN.u_e203_subsys_perips.qspi0_icb_cmd_addr;
  `include "check_layers.svh"
  `include "check_full.svh"
  `include "check_boot_icb.svh"

`ifdef USING_IVERILOG
  initial begin
    $dumpfile("waveout.vcd");
    $dumpvars(0, clk, rst_n, soc_reset_n, rtc_clk, mtime_low, gpio_out, uart_tx, cmd_addr);
    $dumpvars(1, `REG_PORT);
  end
 `endif

`ifdef USING_VCS
  initial begin
    $fsdbDumpfile("test.fsdb");
    $fsdbDumpvars;
  end
`endif

  initial begin
    if ($test$plusargs("check")) begin
      if ($test$plusargs("full")) #18ms; else if ($test$plusargs("layers")) #12ms; else #5ms;
      $fatal(1, "Timeout waiting for E203 checks");
    end
    #80ms;
    $finish;
  end

  initial begin

    rst_n      <=0;
    #320us rst_n <=1;
  end

  always #(CLK_PERIOD_NS / 2) clk = ~clk;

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

  `undef REG_PORT
  `undef MAIN
endmodule
