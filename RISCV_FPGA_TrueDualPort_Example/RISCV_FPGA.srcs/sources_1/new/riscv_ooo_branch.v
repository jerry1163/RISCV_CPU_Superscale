`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Branch condition helper used by the OoO/superscalar CPU.
//////////////////////////////////////////////////////////////////////////////////

module riscv_ooo_branch(
    input      [2:0]  funct3,
    input      [31:0] src_a,
    input      [31:0] src_b,
    output reg        taken
    );

    always @(*) begin
        case (funct3)
            3'b000: taken = (src_a == src_b);
            3'b001: taken = (src_a != src_b);
            3'b100: taken = ($signed(src_a) < $signed(src_b));
            3'b101: taken = ($signed(src_a) >= $signed(src_b));
            3'b110: taken = (src_a < src_b);
            3'b111: taken = (src_a >= src_b);
            default: taken = 1'b0;
        endcase
    end
endmodule

