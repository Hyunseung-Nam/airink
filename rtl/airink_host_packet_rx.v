// AIRINK PC-to-FPGA UART: AA 55 + word LE32 + index LE16 + mode LE16 + flags + XOR(payload).
// flags=0x80: descriptor word (index 0..11) or inference request (index 12).
// Other flags are reserved for legacy-compatible keepalive frames; no inference is triggered.
// Frame bounds and checksum checks retain the previously tested wire protocol.
module airink_host_packet_rx #(parameter integer GAP_CYCLES=1000000)(
 input wire clk,rst_n,byte_valid,framing_error,
 input wire [7:0] byte_in,
 output reg sample_valid, output reg [31:0] time_ms,
 output reg [15:0] x,y,output reg [7:0] flags,
 output reg [31:0] errors
);
 reg [3:0] index;
 reg [71:0] payload;
 reg [7:0] checksum;
 reg [31:0] gap;
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin index<=0;payload<=0;checksum<=0;gap<=0;sample_valid<=0;time_ms<=0;x<=0;y<=0;flags<=0;errors<=0;end
  else begin
   sample_valid<=0;
   if(framing_error || (index!=0 && gap>=GAP_CYCLES)) begin index<=0;gap<=0;errors<=errors+1'b1;end
   else if(byte_valid) begin
    gap<=0;
    case(index)
     0: if(byte_in==8'haa) index<=1;
     1: if(byte_in==8'h55) begin index<=2;checksum<=0;end else if(byte_in!=8'haa) index<=0;
     11: begin
      index<=0;
      if(byte_in==checksum && payload[47:32]<320 && payload[63:48]<240 && payload[69:68]!=2'b11) begin
       time_ms<=payload[31:0];x<=payload[47:32];y<=payload[63:48];flags<=payload[71:64];sample_valid<=1;
      end else errors<=errors+1'b1;
     end
     default: begin payload[(index-2)*8+:8]<=byte_in;checksum<=checksum^byte_in;index<=index+1'b1;end
    endcase
   end else if(index!=0) gap<=gap+1'b1;
  end
 end
endmodule
