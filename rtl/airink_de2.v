// AIRINK DE2 top-level. Legacy unused board pins are reserved and kept at zero.
module airink_de2 #(parameter integer CLK_HZ=50000000,PC_BAUD=115200,HUSKY_BAUD=9600, HUSKY_POLL_MS=100)(
 input wire CLOCK_50,reset_n,husky_rx,pc_rx,reserved_switch,
 output wire husky_tx,pc_tx,reserved_output_0,reserved_output_1,
 output wire heartbeat,hand_present,result_ready_led,reserved_led,cpu_halted,packet_error,
 output reg camera_activity, camera_byte_seen,
 output wire camera_timeout, camera_error, host_error
);
 reg [1:0] reset_pipe,enable_pipe;
 always @(posedge CLOCK_50 or negedge reset_n) begin
  if(!reset_n) begin reset_pipe<=0;enable_pipe<=0;end
  else begin reset_pipe<={reset_pipe[0],1'b1};enable_pipe<={enable_pipe[0],reserved_switch};end
 end
 wire rst_n=reset_pipe[1];
 reg [31:0] time_ms,ms_count;
 always @(posedge CLOCK_50 or negedge rst_n) begin
  if(!rst_n) begin time_ms<=0;ms_count<=0;end
  else if(ms_count==CLK_HZ/1000-1) begin ms_count<=0;time_ms<=time_ms+1'b1;end
  else ms_count<=ms_count+1'b1;
 end
 assign heartbeat=time_ms[9];
 wire [7:0] hbyte,htxbyte;
 wire hv,herr,htv,hready,hvalid,hpresent;
 wire [15:0] hx,hy;
 wire [31:0] hchecksum,hformat,htimeout;
 uart_rx #(.CLK_HZ(CLK_HZ),.BAUD(HUSKY_BAUD)) hrx(.clk(CLOCK_50),.rst_n(rst_n),.rx_i(husky_rx),.data_o(hbyte),.valid_o(hv),.framing_error_o(herr));
 uart_tx #(.CLK_HZ(CLK_HZ),.BAUD(HUSKY_BAUD)) htx(.clk(CLOCK_50),.rst_n(rst_n),.data_i(htxbyte),.valid_i(htv),.ready_o(hready),.tx_o(husky_tx));
 huskylens_bridge #(.CLK_HZ(CLK_HZ),.POLL_MS(HUSKY_POLL_MS),.TARGET_ID(1)) husky(
  .clk(CLOCK_50),.rst_n(rst_n),.time_ms_i(time_ms),.rx_byte_i(hbyte),.rx_valid_i(hv),.rx_framing_error_i(herr),
  .tx_byte_o(htxbyte),.tx_valid_o(htv),.tx_ready_i(hready),.sample_valid_o(hvalid),.sample_ready_i(1'b1),
  .sample_present_o(hpresent),.sample_x_o(hx),.sample_y_o(hy),.sample_width_o(),.sample_height_o(),
  .sample_id_o(),.sample_camera_frame_o(),.sample_time_ms_o(),.sample_sequence_o(),.sample_flags_o(),
  .checksum_errors_o(hchecksum),.format_errors_o(hformat),.response_timeouts_o(htimeout),.duplicate_frames_o(),.dropped_samples_o());
 // Diagnostic LEDs: latch raw RX activity and successfully decoded UART bytes.
 reg camera_meta,camera_sync;
 always @(posedge CLOCK_50 or negedge rst_n) begin
  if(!rst_n) begin camera_meta<=1;camera_sync<=1;camera_activity<=0;camera_byte_seen<=0;end
  else begin
   camera_meta<=husky_rx;camera_sync<=camera_meta;
   if(!camera_sync) camera_activity<=1;
   if(hv) camera_byte_seen<=1;
  end
 end
 assign camera_timeout=|htimeout;
 assign camera_error=(|hchecksum)||(|hformat);
 reg hseen,hfound,hand_event;reg [31:0] last_hand;
 reg [15:0] hand_x,hand_y;
 always @(posedge CLOCK_50 or negedge rst_n) begin
  if(!rst_n) begin hseen<=0;hfound<=0;hand_event<=0;last_hand<=0;hand_x<=0;hand_y<=0;end
  else begin
   hand_event<=hvalid;
   if(hvalid) begin hseen<=1;hfound<=hpresent;last_hand<=time_ms;hand_x<=hx;hand_y<=hy;end
  end
 end
 assign hand_present=hseen && hfound && (time_ms-last_hand)<500;
 wire [7:0] pbyte,flags;
 wire pv,perr,sv;
 wire [31:0] stamp,errors,dropped;
 wire [15:0] x,y;
 uart_rx #(.CLK_HZ(CLK_HZ),.BAUD(PC_BAUD)) prx(.clk(CLOCK_50),.rst_n(rst_n),.rx_i(pc_rx),.data_o(pbyte),.valid_o(pv),.framing_error_o(perr));
 airink_host_packet_rx #(.GAP_CYCLES(CLK_HZ/50)) receiver(.clk(CLOCK_50),.rst_n(rst_n),.byte_valid(pv),.framing_error(perr),.byte_in(pbyte),
  .sample_valid(sv),.time_ms(stamp),.x(x),.y(y),.flags(flags),.errors(errors));

 wire done,mode;wire [15:0] winner,req;wire [31:0] cycles;wire [3:0] trap;
 airink_soc soc(.clk(CLOCK_50),.rst_n(rst_n),.host_valid(sv && flags==8'h80),.host_word(stamp),.host_index(x),.host_mode(y),.result_valid(done),.result_index(winner),.request_id(req),.result_cycles(cycles),.result_mode(mode),.cpu_halted(cpu_halted),.cpu_trap(trap));
 assign result_ready_led=done;assign reserved_led=0;assign reserved_output_0=0;assign reserved_output_1=0;assign host_error=|errors;assign packet_error=host_error||camera_error;
 wire [7:0] status={done,1'b1,2'b00,cpu_halted,2'b00,hand_present};
 wire [151:0] payload={{7'd0,mode},{4'd0,trap},status,cycles[31:16],cycles[15:0],req,winner,hand_y,hand_x,time_ms};
 reg [7:0] checksum;integer k;
 always @* begin checksum=0;for(k=0;k<19;k=k+1)checksum=checksum^payload[k*8+:8];end
 reg [175:0] frame;reg [4:0] remaining;wire ready;reg report_pending;reg [31:0] last_report;
 always @(posedge CLOCK_50 or negedge rst_n) begin
 if(!rst_n)begin frame<=0;remaining<=0;report_pending<=0;last_report<=0;end
 else begin
 if(remaining==0&&report_pending)begin frame<={checksum,payload,16'h5aa5};remaining<=22;report_pending<=0;last_report<=time_ms;end
 else if(remaining!=0&&ready)begin frame<={8'd0,frame[175:8]};remaining<=remaining-1'b1;end
 if(hvalid||(!report_pending&&remaining==0&&(time_ms-last_report)>=100))report_pending<=1;
 end
 end
 uart_tx #(.CLK_HZ(CLK_HZ),.BAUD(PC_BAUD)) ptx(.clk(CLOCK_50),.rst_n(rst_n),.data_i(frame[7:0]),.valid_i(remaining!=0),.ready_o(ready),.tx_o(pc_tx));
endmodule
