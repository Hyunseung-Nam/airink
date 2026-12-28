// Original implementation. RV32M, 32 iterations, no inferred division operator.
module rv32_muldiv (
    input  wire        clk, rst_n,
    input  wire        start,
    input  wire [2:0]  op,
    input  wire [31:0] lhs, rhs,
    output reg         busy, done,
    output reg  [31:0] result
);
    reg [2:0] operation;
    reg [5:0] count;
    reg [63:0] product, multiplicand;
    reg [31:0] multiplier;
    reg [31:0] quotient, divisor, original_lhs;
    reg [32:0] remainder;
    reg negate_product, negate_quotient, negate_remainder;
    reg divide_zero, divide_overflow;
    wire is_div = operation[2];
    wire [63:0] mul_sum = product + (multiplier[0] ? multiplicand : 64'd0);
    wire [63:0] signed_product = negate_product ? (~mul_sum + 64'd1) : mul_sum;
    wire [32:0] shifted_remainder = {remainder[31:0], quotient[31]};
    wire subtract_divisor = shifted_remainder >= {1'b0, divisor};
    wire [32:0] next_remainder = subtract_divisor ?
                        shifted_remainder - {1'b0, divisor} : shifted_remainder;
    wire [31:0] next_quotient = {quotient[30:0], subtract_divisor};
    wire [31:0] signed_quotient = negate_quotient ? (~next_quotient + 32'd1) : next_quotient;
    wire [31:0] signed_remainder = negate_remainder ? (~next_remainder[31:0] + 32'd1) : next_remainder[31:0];
    wire lhs_signed = (op == 3'b001) || (op == 3'b010) || (op == 3'b100) || (op == 3'b110);
    wire rhs_signed = (op == 3'b001) || (op == 3'b100) || (op == 3'b110);
    wire lhs_negative = lhs_signed && lhs[31];
    wire rhs_negative = rhs_signed && rhs[31];
    wire [31:0] lhs_magnitude = lhs_negative ? (~lhs + 32'd1) : lhs;
    wire [31:0] rhs_magnitude = rhs_negative ? (~rhs + 32'd1) : rhs;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 0; done <= 0; result <= 0; operation <= 0; count <= 0;
            product <= 0; multiplicand <= 0; multiplier <= 0;
            quotient <= 0; divisor <= 0; remainder <= 0; original_lhs <= 0;
            negate_product <= 0; negate_quotient <= 0; negate_remainder <= 0;
            divide_zero <= 0; divide_overflow <= 0;
        end else begin
            done <= 0;
            if (start && !busy) begin
                busy <= 1; operation <= op; count <= 0;
                product <= 0; multiplicand <= {32'd0,lhs_magnitude}; multiplier <= rhs_magnitude;
                negate_product <= lhs_negative ^ rhs_negative;
                quotient <= lhs_magnitude; divisor <= rhs_magnitude; remainder <= 0; original_lhs <= lhs;
                negate_quotient <= lhs_negative ^ rhs_negative;
                negate_remainder <= lhs_negative;
                divide_zero <= rhs == 0;
                divide_overflow <= lhs == 32'h80000000 && rhs == 32'hffffffff && !op[0];
            end else if (busy) begin
                count <= count + 1'b1;
                if (!is_div) begin
                    product <= mul_sum;
                    multiplicand <= multiplicand << 1;
                    multiplier <= multiplier >> 1;
                    if (count == 31) begin
                        result <= operation == 0 ? signed_product[31:0] : signed_product[63:32];
                        busy <= 0; done <= 1;
                    end
                end else begin
                    quotient <= next_quotient; remainder <= next_remainder;
                    if (count == 31) begin
                        if (divide_zero) result <= operation[1] ? original_lhs : 32'hffffffff;
                        else if (divide_overflow) result <= operation[1] ? 32'd0 : 32'h80000000;
                        else result <= operation[1] ? signed_remainder : signed_quotient;
                        busy <= 0; done <= 1;
                    end
                end
            end
        end
    end
endmodule
