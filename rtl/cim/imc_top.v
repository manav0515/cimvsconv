//==============================================================
// imc_top : 16 ternary IMC columns, registered activations and
// registered outputs (FIX: real flop-to-flop timing/power).
// Latency: apply act_flat -> out_flat valid after 2 clock edges.
//==============================================================
`timescale 1ns/1ps
module imc_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        we,
    input  wire [3:0]  w_addr,
    input  wire [1:0]  w_data,
    input  wire [3:0]  col_sel,
    input  wire [31:0] act_flat,
    output reg  [95:0] out_flat          // 16 x 6-bit signed
);
    reg [31:0] act_q;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) act_q <= 32'd0; else act_q <= act_flat;

    wire [95:0] dots;
    genvar c;
    generate
        for (c = 0; c < 16; c = c + 1) begin : col_loop
            wire this_we = we && (col_sel == c);
            compute_column u_col (
                .clk(clk), .rst_n(rst_n),
                .we(this_we), .w_addr(w_addr), .w_data(w_data),
                .act_flat(act_q),
                .dot(dots[6*c +: 6])
            );
        end
    endgenerate

    always @(posedge clk or negedge rst_n)
        if (!rst_n) out_flat <= 96'd0; else out_flat <= dots;
endmodule
