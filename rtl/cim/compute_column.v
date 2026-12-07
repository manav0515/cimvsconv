//==============================================================
// compute_column : one output neuron (basic ternary IMC column)
// 16 weights (flop array) x 16 activations -> 6-bit signed dot
// (FIX: 16 needs 6 signed bits, not 8; tree widths tightened)
//==============================================================
`timescale 1ns/1ps
module compute_column (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        we,
    input  wire [3:0]  w_addr,
    input  wire [1:0]  w_data,
    input  wire [31:0] act_flat,
    output wire signed [5:0] dot
);
    wire [31:0] w_flat;
    weight_memory #(.W(2)) u_mem (
        .clk(clk), .rst_n(rst_n), .we(we),
        .w_addr(w_addr), .w_data(w_data), .w_out_flat(w_flat)
    );

    wire signed [1:0] prod [0:15];
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : mul_loop
            mult_unit u_mul (
                .w(w_flat[2*i +: 2]), .a(act_flat[2*i +: 2]), .p(prod[i])
            );
        end
    endgenerate

    wire signed [2:0] l1 [0:7];
    wire signed [3:0] l2 [0:3];
    wire signed [4:0] l3 [0:1];
    genvar j;
    generate
        for (j = 0; j < 8; j = j + 1) begin : t1
            assign l1[j] = prod[2*j] + prod[2*j+1];
        end
        for (j = 0; j < 4; j = j + 1) begin : t2
            assign l2[j] = l1[2*j] + l1[2*j+1];
        end
        for (j = 0; j < 2; j = j + 1) begin : t3
            assign l3[j] = l2[2*j] + l2[2*j+1];
        end
    endgenerate
    assign dot = l3[0] + l3[1];
endmodule
