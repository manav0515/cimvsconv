//==============================================================
// conv_top : conventional architecture (NO compute-in-memory)
//   [conv_weight_memory] --2b--> [act mux + conv_mac] --6b--> [conv_out_reg]
//              ^ addr/rd_en              ^ ctrl                   ^ we/col
//              +------------ [conv_controller FSM] --------------+
//
// Interface = CIM imc_top plus ONE extra input (start) because the
// sequential design needs a launch pulse; plus busy/done.
// Ambiguities / decisions (CIM source NOT modified):
//  * CIM samples act_flat every clock (act_q); here act_flat is latched
//    once at the start edge and held for all 256 MAC steps.
//  * CIM write: mem[w_addr] of column col_sel -> address {col_sel,w_addr}.
//  * Writes (we) and start are ignored while busy (weights are read
//    during compute; a mid-compute write would corrupt a result).
//  * out_flat columns update one by one; it is valid only when done=1
//    (and until the next compute reaches its first column store).
//  * Async active-low reset clears weights, activations, outputs, FSM
//    (same as CIM).
//==============================================================
`timescale 1ns/1ps
module conv_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        we,
    input  wire [3:0]  w_addr,
    input  wire [1:0]  w_data,
    input  wire [3:0]  col_sel,
    input  wire [31:0] act_flat,
    input  wire        start,
    output wire [95:0] out_flat,
    output wire        busy,
    output wire        done
);
    // activation buffer
    reg [31:0] act_q;

    wire        act_load, rd_en;
    wire [7:0]  rd_addr;
    wire        mac_en, mac_first, out_we;
    wire [3:0]  mac_row, mac_col;
    wire [1:0]  w_rd;
    wire signed [5:0] acc_next, acc_unused;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)         act_q <= 32'd0;
        else if (act_load)  act_q <= act_flat;
    end

    wire [1:0] a_sel = act_q[2*mac_row +: 2];

    conv_controller u_ctrl (
        .clk(clk), .rst_n(rst_n), .start(start),
        .busy(busy), .done(done), .act_load(act_load),
        .rd_en(rd_en), .rd_addr(rd_addr),
        .mac_en(mac_en), .mac_first(mac_first),
        .mac_row(mac_row), .mac_col(mac_col), .out_we(out_we)
    );

    conv_weight_memory u_wmem (
        .clk(clk), .rst_n(rst_n),
        .we(we & ~busy), .wr_addr({col_sel, w_addr}), .w_data(w_data),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(w_rd)
    );

    conv_mac u_mac (
        .clk(clk), .rst_n(rst_n),
        .en(mac_en), .first(mac_first),
        .w(w_rd), .a(a_sel),
        .acc_next(acc_next), .acc(acc_unused)
    );

    conv_out_reg u_out (
        .clk(clk), .rst_n(rst_n),
        .we(out_we), .col(mac_col), .d(acc_next),
        .out_flat(out_flat)
    );
endmodule
