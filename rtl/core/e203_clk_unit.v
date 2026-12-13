// Tang Mega 138K 31002, device B. The board supplies the 50 MHz system clock.
// Keep the original active-low reset and clock-ready interface.
module clk_unit (
    output reg clkout_rtc, input reset, input clkin,
    output clkout_system, output lock
);
    assign clkout_system = clkin;
    assign lock = reset;

    // Toggle at 65536 Hz on average. The half-period is 762 or 763 clocks.
    reg [25:0] phase;
    always @(posedge clkin or negedge reset) begin
        if (!reset) begin
            phase <= 0;
            clkout_rtc <= 0;
        end else if (phase >= 26'd49934464) begin
            phase <= phase - 26'd49934464;
            clkout_rtc <= ~clkout_rtc;
        end else begin
            phase <= phase + 26'd65536;
        end
    end
endmodule