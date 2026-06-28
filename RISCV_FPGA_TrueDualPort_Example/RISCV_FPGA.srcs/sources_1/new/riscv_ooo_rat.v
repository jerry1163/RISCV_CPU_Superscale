`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Register Alias Table with ROB-tag rename and limited branch checkpoints.
//
// The checkpoint file is a small CAM instead of one full RAT snapshot per ROB
// entry.  This keeps rollback behavior while avoiding a 32-entry checkpoint mux.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_rat #(
    parameter integer ROB_SIZE = 32,
    parameter integer TAGW = 5,
    parameter integer CP_SIZE = 2,
    parameter integer CPW = 1
    )(
    input clk,
    input rst_n,
    input update_en,

    input [ROB_SIZE-1:0] rob_done_bus,
    input [ROB_SIZE*32-1:0] rob_value_bus,

    input src0_use,
    input [4:0] src0_rs,
    input [31:0] src0_arch_value,
    output reg src0_tag_valid,
    output reg [TAGW-1:0] src0_tag,
    output reg [31:0] src0_value,

    input src1_use,
    input [4:0] src1_rs,
    input [31:0] src1_arch_value,
    output reg src1_tag_valid,
    output reg [TAGW-1:0] src1_tag,
    output reg [31:0] src1_value,

    input src2_use,
    input [4:0] src2_rs,
    input [31:0] src2_arch_value,
    output reg src2_tag_valid,
    output reg [TAGW-1:0] src2_tag,
    output reg [31:0] src2_value,

    input src3_use,
    input [4:0] src3_rs,
    input [31:0] src3_arch_value,
    output reg src3_tag_valid,
    output reg [TAGW-1:0] src3_tag,
    output reg [31:0] src3_value,

    input commit0_valid,
    input [4:0] commit0_rd,
    input [TAGW-1:0] commit0_tag,
    input commit1_valid,
    input [4:0] commit1_rd,
    input [TAGW-1:0] commit1_tag,
    input commit2_valid,
    input [4:0] commit2_rd,
    input [TAGW-1:0] commit2_tag,
    input commit3_valid,
    input [4:0] commit3_rd,
    input [TAGW-1:0] commit3_tag,

    input dispatch0_valid,
    input dispatch0_control,
    input dispatch0_dst_valid,
    input [4:0] dispatch0_rd,
    input [TAGW-1:0] dispatch0_tag,
    input dispatch1_valid,
    input dispatch1_control,
    input dispatch1_dst_valid,
    input [4:0] dispatch1_rd,
    input [TAGW-1:0] dispatch1_tag,

    input flush_valid,
    input [TAGW-1:0] flush_tag,
    input [TAGW-1:0] rob_head,
    input [5:0] flush_distance
    );

    reg rat_valid [0:31];
    reg [TAGW-1:0] rat_tag [0:31];

    reg cp_valid [0:CP_SIZE-1];
    reg [TAGW-1:0] cp_tag [0:CP_SIZE-1];
    reg cp_rat_valid [0:CP_SIZE-1][0:31];
    reg [TAGW-1:0] cp_rat_tag [0:CP_SIZE-1][0:31];

    reg [CPW-1:0] cp_alloc0_idx_r;
    reg [CPW-1:0] cp_alloc1_idx_r;
    reg [CPW-1:0] flush_cp_idx_r;
    reg cp_alloc0_found_r;
    reg cp_alloc1_found_r;
    reg flush_cp_found_r;

    reg cp_clear0_valid_r;
    reg [4:0] cp_clear0_rd_r;
    reg [TAGW-1:0] cp_clear0_tag_r;
    reg cp_clear1_valid_r;
    reg [4:0] cp_clear1_rd_r;
    reg [TAGW-1:0] cp_clear1_tag_r;
    reg cp_clear2_valid_r;
    reg [4:0] cp_clear2_rd_r;
    reg [TAGW-1:0] cp_clear2_tag_r;
    reg cp_clear3_valid_r;
    reg [4:0] cp_clear3_rd_r;
    reg [TAGW-1:0] cp_clear3_tag_r;

    integer i;
    integer r;
    integer c;

    function [5:0] rob_distance_local;
        input [TAGW-1:0] tag;
        begin
            if (tag >= rob_head) rob_distance_local = tag - rob_head;
            else rob_distance_local = tag + ROB_SIZE - rob_head;
        end
    endfunction

    function cp_clear_clears_entry;
        input [4:0] rd;
        input [TAGW-1:0] tag;
        begin
            cp_clear_clears_entry = ((cp_clear0_valid_r && (cp_clear0_rd_r != 5'd0) && (cp_clear0_rd_r == rd) && (cp_clear0_tag_r == tag)) ||
                                     (cp_clear1_valid_r && (cp_clear1_rd_r != 5'd0) && (cp_clear1_rd_r == rd) && (cp_clear1_tag_r == tag)) ||
                                     (cp_clear2_valid_r && (cp_clear2_rd_r != 5'd0) && (cp_clear2_rd_r == rd) && (cp_clear2_tag_r == tag)) ||
                                     (cp_clear3_valid_r && (cp_clear3_rd_r != 5'd0) && (cp_clear3_rd_r == rd) && (cp_clear3_tag_r == tag)));
        end
    endfunction

    task read_src;
        input use_src;
        input [4:0] rs;
        input [31:0] arch_value;
        output tag_valid;
        output [TAGW-1:0] tag;
        output [31:0] value;
        begin
            if (!use_src || (rs == 5'd0)) begin
                tag_valid = 1'b0;
                tag = {TAGW{1'b0}};
                value = 32'd0;
            end else if (rat_valid[rs]) begin
                if (rob_done_bus[rat_tag[rs]]) begin
                    tag_valid = 1'b0;
                    tag = {TAGW{1'b0}};
                    value = rob_value_bus[rat_tag[rs]*32 +: 32];
                end else begin
                    tag_valid = 1'b1;
                    tag = rat_tag[rs];
                    value = 32'd0;
                end
            end else begin
                tag_valid = 1'b0;
                tag = {TAGW{1'b0}};
                value = arch_value;
            end
        end
    endtask

    always @(*) begin
        read_src(src0_use, src0_rs, src0_arch_value, src0_tag_valid, src0_tag, src0_value);
        read_src(src1_use, src1_rs, src1_arch_value, src1_tag_valid, src1_tag, src1_value);
        read_src(src2_use, src2_rs, src2_arch_value, src2_tag_valid, src2_tag, src2_value);
        read_src(src3_use, src3_rs, src3_arch_value, src3_tag_valid, src3_tag, src3_value);
    end

    always @(*) begin
        cp_alloc0_idx_r = dispatch0_tag[CPW-1:0];
        cp_alloc1_idx_r = dispatch1_tag[CPW-1:0];
        flush_cp_idx_r = flush_tag[CPW-1:0];
        cp_alloc0_found_r = 1'b0;
        cp_alloc1_found_r = 1'b0;
        flush_cp_found_r = 1'b0;

        for (c = 0; c < CP_SIZE; c = c + 1) begin
            if (!cp_valid[c]) begin
                if (!cp_alloc0_found_r) begin
                    cp_alloc0_found_r = 1'b1;
                    cp_alloc0_idx_r = c;
                end else if (!cp_alloc1_found_r) begin
                    cp_alloc1_found_r = 1'b1;
                    cp_alloc1_idx_r = c;
                end
            end
            if (cp_valid[c] && (cp_tag[c] == flush_tag)) begin
                flush_cp_found_r = 1'b1;
                flush_cp_idx_r = c;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 32; i = i + 1) begin
                rat_valid[i] <= 1'b0;
                rat_tag[i] <= {TAGW{1'b0}};
            end
            for (i = 0; i < CP_SIZE; i = i + 1) begin
                cp_valid[i] <= 1'b0;
                cp_tag[i] <= {TAGW{1'b0}};
                for (r = 0; r < 32; r = r + 1) begin
                    cp_rat_valid[i][r] <= 1'b0;
                    cp_rat_tag[i][r] <= {TAGW{1'b0}};
                end
            end
            cp_clear0_valid_r <= 1'b0;
            cp_clear0_rd_r <= 5'd0;
            cp_clear0_tag_r <= {TAGW{1'b0}};
            cp_clear1_valid_r <= 1'b0;
            cp_clear1_rd_r <= 5'd0;
            cp_clear1_tag_r <= {TAGW{1'b0}};
            cp_clear2_valid_r <= 1'b0;
            cp_clear2_rd_r <= 5'd0;
            cp_clear2_tag_r <= {TAGW{1'b0}};
            cp_clear3_valid_r <= 1'b0;
            cp_clear3_rd_r <= 5'd0;
            cp_clear3_tag_r <= {TAGW{1'b0}};
        end else if (update_en) begin
            if (commit0_valid && (commit0_rd != 5'd0) && rat_valid[commit0_rd] && (rat_tag[commit0_rd] == commit0_tag)) rat_valid[commit0_rd] <= 1'b0;
            if (commit1_valid && (commit1_rd != 5'd0) && rat_valid[commit1_rd] && (rat_tag[commit1_rd] == commit1_tag)) rat_valid[commit1_rd] <= 1'b0;
            if (commit2_valid && (commit2_rd != 5'd0) && rat_valid[commit2_rd] && (rat_tag[commit2_rd] == commit2_tag)) rat_valid[commit2_rd] <= 1'b0;
            if (commit3_valid && (commit3_rd != 5'd0) && rat_valid[commit3_rd] && (rat_tag[commit3_rd] == commit3_tag)) rat_valid[commit3_rd] <= 1'b0;

            // Keep branch/JALR checkpoints coherent with in-order commit.  Otherwise a
            // later rollback can restore a stale ROB tag after that tag number has been
            // reused, creating false dependency cycles.  Use the previous cycle's
            // registered commit-clear bundle so checkpoint RAM enables are not driven
            // directly by the current execute/commit cone.
            for (c = 0; c < CP_SIZE; c = c + 1) begin
                if (cp_valid[c]) begin
                    if (cp_clear0_valid_r && (cp_clear0_rd_r != 5'd0) && cp_rat_valid[c][cp_clear0_rd_r] && (cp_rat_tag[c][cp_clear0_rd_r] == cp_clear0_tag_r)) cp_rat_valid[c][cp_clear0_rd_r] <= 1'b0;
                    if (cp_clear1_valid_r && (cp_clear1_rd_r != 5'd0) && cp_rat_valid[c][cp_clear1_rd_r] && (cp_rat_tag[c][cp_clear1_rd_r] == cp_clear1_tag_r)) cp_rat_valid[c][cp_clear1_rd_r] <= 1'b0;
                    if (cp_clear2_valid_r && (cp_clear2_rd_r != 5'd0) && cp_rat_valid[c][cp_clear2_rd_r] && (cp_rat_tag[c][cp_clear2_rd_r] == cp_clear2_tag_r)) cp_rat_valid[c][cp_clear2_rd_r] <= 1'b0;
                    if (cp_clear3_valid_r && (cp_clear3_rd_r != 5'd0) && cp_rat_valid[c][cp_clear3_rd_r] && (cp_rat_tag[c][cp_clear3_rd_r] == cp_clear3_tag_r)) cp_rat_valid[c][cp_clear3_rd_r] <= 1'b0;
                end
            end

            if (dispatch0_valid) begin
                if (dispatch0_control) begin
                    cp_valid[cp_alloc0_idx_r] <= 1'b1;
                    cp_tag[cp_alloc0_idx_r] <= dispatch0_tag;
                    for (r = 0; r < 32; r = r + 1) begin
                        cp_rat_valid[cp_alloc0_idx_r][r] <= rat_valid[r] && !cp_clear_clears_entry(r[4:0], rat_tag[r]);
                        cp_rat_tag[cp_alloc0_idx_r][r] <= rat_tag[r];
                    end
                    if (dispatch0_dst_valid) begin
                        cp_rat_valid[cp_alloc0_idx_r][dispatch0_rd] <= 1'b1;
                        cp_rat_tag[cp_alloc0_idx_r][dispatch0_rd] <= dispatch0_tag;
                    end
                end
                if (dispatch0_dst_valid) begin
                    rat_valid[dispatch0_rd] <= 1'b1;
                    rat_tag[dispatch0_rd] <= dispatch0_tag;
                end
            end

            if (dispatch1_valid) begin
                if (dispatch1_control) begin
                    cp_valid[cp_alloc1_idx_r] <= 1'b1;
                    cp_tag[cp_alloc1_idx_r] <= dispatch1_tag;
                    for (r = 0; r < 32; r = r + 1) begin
                        cp_rat_valid[cp_alloc1_idx_r][r] <= rat_valid[r] && !cp_clear_clears_entry(r[4:0], rat_tag[r]);
                        cp_rat_tag[cp_alloc1_idx_r][r] <= rat_tag[r];
                    end
                    if (dispatch0_valid && dispatch0_dst_valid) begin
                        cp_rat_valid[cp_alloc1_idx_r][dispatch0_rd] <= 1'b1;
                        cp_rat_tag[cp_alloc1_idx_r][dispatch0_rd] <= dispatch0_tag;
                    end
                    if (dispatch1_dst_valid) begin
                        cp_rat_valid[cp_alloc1_idx_r][dispatch1_rd] <= 1'b1;
                        cp_rat_tag[cp_alloc1_idx_r][dispatch1_rd] <= dispatch1_tag;
                    end
                end
                if (dispatch1_dst_valid) begin
                    rat_valid[dispatch1_rd] <= 1'b1;
                    rat_tag[dispatch1_rd] <= dispatch1_tag;
                end
            end

            cp_clear0_valid_r <= commit0_valid;
            cp_clear0_rd_r <= commit0_rd;
            cp_clear0_tag_r <= commit0_tag;
            cp_clear1_valid_r <= commit1_valid;
            cp_clear1_rd_r <= commit1_rd;
            cp_clear1_tag_r <= commit1_tag;
            cp_clear2_valid_r <= commit2_valid;
            cp_clear2_rd_r <= commit2_rd;
            cp_clear2_tag_r <= commit2_tag;
            cp_clear3_valid_r <= commit3_valid;
            cp_clear3_rd_r <= commit3_rd;
            cp_clear3_tag_r <= commit3_tag;

            if (flush_valid) begin
                if (flush_cp_found_r) begin
                    for (r = 0; r < 32; r = r + 1) begin
                        rat_valid[r] <= cp_rat_valid[flush_cp_idx_r][r];
                        rat_tag[r] <= cp_rat_tag[flush_cp_idx_r][r];
                    end
                end
                for (i = 0; i < CP_SIZE; i = i + 1) begin
                    if (cp_valid[i] && ((cp_tag[i] == flush_tag) || (rob_distance_local(cp_tag[i]) > flush_distance))) begin
                        cp_valid[i] <= 1'b0;
                    end
                end
            end
        end
    end
endmodule


