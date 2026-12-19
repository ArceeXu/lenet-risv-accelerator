create_clock -name sys_clk -period 20.000 -waveform {0 10.000} [get_ports {sys_clk}]
create_clock -name soc_clk -period 40.000 -waveform {0 20.000} [get_nets {soc_clk}]
create_clock -name rtc_clk -period 30480.000 -waveform {20.000 15260.000} [get_pins {soc/clk_unit/clkout_rtc_s0/Q}]
