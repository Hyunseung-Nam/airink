// Binary HUSKYLENS protocol v0.5.1, address 0x11, additive 8-bit checksum.
module huskylens_packet_rx #(parameter integer MAX_PAYLOAD=32, GAP_CYCLES=200000)(
    input wire clk, rst_n,
    input wire [7:0] byte_i,
    input wire byte_valid_i,
    output reg packet_valid_o,
    output reg [7:0] command_o, length_o,
    output reg [MAX_PAYLOAD*8-1:0] payload_o,
    output reg checksum_error_o, format_error_o, timeout_error_o
);
    // Verilog-2001 constant function: ceiling(log2(value)).
    function integer ceil_log2;
        input integer value;
        integer v;
        begin
            v = value - 1;
            ceil_log2 = 0;
            while (v > 0) begin
                v = v >> 1;
                ceil_log2 = ceil_log2 + 1;
            end
        end
    endfunction
    localparam integer TW=ceil_log2(GAP_CYCLES+1);
    reg [2:0] state;
    reg [7:0] sum, length, command, index;
    reg [MAX_PAYLOAD*8-1:0] payload;
    reg [TW-1:0] timer;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state<=0; sum<=0; length<=0; command<=0; index<=0; payload<=0; timer<=0;
            packet_valid_o<=0; command_o<=0; length_o<=0; payload_o<=0;
            checksum_error_o<=0; format_error_o<=0; timeout_error_o<=0;
        end else begin
            packet_valid_o<=0; checksum_error_o<=0; format_error_o<=0; timeout_error_o<=0;
            if(state!=0 && !byte_valid_i) begin
                if(timer==GAP_CYCLES-1) begin state<=0; timer<=0; timeout_error_o<=1; end
                else timer<=timer+1'b1;
            end
            if(byte_valid_i) begin
                timer<=0;
                case(state)
                    0: if(byte_i==8'h55) begin state<=1; sum<=8'h55; end
                    1: if(byte_i==8'haa) begin state<=2; sum<=8'hff; end
                       else if(byte_i!=8'h55) state<=0;
                    2: if(byte_i==8'h11) begin state<=3; sum<=sum+byte_i; end
                       else begin format_error_o<=1; state<=byte_i==8'h55 ? 1 : 0; sum<=8'h55; end
                    3: if(byte_i<=MAX_PAYLOAD) begin
                           length<=byte_i; sum<=sum+byte_i; state<=4; payload<=0; index<=0;
                       end else begin format_error_o<=1; state<=0; end
                    4: begin command<=byte_i; sum<=sum+byte_i; state<=length==0 ? 6 : 5; end
                    5: begin
                        payload[index*8+:8]<=byte_i; sum<=sum+byte_i; index<=index+1'b1;
                        if(index+1'b1==length) state<=6;
                    end
                    6: begin
                        if(byte_i==sum) begin
                            packet_valid_o<=1; command_o<=command; length_o<=length; payload_o<=payload;
                        end else checksum_error_o<=1;
                        // The checksum is part of this frame, not a new header.
                        state<=0;
                    end
                    default: state<=0;
                endcase
            end
        end
    end
endmodule
