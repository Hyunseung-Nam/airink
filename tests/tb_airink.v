`timescale 1ns/1ps
module tb_airink;
 reg clk; always #10 clk=~clk;
 reg rst_n,valid; reg [31:0] data; reg [15:0] idx,mode;
 wire done,rm,halted;wire [15:0] winner,req;wire [31:0] cycles;wire [3:0] trap;
 reg [31:0] q[0:11];integer i;reg [31:0] scalar_cycles;
 airink_soc dut(.clk(clk),.rst_n(rst_n),.host_valid(valid),.host_word(data),.host_index(idx),.host_mode(mode),.result_valid(done),.result_index(winner),.request_id(req),.result_cycles(cycles),.result_mode(rm),.cpu_halted(halted),.cpu_trap(trap));
 task send;
 input [15:0] k;
 input [31:0] v;
 input [15:0] m;
 begin @(negedge clk);idx=k;data=v;mode=m;valid=1;@(negedge clk);valid=0;end
 endtask
 task request;
 input [15:0] m;
 begin for(i=0;i<12;i=i+1)send(i,q[i],0);send(12,m+1,m);wait(done);#1;
 if(halted||trap||winner!==16'd3||rm!==m[0]) begin
 $display("FAIL: Mismatch winner=%d trap=%d",winner,trap); $finish; end
 $display("mode=%d winner=%d cycles=%d",m,winner,cycles);
 end endtask
 initial begin
 clk=0; rst_n=0; valid=0; data=0; idx=0; mode=0;
 q[0]=32'h89898080;
 q[1]=32'h89aa8d93;
 q[2]=32'h88d38cc1;
 q[3]=32'h89ab86c2;
 q[4]=32'h8a7e8794;
 q[5]=32'h95a99392;
 q[6]=32'h92c897c0;
 q[7]=32'h87cb8fdf;
 q[8]=32'h8a9d8ab4;
 q[9]=32'hce188ea7;
 q[10]=32'h9bfc01ff;
 q[11]=32'h3bb87701;
 repeat(4)@(negedge clk);rst_n=1;request(0);scalar_cycles=cycles;request(1);
 if(cycles>=scalar_cycles) begin $display("FAIL: No speedup"); $finish; end
 $display("PASS");$finish;
 end
 initial begin #20000000;$display("FAIL: Timeout"); $finish;end
endmodule
