//==============================================================
// conv_mac : single shared ternary multiply-accumulate unit
// Encoding: 00=0, 01=+1, 10=-1, 11=invalid -> 0 (weights AND acts)
// Same sign rule as the CIM mult_unit (re-implemented, no sharing).
// acc range -16..+16 -> 6-bit signed (same as CIM dot width).
// first=1 : accumulation restarts (acc_next = 0 + product)
// acc_next is combinational (used by output storage at the last
// element); acc is the running register.
// +define+INJECT_BUG flips the sign rule (mutation test).
//==============================================================
`timescale 1ns/1ps
module conv_mac (
    input  wire              clk,
    input  wire              rst_n,
    input  wire              en,
    input  wire              first,
    input  wire [1:0]        w,
    input  wire [1:0]        a,
    output wire signed [5:0] acc_next,
    output reg  signed [5:0] acc
);
    wire w_nz = w[1] ^ w[0];
    wire a_nz = a[1] ^ a[0];
`ifdef INJECT_BUG
    wire neg  = ~(w[1] ^ a[1]);
`else
    wire neg  = w[1] ^ a[1];
`endif
    wire nz   = w_nz & a_nz;

    wire signed [5:0] prod = nz ? (neg ? 6'sb111111 : 6'sb000001) : 6'sb000000;
    wire signed [5:0] base = first ? 6'sb000000 : acc;

    assign acc_next = base + prod;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)  acc <= 6'sb000000;
        else if (en) acc <= acc_next;
    end
endmodule
