// AIRINK FINAL: 48 offset-binary descriptor bytes, 36 position + 12 geometry.
// Original four-lane L1 datapath unchanged; generated ROM/firmware count are model-specific.
module airink_soc(input wire clk,rst_n, input wire host_valid, input wire [31:0] host_word, input wire [15:0] host_index,host_mode,
 output reg result_valid, output reg [15:0] result_index,request_id, output reg [31:0] result_cycles,output reg result_mode,
 output wire cpu_halted,output wire [3:0] cpu_trap);
 `include "airink_count.vh"
 `include "airink_rom.vh"
 reg [31:0] query[0:11];
 reg [31:0] templates[0:N_TEMPLATES*12-1];
 initial $readmemh("rtl/template_mem.hex",templates);
 reg [11:0] mask;
 reg pending,mode;
 reg [31:0] cycles;
 reg [15:0] rom_ptr;
 reg [3:0] qidx,acc_idx;
 reg [15:0] acc_base;
 reg acc_busy,acc_done,acc_phase;
 reg [15:0] acc_sum;
 reg [31:0] rom_data;
 wire [15:0] rom_address=acc_busy ? acc_base+{12'd0,acc_idx}:rom_ptr;
 always @(posedge clk) rom_data<=templates[rom_address];
 function automatic [8:0] absdiff;
 input [7:0] a,b;
 begin absdiff=(a>=b)?({1'b0,a}-{1'b0,b}):({1'b0,b}-{1'b0,a});end
 endfunction
 wire [31:0] qw=query[acc_idx];
 wire [9:0] pair0={1'b0,absdiff(qw[7:0],rom_data[7:0])}+{1'b0,absdiff(qw[15:8],rom_data[15:8])};
 wire [9:0] pair1={1'b0,absdiff(qw[23:16],rom_data[23:16])}+{1'b0,absdiff(qw[31:24],rom_data[31:24])};
 wire [10:0] word_sum={1'b0,pair0}+{1'b0,pair1};
 wire [31:0] ia,da,dw; wire dv,we;wire [3:0] strb;reg [31:0] dr;
 wire fault=da[31:8]!=24'h100000 || da[1:0]!=0 || da[7:0]>36;
 wire wr=dv&&we&&!fault;
 rv32im_core cpu(.clk(clk),.rst_n(rst_n),.imem_addr(ia),.imem_rdata(airink_word(ia)),.imem_fault(ia>=AIRINK_BYTES),.dmem_valid(dv),.dmem_write(we),.dmem_addr(da),.dmem_wdata(dw),.dmem_wstrb(strb),.dmem_rdata(dr),.dmem_ready(dv),.dmem_fault(fault),.halted(cpu_halted),.trap_cause(cpu_trap),.retire(),.debug_pc());
 always @* begin
 dr=0;
 case(da[7:0])
 0:dr={31'd0,pending};4:dr={31'd0,mode};16:dr=query[qidx];20:dr=rom_data;28:dr={31'd0,acc_done};32:dr={16'd0,acc_sum};default:dr=0;
 endcase
 end
 integer j;
 always @(posedge clk or negedge rst_n) begin
 if(!rst_n) begin
 mask<=0;pending<=0;mode<=0;cycles<=0;result_valid<=0;result_index<=0;request_id<=0;result_cycles<=0;result_mode<=0;rom_ptr<=0;qidx<=0;acc_idx<=0;acc_base<=0;acc_busy<=0;acc_done<=0;acc_phase<=0;acc_sum<=0;
 for(j=0;j<12;j=j+1)query[j]<=0;
 end else begin
 if(pending)cycles<=cycles+1'b1;
 if(host_valid&&!pending)begin
 if(host_index<12)begin query[host_index]<=host_word;if(host_index==0)mask<=12'h001;else mask[host_index]<=1;result_valid<=0;end
 else if(host_index==12)begin
 if(mask==12'hfff)begin pending<=1;mode<=host_mode[0];request_id<=host_word[15:0];cycles<=0;result_valid<=0;end
 mask<=0;
 end
 end
 if(wr)case(da[7:0])
 8:rom_ptr<=dw[15:0];12:qidx<=dw[3:0];
 24:if(!acc_busy)begin acc_base<=(dw[15:0]<<3)+(dw[15:0]<<2);acc_idx<=0;acc_sum<=0;acc_done<=0;acc_busy<=1;acc_phase<=0;end
 36:begin result_index<=dw[15:0];result_cycles<=cycles+1'b1;result_mode<=mode;result_valid<=1;pending<=0;end
 default:begin end
 endcase
 if(acc_busy)begin
 if(!acc_phase)acc_phase<=1;
 else begin acc_sum<=acc_sum+word_sum;acc_phase<=0;
 if(acc_idx==11)begin acc_busy<=0;acc_done<=1;end else acc_idx<=acc_idx+1'b1;
 end
 end
 end
 end
endmodule
