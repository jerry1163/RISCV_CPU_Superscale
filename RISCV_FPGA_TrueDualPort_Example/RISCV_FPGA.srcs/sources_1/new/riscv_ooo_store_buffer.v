`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Committed store buffer for the OoO/superscalar CPU.
//
// Stores enter this buffer only after in-order ROB commit. Commit inputs are first
// captured into a tiny pending stage; the next cycle appends them to the ring FIFO.
// That keeps ROB/execute results off the high-fanout store-buffer entry enables.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_store_buffer #(
    parameter integer SB_SIZE = 64,
    parameter integer SBW = 6,
    parameter integer QUERY_COUNT = 32
    )(
    input clk,
    input rst_n,
    input update_en,

    input drain0_block,
    input drain1_block,

    input commit0_valid,
    input [31:0] commit0_addr,
    input [31:0] commit0_data,
    input [3:0]  commit0_mask,
    input commit1_valid,
    input [31:0] commit1_addr,
    input [31:0] commit1_data,
    input [3:0]  commit1_mask,
    input commit2_valid,
    input [31:0] commit2_addr,
    input [31:0] commit2_data,
    input [3:0]  commit2_mask,
    input commit3_valid,
    input [31:0] commit3_addr,
    input [31:0] commit3_data,
    input [3:0]  commit3_mask,

    input [QUERY_COUNT*30-1:0] query_addr_bus,
    output reg [QUERY_COUNT-1:0] query_block,

    output drain0_fire,
    output drain1_fire,
    output [31:0] drain0_addr,
    output [31:0] drain1_addr,
    output [31:0] drain0_data,
    output [31:0] drain1_data,
    output [3:0]  drain0_mask,
    output [3:0]  drain1_mask,
    output [6:0]  count
    );

    reg [SBW-1:0] head_r;
    reg [SBW-1:0] tail_r;
    reg [6:0] count_r;
    reg valid [0:SB_SIZE-1];
    reg [31:0] addr [0:SB_SIZE-1];
    reg [31:0] data [0:SB_SIZE-1];
    reg [3:0] mask [0:SB_SIZE-1];

    reg pend0_valid;
    reg pend1_valid;
    reg pend2_valid;
    reg pend3_valid;
    reg [31:0] pend0_addr;
    reg [31:0] pend1_addr;
    reg [31:0] pend2_addr;
    reg [31:0] pend3_addr;
    reg [31:0] pend0_data;
    reg [31:0] pend1_data;
    reg [31:0] pend2_data;
    reg [31:0] pend3_data;
    reg [3:0] pend0_mask;
    reg [3:0] pend1_mask;
    reg [3:0] pend2_mask;
    reg [3:0] pend3_mask;

    integer i;

    wire [6:0] count_after_drain0 = count_r - {6'd0, drain0_fire};
    wire [SBW-1:0] drain1_idx = head_r + {{(SBW-1){1'b0}}, drain0_fire};
    wire [2:0] drain_count = {2'b0, drain0_fire} + {2'b0, drain1_fire};
    wire [2:0] enqueue_count = {2'b0, pend0_valid} + {2'b0, pend1_valid} + {2'b0, pend2_valid} + {2'b0, pend3_valid};

    wire [SBW-1:0] enqueue_idx0 = tail_r;
    wire [SBW-1:0] enqueue_idx1 = tail_r + {{(SBW-1){1'b0}}, pend0_valid};
    wire [SBW-1:0] enqueue_idx2 = tail_r + {{(SBW-1){1'b0}}, pend0_valid} + {{(SBW-1){1'b0}}, pend1_valid};
    wire [SBW-1:0] enqueue_idx3 = tail_r + {{(SBW-1){1'b0}}, pend0_valid} + {{(SBW-1){1'b0}}, pend1_valid} + {{(SBW-1){1'b0}}, pend2_valid};

    assign drain0_fire = !drain0_block && (count_r != 7'd0);
    assign drain1_fire = !drain1_block && (count_after_drain0 != 7'd0);
    assign drain0_addr = drain0_fire ? addr[head_r] : 32'd0;
    assign drain1_addr = drain1_fire ? addr[drain1_idx] : 32'd0;
    assign drain0_data = drain0_fire ? data[head_r] : 32'd0;
    assign drain1_data = drain1_fire ? data[drain1_idx] : 32'd0;
    assign drain0_mask = drain0_fire ? mask[head_r] : 4'd0;
    assign drain1_mask = drain1_fire ? mask[drain1_idx] : 4'd0;
    assign count = count_r + {4'd0, enqueue_count};

    always @(*) begin
        // Committed stores drain in order; avoid a full IQ x store-buffer CAM in timing-critical issue logic.
        query_block = {QUERY_COUNT{1'b0}};
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            head_r <= {SBW{1'b0}};
            tail_r <= {SBW{1'b0}};
            count_r <= 7'd0;
            pend0_valid <= 1'b0;
            pend1_valid <= 1'b0;
            pend2_valid <= 1'b0;
            pend3_valid <= 1'b0;
            pend0_addr <= 32'd0;
            pend1_addr <= 32'd0;
            pend2_addr <= 32'd0;
            pend3_addr <= 32'd0;
            pend0_data <= 32'd0;
            pend1_data <= 32'd0;
            pend2_data <= 32'd0;
            pend3_data <= 32'd0;
            pend0_mask <= 4'd0;
            pend1_mask <= 4'd0;
            pend2_mask <= 4'd0;
            pend3_mask <= 4'd0;
            for (i = 0; i < SB_SIZE; i = i + 1) begin
                valid[i] <= 1'b0;
                addr[i] <= 32'd0;
                data[i] <= 32'd0;
                mask[i] <= 4'd0;
            end
        end else if (update_en) begin
            if (drain0_fire) begin
                valid[head_r] <= 1'b0;
            end
            if (drain1_fire) begin
                valid[drain1_idx] <= 1'b0;
            end
            if (pend0_valid) begin
                valid[enqueue_idx0] <= 1'b1;
                addr[enqueue_idx0] <= pend0_addr;
                data[enqueue_idx0] <= pend0_data;
                mask[enqueue_idx0] <= pend0_mask;
            end
            if (pend1_valid) begin
                valid[enqueue_idx1] <= 1'b1;
                addr[enqueue_idx1] <= pend1_addr;
                data[enqueue_idx1] <= pend1_data;
                mask[enqueue_idx1] <= pend1_mask;
            end
            if (pend2_valid) begin
                valid[enqueue_idx2] <= 1'b1;
                addr[enqueue_idx2] <= pend2_addr;
                data[enqueue_idx2] <= pend2_data;
                mask[enqueue_idx2] <= pend2_mask;
            end
            if (pend3_valid) begin
                valid[enqueue_idx3] <= 1'b1;
                addr[enqueue_idx3] <= pend3_addr;
                data[enqueue_idx3] <= pend3_data;
                mask[enqueue_idx3] <= pend3_mask;
            end

            head_r <= head_r + {{(SBW-1){1'b0}}, drain0_fire} + {{(SBW-1){1'b0}}, drain1_fire};
            tail_r <= tail_r + {{(SBW-3){1'b0}}, enqueue_count};
            count_r <= count_r + {4'd0, enqueue_count} - {4'd0, drain_count};

            pend0_valid <= commit0_valid;
            pend1_valid <= commit1_valid;
            pend2_valid <= commit2_valid;
            pend3_valid <= commit3_valid;
            pend0_addr <= commit0_addr;
            pend1_addr <= commit1_addr;
            pend2_addr <= commit2_addr;
            pend3_addr <= commit3_addr;
            pend0_data <= commit0_data;
            pend1_data <= commit1_data;
            pend2_data <= commit2_data;
            pend3_data <= commit3_data;
            pend0_mask <= commit0_mask;
            pend1_mask <= commit1_mask;
            pend2_mask <= commit2_mask;
            pend3_mask <= commit3_mask;
        end
    end
endmodule
