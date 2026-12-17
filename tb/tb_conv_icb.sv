`timescale 1ns/1ps
module tb;
    reg clk=0,rst_n=0,valid=0;
    always #10 clk=~clk;
    reg [11:0] addr;
    reg [31:0] data;
    wire ready,rsp,err;
    wire [31:0] rdata;
    lenet_icb_reg dut(clk,rst_n,valid,ready,addr,1'b0,data,4'hf,rsp,1'b1,rdata,err);
    task write(input [11:0] a,input [31:0] d);
        begin
            @(negedge clk);
            while(!ready) @(negedge clk);
            valid=1; addr=a; data=d;
            @(negedge clk); valid=0;
            if(!rsp || err) $fatal(1,"ICB write");
        end
    endtask
    reg [7:0] src[0:863],gold[0:3455];
    reg [31:0] sums[0:3455];
    reg [3455:0] seen;
    integer sample_id,l,i,n,cnt,idx;
    string dir;
    wire signed [31:0] sum=dut.ops.conv.acc[dut.ops.conv.lane];
    wire signed [15:0] product=dut.ops.conv.mac[0].product;
    always @(posedge clk) begin
        if(dut.ops.conv.state==5) begin
            idx=dut.ops.conv.lane*dut.ops.conv.area+dut.ops.conv.pos;
            if(sum!==sums[idx]) $fatal(1,"acc[%0d] %d vs %d",idx,sum,sums[idx]);
        end
        if(dut.wr_en) begin
            if(^dut.wr_addr===1'bx || dut.wr_addr>=n || seen[dut.wr_addr] ||
               dut.wr_data!==gold[dut.wr_addr]) $fatal(1,"write %d",dut.wr_addr);
            seen[dut.wr_addr]=1; cnt=cnt+1;
        end
    end
    initial #20000000 $fatal(1,"timeout");
    initial begin
        $dumpfile("../build/conv.vcd");
        $dumpvars(1,tb,dut,dut.ops.conv);
        #45 rst_n=1;
        for(sample_id=0;sample_id<10;sample_id++) begin
            dir=$sformatf("../data/test_vectors/int8/sample_%04d/",sample_id);
            for(l=1;l<=2;l++) begin
                n=l==1?3456:1024; cnt=0; seen=0;
                if(l==1) $readmemh({dir,"input.mem"},src,0,783);
                else $readmemh({dir,"pool1.mem"},src);
                $readmemh($sformatf("%sconv%0d_acc.mem",dir,l),sums,0,n-1);
                $readmemh($sformatf("%srelu%0d.mem",dir,l),gold,0,n-1);
                write(0,2); write(20,0);
                for(i=0;i<(l==1?784:864);i++) write(24,src[i]);
                write(12,l+4); write(0,1);
                wait(dut.done_latched); @(negedge clk);
                if(cnt!=n || dut.status!==2 || dut.cycle_count!==(l==1?20311:13281))
                    $fatal(1,"count=%d cycles=%d",cnt,dut.cycle_count);
                $display("PASS sample=%0d conv%0d acc+relu=%0d cycles=%0d",sample_id,l,n,dut.cycle_count);
            end
            if(sample_id==0) $dumpoff;
        end
        $finish;
    end
endmodule
