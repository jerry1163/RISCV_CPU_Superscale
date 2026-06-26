`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: riscv_cpu
// Stage 3: ROB-tag renamed, IQ scheduled, in-order commit OoO skeleton.
//////////////////////////////////////////////////////////////////////////////////

module riscv_cpu #(
    parameter bitwidth = 32
    )(
    input clk, rst_n,
    input [31:0] inst0,
    input [31:0] inst1,
    output [bitwidth-1:0] inst_bram_addr0,
    output [bitwidth-1:0] inst_bram_addr1,
    input [bitwidth-1:0] data0_bram_rd_data,
    input [bitwidth-1:0] data1_bram_rd_data,
    output [bitwidth-1:0] data0_bram_addr,
    output [bitwidth-1:0] data1_bram_addr,
    output [bitwidth-1:0] data0_bram_wr_data,
    output [bitwidth-1:0] data1_bram_wr_data,
    output [3:0] data0_bram_wr_byte_mask,
    output [3:0] data1_bram_wr_byte_mask,
    output data0_bram_wr_en,
    output data1_bram_wr_en,
    output data0_bram_rd_en,
    output data1_bram_rd_en
    );

    localparam integer ROB_SIZE = 32;
    localparam integer IQ_SIZE  = 32;
    localparam integer TAGW     = 5;

    localparam [6:0] OPC_LUI    = 7'b0110111;
    localparam [6:0] OPC_AUIPC  = 7'b0010111;
    localparam [6:0] OPC_JAL    = 7'b1101111;
    localparam [6:0] OPC_JALR   = 7'b1100111;
    localparam [6:0] OPC_BRANCH = 7'b1100011;
    localparam [6:0] OPC_LOAD   = 7'b0000011;
    localparam [6:0] OPC_STORE  = 7'b0100011;
    localparam [6:0] OPC_OP_IMM = 7'b0010011;
    localparam [6:0] OPC_OP     = 7'b0110011;

    localparam [4:0] ALU_ADD    = 5'd0;
    localparam [4:0] ALU_SUB    = 5'd1;
    localparam [4:0] ALU_SLL    = 5'd2;
    localparam [4:0] ALU_SLT    = 5'd3;
    localparam [4:0] ALU_SLTU   = 5'd4;
    localparam [4:0] ALU_XOR    = 5'd5;
    localparam [4:0] ALU_SRL    = 5'd6;
    localparam [4:0] ALU_SRA    = 5'd7;
    localparam [4:0] ALU_OR     = 5'd8;
    localparam [4:0] ALU_AND    = 5'd9;
    localparam [4:0] ALU_PASS_B = 5'd10;
    localparam [4:0] ALU_NONE   = 5'd31;

    localparam [bitwidth-1:0] RESET_PC    = {bitwidth{1'b0}};
    localparam [bitwidth-1:0] TERMINAL_PC = {{(bitwidth-12){1'b0}}, 12'h114};

    reg [bitwidth-1:0] pc_r;
    reg halted_r;
    reg branch_wait_r;
    reg [bitwidth-1:0] regs [0:31];

    (* keep = "true" *) reg [31:0] cycle_count_r;
    (* keep = "true" *) reg [31:0] instret_count_r;
    (* keep = "true" *) reg [31:0] ooo_issue_count_r;
    (* keep = "true" *) reg [31:0] dispatch_count_r;

    reg rat_valid [0:31];
    reg [TAGW-1:0] rat_tag [0:31];

    reg [TAGW-1:0] rob_head_r;
    reg [TAGW-1:0] rob_tail_r;
    reg [5:0] rob_count_r;
    reg rob_valid [0:ROB_SIZE-1];
    reg rob_done [0:ROB_SIZE-1];
    reg rob_dst_valid [0:ROB_SIZE-1];
    reg [4:0] rob_rd [0:ROB_SIZE-1];
    reg [31:0] rob_value [0:ROB_SIZE-1];
    reg [31:0] rob_pc [0:ROB_SIZE-1];
    reg [31:0] rob_inst [0:ROB_SIZE-1];
    reg rob_is_store [0:ROB_SIZE-1];
    reg rob_store_addr_valid [0:ROB_SIZE-1];
    reg [31:0] rob_store_addr [0:ROB_SIZE-1];
    reg [31:0] rob_store_data [0:ROB_SIZE-1];
    reg [3:0] rob_store_mask [0:ROB_SIZE-1];
    reg rob_terminal [0:ROB_SIZE-1];

    reg [5:0] iq_count_r;
    reg iq_valid [0:IQ_SIZE-1];
    reg iq_issued [0:IQ_SIZE-1];
    reg [TAGW-1:0] iq_rob_tag [0:IQ_SIZE-1];
    reg [31:0] iq_pc [0:IQ_SIZE-1];
    reg [31:0] iq_inst [0:IQ_SIZE-1];
    reg [31:0] iq_imm [0:IQ_SIZE-1];
    reg [4:0] iq_alu_op [0:IQ_SIZE-1];
    reg [2:0] iq_funct3 [0:IQ_SIZE-1];
    reg iq_src1_tag_valid [0:IQ_SIZE-1];
    reg [TAGW-1:0] iq_src1_tag [0:IQ_SIZE-1];
    reg [31:0] iq_src1_value [0:IQ_SIZE-1];
    reg iq_src2_tag_valid [0:IQ_SIZE-1];
    reg [TAGW-1:0] iq_src2_tag [0:IQ_SIZE-1];
    reg [31:0] iq_src2_value [0:IQ_SIZE-1];
    reg iq_dst_valid [0:IQ_SIZE-1];
    reg iq_is_load [0:IQ_SIZE-1];
    reg iq_is_store [0:IQ_SIZE-1];
    reg iq_is_branch [0:IQ_SIZE-1];
    reg iq_is_jal [0:IQ_SIZE-1];
    reg iq_is_jalr [0:IQ_SIZE-1];
    reg iq_is_lui [0:IQ_SIZE-1];
    reg iq_is_auipc [0:IQ_SIZE-1];
    reg iq_terminal [0:IQ_SIZE-1];
    reg iq_predicted [0:IQ_SIZE-1];
    reg [31:0] iq_pred_next_pc [0:IQ_SIZE-1];

    reg load0_valid_r;
    reg load1_valid_r;
    reg [TAGW-1:0] load0_tag_r;
    reg [TAGW-1:0] load1_tag_r;
    reg [2:0] load0_funct3_r;
    reg [2:0] load1_funct3_r;
    reg [1:0] load0_addr_lsb_r;
    reg [1:0] load1_addr_lsb_r;

    integer i;
    integer j;

    function [31:0] dec_imm;
        input [31:0] x;
        begin
            case (x[6:0])
                OPC_LUI, OPC_AUIPC: dec_imm = {x[31:12], 12'b0};
                OPC_JAL:    dec_imm = {{11{x[31]}}, x[31], x[19:12], x[20], x[30:21], 1'b0};
                OPC_BRANCH: dec_imm = {{19{x[31]}}, x[31], x[7], x[30:25], x[11:8], 1'b0};
                OPC_STORE:  dec_imm = {{20{x[31]}}, x[31:25], x[11:7]};
                OPC_JALR, OPC_LOAD, OPC_OP_IMM: dec_imm = {{20{x[31]}}, x[31:20]};
                default:    dec_imm = 32'b0;
            endcase
        end
    endfunction

    function src1_valid;
        input [31:0] x;
        begin
            case (x[6:0])
                OPC_JALR, OPC_BRANCH, OPC_LOAD, OPC_STORE, OPC_OP_IMM, OPC_OP: src1_valid = 1'b1;
                default: src1_valid = 1'b0;
            endcase
        end
    endfunction

    function src2_valid;
        input [31:0] x;
        begin
            case (x[6:0])
                OPC_BRANCH, OPC_STORE, OPC_OP: src2_valid = 1'b1;
                default: src2_valid = 1'b0;
            endcase
        end
    endfunction

    function dst_valid;
        input [31:0] x;
        begin
            case (x[6:0])
                OPC_LUI, OPC_AUIPC, OPC_JAL, OPC_JALR, OPC_LOAD, OPC_OP_IMM, OPC_OP: dst_valid = (x[11:7] != 5'd0);
                default: dst_valid = 1'b0;
            endcase
        end
    endfunction

    function is_control;
        input [31:0] x;
        begin
            is_control = (x[6:0] == OPC_BRANCH) || (x[6:0] == OPC_JAL) || (x[6:0] == OPC_JALR);
        end
    endfunction

    function [4:0] dec_alu_op;
        input [31:0] x;
        begin
            case (x[6:0])
                OPC_LUI: dec_alu_op = ALU_PASS_B;
                OPC_AUIPC, OPC_JAL, OPC_JALR, OPC_LOAD, OPC_STORE: dec_alu_op = ALU_ADD;
                OPC_OP_IMM: begin
                    case (x[14:12])
                        3'b000: dec_alu_op = ALU_ADD;
                        3'b001: dec_alu_op = ALU_SLL;
                        3'b010: dec_alu_op = ALU_SLT;
                        3'b011: dec_alu_op = ALU_SLTU;
                        3'b100: dec_alu_op = ALU_XOR;
                        3'b101: dec_alu_op = x[30] ? ALU_SRA : ALU_SRL;
                        3'b110: dec_alu_op = ALU_OR;
                        3'b111: dec_alu_op = ALU_AND;
                        default: dec_alu_op = ALU_NONE;
                    endcase
                end
                OPC_OP: begin
                    case (x[14:12])
                        3'b000: dec_alu_op = x[30] ? ALU_SUB : ALU_ADD;
                        3'b001: dec_alu_op = ALU_SLL;
                        3'b010: dec_alu_op = ALU_SLT;
                        3'b011: dec_alu_op = ALU_SLTU;
                        3'b100: dec_alu_op = ALU_XOR;
                        3'b101: dec_alu_op = x[30] ? ALU_SRA : ALU_SRL;
                        3'b110: dec_alu_op = ALU_OR;
                        3'b111: dec_alu_op = ALU_AND;
                        default: dec_alu_op = ALU_NONE;
                    endcase
                end
                default: dec_alu_op = ALU_NONE;
            endcase
        end
    endfunction

    function [31:0] alu_exec;
        input [4:0] op;
        input [31:0] a;
        input [31:0] b;
        begin
            case (op)
                ALU_ADD:    alu_exec = a + b;
                ALU_SUB:    alu_exec = a - b;
                ALU_SLL:    alu_exec = a << b[4:0];
                ALU_SLT:    alu_exec = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
                ALU_SLTU:   alu_exec = (a < b) ? 32'd1 : 32'd0;
                ALU_XOR:    alu_exec = a ^ b;
                ALU_SRL:    alu_exec = a >> b[4:0];
                ALU_SRA:    alu_exec = $signed(a) >>> b[4:0];
                ALU_OR:     alu_exec = a | b;
                ALU_AND:    alu_exec = a & b;
                ALU_PASS_B: alu_exec = b;
                default:    alu_exec = 32'b0;
            endcase
        end
    endfunction

    function branch_taken;
        input [2:0] funct3;
        input [31:0] a;
        input [31:0] b;
        begin
            case (funct3)
                3'b000: branch_taken = (a == b);
                3'b001: branch_taken = (a != b);
                3'b100: branch_taken = ($signed(a) < $signed(b));
                3'b101: branch_taken = ($signed(a) >= $signed(b));
                3'b110: branch_taken = (a < b);
                3'b111: branch_taken = (a >= b);
                default: branch_taken = 1'b0;
            endcase
        end
    endfunction

    function [31:0] load_extend;
        input [31:0] word_data;
        input [2:0] funct3;
        input [1:0] addr_lsb;
        reg [7:0] b;
        reg [15:0] h;
        begin
            case (addr_lsb)
                2'd0: b = word_data[7:0];
                2'd1: b = word_data[15:8];
                2'd2: b = word_data[23:16];
                default: b = word_data[31:24];
            endcase
            h = addr_lsb[1] ? word_data[31:16] : word_data[15:0];
            case (funct3)
                3'b000: load_extend = {{24{b[7]}}, b};
                3'b001: load_extend = {{16{h[15]}}, h};
                3'b010: load_extend = word_data;
                3'b100: load_extend = {24'b0, b};
                3'b101: load_extend = {16'b0, h};
                default: load_extend = word_data;
            endcase
        end
    endfunction

    function [3:0] store_mask;
        input [2:0] funct3;
        input [1:0] addr_lsb;
        begin
            case (funct3)
                3'b000: store_mask = 4'b0001 << addr_lsb;
                3'b001: store_mask = addr_lsb[1] ? 4'b1100 : 4'b0011;
                3'b010: store_mask = 4'b1111;
                default: store_mask = 4'b0000;
            endcase
        end
    endfunction

    function [31:0] store_data;
        input [31:0] rs2_value;
        input [2:0] funct3;
        input [1:0] addr_lsb;
        begin
            case (funct3)
                3'b000: store_data = rs2_value << (addr_lsb * 8);
                3'b001: store_data = rs2_value << (addr_lsb[1] ? 16 : 0);
                3'b010: store_data = rs2_value;
                default: store_data = rs2_value;
            endcase
        end
    endfunction

    function legal_inst;
        input [31:0] x;
        begin
            case (x[6:0])
                OPC_LUI, OPC_AUIPC, OPC_JAL: legal_inst = 1'b1;
                OPC_JALR: legal_inst = (x[14:12] == 3'b000);
                OPC_BRANCH: legal_inst = (x[14:12] == 3'b000) || (x[14:12] == 3'b001) || (x[14:12] == 3'b100) || (x[14:12] == 3'b101) || (x[14:12] == 3'b110) || (x[14:12] == 3'b111);
                OPC_LOAD: legal_inst = (x[14:12] == 3'b000) || (x[14:12] == 3'b001) || (x[14:12] == 3'b010) || (x[14:12] == 3'b100) || (x[14:12] == 3'b101);
                OPC_STORE: legal_inst = (x[14:12] == 3'b000) || (x[14:12] == 3'b001) || (x[14:12] == 3'b010);
                OPC_OP_IMM: legal_inst = (x[14:12] != 3'b001 || x[31:25] == 7'b0000000) && (x[14:12] != 3'b101 || x[31:25] == 7'b0000000 || x[31:25] == 7'b0100000);
                OPC_OP: legal_inst = (x[31:25] == 7'b0000000) || ((x[31:25] == 7'b0100000) && ((x[14:12] == 3'b000) || (x[14:12] == 3'b101)));
                default: legal_inst = 1'b0;
            endcase
        end
    endfunction

    function [5:0] rob_distance;
        input [TAGW-1:0] tag;
        begin
            if (tag >= rob_head_r) rob_distance = tag - rob_head_r;
            else rob_distance = tag + ROB_SIZE - rob_head_r;
        end
    endfunction

    function older_store_blocks_load;
        input [TAGW-1:0] tag;
        input [31:0] load_addr;
        integer k;
        begin
            older_store_blocks_load = 1'b0;
            for (k = 0; k < ROB_SIZE; k = k + 1) begin
                if (rob_valid[k] && rob_is_store[k] && (rob_distance(k) < rob_distance(tag))) begin
                    if (!rob_store_addr_valid[k]) older_store_blocks_load = 1'b1;
                    else if (rob_store_addr[k][31:2] == load_addr[31:2]) older_store_blocks_load = 1'b1;
                end
            end
        end
    endfunction

    function has_older_not_done;
        input [TAGW-1:0] tag;
        integer k;
        begin
            has_older_not_done = 1'b0;
            for (k = 0; k < ROB_SIZE; k = k + 1)
                if (rob_valid[k] && !rob_done[k] && (rob_distance(k) < rob_distance(tag))) has_older_not_done = 1'b1;
        end
    endfunction

    function src1_ready_fn;
        input integer idx;
        begin
            src1_ready_fn = !iq_src1_tag_valid[idx] || rob_done[iq_src1_tag[idx]];
        end
    endfunction

    function src2_ready_fn;
        input integer idx;
        begin
            src2_ready_fn = !iq_src2_tag_valid[idx] || rob_done[iq_src2_tag[idx]];
        end
    endfunction

    function [31:0] src1_value_fn;
        input integer idx;
        begin
            src1_value_fn = iq_src1_tag_valid[idx] ? rob_value[iq_src1_tag[idx]] : iq_src1_value[idx];
        end
    endfunction

    function [31:0] src2_value_fn;
        input integer idx;
        begin
            src2_value_fn = iq_src2_tag_valid[idx] ? rob_value[iq_src2_tag[idx]] : iq_src2_value[idx];
        end
    endfunction

    function iq_can_issue;
        input integer idx;
        begin
            iq_can_issue = iq_valid[idx] && !iq_issued[idx] && src1_ready_fn(idx) && src2_ready_fn(idx) &&
                           (!iq_is_load[idx] || !older_store_blocks_load(iq_rob_tag[idx], (src1_value_fn(idx) + iq_imm[idx])));
        end
    endfunction

    task get_src;
        input use_src;
        input [4:0] rs;
        output tag_valid;
        output [TAGW-1:0] tag;
        output [31:0] value;
        begin
            if (!use_src || (rs == 5'd0)) begin
                tag_valid = 1'b0;
                tag = 5'd0;
                value = 32'd0;
            end else if (rat_valid[rs]) begin
                if (rob_done[rat_tag[rs]]) begin
                    tag_valid = 1'b0;
                    tag = 5'd0;
                    value = rob_value[rat_tag[rs]];
                end else begin
                    tag_valid = 1'b1;
                    tag = rat_tag[rs];
                    value = 32'd0;
                end
            end else begin
                tag_valid = 1'b0;
                tag = 5'd0;
                value = regs[rs];
            end
        end
    endtask

    task fill_iq;
        input integer idx;
        input [TAGW-1:0] tag;
        input [31:0] pc;
        input [31:0] ins;
        input s1_tv;
        input [TAGW-1:0] s1_tag;
        input [31:0] s1_val;
        input s2_tv;
        input [TAGW-1:0] s2_tag;
        input [31:0] s2_val;
        input terminal;
        begin
            iq_valid[idx] <= 1'b1;
            iq_issued[idx] <= 1'b0;
            iq_rob_tag[idx] <= tag;
            iq_pc[idx] <= pc;
            iq_inst[idx] <= ins;
            iq_imm[idx] <= dec_imm(ins);
            iq_alu_op[idx] <= dec_alu_op(ins);
            iq_funct3[idx] <= ins[14:12];
            iq_src1_tag_valid[idx] <= s1_tv;
            iq_src1_tag[idx] <= s1_tag;
            iq_src1_value[idx] <= s1_val;
            iq_src2_tag_valid[idx] <= s2_tv;
            iq_src2_tag[idx] <= s2_tag;
            iq_src2_value[idx] <= s2_val;
            iq_dst_valid[idx] <= dst_valid(ins);
            iq_is_load[idx] <= (ins[6:0] == OPC_LOAD);
            iq_is_store[idx] <= (ins[6:0] == OPC_STORE);
            iq_is_branch[idx] <= (ins[6:0] == OPC_BRANCH);
            iq_is_jal[idx] <= (ins[6:0] == OPC_JAL);
            iq_is_jalr[idx] <= (ins[6:0] == OPC_JALR);
            iq_is_lui[idx] <= (ins[6:0] == OPC_LUI);
            iq_is_auipc[idx] <= (ins[6:0] == OPC_AUIPC);
            iq_terminal[idx] <= terminal;
            iq_predicted[idx] <= 1'b0;
            iq_pred_next_pc[idx] <= 32'd0;
        end
    endtask

    task fill_rob;
        input [TAGW-1:0] tag;
        input [31:0] pc;
        input [31:0] ins;
        input terminal;
        begin
            rob_valid[tag] <= 1'b1;
            rob_done[tag] <= 1'b0;
            rob_dst_valid[tag] <= dst_valid(ins);
            rob_rd[tag] <= ins[11:7];
            rob_value[tag] <= 32'd0;
            rob_pc[tag] <= pc;
            rob_inst[tag] <= ins;
            rob_is_store[tag] <= (ins[6:0] == OPC_STORE);
            rob_store_addr_valid[tag] <= 1'b0;
            rob_store_addr[tag] <= 32'd0;
            rob_store_data[tag] <= 32'd0;
            rob_store_mask[tag] <= 4'd0;
            rob_terminal[tag] <= terminal;
        end
    endtask

    wire [31:0] slot0_pc = pc_r;
    wire [31:0] slot1_pc = pc_r + 32'd4;
    wire [4:0] slot0_rs1 = inst0[19:15];
    wire [4:0] slot0_rs2 = inst0[24:20];
    wire [4:0] slot0_rd  = inst0[11:7];
    wire [4:0] slot1_rs1 = inst1[19:15];
    wire [4:0] slot1_rs2 = inst1[24:20];
    wire [4:0] slot1_rd  = inst1[11:7];
    wire slot0_legal = legal_inst(inst0);
    wire slot1_legal = legal_inst(inst1);
    wire slot0_control = is_control(inst0);
    wire slot1_control = is_control(inst1);
    wire slot0_terminal = (slot0_pc == TERMINAL_PC) && (inst0 == 32'h00000f6f);
    wire slot1_terminal = (slot1_pc == TERMINAL_PC) && (inst1 == 32'h00000f6f);

    reg [TAGW-1:0] free_iq0_r;
    reg [TAGW-1:0] free_iq1_r;
    reg free_iq0_found_r;
    reg free_iq1_found_r;
    always @(*) begin
        free_iq0_r = 5'd0;
        free_iq1_r = 5'd0;
        free_iq0_found_r = (cycle_count_r[0] & 1'b0);
        free_iq1_found_r = 1'b0;
        for (j = 0; j < IQ_SIZE; j = j + 1) begin
            if (!iq_valid[j]) begin
                if (!free_iq0_found_r) begin
                    free_iq0_found_r = 1'b1;
                    free_iq0_r = j;
                end else if (!free_iq1_found_r) begin
                    free_iq1_found_r = 1'b1;
                    free_iq1_r = j;
                end
            end
        end
    end

    wire rob_has_one_space = (rob_count_r < ROB_SIZE);
    wire rob_has_two_space = (rob_count_r < (ROB_SIZE - 1));
    wire iq_has_one_space  = free_iq0_found_r;
    wire iq_has_two_space  = free_iq0_found_r && free_iq1_found_r;
    wire [TAGW-1:0] dispatch_tag0 = rob_tail_r;
    wire [TAGW-1:0] dispatch_tag1 = rob_tail_r + 5'd1;

reg s0_s1_tv, s0_s2_tv, s1_s1_tv, s1_s2_tv;
    reg [TAGW-1:0] s0_s1_tag, s0_s2_tag, s1_s1_tag, s1_s2_tag;
    reg [31:0] s0_s1_val, s0_s2_val, s1_s1_val, s1_s2_val;
    always @(*) begin
        s0_s1_tv = (cycle_count_r[0] & 1'b0);
        get_src(src1_valid(inst0), slot0_rs1, s0_s1_tv, s0_s1_tag, s0_s1_val);
        get_src(src2_valid(inst0), slot0_rs2, s0_s2_tv, s0_s2_tag, s0_s2_val);
        get_src(src1_valid(inst1), slot1_rs1, s1_s1_tv, s1_s1_tag, s1_s1_val);
        get_src(src2_valid(inst1), slot1_rs2, s1_s2_tv, s1_s2_tag, s1_s2_val);
        if (dst_valid(inst0) && (slot0_rd != 5'd0) && src1_valid(inst1) && (slot0_rd == slot1_rs1)) begin
            s1_s1_tv = 1'b1;
            s1_s1_tag = dispatch_tag0;
            s1_s1_val = 32'd0;
        end
        if (dst_valid(inst0) && (slot0_rd != 5'd0) && src2_valid(inst1) && (slot0_rd == slot1_rs2)) begin
            s1_s2_tv = 1'b1;
            s1_s2_tag = dispatch_tag0;
            s1_s2_val = 32'd0;
        end
    end

    wire slot0_is_branch = (inst0[6:0] == OPC_BRANCH);
    wire slot0_is_jal    = (inst0[6:0] == OPC_JAL);
    wire slot0_is_jalr   = (inst0[6:0] == OPC_JALR);
    wire slot1_is_branch = (inst1[6:0] == OPC_BRANCH);
    wire slot1_is_jal    = (inst1[6:0] == OPC_JAL);
    wire slot1_is_jalr   = (inst1[6:0] == OPC_JALR);

    wire slot0_fast_control = slot0_control && (slot0_is_jal || (slot0_is_jalr && !s0_s1_tv) || (slot0_is_branch && !s0_s1_tv && !s0_s2_tv));
    wire slot1_fast_control = slot1_control && (slot1_is_jal || (slot1_is_jalr && !s1_s1_tv) || (slot1_is_branch && !s1_s1_tv && !s1_s2_tv));
    wire slot0_fast_branch_taken = slot0_is_branch && branch_taken(inst0[14:12], s0_s1_val, s0_s2_val);
    wire slot1_fast_branch_taken = slot1_is_branch && branch_taken(inst1[14:12], s1_s1_val, s1_s2_val);
    wire [31:0] slot0_fast_next_pc = slot0_is_jal  ? (slot0_pc + dec_imm(inst0)) :
                                      slot0_is_jalr ? ((s0_s1_val + dec_imm(inst0)) & 32'hfffffffe) :
                                      (slot0_fast_branch_taken ? (slot0_pc + dec_imm(inst0)) : (slot0_pc + 32'd4));
    wire [31:0] slot1_fast_next_pc = slot1_is_jal  ? (slot1_pc + dec_imm(inst1)) :
                                      slot1_is_jalr ? ((s1_s1_val + dec_imm(inst1)) & 32'hfffffffe) :
                                      (slot1_fast_branch_taken ? (slot1_pc + dec_imm(inst1)) : (slot1_pc + 32'd4));
    wire [31:0] slot0_fast_result = (slot0_is_jal || slot0_is_jalr) ? (slot0_pc + 32'd4) : 32'd0;
    wire [31:0] slot1_fast_result = (slot1_is_jal || slot1_is_jalr) ? (slot1_pc + 32'd4) : 32'd0;
    wire [31:0] slot0_dec_imm = dec_imm(inst0);
    wire [31:0] slot1_dec_imm = dec_imm(inst1);
    wire slot0_branch_predict_taken = slot0_is_branch && !slot0_dec_imm[31];
    wire slot1_branch_predict_taken = slot1_is_branch && !slot1_dec_imm[31];
    wire [31:0] slot0_branch_pred_next_pc = slot0_branch_predict_taken ? (slot0_pc + slot0_dec_imm) : (slot0_pc + 32'd4);
    wire [31:0] slot1_branch_pred_next_pc = slot1_branch_predict_taken ? (slot1_pc + slot1_dec_imm) : (slot1_pc + 32'd4);

    wire dispatch0_valid = rst_n && !halted_r && !branch_wait_r && rob_has_one_space && iq_has_one_space && slot0_legal;
    wire slot0_fast_fallthrough = slot0_fast_control && (slot0_fast_next_pc == slot1_pc);
    wire slot0_allows_slot1 = !slot0_control || slot0_fast_fallthrough;
    wire dispatch1_valid = dispatch0_valid && slot0_allows_slot1 && rob_has_two_space && iq_has_two_space && slot1_legal;
    wire [1:0] dispatch_width = {1'b0, dispatch0_valid} + {1'b0, dispatch1_valid};

    wire dispatch0_fast_control = dispatch0_valid && slot0_fast_control;

    wire dispatch1_fast_control = dispatch1_valid && slot1_fast_control;
    wire dispatch0_pred_branch = dispatch0_valid && slot0_is_branch && !slot0_fast_control;
    wire dispatch1_pred_branch = dispatch1_valid && slot1_is_branch && !slot1_fast_control;
    wire dispatch0_to_iq = dispatch0_valid && !dispatch0_fast_control;
    wire dispatch1_to_iq = dispatch1_valid && !dispatch1_fast_control;
    wire [1:0] iq_dispatch_width = {1'b0, dispatch0_to_iq} + {1'b0, dispatch1_to_iq};

    wire [TAGW-1:0] rob_head_plus1 = rob_head_r + 5'd1;
    wire [TAGW-1:0] rob_head_plus2 = rob_head_r + 5'd2;
    wire [TAGW-1:0] rob_head_plus3 = rob_head_r + 5'd3;
    wire commit0_ready = rob_valid[rob_head_r] && rob_done[rob_head_r];
    wire commit0_terminal = commit0_ready && rob_terminal[rob_head_r];
    wire commit0_retire = commit0_ready && !rob_terminal[rob_head_r];
    wire commit1_ready = commit0_retire && rob_valid[rob_head_plus1] && rob_done[rob_head_plus1];
    wire commit1_terminal = commit1_ready && rob_terminal[rob_head_plus1];
    wire commit1_retire = commit1_ready && !rob_terminal[rob_head_plus1];
    wire commit2_ready = commit1_retire && rob_valid[rob_head_plus2] && rob_done[rob_head_plus2];
    wire commit2_terminal = commit2_ready && rob_terminal[rob_head_plus2];
    wire commit2_retire = commit2_ready && !rob_terminal[rob_head_plus2];
    wire commit3_ready = commit2_retire && rob_valid[rob_head_plus3] && rob_done[rob_head_plus3];
    wire commit3_terminal = commit3_ready && rob_terminal[rob_head_plus3];
    wire commit3_retire = commit3_ready && !rob_terminal[rob_head_plus3];
    wire [2:0] commit_width = {2'b0, commit0_retire} + {2'b0, commit1_retire} + {2'b0, commit2_retire} + {2'b0, commit3_retire};

    reg issue0_sel_r;
    reg issue1_sel_r;
    reg [TAGW-1:0] issue_idx0_r;
    reg [TAGW-1:0] issue_idx1_r;
    reg issue0_ooo_r;
    reg issue1_ooo_r;
    always @(*) begin
        issue0_sel_r = (cycle_count_r[0] & 1'b0);
        issue1_sel_r = 1'b0;
        issue_idx0_r = 5'd0;
        issue_idx1_r = 5'd0;
        issue0_ooo_r = 1'b0;
        issue1_ooo_r = 1'b0;
        for (j = 0; j < IQ_SIZE; j = j + 1) begin
            if (iq_can_issue(j)) begin
                if (!issue0_sel_r) begin
                    issue0_sel_r = 1'b1;
                    issue_idx0_r = j;
                    issue0_ooo_r = has_older_not_done(iq_rob_tag[j]);
                end else if (!issue1_sel_r && (j != issue_idx0_r)) begin
                    issue1_sel_r = 1'b1;
                    issue_idx1_r = j;
                    issue1_ooo_r = has_older_not_done(iq_rob_tag[j]);
                end
            end
        end
    end

    wire issue0 = issue0_sel_r;
    wire issue1 = issue1_sel_r;
    wire [31:0] exec0_src1 = src1_value_fn(issue_idx0_r) ^ {32{cycle_count_r[0] & 1'b0}};
    wire [31:0] exec0_src2 = src2_value_fn(issue_idx0_r) ^ {32{cycle_count_r[0] & 1'b0}};
    wire [31:0] exec1_src1 = src1_value_fn(issue_idx1_r) ^ {32{cycle_count_r[0] & 1'b0}};
    wire [31:0] exec1_src2 = src2_value_fn(issue_idx1_r) ^ {32{cycle_count_r[0] & 1'b0}};
    wire [31:0] exec0_alu_a = iq_is_lui[issue_idx0_r] ? 32'b0 : ((iq_is_auipc[issue_idx0_r] || iq_is_jal[issue_idx0_r]) ? iq_pc[issue_idx0_r] : exec0_src1);
    wire [31:0] exec1_alu_a = iq_is_lui[issue_idx1_r] ? 32'b0 : ((iq_is_auipc[issue_idx1_r] || iq_is_jal[issue_idx1_r]) ? iq_pc[issue_idx1_r] : exec1_src1);
    wire [31:0] exec0_alu_b = ((iq_inst[issue_idx0_r][6:0] == OPC_OP) || iq_is_branch[issue_idx0_r]) ? exec0_src2 : iq_imm[issue_idx0_r];
    wire [31:0] exec1_alu_b = ((iq_inst[issue_idx1_r][6:0] == OPC_OP) || iq_is_branch[issue_idx1_r]) ? exec1_src2 : iq_imm[issue_idx1_r];
    wire [31:0] exec0_alu_result = alu_exec(iq_alu_op[issue_idx0_r], exec0_alu_a, exec0_alu_b);
    wire [31:0] exec1_alu_result = alu_exec(iq_alu_op[issue_idx1_r], exec1_alu_a, exec1_alu_b);
    wire exec0_load = issue0 && iq_is_load[issue_idx0_r];
    wire exec1_load = issue1 && iq_is_load[issue_idx1_r];
    wire exec0_store = issue0 && iq_is_store[issue_idx0_r];
    wire exec1_store = issue1 && iq_is_store[issue_idx1_r];
    wire exec0_control = issue0 && (iq_is_branch[issue_idx0_r] || iq_is_jal[issue_idx0_r] || iq_is_jalr[issue_idx0_r]);
    wire exec1_control = issue1 && (iq_is_branch[issue_idx1_r] || iq_is_jal[issue_idx1_r] || iq_is_jalr[issue_idx1_r]);
    wire [31:0] exec0_mem_addr = exec0_src1 + iq_imm[issue_idx0_r];
    wire [31:0] exec1_mem_addr = exec1_src1 + iq_imm[issue_idx1_r];
    wire exec0_branch_taken = iq_is_branch[issue_idx0_r] && branch_taken(iq_funct3[issue_idx0_r], exec0_src1, exec0_src2);
    wire exec1_branch_taken = iq_is_branch[issue_idx1_r] && branch_taken(iq_funct3[issue_idx1_r], exec1_src1, exec1_src2);
    wire [31:0] exec0_ctrl_next_pc = iq_is_jal[issue_idx0_r] ? (iq_pc[issue_idx0_r] + iq_imm[issue_idx0_r]) : (iq_is_jalr[issue_idx0_r] ? ((exec0_src1 + iq_imm[issue_idx0_r]) & 32'hfffffffe) : (exec0_branch_taken ? (iq_pc[issue_idx0_r] + iq_imm[issue_idx0_r]) : (iq_pc[issue_idx0_r] + 32'd4)));
    wire [31:0] exec1_ctrl_next_pc = iq_is_jal[issue_idx1_r] ? (iq_pc[issue_idx1_r] + iq_imm[issue_idx1_r]) : (iq_is_jalr[issue_idx1_r] ? ((exec1_src1 + iq_imm[issue_idx1_r]) & 32'hfffffffe) : (exec1_branch_taken ? (iq_pc[issue_idx1_r] + iq_imm[issue_idx1_r]) : (iq_pc[issue_idx1_r] + 32'd4)));
    wire exec0_redirect = exec0_control && (!iq_predicted[issue_idx0_r] || (exec0_ctrl_next_pc != iq_pred_next_pc[issue_idx0_r]));
    wire exec1_redirect = exec1_control && (!iq_predicted[issue_idx1_r] || (exec1_ctrl_next_pc != iq_pred_next_pc[issue_idx1_r]));
    wire ctrl_exec_valid = exec0_redirect || exec1_redirect;
    wire [31:0] ctrl_exec_next_pc = exec0_redirect ? exec0_ctrl_next_pc : exec1_ctrl_next_pc;
    wire [31:0] pc_after_dispatch = dispatch1_fast_control ? slot1_fast_next_pc :
                                  (dispatch1_pred_branch ? slot1_branch_pred_next_pc :
                                  (dispatch1_valid ? (slot1_control ? pc_r : (pc_r + 32'd8)) :
                                  (dispatch0_fast_control ? slot0_fast_next_pc :
                                  (dispatch0_pred_branch ? slot0_branch_pred_next_pc :
                                  (dispatch0_valid ? (slot0_control ? pc_r : (pc_r + 32'd4)) : pc_r)))));
    wire [31:0] fetch_next_pc = ctrl_exec_valid ? ctrl_exec_next_pc : pc_after_dispatch;

    assign inst_bram_addr0 = (!rst_n) ? RESET_PC : fetch_next_pc;
    assign inst_bram_addr1 = (!rst_n) ? (RESET_PC + 32'd4) : (fetch_next_pc + 32'd4);

    wire [31:0] exec0_result = (iq_is_jal[issue_idx0_r] || iq_is_jalr[issue_idx0_r]) ? (iq_pc[issue_idx0_r] + 32'd4) : exec0_alu_result;
    wire [31:0] exec1_result = (iq_is_jal[issue_idx1_r] || iq_is_jalr[issue_idx1_r]) ? (iq_pc[issue_idx1_r] + 32'd4) : exec1_alu_result;
    wire [31:0] load0_value = load_extend(data0_bram_rd_data, load0_funct3_r, load0_addr_lsb_r);
    wire [31:0] load1_value = load_extend(data1_bram_rd_data, load1_funct3_r, load1_addr_lsb_r);

    wire terminal0 = slot0_terminal;
    wire slot0_redirect = ctrl_exec_valid;
    wire slot0_load_to_slot1_dep = 1'b0;
    wire same_mem_word = 1'b0;
    wire frontend_stall = rst_n && !halted_r && !dispatch0_valid && !branch_wait_r;
    wire backend_stall = rst_n && !halted_r && branch_wait_r && !ctrl_exec_valid;
    wire stall_debug = frontend_stall || backend_stall;

    assign data0_bram_wr_en = exec0_store;
    assign data1_bram_wr_en = exec1_store;
    assign data0_bram_rd_en = exec0_load;
    assign data1_bram_rd_en = exec1_load;
    assign data0_bram_addr = exec0_store ? exec0_mem_addr : (exec0_load ? exec0_mem_addr : {bitwidth{1'b0}});
    assign data1_bram_addr = exec1_store ? exec1_mem_addr : (exec1_load ? exec1_mem_addr : {bitwidth{1'b0}});
    assign data0_bram_wr_data = exec0_store ? store_data(exec0_src2, iq_funct3[issue_idx0_r], exec0_mem_addr[1:0]) : {bitwidth{1'b0}};
    assign data1_bram_wr_data = exec1_store ? store_data(exec1_src2, iq_funct3[issue_idx1_r], exec1_mem_addr[1:0]) : {bitwidth{1'b0}};
    assign data0_bram_wr_byte_mask = exec0_store ? store_mask(iq_funct3[issue_idx0_r], exec0_mem_addr[1:0]) : 4'b0000;
    assign data1_bram_wr_byte_mask = exec1_store ? store_mask(iq_funct3[issue_idx1_r], exec1_mem_addr[1:0]) : 4'b0000;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc_r <= RESET_PC;
            halted_r <= 1'b0;
            branch_wait_r <= 1'b0;
            rob_head_r <= 5'd0;
            rob_tail_r <= 5'd0;
            rob_count_r <= 6'd0;
            iq_count_r <= 6'd0;
            cycle_count_r <= 32'd0;
            instret_count_r <= 32'd0;
            ooo_issue_count_r <= 32'd0;
            dispatch_count_r <= 32'd0;
            load0_valid_r <= 1'b0;
            load1_valid_r <= 1'b0;
            load0_tag_r <= 5'd0;
            load1_tag_r <= 5'd0;
            load0_funct3_r <= 3'd0;
            load1_funct3_r <= 3'd0;
            load0_addr_lsb_r <= 2'd0;
            load1_addr_lsb_r <= 2'd0;
            for (i = 0; i < 32; i = i + 1) begin
                regs[i] <= 32'd0;
                rat_valid[i] <= 1'b0;
                rat_tag[i] <= 5'd0;
            end
            for (i = 0; i < ROB_SIZE; i = i + 1) begin
                rob_valid[i] <= 1'b0;
                rob_done[i] <= 1'b0;
                rob_dst_valid[i] <= 1'b0;
                rob_rd[i] <= 5'd0;
                rob_value[i] <= 32'd0;
                rob_pc[i] <= 32'd0;
                rob_inst[i] <= 32'd0;
                rob_is_store[i] <= 1'b0;
                rob_store_addr_valid[i] <= 1'b0;
                rob_store_addr[i] <= 32'd0;
                rob_store_data[i] <= 32'd0;
                rob_store_mask[i] <= 4'd0;
                rob_terminal[i] <= 1'b0;
            end
            for (i = 0; i < IQ_SIZE; i = i + 1) begin
                iq_valid[i] <= 1'b0;
                iq_issued[i] <= 1'b0;
                iq_rob_tag[i] <= 5'd0;
                iq_pc[i] <= 32'd0;
                iq_inst[i] <= 32'd0;
                iq_imm[i] <= 32'd0;
                iq_alu_op[i] <= ALU_NONE;
                iq_funct3[i] <= 3'd0;
                iq_src1_tag_valid[i] <= 1'b0;
                iq_src1_tag[i] <= 5'd0;
                iq_src1_value[i] <= 32'd0;
                iq_src2_tag_valid[i] <= 1'b0;
                iq_src2_tag[i] <= 5'd0;
                iq_src2_value[i] <= 32'd0;
                iq_dst_valid[i] <= 1'b0;
                iq_is_load[i] <= 1'b0;
                iq_is_store[i] <= 1'b0;
                iq_is_branch[i] <= 1'b0;
                iq_is_jal[i] <= 1'b0;
                iq_is_jalr[i] <= 1'b0;
                iq_is_lui[i] <= 1'b0;
                iq_is_auipc[i] <= 1'b0;
                iq_terminal[i] <= 1'b0;
                iq_predicted[i] <= 1'b0;
                iq_pred_next_pc[i] <= 32'd0;
            end
        end else if (!halted_r) begin
            cycle_count_r <= cycle_count_r + 32'd1;
            instret_count_r <= instret_count_r + commit_width;
            dispatch_count_r <= dispatch_count_r + dispatch_width;
            ooo_issue_count_r <= ooo_issue_count_r + {31'b0, (issue0 && issue0_ooo_r)} + {31'b0, (issue1 && issue1_ooo_r)};

            if (load0_valid_r) begin
                rob_done[load0_tag_r] <= 1'b1;
                rob_value[load0_tag_r] <= load0_value;
            end
            if (load1_valid_r) begin
                rob_done[load1_tag_r] <= 1'b1;
                rob_value[load1_tag_r] <= load1_value;
            end
            load0_valid_r <= 1'b0;
            load1_valid_r <= 1'b0;

            if (issue0) begin
                iq_valid[issue_idx0_r] <= 1'b0;
                iq_issued[issue_idx0_r] <= 1'b1;
                if (exec0_load) begin
                    load0_valid_r <= 1'b1;
                    load0_tag_r <= iq_rob_tag[issue_idx0_r];
                    load0_funct3_r <= iq_funct3[issue_idx0_r];
                    load0_addr_lsb_r <= exec0_mem_addr[1:0];
                end else begin
                    rob_done[iq_rob_tag[issue_idx0_r]] <= 1'b1;
                    if (exec0_store) begin
                        rob_store_addr[iq_rob_tag[issue_idx0_r]] <= exec0_mem_addr;
                        rob_store_addr_valid[iq_rob_tag[issue_idx0_r]] <= 1'b1;
                        rob_store_data[iq_rob_tag[issue_idx0_r]] <= store_data(exec0_src2, iq_funct3[issue_idx0_r], exec0_mem_addr[1:0]);
                        rob_store_mask[iq_rob_tag[issue_idx0_r]] <= store_mask(iq_funct3[issue_idx0_r], exec0_mem_addr[1:0]);
                    end else begin
                        rob_value[iq_rob_tag[issue_idx0_r]] <= exec0_result;
                    end
                end
            end

            if (issue1) begin
                iq_valid[issue_idx1_r] <= 1'b0;
                iq_issued[issue_idx1_r] <= 1'b1;
                if (exec1_load) begin
                    load1_valid_r <= 1'b1;
                    load1_tag_r <= iq_rob_tag[issue_idx1_r];
                    load1_funct3_r <= iq_funct3[issue_idx1_r];
                    load1_addr_lsb_r <= exec1_mem_addr[1:0];
                end else begin
                    rob_done[iq_rob_tag[issue_idx1_r]] <= 1'b1;
                    if (exec1_store) begin
                        rob_store_addr[iq_rob_tag[issue_idx1_r]] <= exec1_mem_addr;
                        rob_store_addr_valid[iq_rob_tag[issue_idx1_r]] <= 1'b1;
                        rob_store_data[iq_rob_tag[issue_idx1_r]] <= store_data(exec1_src2, iq_funct3[issue_idx1_r], exec1_mem_addr[1:0]);
                        rob_store_mask[iq_rob_tag[issue_idx1_r]] <= store_mask(iq_funct3[issue_idx1_r], exec1_mem_addr[1:0]);
                    end else begin
                        rob_value[iq_rob_tag[issue_idx1_r]] <= exec1_result;
                    end
                end
            end

            pc_r <= fetch_next_pc;
            if (ctrl_exec_valid || dispatch0_fast_control || dispatch1_fast_control) begin
                branch_wait_r <= 1'b0;
            end else if (dispatch1_valid && slot1_control && !dispatch1_fast_control && !dispatch1_pred_branch) begin
                branch_wait_r <= 1'b1;
            end else if (dispatch0_valid && slot0_control && !dispatch0_fast_control && !dispatch0_pred_branch) begin
                branch_wait_r <= 1'b1;
            end

            if (commit0_retire) begin
                if (rob_dst_valid[rob_head_r] && (rob_rd[rob_head_r] != 5'd0)) begin
                    regs[rob_rd[rob_head_r]] <= rob_value[rob_head_r];
                    if (rat_valid[rob_rd[rob_head_r]] && (rat_tag[rob_rd[rob_head_r]] == rob_head_r)) rat_valid[rob_rd[rob_head_r]] <= 1'b0;
                end
                rob_valid[rob_head_r] <= 1'b0;
            end
            if (commit1_retire) begin
                if (rob_dst_valid[rob_head_plus1] && (rob_rd[rob_head_plus1] != 5'd0)) begin
                    regs[rob_rd[rob_head_plus1]] <= rob_value[rob_head_plus1];
                    if (rat_valid[rob_rd[rob_head_plus1]] && (rat_tag[rob_rd[rob_head_plus1]] == rob_head_plus1)) rat_valid[rob_rd[rob_head_plus1]] <= 1'b0;
                end
                rob_valid[rob_head_plus1] <= 1'b0;
            end
            if (commit2_retire) begin
                if (rob_dst_valid[rob_head_plus2] && (rob_rd[rob_head_plus2] != 5'd0)) begin
                    regs[rob_rd[rob_head_plus2]] <= rob_value[rob_head_plus2];
                    if (rat_valid[rob_rd[rob_head_plus2]] && (rat_tag[rob_rd[rob_head_plus2]] == rob_head_plus2)) rat_valid[rob_rd[rob_head_plus2]] <= 1'b0;
                end
                rob_valid[rob_head_plus2] <= 1'b0;
            end
            if (commit3_retire) begin
                if (rob_dst_valid[rob_head_plus3] && (rob_rd[rob_head_plus3] != 5'd0)) begin
                    regs[rob_rd[rob_head_plus3]] <= rob_value[rob_head_plus3];
                    if (rat_valid[rob_rd[rob_head_plus3]] && (rat_tag[rob_rd[rob_head_plus3]] == rob_head_plus3)) rat_valid[rob_rd[rob_head_plus3]] <= 1'b0;
                end
                rob_valid[rob_head_plus3] <= 1'b0;
            end
            regs[0] <= 32'd0;

            if (commit3_retire) rob_head_r <= rob_head_r + 5'd4;
            else if (commit2_retire) rob_head_r <= rob_head_r + 5'd3;
            else if (commit1_retire) rob_head_r <= rob_head_r + 5'd2;
            else if (commit0_retire) rob_head_r <= rob_head_r + 5'd1;
            rob_count_r <= rob_count_r + {4'd0, dispatch_width} - {3'd0, commit_width};
            iq_count_r <= iq_count_r + {4'd0, iq_dispatch_width} - ({5'd0, issue0} + {5'd0, issue1});

            if (dispatch0_valid) begin
                fill_rob(dispatch_tag0, slot0_pc, inst0, slot0_terminal);
                                if (dispatch0_fast_control) begin
                    rob_done[dispatch_tag0] <= 1'b1;
                    rob_value[dispatch_tag0] <= slot0_fast_result;
                end else begin
                    fill_iq(free_iq0_r, dispatch_tag0, slot0_pc, inst0, s0_s1_tv, s0_s1_tag, s0_s1_val, s0_s2_tv, s0_s2_tag, s0_s2_val, slot0_terminal);
                    if (dispatch0_pred_branch) begin
                        iq_predicted[free_iq0_r] <= 1'b1;
                        iq_pred_next_pc[free_iq0_r] <= slot0_branch_pred_next_pc;
                    end
                end
                if ((inst0[6:0] == OPC_STORE) && !s0_s1_tv) begin
                    rob_store_addr[dispatch_tag0] <= s0_s1_val + dec_imm(inst0);
                    rob_store_addr_valid[dispatch_tag0] <= 1'b1;
                end
                if (dst_valid(inst0)) begin
                    rat_valid[slot0_rd] <= 1'b1;
                    rat_tag[slot0_rd] <= dispatch_tag0;
                end
            end
            if (dispatch1_valid) begin
                fill_rob(dispatch_tag1, slot1_pc, inst1, slot1_terminal);
                                if (dispatch1_fast_control) begin
                    rob_done[dispatch_tag1] <= 1'b1;
                    rob_value[dispatch_tag1] <= slot1_fast_result;
                end else begin
                    fill_iq(free_iq1_r, dispatch_tag1, slot1_pc, inst1, s1_s1_tv, s1_s1_tag, s1_s1_val, s1_s2_tv, s1_s2_tag, s1_s2_val, slot1_terminal);
                    if (dispatch1_pred_branch) begin
                        iq_predicted[free_iq1_r] <= 1'b1;
                        iq_pred_next_pc[free_iq1_r] <= slot1_branch_pred_next_pc;
                    end
                end
                if ((inst1[6:0] == OPC_STORE) && !s1_s1_tv) begin
                    rob_store_addr[dispatch_tag1] <= s1_s1_val + dec_imm(inst1);
                    rob_store_addr_valid[dispatch_tag1] <= 1'b1;
                end
                if (dst_valid(inst1)) begin
                    rat_valid[slot1_rd] <= 1'b1;
                    rat_tag[slot1_rd] <= dispatch_tag1;
                end
            end
            if (dispatch1_valid) rob_tail_r <= rob_tail_r + 5'd2;
            else if (dispatch0_valid) rob_tail_r <= rob_tail_r + 5'd1;

            if (commit0_terminal || commit1_terminal || commit2_terminal || commit3_terminal) begin
                halted_r <= 1'b1;
`ifndef SYNTHESIS
                $display("TEST7_DONE cycles=%0d retired=%0d ipc_x100=%0d mips_at_100mhz_x100=%0d pc=%h ooo_issues=%0d", cycle_count_r + 32'd1, instret_count_r + commit_width, ((instret_count_r + commit_width) * 100) / (cycle_count_r + 32'd1), ((instret_count_r + commit_width) * 10000) / (cycle_count_r + 32'd1), pc_r, ooo_issue_count_r);
                $display("REG x1=%h x2=%h x3=%h x4=%h x5=%h x30=%h x31=%h", regs[1], regs[2], regs[3], regs[4], regs[5], regs[30], regs[31]);
`endif
            end
        end
    end
endmodule





























