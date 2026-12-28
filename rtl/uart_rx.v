module uart_rx #(parameter integer CLK_HZ=10000000, BAUD=9600)(
    input wire clk, rst_n, rx_i,
    output reg [7:0] data_o,
    output reg valid_o, framing_error_o
);
    localparam integer DIV=(CLK_HZ+BAUD/2)/BAUD;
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
    localparam integer CW=ceil_log2(DIV+1);
    reg rx_meta, rx_sync;
    reg [1:0] state;
    reg [CW-1:0] count;
    reg [2:0] bit_index;
    reg [7:0] data;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin rx_meta<=1; rx_sync<=1; end
        else begin rx_meta<=rx_i; rx_sync<=rx_meta; end
    end
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state<=0; count<=0; bit_index<=0; data<=0;
            data_o<=0; valid_o<=0; framing_error_o<=0;
        end else begin
            valid_o<=0; framing_error_o<=0;
            case(state)
                0: if(!rx_sync) begin count<=DIV/2-1; state<=1; end
                1: if(count!=0) count<=count-1'b1;
                   else if(!rx_sync) begin state<=2; count<=DIV-1; bit_index<=0; end
                   else state<=0;
                2: if(count!=0) count<=count-1'b1;
                   else begin
                       data[bit_index]<=rx_sync; count<=DIV-1;
                       if(bit_index==7) state<=3; else bit_index<=bit_index+1'b1;
                   end
                3: if(count!=0) count<=count-1'b1;
                   else begin
                       if(rx_sync) begin data_o<=data; valid_o<=1; end
                       else framing_error_o<=1;
                       state<=0;
                   end
                default: state<=0;
            endcase
        end
    end
endmodule
