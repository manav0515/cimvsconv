//==============================================================
// mult_unit : ternary multiply  (FIX: 2'b11 is now treated as 0)
// Encoding: 00 = 0, 01 = +1, 10 = -1, 11 = invalid -> behaves as 0
// Product is signed 2-bit (range -1..+1)
// Compile with +define+INJECT_BUG to flip the sign rule (mutation
// test: the testbench MUST report FAIL with this define).
//==============================================================
`timescale 1ns/1ps
module mult_unit (
    input  wire [1:0]        w,
    input  wire [1:0]        a,
    output wire signed [1:0] p
);
    wire w_nz = w[1] ^ w[0];          // 01 or 10
    wire a_nz = a[1] ^ a[0];
`ifdef INJECT_BUG
    wire neg  = ~(w[1] ^ a[1]);
`else
    wire neg  = w[1] ^ a[1];          // signs differ -> negative
`endif
    assign p = (w_nz & a_nz) ? (neg ? 2'b11 : 2'b01) : 2'b00;
endmodule
