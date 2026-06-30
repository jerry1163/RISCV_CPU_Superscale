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
    output [bitwidth-1:0] data0_bram_wr_addr,
    output [bitwidth-1:0] data1_bram_wr_addr,
    output [3:0] data0_bram_wr_byte_mask,
    output [3:0] data1_bram_wr_byte_mask,
    output data0_bram_wr_en,
    output data1_bram_wr_en,
    output data0_bram_rd_en,
    output data1_bram_rd_en
    );

    // Synth-friendly OoO window: keep ROB deep for throughput, reduce IQ/SB CAM fanout for Vivado runtime.
    localparam integer ROB_SIZE = 32;
    localparam integer IQ_SIZE  = 24;
    localparam integer TAGW     = 5;
    localparam integer SB_SIZE  = 16;
    localparam integer SBW      = 4;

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
    (* max_fanout = 16 *) reg branch_wait_r;
    (* max_fanout = 16 *) reg redirect_pending_r;
    reg [bitwidth-1:0] redirect_pc_r;
    reg rat_flush_valid_r;
    reg [TAGW-1:0] rat_flush_tag_r;
    reg [5:0] rat_flush_distance_r;
    (* max_fanout = 16 *) reg core_flush_valid_r;
    reg [TAGW-1:0] core_flush_tag_r;
    reg [5:0] core_flush_distance_r;
    reg [5:0] core_flush_keep_rob_count_r;
    reg [5:0] core_flush_keep_iq_count_r;
    reg [bitwidth-1:0] regs [0:31];

    (* keep = "true" *) reg [31:0] cycle_count_r;
    (* keep = "true" *) reg [31:0] instret_count_r;
    (* keep = "true" *) reg [31:0] ooo_issue_count_r;
    (* keep = "true" *) reg [31:0] dispatch_count_r;

    reg fe_valid_r;
    reg [31:0] fe_pc_r;
    reg [31:0] fe_pc_plus4_r;
    reg [31:0] fe_pc_plus8_r;
    reg [31:0] fe_inst0_r;
    reg [31:0] fe_inst1_r;
    reg fe_slot0_legal_r;
    reg fe_slot1_legal_r;
    reg fe_slot0_control_r;
    reg fe_slot1_control_r;
    reg fe_slot0_is_jal_r;
    reg fe_slot1_is_jal_r;
    reg fe_slot0_is_branch_r;
    reg fe_slot1_is_branch_r;
    reg [31:0] fe_slot0_jal_target_r;
    reg [31:0] fe_slot1_jal_target_r;
    reg [31:0] fe_slot0_branch_pred_pc_r;
    reg [31:0] fe_slot1_branch_pred_pc_r;

    reg [TAGW-1:0] rob_head_r;
    reg [TAGW-1:0] rob_tail_r;
    reg [5:0] rob_count_r;
    (* max_fanout = 16 *) reg rob_valid [0:ROB_SIZE-1];
    (* max_fanout = 16 *) reg rob_done [0:ROB_SIZE-1];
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
    (* max_fanout = 16 *) reg iq_valid [0:IQ_SIZE-1];
    (* max_fanout = 16 *) reg iq_issued [0:IQ_SIZE-1];
    reg [TAGW-1:0] iq_rob_tag [0:IQ_SIZE-1];
    reg [31:0] iq_pc [0:IQ_SIZE-1];
    reg [31:0] iq_inst [0:IQ_SIZE-1];
    reg [31:0] iq_imm [0:IQ_SIZE-1];
    reg [4:0] iq_alu_op [0:IQ_SIZE-1];
    reg [2:0] iq_funct3 [0:IQ_SIZE-1];
    (* max_fanout = 16 *) reg iq_src1_tag_valid [0:IQ_SIZE-1];
    reg [TAGW-1:0] iq_src1_tag [0:IQ_SIZE-1];
    reg [31:0] iq_src1_value [0:IQ_SIZE-1];
    (* max_fanout = 16 *) reg iq_src1_ready [0:IQ_SIZE-1];
    (* max_fanout = 16 *) reg iq_src2_tag_valid [0:IQ_SIZE-1];
    reg [TAGW-1:0] iq_src2_tag [0:IQ_SIZE-1];
    reg [31:0] iq_src2_value [0:IQ_SIZE-1];
    (* max_fanout = 16 *) reg iq_src2_ready [0:IQ_SIZE-1];
    (* max_fanout = 16 *) reg iq_mem_ready [0:IQ_SIZE-1];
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


    reg sb_wr0_valid_r;
    reg sb_wr1_valid_r;
    reg [31:0] sb_wr0_addr_r;
    reg [31:0] sb_wr1_addr_r;
    reg [31:0] sb_wr0_data_r;
    reg [31:0] sb_wr1_data_r;
    reg [3:0] sb_wr0_mask_r;
    reg [3:0] sb_wr1_mask_r;


    reg ex0_valid_r;
    reg ex1_valid_r;
    reg [TAGW-1:0] ex0_rob_tag_r;
    reg [TAGW-1:0] ex1_rob_tag_r;
    reg [31:0] ex0_pc_r;
    reg [31:0] ex1_pc_r;
    reg [31:0] ex0_inst_r;
    reg [31:0] ex1_inst_r;
    reg [31:0] ex0_imm_r;
    reg [31:0] ex1_imm_r;
    reg [4:0] ex0_alu_op_r;
    reg [4:0] ex1_alu_op_r;
    reg [2:0] ex0_funct3_r;
    reg [2:0] ex1_funct3_r;
    reg [31:0] ex0_src1_r;
    reg [31:0] ex1_src1_r;
    reg [31:0] ex0_src2_r;
    reg [31:0] ex1_src2_r;
    reg ex0_dst_valid_r;
    reg ex1_dst_valid_r;
    reg ex0_is_load_r;
    reg ex1_is_load_r;
    reg ex0_is_store_r;
    reg ex1_is_store_r;
    reg ex0_is_branch_r;
    reg ex1_is_branch_r;
    reg ex0_is_jal_r;
    reg ex1_is_jal_r;
    reg ex0_is_jalr_r;
    reg ex1_is_jalr_r;
    reg ex0_is_lui_r;
    reg ex1_is_lui_r;
    reg ex0_is_auipc_r;
    reg ex1_is_auipc_r;
    reg ex0_predicted_r;
    reg ex1_predicted_r;
    reg [31:0] ex0_pred_next_pc_r;
    reg [31:0] ex1_pred_next_pc_r;

    reg wb0_valid_r;
    reg wb1_valid_r;
    reg [TAGW-1:0] wb0_rob_tag_r;
    reg [TAGW-1:0] wb1_rob_tag_r;
    reg wb0_dst_valid_r;
    reg wb1_dst_valid_r;
    reg wb0_is_store_r;
    reg wb1_is_store_r;
    reg [31:0] wb0_value_r;
    reg [31:0] wb1_value_r;
    reg [31:0] wb0_store_addr_r;
    reg [31:0] wb1_store_addr_r;
    reg [31:0] wb0_store_data_r;
    reg [31:0] wb1_store_data_r;
    reg [3:0] wb0_store_mask_r;
    reg [3:0] wb1_store_mask_r;

    wire [31:0] load0_value;
    wire [31:0] load1_value;
    wire exec0_load;
    wire exec1_load;
    wire exec0_store;
    wire exec1_store;
    wire exec0_control;
    wire exec1_control;
    wire [31:0] exec0_mem_addr;
    wire [31:0] exec1_mem_addr;
    wire exec0_branch_taken;
    wire exec1_branch_taken;
    wire [31:0] exec0_ctrl_next_pc;
    wire [31:0] exec1_ctrl_next_pc;
    wire exec0_redirect;
    wire exec1_redirect;
    wire [31:0] exec0_alu_result;
    wire [31:0] exec1_alu_result;
    wire [31:0] exec0_result;
    wire [31:0] exec1_result;
    wire ctrl_exec_valid;
    wire ex0_wb_valid;
    wire ex1_wb_valid;
    wire [TAGW-1:0] ex0_wb_tag;
    wire [TAGW-1:0] ex1_wb_tag;
    wire [31:0] ex0_wb_value;
    wire [31:0] ex1_wb_value;


    integer i;
    integer j;
    integer r;
    integer q;
    integer s;
    integer p;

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
        integer k;
        begin
            // Conservative memory disambiguation: only unknown older stores block a load.
            older_store_blocks_load = 1'b0;
            for (k = 0; k < ROB_SIZE; k = k + 1) begin
                if (rob_valid[k] && rob_is_store[k] && !rob_store_addr_valid[k] && (rob_distance(k) < rob_distance(tag))) begin
                    older_store_blocks_load = 1'b1;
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
            iq_src1_ready[idx] <= !s1_tv;
            iq_src2_tag_valid[idx] <= s2_tv;
            iq_src2_tag[idx] <= s2_tag;
            iq_src2_value[idx] <= s2_val;
            iq_src2_ready[idx] <= !s2_tv;
            iq_dst_valid[idx] <= dst_valid(ins);
            iq_is_load[idx] <= (ins[6:0] == OPC_LOAD);
            iq_is_store[idx] <= (ins[6:0] == OPC_STORE);
            iq_mem_ready[idx] <= (ins[6:0] != OPC_LOAD) || !older_store_blocks_load(tag);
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
            rob_terminal[tag] <= terminal;        end
    endtask


    wire [31:0] slot0_inst = fe_inst0_r;
    wire [31:0] slot1_inst = fe_inst1_r;
    wire [31:0] slot0_pc = fe_pc_r;
    wire [31:0] slot1_pc = fe_pc_plus4_r;
    wire [31:0] raw_slot1_pc = pc_r + 32'd4;

    wire fe_slot0_legal_pre;
    wire fe_slot1_legal_pre;
    wire fe_slot0_control_pre;
    wire fe_slot1_control_pre;
    wire fe_slot0_is_branch_pre;
    wire fe_slot1_is_branch_pre;
    wire fe_slot0_is_jal_pre;
    wire fe_slot1_is_jal_pre;
    wire fe_slot0_is_jalr_pre;
    wire fe_slot1_is_jalr_pre;
    wire fe_slot0_branch_taken_pre;
    wire fe_slot1_branch_taken_pre;
    wire [31:0] fe_slot0_jal_target_pre;
    wire [31:0] fe_slot1_jal_target_pre;
    wire [31:0] fe_slot0_branch_pred_pc_pre;
    wire [31:0] fe_slot1_branch_pred_pc_pre;

    riscv_ooo_frontend_decode u_fe_slot0_predecode(
        .pc(pc_r),
        .inst(inst0),
        .legal(fe_slot0_legal_pre),
        .is_control(fe_slot0_control_pre),
        .is_branch(fe_slot0_is_branch_pre),
        .is_jal(fe_slot0_is_jal_pre),
        .is_jalr(fe_slot0_is_jalr_pre),
        .branch_predict_taken(fe_slot0_branch_taken_pre),
        .jal_target(fe_slot0_jal_target_pre),
        .branch_pred_next_pc(fe_slot0_branch_pred_pc_pre)
    );

    riscv_ooo_frontend_decode u_fe_slot1_predecode(
        .pc(raw_slot1_pc),
        .inst(inst1),
        .legal(fe_slot1_legal_pre),
        .is_control(fe_slot1_control_pre),
        .is_branch(fe_slot1_is_branch_pre),
        .is_jal(fe_slot1_is_jal_pre),
        .is_jalr(fe_slot1_is_jalr_pre),
        .branch_predict_taken(fe_slot1_branch_taken_pre),
        .jal_target(fe_slot1_jal_target_pre),
        .branch_pred_next_pc(fe_slot1_branch_pred_pc_pre)
    );
    wire [4:0] slot0_rs1;
    wire [4:0] slot0_rs2;
    wire [4:0] slot0_rd;
    wire [2:0] slot0_funct3;
    wire [31:0] slot0_dec_imm;
    wire [4:0] slot0_alu_op;
    wire slot0_src1_valid;
    wire slot0_src2_valid;
    wire slot0_dst_valid;
    wire slot0_legal;
    wire slot0_control;
    wire slot0_is_load;
    wire slot0_is_store;
    wire slot0_is_branch;
    wire slot0_is_jal;
    wire slot0_is_jalr;
    wire slot0_is_lui;
    wire slot0_is_auipc;
    wire [4:0] slot1_rs1;
    wire [4:0] slot1_rs2;
    wire [4:0] slot1_rd;
    wire [2:0] slot1_funct3;
    wire [31:0] slot1_dec_imm;
    wire [4:0] slot1_alu_op;
    wire slot1_src1_valid;
    wire slot1_src2_valid;
    wire slot1_dst_valid;
    wire slot1_legal;
    wire slot1_control;
    wire slot1_is_load;
    wire slot1_is_store;
    wire slot1_is_branch;
    wire slot1_is_jal;
    wire slot1_is_jalr;
    wire slot1_is_lui;
    wire slot1_is_auipc;

    riscv_ooo_decode u_slot0_decode(
        .inst(slot0_inst),
        .rs1(slot0_rs1),
        .rs2(slot0_rs2),
        .rd(slot0_rd),
        .funct3(slot0_funct3),
        .imm(slot0_dec_imm),
        .alu_op(slot0_alu_op),
        .src1_valid(slot0_src1_valid),
        .src2_valid(slot0_src2_valid),
        .dst_valid(slot0_dst_valid),
        .legal(slot0_legal),
        .is_control(slot0_control),
        .is_load(slot0_is_load),
        .is_store(slot0_is_store),
        .is_branch(slot0_is_branch),
        .is_jal(slot0_is_jal),
        .is_jalr(slot0_is_jalr),
        .is_lui(slot0_is_lui),
        .is_auipc(slot0_is_auipc)
    );

    riscv_ooo_decode u_slot1_decode(
        .inst(slot1_inst),
        .rs1(slot1_rs1),
        .rs2(slot1_rs2),
        .rd(slot1_rd),
        .funct3(slot1_funct3),
        .imm(slot1_dec_imm),
        .alu_op(slot1_alu_op),
        .src1_valid(slot1_src1_valid),
        .src2_valid(slot1_src2_valid),
        .dst_valid(slot1_dst_valid),
        .legal(slot1_legal),
        .is_control(slot1_control),
        .is_load(slot1_is_load),
        .is_store(slot1_is_store),
        .is_branch(slot1_is_branch),
        .is_jal(slot1_is_jal),
        .is_jalr(slot1_is_jalr),
        .is_lui(slot1_is_lui),
        .is_auipc(slot1_is_auipc)
    );

    wire slot0_terminal = (slot0_pc == TERMINAL_PC) && (slot0_inst == 32'h00000f6f);
    wire slot1_terminal = (slot1_pc == TERMINAL_PC) && (slot1_inst == 32'h00000f6f);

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

    reg [ROB_SIZE-1:0] rob_valid_bus;
    reg [ROB_SIZE-1:0] rob_done_bus;
    reg [ROB_SIZE-1:0] rob_terminal_bus;
    reg [ROB_SIZE-1:0] rob_is_store_bus;
    reg [ROB_SIZE*32-1:0] rob_value_bus;
    always @(*) begin
        for (p = 0; p < ROB_SIZE; p = p + 1) begin
            rob_valid_bus[p] = rob_valid[p];
            rob_done_bus[p] = rob_done[p];
            rob_terminal_bus[p] = rob_terminal[p];
            rob_is_store_bus[p] = rob_is_store[p];
            rob_value_bus[p*32 +: 32] = rob_value[p];
        end
    end

    wire rat_s0_s1_tv;
    wire rat_s0_s2_tv;
    wire rat_s1_s1_tv;
    wire rat_s1_s2_tv;
    wire [TAGW-1:0] rat_s0_s1_tag;
    wire [TAGW-1:0] rat_s0_s2_tag;
    wire [TAGW-1:0] rat_s1_s1_tag;
    wire [TAGW-1:0] rat_s1_s2_tag;
    wire [31:0] rat_s0_s1_val;
    wire [31:0] rat_s0_s2_val;
    wire [31:0] rat_s1_s1_val;
    wire [31:0] rat_s1_s2_val;
    wire [TAGW-1:0] dispatch_tag0;
    wire [TAGW-1:0] dispatch_tag1;

    reg s0_s1_tv, s0_s2_tv, s1_s1_tv, s1_s2_tv;
    reg [TAGW-1:0] s0_s1_tag, s0_s2_tag, s1_s1_tag, s1_s2_tag;
    reg [31:0] s0_s1_val, s0_s2_val, s1_s1_val, s1_s2_val;
    always @(*) begin
        s0_s1_tv = rat_s0_s1_tv;
        s0_s1_tag = rat_s0_s1_tag;
        s0_s1_val = rat_s0_s1_val;
        s0_s2_tv = rat_s0_s2_tv;
        s0_s2_tag = rat_s0_s2_tag;
        s0_s2_val = rat_s0_s2_val;
        s1_s1_tv = rat_s1_s1_tv;
        s1_s1_tag = rat_s1_s1_tag;
        s1_s1_val = rat_s1_s1_val;
        s1_s2_tv = rat_s1_s2_tv;
        s1_s2_tag = rat_s1_s2_tag;
        s1_s2_val = rat_s1_s2_val;
        if (slot0_dst_valid && (slot0_rd != 5'd0) && slot1_src1_valid && (slot0_rd == slot1_rs1)) begin
            s1_s1_tv = 1'b1;
            s1_s1_tag = dispatch_tag0;
            s1_s1_val = 32'd0;
        end
        if (slot0_dst_valid && (slot0_rd != 5'd0) && slot1_src2_valid && (slot0_rd == slot1_rs2)) begin
            s1_s2_tv = 1'b1;
            s1_s2_tag = dispatch_tag0;
            s1_s2_val = 32'd0;
        end
    end

    wire slot0_fetch_legal = fe_slot0_legal_r;
    wire slot1_fetch_legal = fe_slot1_legal_r;
    wire slot0_fetch_control = fe_slot0_control_r;
    wire slot1_fetch_control = fe_slot1_control_r;
    wire slot0_fast_control = fe_slot0_is_jal_r;
    wire slot1_fast_control = fe_slot1_is_jal_r;
    wire [31:0] slot0_fast_next_pc = fe_slot0_jal_target_r;
    wire [31:0] slot1_fast_next_pc = fe_slot1_jal_target_r;
    wire [31:0] slot0_fast_result = fe_pc_plus4_r;
    wire [31:0] slot1_fast_result = fe_pc_plus8_r;
    wire [31:0] slot0_branch_pred_next_pc = fe_slot0_branch_pred_pc_r;
    wire [31:0] slot1_branch_pred_next_pc = fe_slot1_branch_pred_pc_r;
    wire rob_has_one_space = (rob_count_r < ROB_SIZE);
    wire rob_has_two_space = (rob_count_r <= (ROB_SIZE - 2));
    wire iq_has_one_space = free_iq0_found_r;
    wire iq_has_two_space = free_iq0_found_r && free_iq1_found_r;
    assign dispatch_tag0 = rob_tail_r;
    assign dispatch_tag1 = rob_tail_r + 5'd1;

    wire dispatch0_valid = rst_n && fe_valid_r && !halted_r && !branch_wait_r && rob_has_one_space && iq_has_one_space && slot0_fetch_legal;
    wire slot0_fast_fallthrough = slot0_fast_control && (slot0_fast_next_pc == slot1_pc);
    wire slot0_allows_slot1 = !slot0_fetch_control || slot0_fast_fallthrough;
    wire dispatch1_valid = dispatch0_valid && slot0_allows_slot1 && rob_has_two_space && iq_has_two_space && slot1_fetch_legal;
    wire [1:0] dispatch_width = {1'b0, dispatch0_valid} + {1'b0, dispatch1_valid};

    wire dispatch0_fast_control = dispatch0_valid && slot0_fast_control;
    wire dispatch1_fast_control = dispatch1_valid && slot1_fast_control;
    wire dispatch0_pred_branch = dispatch0_valid && fe_slot0_is_branch_r && !slot0_fast_control;
    wire dispatch1_pred_branch = dispatch1_valid && fe_slot1_is_branch_r && !slot1_fast_control;
    wire dispatch0_to_iq = dispatch0_valid && !dispatch0_fast_control;
    wire dispatch1_to_iq = dispatch1_valid && !dispatch1_fast_control;
    wire [1:0] iq_dispatch_width = {1'b0, dispatch0_to_iq} + {1'b0, dispatch1_to_iq};

    wire [TAGW-1:0] rob_head_plus1;
    wire [TAGW-1:0] rob_head_plus2;
    wire [TAGW-1:0] rob_head_plus3;
    wire commit0_ready;
    wire commit0_terminal;
    wire commit0_retire;
    wire commit1_ready;
    wire commit1_terminal;
    wire commit1_retire;
    wire commit2_ready;
    wire commit2_terminal;
    wire commit2_retire;
    wire commit3_ready;
    wire commit3_terminal;
    wire commit3_retire;
    wire [2:0] commit_width;
    wire commit0_store;
    wire commit1_store;
    wire commit2_store;
    wire commit3_store;

    riscv_ooo_commit4 #(
        .ROB_SIZE(ROB_SIZE),
        .TAGW(TAGW)
    ) u_commit4(
        .rob_head(rob_head_r),
        .rob_valid_bus(rob_valid_bus),
        .rob_done_bus(rob_done_bus),
        .rob_terminal_bus(rob_terminal_bus),
        .rob_is_store_bus(rob_is_store_bus),
        .rob_head_plus1(rob_head_plus1),
        .rob_head_plus2(rob_head_plus2),
        .rob_head_plus3(rob_head_plus3),
        .commit0_ready(commit0_ready),
        .commit0_terminal(commit0_terminal),
        .commit0_retire(commit0_retire),
        .commit1_ready(commit1_ready),
        .commit1_terminal(commit1_terminal),
        .commit1_retire(commit1_retire),
        .commit2_ready(commit2_ready),
        .commit2_terminal(commit2_terminal),
        .commit2_retire(commit2_retire),
        .commit3_ready(commit3_ready),
        .commit3_terminal(commit3_terminal),
        .commit3_retire(commit3_retire),
        .commit_width(commit_width),
        .commit0_store(commit0_store),
        .commit1_store(commit1_store),
        .commit2_store(commit2_store),
        .commit3_store(commit3_store)
    );

    wire [IQ_SIZE*30-1:0] sb_query_addr_bus = {IQ_SIZE*30{1'b0}};
    wire [IQ_SIZE-1:0] sb_query_block;
    wire ex0_issue_ready_valid = ex0_valid_r && ex0_dst_valid_r && !ex0_is_load_r && !ex0_is_store_r;
    wire ex1_issue_ready_valid = ex1_valid_r && ex1_dst_valid_r && !ex1_is_load_r && !ex1_is_store_r;
    wire wb0_issue_ready_valid = wb0_valid_r && wb0_dst_valid_r && !wb0_is_store_r;
    wire wb1_issue_ready_valid = wb1_valid_r && wb1_dst_valid_r && !wb1_is_store_r;
    reg issue0_sel_r;
    reg issue1_sel_r;
    reg [TAGW-1:0] issue_idx0_r;
    reg [TAGW-1:0] issue_idx1_r;
    reg issue0_ooo_r;
    reg issue1_ooo_r;
    reg issue_pipe0_valid_r;
    reg issue_pipe1_valid_r;
    reg [TAGW-1:0] issue_pipe_idx0_r;
    reg [TAGW-1:0] issue_pipe_idx1_r;
    reg issue_pipe0_ooo_r;
    reg issue_pipe1_ooo_r;
    reg scan_src1_ready_r;
    reg scan_src2_ready_r;
    reg [5:0] flush_iq_keep_count_r;
    always @(*) begin
        issue0_sel_r = (cycle_count_r[0] & 1'b0);
        issue1_sel_r = 1'b0;
        issue_idx0_r = 5'd0;
        issue_idx1_r = 5'd0;
        issue0_ooo_r = 1'b0;
        issue1_ooo_r = 1'b0;
        scan_src1_ready_r = 1'b0;
        scan_src2_ready_r = 1'b0;
        for (s = 0; s < IQ_SIZE; s = s + 1) begin
            scan_src1_ready_r = !iq_src1_tag_valid[s] || iq_src1_ready[s] || rob_done[iq_src1_tag[s]] ||
                                (ex0_issue_ready_valid && (ex0_rob_tag_r == iq_src1_tag[s])) ||
                                (ex1_issue_ready_valid && (ex1_rob_tag_r == iq_src1_tag[s])) ||
                                (wb0_issue_ready_valid && (wb0_rob_tag_r == iq_src1_tag[s])) ||
                                (wb1_issue_ready_valid && (wb1_rob_tag_r == iq_src1_tag[s]));
            scan_src2_ready_r = !iq_src2_tag_valid[s] || iq_src2_ready[s] || rob_done[iq_src2_tag[s]] ||
                                (ex0_issue_ready_valid && (ex0_rob_tag_r == iq_src2_tag[s])) ||
                                (ex1_issue_ready_valid && (ex1_rob_tag_r == iq_src2_tag[s])) ||
                                (wb0_issue_ready_valid && (wb0_rob_tag_r == iq_src2_tag[s])) ||
                                (wb1_issue_ready_valid && (wb1_rob_tag_r == iq_src2_tag[s]));
            if (iq_valid[s] && !iq_issued[s] &&
                !(issue_pipe0_valid_r && (s == issue_pipe_idx0_r)) &&
                !(issue_pipe1_valid_r && (s == issue_pipe_idx1_r)) &&
                scan_src1_ready_r && scan_src2_ready_r &&
                (!iq_is_load[s] || iq_mem_ready[s])) begin
                if (!issue0_sel_r) begin
                    issue0_sel_r = 1'b1;
                    issue_idx0_r = s;
                    issue0_ooo_r = has_older_not_done(iq_rob_tag[s]);
                end else if (!issue1_sel_r && (s != issue_idx0_r)) begin
                    issue1_sel_r = 1'b1;
                    issue_idx1_r = s;
                    issue1_ooo_r = has_older_not_done(iq_rob_tag[s]);
                end
            end
        end
    end
    wire issue_select_can_accept = !core_flush_valid_r;
    wire issue_pipe_can_accept = !core_flush_valid_r;
    wire issue0 = issue_pipe0_valid_r && issue_pipe_can_accept;
    wire issue1 = issue_pipe1_valid_r && issue_pipe_can_accept;
    wire [TAGW-1:0] issue0_idx = issue_pipe_idx0_r;
    wire [TAGW-1:0] issue1_idx = issue_pipe_idx1_r;

    wire issue0_s1_tv = iq_src1_tag_valid[issue0_idx];
    wire issue0_s2_tv = iq_src2_tag_valid[issue0_idx];
    wire issue1_s1_tv = iq_src1_tag_valid[issue1_idx];
    wire issue1_s2_tv = iq_src2_tag_valid[issue1_idx];
    wire [TAGW-1:0] issue0_s1_tag = iq_src1_tag[issue0_idx];
    wire [TAGW-1:0] issue0_s2_tag = iq_src2_tag[issue0_idx];
    wire [TAGW-1:0] issue1_s1_tag = iq_src1_tag[issue1_idx];
    wire [TAGW-1:0] issue1_s2_tag = iq_src2_tag[issue1_idx];
    wire issue0_s1_ex0_hit = issue0_s1_tv && ex0_wb_valid && (ex0_wb_tag == issue0_s1_tag);
    wire issue0_s1_ex1_hit = issue0_s1_tv && ex1_wb_valid && (ex1_wb_tag == issue0_s1_tag);
    wire issue0_s1_ld0_hit = 1'b0;
    wire issue0_s1_ld1_hit = 1'b0;
    wire issue0_s1_wb0_hit = issue0_s1_tv && wb0_issue_ready_valid && (wb0_rob_tag_r == issue0_s1_tag);
    wire issue0_s1_wb1_hit = issue0_s1_tv && wb1_issue_ready_valid && (wb1_rob_tag_r == issue0_s1_tag);
    wire issue0_s2_ex0_hit = issue0_s2_tv && ex0_wb_valid && (ex0_wb_tag == issue0_s2_tag);
    wire issue0_s2_ex1_hit = issue0_s2_tv && ex1_wb_valid && (ex1_wb_tag == issue0_s2_tag);
    wire issue0_s2_ld0_hit = 1'b0;
    wire issue0_s2_ld1_hit = 1'b0;
    wire issue0_s2_wb0_hit = issue0_s2_tv && wb0_issue_ready_valid && (wb0_rob_tag_r == issue0_s2_tag);
    wire issue0_s2_wb1_hit = issue0_s2_tv && wb1_issue_ready_valid && (wb1_rob_tag_r == issue0_s2_tag);
    wire issue1_s1_ex0_hit = issue1_s1_tv && ex0_wb_valid && (ex0_wb_tag == issue1_s1_tag);
    wire issue1_s1_ex1_hit = issue1_s1_tv && ex1_wb_valid && (ex1_wb_tag == issue1_s1_tag);
    wire issue1_s1_ld0_hit = 1'b0;
    wire issue1_s1_ld1_hit = 1'b0;
    wire issue1_s1_wb0_hit = issue1_s1_tv && wb0_issue_ready_valid && (wb0_rob_tag_r == issue1_s1_tag);
    wire issue1_s1_wb1_hit = issue1_s1_tv && wb1_issue_ready_valid && (wb1_rob_tag_r == issue1_s1_tag);
    wire issue1_s2_ex0_hit = issue1_s2_tv && ex0_wb_valid && (ex0_wb_tag == issue1_s2_tag);
    wire issue1_s2_ex1_hit = issue1_s2_tv && ex1_wb_valid && (ex1_wb_tag == issue1_s2_tag);
    wire issue1_s2_ld0_hit = 1'b0;
    wire issue1_s2_ld1_hit = 1'b0;
    wire issue1_s2_wb0_hit = issue1_s2_tv && wb0_issue_ready_valid && (wb0_rob_tag_r == issue1_s2_tag);
    wire issue1_s2_wb1_hit = issue1_s2_tv && wb1_issue_ready_valid && (wb1_rob_tag_r == issue1_s2_tag);
    wire [31:0] issue0_src1 = !issue0_s1_tv ? iq_src1_value[issue0_idx] :
                               (issue0_s1_ex0_hit ? ex0_wb_value :
                               (issue0_s1_ex1_hit ? ex1_wb_value :
                               (issue0_s1_ld0_hit ? load0_value :
                               (issue0_s1_ld1_hit ? load1_value :
                               (issue0_s1_wb0_hit ? wb0_value_r :
                               (issue0_s1_wb1_hit ? wb1_value_r : rob_value[issue0_s1_tag]))))));
    wire [31:0] issue0_src2 = !issue0_s2_tv ? iq_src2_value[issue0_idx] :
                               (issue0_s2_ex0_hit ? ex0_wb_value :
                               (issue0_s2_ex1_hit ? ex1_wb_value :
                               (issue0_s2_ld0_hit ? load0_value :
                               (issue0_s2_ld1_hit ? load1_value :
                               (issue0_s2_wb0_hit ? wb0_value_r :
                               (issue0_s2_wb1_hit ? wb1_value_r : rob_value[issue0_s2_tag]))))));
    wire [31:0] issue1_src1 = !issue1_s1_tv ? iq_src1_value[issue1_idx] :
                               (issue1_s1_ex0_hit ? ex0_wb_value :
                               (issue1_s1_ex1_hit ? ex1_wb_value :
                               (issue1_s1_ld0_hit ? load0_value :
                               (issue1_s1_ld1_hit ? load1_value :
                               (issue1_s1_wb0_hit ? wb0_value_r :
                               (issue1_s1_wb1_hit ? wb1_value_r : rob_value[issue1_s1_tag]))))));
    wire [31:0] issue1_src2 = !issue1_s2_tv ? iq_src2_value[issue1_idx] :
                               (issue1_s2_ex0_hit ? ex0_wb_value :
                               (issue1_s2_ex1_hit ? ex1_wb_value :
                               (issue1_s2_ld0_hit ? load0_value :
                               (issue1_s2_ld1_hit ? load1_value :
                               (issue1_s2_wb0_hit ? wb0_value_r :
                               (issue1_s2_wb1_hit ? wb1_value_r : rob_value[issue1_s2_tag]))))));
    wire [31:0] exec0_src1 = ex0_src1_r;
    wire [31:0] exec0_src2 = ex0_src2_r;
    wire [31:0] exec1_src1 = ex1_src1_r;
    wire [31:0] exec1_src2 = ex1_src2_r;

    riscv_ooo_exec_lane u_exec0(
        .issue(ex0_valid_r),
        .pc(ex0_pc_r),
        .inst(ex0_inst_r),
        .imm(ex0_imm_r),
        .alu_op(ex0_alu_op_r),
        .funct3(ex0_funct3_r),
        .src1(exec0_src1),
        .src2(exec0_src2),
        .is_load(ex0_is_load_r),
        .is_store(ex0_is_store_r),
        .is_branch(ex0_is_branch_r),
        .is_jal(ex0_is_jal_r),
        .is_jalr(ex0_is_jalr_r),
        .is_lui(ex0_is_lui_r),
        .is_auipc(ex0_is_auipc_r),
        .predicted(ex0_predicted_r),
        .pred_next_pc(ex0_pred_next_pc_r),
        .load(exec0_load),
        .store(exec0_store),
        .control(exec0_control),
        .mem_addr(exec0_mem_addr),
        .branch_taken(exec0_branch_taken),
        .ctrl_next_pc(exec0_ctrl_next_pc),
        .redirect(exec0_redirect),
        .alu_result(exec0_alu_result),
        .result(exec0_result)
    );

    riscv_ooo_exec_lane u_exec1(
        .issue(ex1_valid_r),
        .pc(ex1_pc_r),
        .inst(ex1_inst_r),
        .imm(ex1_imm_r),
        .alu_op(ex1_alu_op_r),
        .funct3(ex1_funct3_r),
        .src1(exec1_src1),
        .src2(exec1_src2),
        .is_load(ex1_is_load_r),
        .is_store(ex1_is_store_r),
        .is_branch(ex1_is_branch_r),
        .is_jal(ex1_is_jal_r),
        .is_jalr(ex1_is_jalr_r),
        .is_lui(ex1_is_lui_r),
        .is_auipc(ex1_is_auipc_r),
        .predicted(ex1_predicted_r),
        .pred_next_pc(ex1_pred_next_pc_r),
        .load(exec1_load),
        .store(exec1_store),
        .control(exec1_control),
        .mem_addr(exec1_mem_addr),
        .branch_taken(exec1_branch_taken),
        .ctrl_next_pc(exec1_ctrl_next_pc),
        .redirect(exec1_redirect),
        .alu_result(exec1_alu_result),
        .result(exec1_result)
    );

    wire ex0_redirect_seen = ex0_valid_r && exec0_redirect;
    wire ex1_redirect_seen = ex1_valid_r && exec1_redirect;
    wire ex0_older_or_same_ex1 = (rob_distance(ex0_rob_tag_r) <= rob_distance(ex1_rob_tag_r));
    wire ex1_older_than_ex0 = (rob_distance(ex1_rob_tag_r) < rob_distance(ex0_rob_tag_r));
    wire ex0_redirect_older = ex0_redirect_seen && (!ex1_redirect_seen || ex0_older_or_same_ex1);
    wire ex0_killed_by_current_redirect = ex1_redirect_seen && ex1_older_than_ex0;
    wire ex1_killed_by_current_redirect = ex0_redirect_seen && ex0_older_or_same_ex1;
    assign ctrl_exec_valid = !core_flush_valid_r && (ex0_redirect_seen || ex1_redirect_seen);
    wire flush_busy = core_flush_valid_r;
    wire [TAGW-1:0] flush_tag = ex0_redirect_older ? ex0_rob_tag_r : ex1_rob_tag_r;
    wire [5:0] flush_distance = rob_distance(flush_tag);
    wire [5:0] flush_keep_rob_count = flush_distance + 6'd1;
    wire [31:0] ctrl_exec_next_pc = ex0_redirect_older ? exec0_ctrl_next_pc : exec1_ctrl_next_pc;
    wire ex0_prior_flush_keep = !core_flush_valid_r || (rob_distance(ex0_rob_tag_r) <= core_flush_distance_r);
    wire ex1_prior_flush_keep = !core_flush_valid_r || (rob_distance(ex1_rob_tag_r) <= core_flush_distance_r);
    wire ex0_accept = ex0_valid_r && ex0_prior_flush_keep && !ex0_killed_by_current_redirect;
    wire ex1_accept = ex1_valid_r && ex1_prior_flush_keep && !ex1_killed_by_current_redirect;

    assign ex0_wb_valid = ex0_accept && ex0_dst_valid_r && !exec0_load && !exec0_store;
    assign ex1_wb_valid = ex1_accept && ex1_dst_valid_r && !exec1_load && !exec1_store;
    assign ex0_wb_tag = ex0_rob_tag_r;
    assign ex1_wb_tag = ex1_rob_tag_r;
    assign ex0_wb_value = exec0_result;
    assign ex1_wb_value = exec1_result;
    riscv_ooo_rat #(
        .ROB_SIZE(ROB_SIZE),
        .TAGW(TAGW)
    ) u_rat(
        .clk(clk),
        .rst_n(rst_n),
        .update_en(!halted_r),
        .rob_done_bus(rob_done_bus),
        .rob_value_bus(rob_value_bus),
        .src0_use(slot0_src1_valid),
        .src0_rs(slot0_rs1),
        .src0_arch_value(regs[slot0_rs1]),
        .src0_tag_valid(rat_s0_s1_tv),
        .src0_tag(rat_s0_s1_tag),
        .src0_value(rat_s0_s1_val),
        .src1_use(slot0_src2_valid),
        .src1_rs(slot0_rs2),
        .src1_arch_value(regs[slot0_rs2]),
        .src1_tag_valid(rat_s0_s2_tv),
        .src1_tag(rat_s0_s2_tag),
        .src1_value(rat_s0_s2_val),
        .src2_use(slot1_src1_valid),
        .src2_rs(slot1_rs1),
        .src2_arch_value(regs[slot1_rs1]),
        .src2_tag_valid(rat_s1_s1_tv),
        .src2_tag(rat_s1_s1_tag),
        .src2_value(rat_s1_s1_val),
        .src3_use(slot1_src2_valid),
        .src3_rs(slot1_rs2),
        .src3_arch_value(regs[slot1_rs2]),
        .src3_tag_valid(rat_s1_s2_tv),
        .src3_tag(rat_s1_s2_tag),
        .src3_value(rat_s1_s2_val),
        .commit0_valid(!flush_busy && commit0_retire && rob_dst_valid[rob_head_r]),
        .commit0_rd(rob_rd[rob_head_r]),
        .commit0_tag(rob_head_r),
        .commit1_valid(!flush_busy && commit1_retire && rob_dst_valid[rob_head_plus1]),
        .commit1_rd(rob_rd[rob_head_plus1]),
        .commit1_tag(rob_head_plus1),
        .commit2_valid(!flush_busy && commit2_retire && rob_dst_valid[rob_head_plus2]),
        .commit2_rd(rob_rd[rob_head_plus2]),
        .commit2_tag(rob_head_plus2),
        .commit3_valid(!flush_busy && commit3_retire && rob_dst_valid[rob_head_plus3]),
        .commit3_rd(rob_rd[rob_head_plus3]),
        .commit3_tag(rob_head_plus3),
        .dispatch0_valid(dispatch0_valid),
        .dispatch0_control(slot0_is_branch || slot0_is_jalr),
        .dispatch0_dst_valid(slot0_dst_valid),
        .dispatch0_rd(slot0_rd),
        .dispatch0_tag(dispatch_tag0),
        .dispatch1_valid(dispatch1_valid),
        .dispatch1_control(slot1_is_branch || slot1_is_jalr),
        .dispatch1_dst_valid(slot1_dst_valid),
        .dispatch1_rd(slot1_rd),
        .dispatch1_tag(dispatch_tag1),
        .flush_valid(rat_flush_valid_r),
        .flush_tag(rat_flush_tag_r),
        .rob_head(rob_head_r),
        .flush_distance(rat_flush_distance_r)
    );


    always @(*) begin
        flush_iq_keep_count_r = 6'd0;
        for (q = 0; q < IQ_SIZE; q = q + 1) begin
            if (iq_valid[q] && !((issue0 && (q == issue0_idx)) || (issue1 && (q == issue1_idx))) &&
                (rob_distance(iq_rob_tag[q]) <= core_flush_distance_r)) begin
                flush_iq_keep_count_r = flush_iq_keep_count_r + 6'd1;
            end
        end
    end
    wire [31:0] dispatch_next_pc = dispatch1_fast_control ? slot1_fast_next_pc :
                                  (dispatch1_pred_branch ? slot1_branch_pred_next_pc :
                                  (dispatch1_valid ? (slot1_fetch_control ? slot1_pc : fe_pc_plus8_r) :
                                  (dispatch0_fast_control ? slot0_fast_next_pc :
                                  (dispatch0_pred_branch ? slot0_branch_pred_next_pc :
                                  (dispatch0_valid ? (slot0_fetch_control ? slot0_pc : fe_pc_plus4_r) : slot0_pc)))));
    wire dispatch_advances = !flush_busy && dispatch0_valid;
    wire frontend_prefetch_match = (pc_r[16:2] == dispatch_next_pc[16:2]);
    wire iq_count_has_one_space = (iq_count_r < IQ_SIZE);
    wire iq_count_has_two_space = (iq_count_r <= (IQ_SIZE - 2));
    wire frontend_fetch0_valid = rst_n && fe_valid_r && !halted_r && !branch_wait_r && rob_has_one_space && iq_count_has_one_space && slot0_fetch_legal;
    wire frontend_fetch1_valid = frontend_fetch0_valid && slot0_allows_slot1 && rob_has_two_space && iq_count_has_two_space && slot1_fetch_legal;
    wire frontend_fetch0_fast_control = frontend_fetch0_valid && slot0_fast_control;
    wire frontend_fetch1_fast_control = frontend_fetch1_valid && slot1_fast_control;
    wire frontend_fetch0_pred_branch = frontend_fetch0_valid && fe_slot0_is_branch_r && !slot0_fast_control;
    wire frontend_fetch1_pred_branch = frontend_fetch1_valid && fe_slot1_is_branch_r && !slot1_fast_control;
    wire [31:0] frontend_fetch_next_pc = frontend_fetch1_fast_control ? slot1_fast_next_pc :
                                  (frontend_fetch1_pred_branch ? slot1_branch_pred_next_pc :
                                  (frontend_fetch1_valid ? (slot1_fetch_control ? slot1_pc : fe_pc_plus8_r) :
                                  (frontend_fetch0_fast_control ? slot0_fast_next_pc :
                                  (frontend_fetch0_pred_branch ? slot0_branch_pred_next_pc :
                                  (frontend_fetch0_valid ? (slot0_fetch_control ? slot0_pc : fe_pc_plus4_r) : slot0_pc)))));
    wire frontend_fetch_advances = !core_flush_valid_r && !redirect_pending_r && frontend_fetch0_valid;
    wire frontend_fetch_prefetch_match = (pc_r[16:2] == frontend_fetch_next_pc[16:2]);
    wire [31:0] frontend_sequential_pc = pc_r + 32'd8;
    wire [31:0] frontend_fetch_pc = (!fe_valid_r && !branch_wait_r) ? frontend_sequential_pc :
                                  (frontend_fetch_advances ? (frontend_fetch_prefetch_match ? frontend_sequential_pc : frontend_fetch_next_pc) : pc_r);
    wire fe_capture_raw = rst_n && !halted_r && !flush_busy && !redirect_pending_r && !branch_wait_r &&
                          (!fe_valid_r || (dispatch_advances && frontend_prefetch_match));
    wire [31:0] fetch_next_pc = redirect_pending_r ? redirect_pc_r : frontend_fetch_pc;

    assign inst_bram_addr0 = (!rst_n) ? RESET_PC : fetch_next_pc;
    assign inst_bram_addr1 = (!rst_n) ? (RESET_PC + 32'd4) : (fetch_next_pc + 32'd4);

    assign load0_value = load_extend(data0_bram_rd_data, load0_funct3_r, load0_addr_lsb_r);
    assign load1_value = load_extend(data1_bram_rd_data, load1_funct3_r, load1_addr_lsb_r);

    wire terminal0 = slot0_terminal;
    wire slot0_redirect = ctrl_exec_valid;
    wire slot0_load_to_slot1_dep = 1'b0;
    wire same_mem_word = 1'b0;
    wire frontend_stall = rst_n && !halted_r && !dispatch0_valid && !branch_wait_r;
    wire backend_stall = rst_n && !halted_r && branch_wait_r && !flush_busy;
    wire stall_debug = frontend_stall || backend_stall;

    wire sb_drain0_fire;
    wire sb_drain1_fire;
    wire [31:0] sb_drain0_addr;
    wire [31:0] sb_drain1_addr;
    wire [31:0] sb_drain0_data;
    wire [31:0] sb_drain1_data;
    wire [3:0] sb_drain0_mask;
    wire [3:0] sb_drain1_mask;
    wire [6:0] sb_count_debug;

    riscv_ooo_store_buffer #(
        .SB_SIZE(SB_SIZE),
        .SBW(SBW),
        .QUERY_COUNT(IQ_SIZE)
    ) u_store_buffer(
        .clk(clk),
        .rst_n(rst_n),
        .update_en(1'b1),
        .drain0_block(issue0 && iq_is_load[issue0_idx]),
        .drain1_block(issue1 && iq_is_load[issue1_idx]),
        .commit0_valid(!halted_r && !flush_busy && commit0_store),
        .commit0_addr(rob_store_addr[rob_head_r]),
        .commit0_data(rob_store_data[rob_head_r]),
        .commit0_mask(rob_store_mask[rob_head_r]),
        .commit1_valid(!halted_r && !flush_busy && commit1_store),
        .commit1_addr(rob_store_addr[rob_head_plus1]),
        .commit1_data(rob_store_data[rob_head_plus1]),
        .commit1_mask(rob_store_mask[rob_head_plus1]),
        .commit2_valid(!halted_r && !flush_busy && commit2_store),
        .commit2_addr(rob_store_addr[rob_head_plus2]),
        .commit2_data(rob_store_data[rob_head_plus2]),
        .commit2_mask(rob_store_mask[rob_head_plus2]),
        .commit3_valid(!halted_r && !flush_busy && commit3_store),
        .commit3_addr(rob_store_addr[rob_head_plus3]),
        .commit3_data(rob_store_data[rob_head_plus3]),
        .commit3_mask(rob_store_mask[rob_head_plus3]),
        .query_addr_bus(sb_query_addr_bus),
        .query_block(sb_query_block),
        .drain0_fire(sb_drain0_fire),
        .drain1_fire(sb_drain1_fire),
        .drain0_addr(sb_drain0_addr),
        .drain1_addr(sb_drain1_addr),
        .drain0_data(sb_drain0_data),
        .drain1_data(sb_drain1_data),
        .drain0_mask(sb_drain0_mask),
        .drain1_mask(sb_drain1_mask),
        .count(sb_count_debug)
    );

    assign data0_bram_wr_en = sb_wr0_valid_r;
    assign data1_bram_wr_en = sb_wr1_valid_r;
    assign data0_bram_wr_addr = sb_wr0_valid_r ? sb_wr0_addr_r : {bitwidth{1'b0}};
    assign data1_bram_wr_addr = sb_wr1_valid_r ? sb_wr1_addr_r : {bitwidth{1'b0}};
    assign data0_bram_rd_en = ex0_accept && exec0_load;
    assign data1_bram_rd_en = ex1_accept && exec1_load;
    assign data0_bram_addr = (ex0_accept && exec0_load) ? exec0_mem_addr : (sb_wr0_valid_r ? sb_wr0_addr_r : {bitwidth{1'b0}});
    assign data1_bram_addr = (ex1_accept && exec1_load) ? exec1_mem_addr : (sb_wr1_valid_r ? sb_wr1_addr_r : {bitwidth{1'b0}});
    assign data0_bram_wr_data = sb_wr0_valid_r ? sb_wr0_data_r : {bitwidth{1'b0}};
    assign data1_bram_wr_data = sb_wr1_valid_r ? sb_wr1_data_r : {bitwidth{1'b0}};
    assign data0_bram_wr_byte_mask = sb_wr0_valid_r ? sb_wr0_mask_r : 4'b0000;
    assign data1_bram_wr_byte_mask = sb_wr1_valid_r ? sb_wr1_mask_r : 4'b0000;

    always @(posedge clk) begin
        if (!rst_n) begin
            sb_wr0_valid_r <= 1'b0;
            sb_wr1_valid_r <= 1'b0;
            sb_wr0_addr_r <= 32'd0;
            sb_wr1_addr_r <= 32'd0;
            sb_wr0_data_r <= 32'd0;
            sb_wr1_data_r <= 32'd0;
            sb_wr0_mask_r <= 4'd0;
            sb_wr1_mask_r <= 4'd0;
        end else begin
            sb_wr0_valid_r <= sb_drain0_fire;
            sb_wr1_valid_r <= sb_drain1_fire;
            sb_wr0_addr_r <= sb_drain0_addr;
            sb_wr1_addr_r <= sb_drain1_addr;
            sb_wr0_data_r <= sb_drain0_data;
            sb_wr1_data_r <= sb_drain1_data;
            sb_wr0_mask_r <= sb_drain0_mask;
            sb_wr1_mask_r <= sb_drain1_mask;
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            pc_r <= RESET_PC;
            fe_valid_r <= 1'b0;
            fe_pc_r <= RESET_PC;
            fe_pc_plus4_r <= RESET_PC + 32'd4;
            fe_pc_plus8_r <= RESET_PC + 32'd8;
            fe_inst0_r <= 32'd0;
            fe_inst1_r <= 32'd0;
            fe_slot0_legal_r <= 1'b0;
            fe_slot1_legal_r <= 1'b0;
            fe_slot0_control_r <= 1'b0;
            fe_slot1_control_r <= 1'b0;
            fe_slot0_is_jal_r <= 1'b0;
            fe_slot1_is_jal_r <= 1'b0;
            fe_slot0_is_branch_r <= 1'b0;
            fe_slot1_is_branch_r <= 1'b0;
            fe_slot0_jal_target_r <= RESET_PC;
            fe_slot1_jal_target_r <= RESET_PC;
            fe_slot0_branch_pred_pc_r <= RESET_PC;
            fe_slot1_branch_pred_pc_r <= RESET_PC;
            halted_r <= 1'b0;
            branch_wait_r <= 1'b0;
            redirect_pending_r <= 1'b0;
            redirect_pc_r <= RESET_PC;
            rat_flush_valid_r <= 1'b0;
            rat_flush_tag_r <= 5'd0;
            rat_flush_distance_r <= 6'd0;
            core_flush_valid_r <= 1'b0;
            core_flush_tag_r <= 5'd0;
            core_flush_distance_r <= 6'd0;
            core_flush_keep_rob_count_r <= 6'd0;
            core_flush_keep_iq_count_r <= 6'd0;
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

            ex0_valid_r <= 1'b0;
            ex1_valid_r <= 1'b0;
            ex0_rob_tag_r <= 5'd0;
            ex1_rob_tag_r <= 5'd0;
            ex0_pc_r <= 32'd0;
            ex1_pc_r <= 32'd0;
            ex0_inst_r <= 32'd0;
            ex1_inst_r <= 32'd0;
            ex0_imm_r <= 32'd0;
            ex1_imm_r <= 32'd0;
            ex0_alu_op_r <= ALU_NONE;
            ex1_alu_op_r <= ALU_NONE;
            ex0_funct3_r <= 3'd0;
            ex1_funct3_r <= 3'd0;
            ex0_src1_r <= 32'd0;
            ex1_src1_r <= 32'd0;
            ex0_src2_r <= 32'd0;
            ex1_src2_r <= 32'd0;
            ex0_dst_valid_r <= 1'b0;
            ex1_dst_valid_r <= 1'b0;
            ex0_is_load_r <= 1'b0;
            ex1_is_load_r <= 1'b0;
            ex0_is_store_r <= 1'b0;
            ex1_is_store_r <= 1'b0;
            ex0_is_branch_r <= 1'b0;
            ex1_is_branch_r <= 1'b0;
            ex0_is_jal_r <= 1'b0;
            ex1_is_jal_r <= 1'b0;
            ex0_is_jalr_r <= 1'b0;
            ex1_is_jalr_r <= 1'b0;
            ex0_is_lui_r <= 1'b0;
            ex1_is_lui_r <= 1'b0;
            ex0_is_auipc_r <= 1'b0;
            ex1_is_auipc_r <= 1'b0;
            ex0_predicted_r <= 1'b0;
            ex1_predicted_r <= 1'b0;
            ex0_pred_next_pc_r <= 32'd0;
            ex1_pred_next_pc_r <= 32'd0;
            wb0_valid_r <= 1'b0;
            wb1_valid_r <= 1'b0;
            wb0_rob_tag_r <= 5'd0;
            wb1_rob_tag_r <= 5'd0;
            wb0_dst_valid_r <= 1'b0;
            wb1_dst_valid_r <= 1'b0;
            wb0_is_store_r <= 1'b0;
            wb1_is_store_r <= 1'b0;
            wb0_value_r <= 32'd0;
            wb1_value_r <= 32'd0;
            wb0_store_addr_r <= 32'd0;
            wb1_store_addr_r <= 32'd0;
            wb0_store_data_r <= 32'd0;
            wb1_store_data_r <= 32'd0;
            wb0_store_mask_r <= 4'd0;
            wb1_store_mask_r <= 4'd0;

            issue_pipe0_valid_r <= 1'b0;
            issue_pipe1_valid_r <= 1'b0;
            issue_pipe_idx0_r <= 5'd0;
            issue_pipe_idx1_r <= 5'd0;
            issue_pipe0_ooo_r <= 1'b0;
            issue_pipe1_ooo_r <= 1'b0;
            for (i = 0; i < 32; i = i + 1) begin
                regs[i] <= 32'd0;            end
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
                rob_terminal[i] <= 1'b0;            end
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
                iq_src1_ready[i] <= 1'b0;
                iq_src2_tag_valid[i] <= 1'b0;
                iq_src2_tag[i] <= 5'd0;
                iq_src2_value[i] <= 32'd0;
                iq_src2_ready[i] <= 1'b0;
                iq_mem_ready[i] <= 1'b0;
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
            instret_count_r <= instret_count_r + (flush_busy ? 3'd0 : commit_width);
            dispatch_count_r <= dispatch_count_r + (flush_busy ? 2'd0 : dispatch_width);
            ooo_issue_count_r <= ooo_issue_count_r + {31'b0, (issue0 && issue_pipe0_ooo_r)} + {31'b0, (issue1 && issue_pipe1_ooo_r)};

            if (load0_valid_r) begin
                rob_done[load0_tag_r] <= 1'b1;
                rob_value[load0_tag_r] <= load0_value;
            end
            if (load1_valid_r) begin
                rob_done[load1_tag_r] <= 1'b1;
                rob_value[load1_tag_r] <= load1_value;
            end
            if (wb0_valid_r) begin
                rob_done[wb0_rob_tag_r] <= 1'b1;
                if (wb0_is_store_r) begin
                    rob_store_addr[wb0_rob_tag_r] <= wb0_store_addr_r;
                    rob_store_addr_valid[wb0_rob_tag_r] <= 1'b1;
                    rob_store_data[wb0_rob_tag_r] <= wb0_store_data_r;
                    rob_store_mask[wb0_rob_tag_r] <= wb0_store_mask_r;
                end else if (wb0_dst_valid_r) begin
                    rob_value[wb0_rob_tag_r] <= wb0_value_r;
                end
            end
            if (wb1_valid_r) begin
                rob_done[wb1_rob_tag_r] <= 1'b1;
                if (wb1_is_store_r) begin
                    rob_store_addr[wb1_rob_tag_r] <= wb1_store_addr_r;
                    rob_store_addr_valid[wb1_rob_tag_r] <= 1'b1;
                    rob_store_data[wb1_rob_tag_r] <= wb1_store_data_r;
                    rob_store_mask[wb1_rob_tag_r] <= wb1_store_mask_r;
                end else if (wb1_dst_valid_r) begin
                    rob_value[wb1_rob_tag_r] <= wb1_value_r;
                end
            end

            load0_valid_r <= 1'b0;
            load1_valid_r <= 1'b0;
            wb0_valid_r <= 1'b0;
            wb1_valid_r <= 1'b0;
            if (ex0_accept) begin
                if (exec0_load) begin
                    load0_valid_r <= 1'b1;
                    load0_tag_r <= ex0_rob_tag_r;
                    load0_funct3_r <= ex0_funct3_r;
                    load0_addr_lsb_r <= exec0_mem_addr[1:0];
                end else begin
                    wb0_valid_r <= 1'b1;
                    wb0_rob_tag_r <= ex0_rob_tag_r;
                    wb0_dst_valid_r <= ex0_dst_valid_r;
                    wb0_is_store_r <= exec0_store;
                    wb0_value_r <= exec0_result;
                    wb0_store_addr_r <= exec0_mem_addr;
                    wb0_store_data_r <= store_data(exec0_src2, ex0_funct3_r, exec0_mem_addr[1:0]);
                    wb0_store_mask_r <= store_mask(ex0_funct3_r, exec0_mem_addr[1:0]);
                end
            end

            if (ex1_accept) begin
                if (exec1_load) begin
                    load1_valid_r <= 1'b1;
                    load1_tag_r <= ex1_rob_tag_r;
                    load1_funct3_r <= ex1_funct3_r;
                    load1_addr_lsb_r <= exec1_mem_addr[1:0];
                end else begin
                    wb1_valid_r <= 1'b1;
                    wb1_rob_tag_r <= ex1_rob_tag_r;
                    wb1_dst_valid_r <= ex1_dst_valid_r;
                    wb1_is_store_r <= exec1_store;
                    wb1_value_r <= exec1_result;
                    wb1_store_addr_r <= exec1_mem_addr;
                    wb1_store_data_r <= store_data(exec1_src2, ex1_funct3_r, exec1_mem_addr[1:0]);
                    wb1_store_mask_r <= store_mask(ex1_funct3_r, exec1_mem_addr[1:0]);
                end
            end

            for (q = 0; q < IQ_SIZE; q = q + 1) begin
                if (iq_valid[q]) begin
                    if (iq_src1_tag_valid[q] && !iq_src1_ready[q]) begin
                        if (rob_done[iq_src1_tag[q]] ||
                            (ex0_issue_ready_valid && (ex0_rob_tag_r == iq_src1_tag[q])) ||
                            (ex1_issue_ready_valid && (ex1_rob_tag_r == iq_src1_tag[q])) ||
                            (wb0_issue_ready_valid && (wb0_rob_tag_r == iq_src1_tag[q])) ||
                            (wb1_issue_ready_valid && (wb1_rob_tag_r == iq_src1_tag[q]))) begin
                            iq_src1_ready[q] <= 1'b1;
                        end
                    end
                    if (iq_src2_tag_valid[q] && !iq_src2_ready[q]) begin
                        if (rob_done[iq_src2_tag[q]] ||
                            (ex0_issue_ready_valid && (ex0_rob_tag_r == iq_src2_tag[q])) ||
                            (ex1_issue_ready_valid && (ex1_rob_tag_r == iq_src2_tag[q])) ||
                            (wb0_issue_ready_valid && (wb0_rob_tag_r == iq_src2_tag[q])) ||
                            (wb1_issue_ready_valid && (wb1_rob_tag_r == iq_src2_tag[q]))) begin
                            iq_src2_ready[q] <= 1'b1;
                        end
                    end
                end
                if (iq_is_load[q] && !iq_mem_ready[q] && !older_store_blocks_load(iq_rob_tag[q])) begin
                    iq_mem_ready[q] <= 1'b1;
                end
            end

            if (issue_select_can_accept) begin
                issue_pipe0_valid_r <= issue0_sel_r;
                issue_pipe1_valid_r <= issue1_sel_r;
                issue_pipe_idx0_r <= issue_idx0_r;
                issue_pipe_idx1_r <= issue_idx1_r;
                issue_pipe0_ooo_r <= issue0_ooo_r;
                issue_pipe1_ooo_r <= issue1_ooo_r;
            end else begin
                issue_pipe0_valid_r <= 1'b0;
                issue_pipe1_valid_r <= 1'b0;
                issue_pipe_idx0_r <= 5'd0;
                issue_pipe_idx1_r <= 5'd0;
                issue_pipe0_ooo_r <= 1'b0;
                issue_pipe1_ooo_r <= 1'b0;
            end

            if (issue0) begin
                iq_valid[issue0_idx] <= 1'b0;
                iq_issued[issue0_idx] <= 1'b1;
                iq_src1_ready[issue0_idx] <= 1'b0;
                iq_src2_ready[issue0_idx] <= 1'b0;
                iq_mem_ready[issue0_idx] <= 1'b0;
                ex0_valid_r <= 1'b1;
                ex0_rob_tag_r <= iq_rob_tag[issue0_idx];
                ex0_pc_r <= iq_pc[issue0_idx];
                ex0_inst_r <= iq_inst[issue0_idx];
                ex0_imm_r <= iq_imm[issue0_idx];
                ex0_alu_op_r <= iq_alu_op[issue0_idx];
                ex0_funct3_r <= iq_funct3[issue0_idx];
                ex0_src1_r <= issue0_src1;
                ex0_src2_r <= issue0_src2;
                ex0_dst_valid_r <= iq_dst_valid[issue0_idx];
                ex0_is_load_r <= iq_is_load[issue0_idx];
                ex0_is_store_r <= iq_is_store[issue0_idx];
                ex0_is_branch_r <= iq_is_branch[issue0_idx];
                ex0_is_jal_r <= iq_is_jal[issue0_idx];
                ex0_is_jalr_r <= iq_is_jalr[issue0_idx];
                ex0_is_lui_r <= iq_is_lui[issue0_idx];
                ex0_is_auipc_r <= iq_is_auipc[issue0_idx];
                ex0_predicted_r <= iq_predicted[issue0_idx];
                ex0_pred_next_pc_r <= iq_pred_next_pc[issue0_idx];
            end else begin
                ex0_valid_r <= 1'b0;
            end

            if (issue1) begin
                iq_valid[issue1_idx] <= 1'b0;
                iq_issued[issue1_idx] <= 1'b1;
                iq_src1_ready[issue1_idx] <= 1'b0;
                iq_src2_ready[issue1_idx] <= 1'b0;
                iq_mem_ready[issue1_idx] <= 1'b0;
                ex1_valid_r <= 1'b1;
                ex1_rob_tag_r <= iq_rob_tag[issue1_idx];
                ex1_pc_r <= iq_pc[issue1_idx];
                ex1_inst_r <= iq_inst[issue1_idx];
                ex1_imm_r <= iq_imm[issue1_idx];
                ex1_alu_op_r <= iq_alu_op[issue1_idx];
                ex1_funct3_r <= iq_funct3[issue1_idx];
                ex1_src1_r <= issue1_src1;
                ex1_src2_r <= issue1_src2;
                ex1_dst_valid_r <= iq_dst_valid[issue1_idx];
                ex1_is_load_r <= iq_is_load[issue1_idx];
                ex1_is_store_r <= iq_is_store[issue1_idx];
                ex1_is_branch_r <= iq_is_branch[issue1_idx];
                ex1_is_jal_r <= iq_is_jal[issue1_idx];
                ex1_is_jalr_r <= iq_is_jalr[issue1_idx];
                ex1_is_lui_r <= iq_is_lui[issue1_idx];
                ex1_is_auipc_r <= iq_is_auipc[issue1_idx];
                ex1_predicted_r <= iq_predicted[issue1_idx];
                ex1_pred_next_pc_r <= iq_pred_next_pc[issue1_idx];
            end else begin
                ex1_valid_r <= 1'b0;
            end
            pc_r <= fetch_next_pc;
            if (flush_busy || redirect_pending_r) begin
                fe_valid_r <= 1'b0;
            end else if (fe_capture_raw) begin
                fe_valid_r <= 1'b1;
                fe_pc_r <= pc_r;
                fe_pc_plus4_r <= pc_r + 32'd4;
                fe_pc_plus8_r <= pc_r + 32'd8;
                fe_inst0_r <= inst0;
                fe_inst1_r <= inst1;
                fe_slot0_legal_r <= fe_slot0_legal_pre;
                fe_slot1_legal_r <= fe_slot1_legal_pre;
                fe_slot0_control_r <= fe_slot0_control_pre;
                fe_slot1_control_r <= fe_slot1_control_pre;
                fe_slot0_is_jal_r <= fe_slot0_is_jal_pre;
                fe_slot1_is_jal_r <= fe_slot1_is_jal_pre;
                fe_slot0_is_branch_r <= fe_slot0_is_branch_pre;
                fe_slot1_is_branch_r <= fe_slot1_is_branch_pre;
                fe_slot0_jal_target_r <= fe_slot0_jal_target_pre;
                fe_slot1_jal_target_r <= fe_slot1_jal_target_pre;
                fe_slot0_branch_pred_pc_r <= fe_slot0_branch_pred_pc_pre;
                fe_slot1_branch_pred_pc_r <= fe_slot1_branch_pred_pc_pre;
            end else if (dispatch_advances) begin
                fe_valid_r <= 1'b0;
            end
            if (ctrl_exec_valid) begin
                redirect_pending_r <= 1'b1;
                redirect_pc_r <= ctrl_exec_next_pc;
                rat_flush_valid_r <= 1'b1;
                rat_flush_tag_r <= flush_tag;
                rat_flush_distance_r <= flush_distance;
                core_flush_valid_r <= 1'b1;
                core_flush_tag_r <= flush_tag;
                core_flush_distance_r <= flush_distance;
                core_flush_keep_rob_count_r <= flush_keep_rob_count;
                core_flush_keep_iq_count_r <= 6'd0;
            end else begin
                rat_flush_valid_r <= 1'b0;
                if (core_flush_valid_r) begin
                    core_flush_valid_r <= 1'b0;
                end
                if (redirect_pending_r) begin
                    redirect_pending_r <= 1'b0;
                end
            end
            if (ctrl_exec_valid) begin
                branch_wait_r <= 1'b1;
            end else if (redirect_pending_r || dispatch0_fast_control || dispatch1_fast_control) begin
                branch_wait_r <= 1'b0;
            end else if (dispatch1_valid && slot1_fetch_control && !dispatch1_fast_control && !dispatch1_pred_branch) begin
                branch_wait_r <= 1'b1;
            end else if (dispatch0_valid && slot0_fetch_control && !dispatch0_fast_control && !dispatch0_pred_branch) begin
                branch_wait_r <= 1'b1;
            end

            if (!flush_busy && commit0_retire) begin
                if (rob_dst_valid[rob_head_r] && (rob_rd[rob_head_r] != 5'd0)) begin
                    regs[rob_rd[rob_head_r]] <= rob_value[rob_head_r];                end
                rob_valid[rob_head_r] <= 1'b0;
            end
            if (!flush_busy && commit1_retire) begin
                if (rob_dst_valid[rob_head_plus1] && (rob_rd[rob_head_plus1] != 5'd0)) begin
                    regs[rob_rd[rob_head_plus1]] <= rob_value[rob_head_plus1];                end
                rob_valid[rob_head_plus1] <= 1'b0;
            end
            if (!flush_busy && commit2_retire) begin
                if (rob_dst_valid[rob_head_plus2] && (rob_rd[rob_head_plus2] != 5'd0)) begin
                    regs[rob_rd[rob_head_plus2]] <= rob_value[rob_head_plus2];                end
                rob_valid[rob_head_plus2] <= 1'b0;
            end
            if (!flush_busy && commit3_retire) begin
                if (rob_dst_valid[rob_head_plus3] && (rob_rd[rob_head_plus3] != 5'd0)) begin
                    regs[rob_rd[rob_head_plus3]] <= rob_value[rob_head_plus3];                end
                rob_valid[rob_head_plus3] <= 1'b0;
            end
            regs[0] <= 32'd0;

            if (!flush_busy && commit3_retire) rob_head_r <= rob_head_r + 5'd4;
            else if (!flush_busy && commit2_retire) rob_head_r <= rob_head_r + 5'd3;
            else if (!flush_busy && commit1_retire) rob_head_r <= rob_head_r + 5'd2;
            else if (!flush_busy && commit0_retire) rob_head_r <= rob_head_r + 5'd1;
            rob_count_r <= rob_count_r + {4'd0, dispatch_width} - {3'd0, commit_width};
            iq_count_r <= iq_count_r + {4'd0, iq_dispatch_width} - ({5'd0, issue0} + {5'd0, issue1});

            if (!flush_busy && dispatch0_valid) begin
                fill_rob(dispatch_tag0, slot0_pc, slot0_inst, slot0_terminal);
                                if (dispatch0_fast_control) begin
                    rob_done[dispatch_tag0] <= 1'b1;
                    rob_value[dispatch_tag0] <= slot0_fast_result;
                end else begin
                    fill_iq(free_iq0_r, dispatch_tag0, slot0_pc, slot0_inst, s0_s1_tv, s0_s1_tag, s0_s1_val, s0_s2_tv, s0_s2_tag, s0_s2_val, slot0_terminal);
                    if (dispatch0_pred_branch) begin
                        iq_predicted[free_iq0_r] <= 1'b1;
                        iq_pred_next_pc[free_iq0_r] <= slot0_branch_pred_next_pc;
                    end
                end
            if (slot0_is_store && !s0_s1_tv) begin
                    rob_store_addr_valid[dispatch_tag0] <= 1'b1;
                end
            end
            if (!flush_busy && dispatch1_valid) begin
                fill_rob(dispatch_tag1, slot1_pc, slot1_inst, slot1_terminal);
                                if (dispatch1_fast_control) begin
                    rob_done[dispatch_tag1] <= 1'b1;
                    rob_value[dispatch_tag1] <= slot1_fast_result;
                end else begin
                    fill_iq(free_iq1_r, dispatch_tag1, slot1_pc, slot1_inst, s1_s1_tv, s1_s1_tag, s1_s1_val, s1_s2_tv, s1_s2_tag, s1_s2_val, slot1_terminal);
                    if (dispatch1_pred_branch) begin
                        iq_predicted[free_iq1_r] <= 1'b1;
                        iq_pred_next_pc[free_iq1_r] <= slot1_branch_pred_next_pc;
                    end
                end
            if (slot1_is_store && !s1_s1_tv) begin
                    rob_store_addr_valid[dispatch_tag1] <= 1'b1;
                end
            end
            if (dispatch1_valid) rob_tail_r <= rob_tail_r + 5'd2;
            else if (dispatch0_valid) rob_tail_r <= rob_tail_r + 5'd1;

            if (core_flush_valid_r) begin
                for (r = 0; r < ROB_SIZE; r = r + 1) begin
                    if (rob_valid[r] && (rob_distance(r) > core_flush_distance_r)) begin
                        rob_valid[r] <= 1'b0;
                        rob_done[r] <= 1'b0;                    end
                end
                for (r = 0; r < IQ_SIZE; r = r + 1) begin
                    if (iq_valid[r] && (rob_distance(iq_rob_tag[r]) > core_flush_distance_r)) begin
                        iq_valid[r] <= 1'b0;
                        iq_issued[r] <= 1'b0;
                        iq_src1_ready[r] <= 1'b0;
                        iq_src2_ready[r] <= 1'b0;
                        iq_mem_ready[r] <= 1'b0;
                    end
                end
                rob_tail_r <= core_flush_tag_r + 5'd1;
                rob_count_r <= core_flush_keep_rob_count_r;
                core_flush_keep_iq_count_r <= flush_iq_keep_count_r;
                iq_count_r <= flush_iq_keep_count_r;
                branch_wait_r <= 1'b0;
`ifndef SYNTHESIS
                $display("BR_FLUSH cycle=%0d tag=%0d next_pc=%h keep_rob=%0d keep_iq=%0d", cycle_count_r, core_flush_tag_r, redirect_pc_r, core_flush_keep_rob_count_r, flush_iq_keep_count_r);
`endif
            end

            if (!flush_busy && (commit0_terminal || commit1_terminal || commit2_terminal || commit3_terminal)) begin
                halted_r <= 1'b1;
`ifndef SYNTHESIS
                $display("TEST7_DONE cycles=%0d retired=%0d ipc_x100=%0d mips_at_100mhz_x100=%0d pc=%h ooo_issues=%0d", cycle_count_r + 32'd1, instret_count_r + commit_width, ((instret_count_r + commit_width) * 100) / (cycle_count_r + 32'd1), ((instret_count_r + commit_width) * 10000) / (cycle_count_r + 32'd1), pc_r, ooo_issue_count_r);
                $display("REG x1=%h x2=%h x3=%h x4=%h x5=%h x30=%h x31=%h", regs[1], regs[2], regs[3], regs[4], regs[5], regs[30], regs[31]);
`endif
            end
        end
    end
endmodule










































































