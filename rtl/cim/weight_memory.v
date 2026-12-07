//==============================================================
// weight_memory : 16 entries x W bits, flop array (SRAM-equivalent)
// Output is a flat vector {e15,...,e0}  (DC rejects unpacked ports)
//==============================================================
`timescale 1ns/1ps
module weight_memory #(parameter W = 2) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             we,
    input  wire [3:0]       w_addr,
    input  wire [W-1:0]     w_data,
    output wire [16*W-1:0]  w_out_flat
);
    reg [W-1:0] mem [0:15];
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 16; i = i + 1)
                mem[i] <= {W{1'b0}};
        end else if (we) begin
            mem[w_addr] <= w_data;
        end
    end

    genvar g;
    generate
        for (g = 0; g < 16; g = g + 1) begin : pack
            assign w_out_flat[W*g +: W] = mem[g];
        end
    endgenerate
endmodule
