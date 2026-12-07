//==============================================================
// conv_weight_memory : SEPARATE 256 x 2-bit ternary weight store
// Write : same scheme as CIM  -> address = {col_sel, w_addr}
// Read  : ONE 2-bit synchronous read port (1-cycle latency),
//         256:1 read mux. (CIM exposes all 512 bits in parallel.)
// Storage is a flop array (same as the CIM weight_memory) so that
// storage cells are comparable; only the read structure differs.
// Code 11 is stored as-is; it is treated as 0 in conv_mac.
//==============================================================
`timescale 1ns/1ps
module conv_weight_memory (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       we,
    input  wire [7:0] wr_addr,      // {col_sel, w_addr}
    input  wire [1:0] w_data,
    input  wire       rd_en,
    input  wire [7:0] rd_addr,      // {column, row}
    output reg  [1:0] rd_data
);
    reg [1:0] mem [0:255];
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 256; i = i + 1)
                mem[i] <= 2'b00;
        end else if (we) begin
            mem[wr_addr] <= w_data;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)       rd_data <= 2'b00;
        else if (rd_en)   rd_data <= mem[rd_addr];
    end
endmodule
