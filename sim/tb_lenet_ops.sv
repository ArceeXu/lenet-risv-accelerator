// Run from sim/. Reference files use one hexadecimal element per line.
`timescale 1ns/1ps
module tb_lenet_ops;
    reg clk=0, rst_n=0, start=0;
    always #10 clk = ~clk;
    reg [2:0] op;
    wire busy, done, rd_en, wr_en;
    wire [11:0] rd_addr;
    wire [14:0] weight_addr;
    wire [6:0] param_addr;
    wire [11:0] wr_addr;
    wire signed [7:0] wr_data;
    reg signed [7:0] rd_data, weight_data;
    reg signed [31:0] bias, multiplier;
    reg [5:0] shift;
    reg signed [7:0] src[0:3455], expected[0:863], weights[0:30719];
    reg [31:0] biases[0:119], mults[0:119], shifts[0:119];
    integer sample, count, n_in, n_out;
    string folder;
    lenet_ops dut (.*);

    always @(posedge clk) begin
        if (rd_en) begin
            if (rd_addr >= n_in) $fatal(1,"input address %d",rd_addr);
            rd_data <= src[rd_addr];
            if (op >= 2) begin
                if (weight_addr >= n_in*n_out || param_addr >= n_out)
                    $fatal(1,"FC parameter address");
                weight_data <= weights[weight_addr];
                bias <= biases[param_addr];
                multiplier <= mults[param_addr];
                shift <= shifts[param_addr];
            end
        end
        if (wr_en) begin
            if (op < 2 && busy !== 1'b1)
                $fatal(1,"pool write without busy at output %0d",count);
            if (count >= n_out || wr_addr !== count[11:0] ||
                (^wr_data === 1'bx) || wr_data !== expected[count])
                $fatal(1,"sample=%0d op=%0d addr=%0d got=%0d expected[%0d]=%0d",
                       sample,op,wr_addr,wr_data,count,expected[count]);
            count = count + 1;
        end
    end

    task automatic run_layer;
        begin
            count = 0;
            start = 1;
            @(negedge clk);
            start = 0;
            while (!done) @(negedge clk);
            if (busy !== 1'b0 || count != n_out)
                $fatal(1,"op=%d wrote %d of %d",op,count,n_out);
            @(negedge clk);
            if (done !== 1'b0) $fatal(1,"op=%d done longer than one cycle",op);
        end
    endtask

    task automatic check_layer(input integer id, ni, no,
                               input string source_name, result_name, layer_name);
        string prefix;
        begin
            op = id;
            n_in = ni;
            n_out = no;
            $readmemh({folder,source_name,".mem"},src,0,ni-1);
            $readmemh({folder,result_name,".mem"},expected,0,no-1);
            if (id >= 2) begin
                prefix = {"../data/weights/int8/",layer_name};
                $readmemh({prefix,"_weight.mem"},weights,0,ni*no-1);
                $readmemh({prefix,"_bias.mem"},biases,0,no-1);
                $readmemh({prefix,"_multiplier.mem"},mults,0,no-1);
                $readmemh({prefix,"_shift.mem"},shifts,0,no-1);
            end
            run_layer();
        end
    endtask

    // 两种输入宽度均覆盖相邻窗口、换行、跨通道及最后一次写回。
    task automatic check_pool_edges(input integer id, width, channels);
        integer i, plane;
        begin
            op = id;
            plane = width * width;
            n_in = plane * channels;
            n_out = n_in / 4;
            for (i=0; i<n_in; i=i+1) src[i] = 8'sh80;
            for (i=0; i<n_out; i=i+1) expected[i] = 8'sh80;

            // 第一窗最大值在末项，紧随的全负窗口不能保留上一窗的 127。
            src[width+1] = 127;
            expected[0] = 127;
            src[2] = -8;
            src[3] = -5;
            src[width+2] = -7;
            src[width+3] = -3;
            expected[1] = -3;
            src[2*width+1] = -11;
            expected[width/2] = -11;
            src[plane-1] = 42;
            expected[plane/4-1] = 42;
            src[plane] = -17;
            expected[plane/4] = -17;
            src[n_in-1] = -1;
            expected[n_out-1] = -1;
            run_layer();
        end
    endtask

    initial begin
        #25000000;
        $fatal(1,"timeout");
    end
    initial begin
        if ($test$plusargs("wave")) begin
            $dumpfile("lenet_ops.vcd");
            $dumpvars(0,dut);
        end
        repeat (3) @(negedge clk);
        rst_n = 1;
        for (sample=0; sample<10; sample=sample+1) begin
            folder = $sformatf("../data/test_vectors/int8/sample_%04d/",sample);
            check_layer(0,3456,864,"relu1","pool1","");
            check_layer(1,1024,256,"relu2","pool2","");
            check_layer(2,256,120,"pool2","relu3","fc1");
            check_layer(3,120,84,"relu3","relu4","fc2");
            check_layer(4,84,10,"relu4","fc3","fc3");
        end
        check_pool_edges(0,24,6);
        check_pool_edges(1,8,16);
        $display("PASS: Pool1 and Pool2 signed edge cases");
        $display("PASS: 10 samples x 5 layers");
        $finish;
    end
endmodule
