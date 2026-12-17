// 第 5 路负责高位地址译码。本模块管理页内寄存器、存储端口和单层启动。
module lenet_icb_reg (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        cmd_valid,
    output wire        cmd_ready,
    input  wire [11:0] cmd_addr,
    input  wire        cmd_read,
    input  wire [31:0] cmd_wdata,
    input  wire [3:0]  cmd_wmask,
    output reg         rsp_valid,
    input  wire        rsp_ready,
    output reg  [31:0] rsp_rdata,
    output reg         rsp_err
);
    localparam [11:0] CONTROL = 12'h000, SCRATCH = 12'h004, STATUS = 12'h008,
                      OP = 12'h00c, BANK = 12'h010, DATA_ADDR = 12'h014,
                      DATA_WRITE = 12'h018, DATA_READ = 12'h01c, CYCLES = 12'h020;
    localparam [11:0] BANK_SIZE = 12'd3456;

    reg [31:0] scratch, cycle_count;
    reg [2:0] op;
    reg bank;
    reg [11:0] data_addr;
    reg done_latched, error_latched, read_pending;
    wire busy, done;
    wire active = busy || done; // 包括完成脉冲转入锁存器的这一拍。
    wire [31:0] status = {29'b0, error_latched, done_latched, active};

    // 未取走的响应和同步读等待期间都不接受新命令。
    assign cmd_ready = rst_n && !rsp_valid && !read_pending;
    wire accept = cmd_valid && cmd_ready;
    wire write_ok = accept && !cmd_read && cmd_wmask == 4'hf;
    wire start = write_ok && cmd_addr == CONTROL && cmd_wdata == 1 &&
                 !active && !error_latched;
    wire data_ok = !active && data_addr < BANK_SIZE;
    wire host_read = accept && cmd_read && cmd_addr == DATA_READ && data_ok;
    wire host_write = write_ok && cmd_addr == DATA_WRITE && data_ok;

    // 空闲时处理器访问选中的区。运算时从该区取输入，向另一区写结果。
    wire rd_en, wr_en;
    wire [11:0] rd_addr;
    wire [11:0] wr_addr;
    wire signed [7:0] rd_data, wr_data, weight_data;
    wire [14:0] weight_addr;
    wire [6:0] param_addr;
    wire signed [31:0] bias, multiplier;
    wire [5:0] shift;
    wire ram_wr_en = wr_en || host_write;
    wire ram_wr_bank = wr_en ? !bank : bank;
    wire [11:0] ram_wr_addr = wr_en ? wr_addr : data_addr;
    wire [7:0] ram_wr_data = wr_en ? wr_data : cmd_wdata[7:0];

    feature_ram features (
        .clk(clk), .rd_en(rd_en || host_read), .rd_bank(bank),
        .rd_addr(rd_en ? rd_addr : data_addr), .rd_data(rd_data),
        .wr_en(ram_wr_en), .wr_bank(ram_wr_bank),
        .wr_addr(ram_wr_addr), .wr_data(ram_wr_data)
    );

    weight_rom weights (
        .clk(clk), .rd_en(rd_en && op >= 2), .layer(op >= 5 ? op - 3'd5 : op),
        .weight_addr(weight_addr), .param_addr(param_addr), .weight(weight_data),
        .bias(bias), .multiplier(multiplier), .shift(shift)
    );

    lenet_ops ops (
        .clk(clk), .rst_n(rst_n), .start(start), .op(op), .busy(busy), .done(done),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data),
        .weight_addr(weight_addr), .param_addr(param_addr), .weight_data(weight_data),
        .bias(bias), .multiplier(multiplier), .shift(shift),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            scratch <= 0;
            cycle_count <= 0;
            op <= 0;
            bank <= 0;
            data_addr <= 0;
            done_latched <= 0;
            error_latched <= 0;
            read_pending <= 0;
            rsp_valid <= 0;
            rsp_rdata <= 0;
            rsp_err <= 0;
        end else begin
            if (busy)
                cycle_count <= cycle_count + 1'b1;
            if (done)
                done_latched <= 1;

            if (read_pending) begin
                // RAM 在上一拍接收地址，本拍锁存符号扩展后的数据。
                read_pending <= 0;
                rsp_valid <= 1;
                rsp_rdata <= {{24{rd_data[7]}}, rd_data};
            end else if (rsp_valid && rsp_ready) begin
                rsp_valid <= 0;
            end else if (accept) begin
                rsp_valid <= !host_read;
                read_pending <= host_read;
                rsp_rdata <= 0;
                rsp_err <= 0;
                // 地址只在成功的命令接收沿增加一次，末尾停在越界标记。
                if (host_read || host_write)
                    data_addr <= data_addr + 1'b1;

                if (cmd_read) begin
                    case (cmd_addr)
                        SCRATCH:   rsp_rdata <= scratch;
                        STATUS:    rsp_rdata <= status;
                        OP:        rsp_rdata <= {29'b0, op};
                        BANK:      rsp_rdata <= {31'b0, bank};
                        DATA_ADDR: rsp_rdata <= {20'b0, data_addr};
                        DATA_READ: if (!data_ok) error_latched <= 1;
                        CYCLES:    rsp_rdata <= cycle_count;
                        default:   rsp_err <= 1;
                    endcase
                end else if (!write_ok) begin
                    rsp_err <= 1;
                end else begin
                    // 总线格式错误返回 rsp_err。运行期操作错误由固件读取状态处理。
                    case (cmd_addr)
                        SCRATCH: scratch <= cmd_wdata;
                        CONTROL: begin
                            if (start) begin
                                done_latched <= 0;
                                cycle_count <= 0;
                            end else if (!active && cmd_wdata == 2) begin
                                done_latched <= 0;
                                error_latched <= 0;
                            end else error_latched <= 1;
                        end
                        OP: if (!active && cmd_wdata <= 6) op <= cmd_wdata[2:0];
                            else error_latched <= 1;
                        BANK: if (!active && cmd_wdata <= 1) bank <= cmd_wdata[0];
                              else error_latched <= 1;
                        DATA_ADDR: if (!active && cmd_wdata < BANK_SIZE)
                                       data_addr <= cmd_wdata[11:0];
                                   else error_latched <= 1;
                        DATA_WRITE: if (!data_ok) error_latched <= 1;
                        default: rsp_err <= 1;
                    endcase
                end
            end
        end
    end
endmodule
