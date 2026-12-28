// Active polling host. Publishes only checksum-verified, complete transactions.
// REQUEST_BLOCKS_LEARNED = 55 AA 11 00 24 34. Target selected by learned ID.
module huskylens_bridge #(
    parameter integer CLK_HZ=10000000, POLL_MS=100, RESPONSE_TIMEOUT_MS=250,
    parameter integer TARGET_ID=1, MAX_RESPONSE_BLOCKS=8
)(
    input wire clk, rst_n,
    input wire [31:0] time_ms_i,
    input wire [7:0] rx_byte_i,
    input wire rx_valid_i, rx_framing_error_i,
    output reg [7:0] tx_byte_o,
    output wire tx_valid_o,
    input wire tx_ready_i,
    output reg sample_valid_o,
    input wire sample_ready_i,
    output reg sample_present_o,
    output reg [15:0] sample_x_o, sample_y_o, sample_width_o, sample_height_o,
    output reg [15:0] sample_id_o, sample_camera_frame_o,
    output reg [31:0] sample_time_ms_o, sample_sequence_o,
    output reg [7:0] sample_flags_o,
    output reg [31:0] checksum_errors_o, format_errors_o, response_timeouts_o,
    output reg [31:0] duplicate_frames_o, dropped_samples_o
);
    localparam IDLE=2'd0,SEND=2'd1,INFO=2'd2,BLOCKS=2'd3;
    reg [1:0] state;
    reg [2:0] tx_index;
    reg [31:0] last_poll_ms, response_start_ms;
    reg [15:0] remaining, frame, last_frame;
    reg have_last_frame, duplicate_session, found;
    reg [15:0] found_x,found_y,found_w,found_h;
    wire packet_valid, checksum_error, format_error, parser_timeout;
    wire [7:0] command,length;
    wire [255:0] payload;
    wire [15:0] px=payload[15:0],py=payload[31:16],pw=payload[47:32],ph=payload[63:48],pid=payload[79:64];
    wire good_target=pid==TARGET_ID && px<320 && py<240 && pw!=0 && ph!=0;
    assign tx_valid_o=state==SEND;
    always @* begin
        case(tx_index)
            0:tx_byte_o=8'h55;1:tx_byte_o=8'haa;2:tx_byte_o=8'h11;
            3:tx_byte_o=0;4:tx_byte_o=8'h24;default:tx_byte_o=8'h34;
        endcase
    end
    huskylens_packet_rx #(.GAP_CYCLES(CLK_HZ/50)) parser(
        .clk(clk),.rst_n(rst_n),.byte_i(rx_byte_i),.byte_valid_i(rx_valid_i),
        .packet_valid_o(packet_valid),.command_o(command),.length_o(length),.payload_o(payload),
        .checksum_error_o(checksum_error),.format_error_o(format_error),.timeout_error_o(parser_timeout));
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state<=IDLE; tx_index<=0; last_poll_ms<=0; response_start_ms<=0;
            remaining<=0; frame<=0; last_frame<=0; have_last_frame<=0; duplicate_session<=0; found<=0;
            found_x<=0;found_y<=0;found_w<=0;found_h<=0;
            sample_valid_o<=0;sample_present_o<=0;sample_x_o<=0;sample_y_o<=0;sample_width_o<=0;sample_height_o<=0;
            sample_id_o<=TARGET_ID; sample_camera_frame_o<=0; sample_time_ms_o<=0; sample_sequence_o<=0; sample_flags_o<=0;
            checksum_errors_o<=0;format_errors_o<=0;response_timeouts_o<=0;duplicate_frames_o<=0;dropped_samples_o<=0;
        end else begin
            sample_valid_o<=0;
            if(sample_valid_o && !sample_ready_i) dropped_samples_o<=dropped_samples_o+1'b1;
            if(checksum_error) checksum_errors_o<=checksum_errors_o+1'b1;
            if(format_error || parser_timeout || rx_framing_error_i) format_errors_o<=format_errors_o+1'b1;
            if((state==INFO || state==BLOCKS) && (time_ms_i-response_start_ms)>=RESPONSE_TIMEOUT_MS) begin
                response_timeouts_o<=response_timeouts_o+1'b1; state<=IDLE;
                sample_valid_o<=1;sample_present_o<=0;sample_flags_o<=8'h04;
                sample_time_ms_o<=time_ms_i; sample_camera_frame_o<=16'hffff;
                sample_sequence_o<=sample_sequence_o+1'b1;
            end else case(state)
                IDLE: if((time_ms_i-last_poll_ms)>=POLL_MS) begin
                    state<=SEND; tx_index<=0;last_poll_ms<=time_ms_i;found<=0;
                end
                SEND: if(tx_ready_i) begin
                    if(tx_index==5) begin state<=INFO; response_start_ms<=time_ms_i; end
                    else tx_index<=tx_index+1'b1;
                end
                INFO: if(packet_valid && command==8'h29 && length==10) begin
                    frame<=payload[47:32]; remaining<=payload[15:0]; found<=0;
                    duplicate_session<=have_last_frame && payload[47:32]==last_frame;
                    if(have_last_frame && payload[47:32]==last_frame) duplicate_frames_o<=duplicate_frames_o+1'b1;
                    if(payload[15:0]>MAX_RESPONSE_BLOCKS) begin
                        format_errors_o<=format_errors_o+1'b1; state<=IDLE;
                    end else if(payload[15:0]==0) begin
                        state<=IDLE;
                        if(!have_last_frame || payload[47:32]!=last_frame) begin
                            sample_valid_o<=1;sample_present_o<=0;sample_flags_o<=0;
                            sample_sequence_o<=sample_sequence_o+1'b1;sample_time_ms_o<=time_ms_i;
                            sample_camera_frame_o<=payload[47:32];
                            have_last_frame<=1;last_frame<=payload[47:32];
                        end
                    end else state<=BLOCKS;
                end
                BLOCKS: if(packet_valid && command==8'h2a && length==10) begin
                    if(good_target && !found) begin
                        found<=1;found_x<=px;found_y<=py;found_w<=pw;found_h<=ph;
                    end
                    remaining<=remaining-1'b1;
                    if(remaining==1) begin
                        state<=IDLE;
                        if(!duplicate_session) begin
                            sample_valid_o<=1; sample_present_o<=found||good_target; sample_flags_o<=0;
                            sample_x_o<=found ? found_x : px;sample_y_o<=found ? found_y : py;
                            sample_width_o<=found ? found_w : pw;sample_height_o<=found ? found_h : ph;
                            sample_id_o<=TARGET_ID;sample_camera_frame_o<=frame;
                            sample_sequence_o<=sample_sequence_o+1'b1;sample_time_ms_o<=time_ms_i;
                            have_last_frame<=1;last_frame<=frame;
                        end
                    end
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
