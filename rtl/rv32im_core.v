// RV32IM bare-metal multicycle core. No privileged ISA, CSR or interrupts.
// Harvard instruction interface; data requests stay stable until ready.
module rv32im_core (
    input wire clk, rst_n,
    output wire [31:0] imem_addr,
    input wire [31:0] imem_rdata,
    input wire imem_fault,
    output wire dmem_valid, dmem_write,
    output wire [31:0] dmem_addr, dmem_wdata,
    output wire [3:0] dmem_wstrb,
    input wire [31:0] dmem_rdata,
    input wire dmem_ready, dmem_fault,
    output reg halted,
    output reg [3:0] trap_cause,
    output reg retire,
    output wire [31:0] debug_pc
);
    localparam FETCH=3'd0, EXEC=3'd1, MEMORY=3'd2, MULTIPLY=3'd3, STOP=3'd4;
    reg [2:0] state;
    reg [31:0] pc, instruction;
    reg [31:0] regs [0:31];
    reg [31:0] mem_addr, mem_data;
    reg [3:0] mem_strobes;
    reg mem_write;
    reg [2:0] mem_kind;
    reg [4:0] destination;
    reg md_start;
    reg [2:0] md_op;
    reg [31:0] md_lhs, md_rhs;
    wire md_busy, md_done;
    wire [31:0] md_result;
    integer ri;
    wire [6:0] opcode=instruction[6:0], funct7=instruction[31:25];
    wire [2:0] funct3=instruction[14:12];
    wire [4:0] rd=instruction[11:7], rs1=instruction[19:15], rs2=instruction[24:20];
    wire [31:0] a=rs1 == 0 ? 32'd0 : regs[rs1];
    wire [31:0] b=rs2 == 0 ? 32'd0 : regs[rs2];
    wire [31:0] imm_i={{20{instruction[31]}},instruction[31:20]};
    wire [31:0] imm_s={{20{instruction[31]}},instruction[31:25],instruction[11:7]};
    wire [31:0] imm_b={{19{instruction[31]}},instruction[31],instruction[7],instruction[30:25],instruction[11:8],1'b0};
    wire [31:0] imm_j={{11{instruction[31]}},instruction[31],instruction[19:12],instruction[20],instruction[30:21],1'b0};
    reg [31:0] value, target, address;
    reg branch_taken, illegal, do_write, do_memory, do_multiply;
    reg [3:0] exception;
    wire [31:0] shifted_load=dmem_rdata >> (mem_addr[1:0]*8);
    assign imem_addr=pc;
    assign debug_pc=pc;
    assign dmem_valid=state==MEMORY;
    assign dmem_write=mem_write;
    assign dmem_addr=mem_addr;
    assign dmem_wdata=mem_data;
    assign dmem_wstrb=mem_strobes;
    rv32_muldiv muldiv(.clk(clk),.rst_n(rst_n),.start(md_start),.op(md_op),
        .lhs(md_lhs),.rhs(md_rhs),.busy(md_busy),.done(md_done),.result(md_result));

    always @* begin
        value=0; target=pc+4; address=0;
        branch_taken=0; illegal=0; do_write=0; do_memory=0; do_multiply=0; exception=0;
        case(opcode)
            7'b0110111: begin value={instruction[31:12],12'd0}; do_write=1; end
            7'b0010111: begin value=pc+{instruction[31:12],12'd0}; do_write=1; end
            7'b1101111: begin value=pc+4; target=pc+imm_j; do_write=1; end
            7'b1100111: begin
                value=pc+4; target=(a+imm_i)&32'hfffffffe; do_write=1;
                if(funct3!=0) illegal=1;
            end
            7'b1100011: begin
                case(funct3)
                    0: branch_taken=a==b;
                    1: branch_taken=a!=b;
                    4: branch_taken=$signed(a)<$signed(b);
                    5: branch_taken=$signed(a)>=$signed(b);
                    6: branch_taken=a<b;
                    7: branch_taken=a>=b;
                    default: illegal=1;
                endcase
                if(branch_taken) target=pc+imm_b;
            end
            7'b0010011: begin
                do_write=1;
                case(funct3)
                    0: value=a+imm_i;
                    2: value={31'd0,$signed(a)<$signed(imm_i)};
                    3: value={31'd0,a<imm_i};
                    4: value=a^imm_i;
                    6: value=a|imm_i;
                    7: value=a&imm_i;
                    1: begin value=a<<instruction[24:20]; if(funct7!=0) illegal=1; end
                    5: begin
                        if(funct7==0) value=a>>instruction[24:20];
                        else if(funct7==7'b0100000) value=$signed(a)>>>instruction[24:20];
                        else illegal=1;
                    end
                    default: illegal=1;
                endcase
            end
            7'b0110011: begin
                do_write=1;
                if(funct7==1) begin do_multiply=1; do_write=0; end
                else begin
                    case(funct3)
                        0: begin
                            if(funct7==0) value=a+b;
                            else if(funct7==7'b0100000) value=a-b;
                            else illegal=1;
                        end
                        1: value=a<<b[4:0];
                        2: value={31'd0,$signed(a)<$signed(b)};
                        3: value={31'd0,a<b};
                        4: value=a^b;
                        5: begin
                            if(funct7==0) value=a>>b[4:0];
                            else if(funct7==7'b0100000) value=$signed(a)>>>b[4:0];
                            else illegal=1;
                        end
                        6: value=a|b;
                        7: value=a&b;
                        default: illegal=1;
                    endcase
                    if(funct3!=0 && funct3!=5 && funct7!=0) illegal=1;
                end
            end
            7'b0000011: begin
                address=a+imm_i; do_memory=1;
                case(funct3)
                    0,4: begin end
                    1,5: if(address[0]) exception=4;
                    2: if(address[1:0]!=0) exception=4;
                    default: illegal=1;
                endcase
            end
            7'b0100011: begin
                address=a+imm_s; do_memory=1;
                case(funct3)
                    0: begin end
                    1: if(address[0]) exception=6;
                    2: if(address[1:0]!=0) exception=6;
                    default: illegal=1;
                endcase
            end
            7'b0001111: begin if(funct3!=0 && funct3!=1) illegal=1; end
            7'b1110011: begin
                if(instruction==32'h00100073) exception=3;
                else if(instruction==32'h00000073) exception=11;
                else illegal=1;
            end
            default: illegal=1;
        endcase
        if(target[1:0]!=0) exception=0;
    end

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state<=FETCH; pc<=0; instruction<=0; halted<=0; trap_cause<=0; retire<=0;
            mem_addr<=0; mem_data<=0; mem_strobes<=0; mem_write<=0; mem_kind<=0;
            destination<=0; md_start<=0; md_op<=0; md_lhs<=0; md_rhs<=0;
            for(ri=0;ri<32;ri=ri+1) regs[ri]<=0;
        end else begin
            retire<=0; md_start<=0; regs[0]<=0;
            case(state)
                FETCH: begin
                    if(imem_fault || pc[1:0]!=0) begin halted<=1; trap_cause<=1; state<=STOP; end
                    else begin instruction<=imem_rdata; state<=EXEC; end
                end
                EXEC: begin
                    if(illegal || exception!=0 || target[1:0]!=0) begin
                        halted<=1; state<=STOP;
                        trap_cause<=illegal ? 4'd2 : (target[1:0]!=0 ? 4'd0 : exception);
                    end else if(do_multiply) begin
                        md_start<=1; md_lhs<=a; md_rhs<=b; md_op<=funct3; destination<=rd;
                        state<=MULTIPLY;
                    end else if(do_memory) begin
                        mem_addr<=address; mem_write<=opcode==7'b0100011; mem_kind<=funct3;
                        destination<=rd; mem_data<=b << (address[1:0]*8);
                        case(funct3)
                            0: mem_strobes<=4'b0001<<address[1:0];
                            1: mem_strobes<=4'b0011<<address[1:0];
                            default: mem_strobes<=4'b1111;
                        endcase
                        state<=MEMORY;
                    end else begin
                        if(do_write && rd!=0) regs[rd]<=value;
                        pc<=target; state<=FETCH; retire<=1;
                    end
                end
                MEMORY: if(dmem_ready) begin
                    if(dmem_fault) begin
                        halted<=1; trap_cause<=mem_write ? 4'd7 : 4'd5; state<=STOP;
                    end else begin
                        if(!mem_write && destination!=0) begin
                            case(mem_kind)
                                0: regs[destination]<={{24{shifted_load[7]}},shifted_load[7:0]};
                                1: regs[destination]<={{16{shifted_load[15]}},shifted_load[15:0]};
                                2: regs[destination]<=shifted_load;
                                4: regs[destination]<={24'd0,shifted_load[7:0]};
                                5: regs[destination]<={16'd0,shifted_load[15:0]};
                                default: regs[destination]<=0;
                            endcase
                        end
                        pc<=pc+4; state<=FETCH; retire<=1;
                    end
                end
                MULTIPLY: if(md_done) begin
                    if(destination!=0) regs[destination]<=md_result;
                    pc<=pc+4; state<=FETCH; retire<=1;
                end
                default: begin state<=STOP; halted<=1; end
            endcase
        end
    end
endmodule
