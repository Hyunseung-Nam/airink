module uart_tx #(parameter integer CLK_HZ=10000000, BAUD=9600)(
    input wire clk, rst_n,
    input wire [7:0] data_i,
    input wire valid_i,
    output wire ready_o,
    output wire tx_o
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
    reg [CW-1:0] count;
    reg [3:0] bits_left;
    reg [9:0] frame;
    assign ready_o=bits_left==0;
    assign tx_o=bits_left==0 ? 1'b1 : frame[0];
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin count<=0; bits_left<=0; frame<=10'h3ff; end
        else if(bits_left==0) begin
            if(valid_i) begin frame<={1'b1,data_i,1'b0}; bits_left<=10; count<=DIV-1; end
        end else if(count!=0) count<=count-1'b1;
        else begin frame<={1'b1,frame[9:1]}; count<=DIV-1; bits_left<=bits_left-1'b1; end
    end
endmodule
