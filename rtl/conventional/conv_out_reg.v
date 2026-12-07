//==============================================================
// conv_out_reg : output storage, 16 x 6-bit signed
// Packing identical to CIM: out_flat[6*c +: 6] = Y[c]
//==============================================================
`timescale 1ns/1ps
module conv_out_reg (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        we,
    input  wire [3:0]  col,
    input  wire [5:0]  d,
    output reg  [95:0] out_flat
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)  out_flat <= 96'd0;
        else if (we) out_flat[6*col +: 6] <= d;
    end
endmodule
