//==============================================================
// conv_controller : FSM for sequential matrix-vector product
// Address = {column, row}.  Order: col0 row0..15, col1 row0..15 ...
//
// Timeline (E0 = clock edge that samples start):
//   E0        IDLE -> RUN, activation vector latched (act_load)
//   E1..E256  RUN  : issue read of address 0..255
//   E2..E257  MAC  : stage-2 consumes data read one edge earlier
//   E257      last product accumulated, out_flat[5] column stored
//   after E257: DONE (done=1, 1 cycle, out_flat valid) -> E258 IDLE
// Latency start-edge -> out valid = 257 clocks.
// busy = 1 in RUN, DRAIN, DONE.  start ignored unless IDLE.
//==============================================================
`timescale 1ns/1ps
module conv_controller (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    output wire       busy,
    output wire       done,
    output wire       act_load,
    output wire       rd_en,
    output wire [7:0] rd_addr,
    // stage-2 (MAC stage) controls, aligned with registered memory data
    output wire       mac_en,
    output wire       mac_first,
    output wire [3:0] mac_row,
    output wire [3:0] mac_col,
    output wire       out_we
);
    localparam [1:0] S_IDLE  = 2'd0,
                     S_RUN   = 2'd1,
                     S_DRAIN = 2'd2,
                     S_DONE  = 2'd3;

    reg [1:0] state;
    reg [7:0] addr;
    reg       s2_valid;
    reg [7:0] s2_addr;

    assign rd_addr   = addr;
    assign rd_en     = (state == S_RUN);
    assign act_load  = (state == S_IDLE) && start;
    assign busy      = (state != S_IDLE);
    assign done      = (state == S_DONE);

    assign mac_en    = s2_valid;
    assign mac_row   = s2_addr[3:0];
    assign mac_col   = s2_addr[7:4];
    assign mac_first = (s2_addr[3:0] == 4'd0);
    assign out_we    = s2_valid && (s2_addr[3:0] == 4'd15);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= S_IDLE;
            addr     <= 8'd0;
            s2_valid <= 1'b0;
            s2_addr  <= 8'd0;
        end else begin
            s2_valid <= (state == S_RUN);
            s2_addr  <= addr;
            case (state)
                S_IDLE: begin
                    if (start) begin
                        addr  <= 8'd0;
                        state <= S_RUN;
                    end
                end
                S_RUN: begin
                    addr <= addr + 8'd1;
                    if (addr == 8'd255) state <= S_DRAIN;
                end
                S_DRAIN: state <= S_DONE;
                S_DONE:  state <= S_IDLE;
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
