`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Four-wide in-order ROB commit decision helper.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_commit4 #(
    parameter integer ROB_SIZE = 32,
    parameter integer TAGW = 5
    )(
    input [TAGW-1:0] rob_head,
    input [ROB_SIZE-1:0] rob_valid_bus,
    input [ROB_SIZE-1:0] rob_done_bus,
    input [ROB_SIZE-1:0] rob_terminal_bus,
    input [ROB_SIZE-1:0] rob_is_store_bus,

    output [TAGW-1:0] rob_head_plus1,
    output [TAGW-1:0] rob_head_plus2,
    output [TAGW-1:0] rob_head_plus3,

    output commit0_ready,
    output commit0_terminal,
    output commit0_retire,
    output commit1_ready,
    output commit1_terminal,
    output commit1_retire,
    output commit2_ready,
    output commit2_terminal,
    output commit2_retire,
    output commit3_ready,
    output commit3_terminal,
    output commit3_retire,

    output [2:0] commit_width,
    output commit0_store,
    output commit1_store,
    output commit2_store,
    output commit3_store
    );

    assign rob_head_plus1 = rob_head + 5'd1;
    assign rob_head_plus2 = rob_head + 5'd2;
    assign rob_head_plus3 = rob_head + 5'd3;

    assign commit0_ready    = rob_valid_bus[rob_head] && rob_done_bus[rob_head];
    assign commit0_terminal = commit0_ready && rob_terminal_bus[rob_head];
    assign commit0_retire   = commit0_ready && !rob_terminal_bus[rob_head];

    assign commit1_ready    = commit0_retire && rob_valid_bus[rob_head_plus1] && rob_done_bus[rob_head_plus1];
    assign commit1_terminal = commit1_ready && rob_terminal_bus[rob_head_plus1];
    assign commit1_retire   = commit1_ready && !rob_terminal_bus[rob_head_plus1];

    assign commit2_ready    = commit1_retire && rob_valid_bus[rob_head_plus2] && rob_done_bus[rob_head_plus2];
    assign commit2_terminal = commit2_ready && rob_terminal_bus[rob_head_plus2];
    assign commit2_retire   = commit2_ready && !rob_terminal_bus[rob_head_plus2];

    assign commit3_ready    = commit2_retire && rob_valid_bus[rob_head_plus3] && rob_done_bus[rob_head_plus3];
    assign commit3_terminal = commit3_ready && rob_terminal_bus[rob_head_plus3];
    assign commit3_retire   = commit3_ready && !rob_terminal_bus[rob_head_plus3];

    assign commit_width = {2'b0, commit0_retire} + {2'b0, commit1_retire} + {2'b0, commit2_retire} + {2'b0, commit3_retire};

    assign commit0_store = commit0_retire && rob_is_store_bus[rob_head];
    assign commit1_store = commit1_retire && rob_is_store_bus[rob_head_plus1];
    assign commit2_store = commit2_retire && rob_is_store_bus[rob_head_plus2];
    assign commit3_store = commit3_retire && rob_is_store_bus[rob_head_plus3];
endmodule

