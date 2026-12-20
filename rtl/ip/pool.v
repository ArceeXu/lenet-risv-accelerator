// CHW, 2x2 max, stride 2. pool2=0: 6x24x24; pool2=1: 16x8x8.
// The source RAM returns a signed byte one clock after rd_en.
module lenet_pool (
    input clk, input rst_n, input start, input pool2,
    output busy, output reg done,
    output rd_en, output [11:0] rd_addr, input signed [7:0] rd_data,
    output wr_en, output reg [9:0] wr_addr, output signed [7:0] wr_data
);
    localparam IDLE=0, FETCH=1, WRITEBACK=2;
    reg [1:0] state, tap;
    reg [11:0] base;
    reg [4:0] width;
    reg [3:0] column;
    reg [9:0] last_index;
    reg signed [7:0] maximum;

    assign busy = state != IDLE;
    assign rd_en = state == FETCH;
    assign rd_addr = base + (tap[1] ? width : 5'd0) + tap[0];
    assign wr_en = state == WRITEBACK;
    // 第五拍将第四项与前三项的最大值比较，直接写回。
    assign wr_data = rd_data > maximum ? rd_data : maximum;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            done <= 0;
            wr_addr <= 0;
            base <= 0;
            tap <= 0;
        end else begin
            done <= 0;
            case (state)
                IDLE: if (start) begin
                    width <= pool2 ? 8 : 24;
                    last_index <= pool2 ? 255 : 863;
                    base <= 0;
                    column <= 0;
                    tap <= 0;
                    wr_addr <= 0;
                    state <= FETCH;
                end
                FETCH: begin
                    // tap 表示正在请求的项。首拍无有效返回，第二拍用第一项初始化。
                    if (tap == 1)
                        maximum <= rd_data;
                    else if (tap > 1 && rd_data > maximum)
                        maximum <= rd_data;

                    if (tap == 3)
                        state <= WRITEBACK;
                    else
                        tap <= tap + 1'b1;
                end
                WRITEBACK: begin
                    tap <= 0;
                    if (wr_addr == last_index) begin
                        state <= IDLE;
                        done <= 1;
                    end else begin
                        state <= FETCH;
                        wr_addr <= wr_addr + 1'b1;
                        // 行末跳过窗口覆盖的第二行。
                        if (column == width[4:1] - 1'b1) begin
                            base <= base + width + 12'd2;
                            column <= 0;
                        end else begin
                            base <= base + 12'd2;
                            column <= column + 1'b1;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
