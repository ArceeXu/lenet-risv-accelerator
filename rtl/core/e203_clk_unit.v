// Tang Mega 138K 31002, device B. The board supplies the 50 MHz system clock.
// Keep the original active-low reset and clock-ready interface.
module clk_unit (
    output reg clkout_rtc, input reset, input clkin,
    output clkout_system, output reg lock
);
    assign clkout_system = clkin;
    // 处理器为 25 MHz。相位累加器产生平均 65536 Hz 的翻转事件。
    reg [25:0] phase;
    reg rtc_level;
    always @(posedge clkin or negedge reset) begin
        if (!reset) begin
            phase <= 0;
            rtc_level <= 0;
        end else if (phase >= 26'd24934464) begin
            phase <= phase - 26'd24934464;
            rtc_level <= ~rtc_level;
        end else begin
            phase <= phase + 26'd65536;
        end
    end

    // 独立输出寄存器只驱动低频时钟。下降沿采样，和主时钟上升沿错开半拍。
    always @(negedge clkin or negedge reset) begin
        if (!reset)
            clkout_rtc <= 0;
        else
            clkout_rtc <= rtc_level;
    end

    // 主时钟域依据内部状态释放复位，此前低频时钟已在下降沿更新。
    always @(posedge clkin or negedge reset) begin
        if (!reset)
            lock <= 1'b0;
        else if (rtc_level)
            lock <= 1'b1;
    end
endmodule