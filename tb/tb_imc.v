//==============================================================
// tb_imc : self-checking testbench for the TERNARY designs
//   imc_top | imc_top_trunc | base_tern_top   (same ports)
// Select DUT:  +define+DUT_MOD=imc_top_trunc
// Select clk:  +define+CLK_PERIOD=2.0   (ns)
//
// Modes (plusargs):
//   (default)            functional regression, prints TB_RESULT
//   +POWER +SP=<0..100> +SAIF=<file>   activity run for power:
//        random weights, then 2000 cycles of random activations
//        with SP % zeros, SAIF dumped over the compute window only
//   +SEED=<n>            random seed
//==============================================================
`timescale 1ns/1ps
`ifndef DUT_MOD
 `define DUT_MOD imc_top
`endif
`ifndef CLK_PERIOD
 `define CLK_PERIOD 2.0
`endif

module tb_imc;
    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    reg         we = 1'b0;
    reg  [3:0]  w_addr = 4'd0, col_sel = 4'd0;
    reg  [1:0]  w_data = 2'd0;
    reg  [31:0] act_flat = 32'd0;
    wire [95:0] out_flat;

    `DUT_MOD dut (
        .clk(clk), .rst_n(rst_n), .we(we), .w_addr(w_addr),
        .w_data(w_data), .col_sel(col_sel),
        .act_flat(act_flat), .out_flat(out_flat)
    );

    always #(`CLK_PERIOD/2.0) clk = ~clk;

    // ---------------- reference model ----------------
    reg [1:0] wmodel [0:255];            // [col*16+row]
    integer errors = 0, nvec = 0;
    integer seed = 1;
    integer sp = 50;
    string saif_name;

    function integer dec(input [1:0] x);
        dec = (x == 2'b01) ? 1 : (x == 2'b10) ? -1 : 0;   // 11 -> 0
    endfunction

    function integer expected(input integer c, input [31:0] a);
        integer r, s;
        begin
            s = 0;
            for (r = 0; r < 16; r = r + 1)
                s = s + dec(wmodel[c*16+r]) * dec(a[2*r +: 2]);
            expected = s;
        end
    endfunction

    // ---------------- helpers ----------------
    task wr(input integer c, input integer r, input [1:0] d);
        begin
            @(negedge clk);
            we = 1; col_sel = c; w_addr = r; w_data = d;
            wmodel[c*16+r] = d;
            @(negedge clk);
            we = 0;
        end
    endtask

    // weight mode: 0=zeros 1=all +1  2=all -1  3=alternating +1/-1
    //              4=random ternary  5=random incl. invalid 11
    task load_weights(input integer mode);
        integer c, r; reg [1:0] d;
        begin
            for (c = 0; c < 16; c = c + 1)
                for (r = 0; r < 16; r = r + 1) begin
                    case (mode)
                        0: d = 2'b00;
                        1: d = 2'b01;
                        2: d = 2'b10;
                        3: d = (r % 2 == 0) ? 2'b01 : 2'b10;
                        4: begin d = $urandom % 3; end          // 0,1,2
                        default: d = $urandom % 4;              // 0..3
                    endcase
                    wr(c, r, d);
                end
        end
    endtask

    // random activation word: sp% zeros, rest +1/-1, optional invalid codes
    function [31:0] rand_act(input integer spct, input integer inv);
        integer i; reg [31:0] v; reg [1:0] code;
        begin
            v = 0;
            for (i = 0; i < 16; i = i + 1) begin
                if (($urandom % 100) < spct) code = 2'b00;
                else code = (($urandom % 2) == 0) ? 2'b01 : 2'b10;
                if (inv && (($urandom % 20) == 0)) code = 2'b11;
                v[2*i +: 2] = code;
            end
            rand_act = v;
        end
    endfunction

    task check_vec(input [31:0] a);
        integer c, got, exp;
        begin
            @(negedge clk);
            act_flat = a;
            repeat (2) @(posedge clk);      // act_q, then out_flat
            @(negedge clk);
            nvec = nvec + 1;
            for (c = 0; c < 16; c = c + 1) begin
                got = $signed(out_flat[6*c +: 6]);
                exp = expected(c, a);
                if (got !== exp) begin
                    errors = errors + 1;
                    if (errors <= 10)
                        $display("MISMATCH col %0d act=%h got=%0d exp=%0d (t=%0t)",
                                 c, a, got, exp, $time);
                end
            end
        end
    endtask

    task do_reset;
        integer q;
        begin
            for (q = 0; q < 256; q = q + 1) wmodel[q] = 0;
            rst_n = 0; we = 0;
            repeat (4) @(posedge clk);
            @(negedge clk); rst_n = 1;
            @(negedge clk);
        end
    endtask

    // ---------------- functional regression ----------------
    integer s, n;
    task run_func;
        begin
            // 1. reset state: all weights 0 -> output 0 for any activation
            do_reset;
            for (n = 0; n < 20; n = n + 1) check_vec(rand_act(0, 0));

            // 2. directed extremes (these catch a stuck-at-0 design)
            load_weights(1);                      // all +1
            check_vec({16{2'b01}});               // expect +16
            check_vec({16{2'b10}});               // expect -16
            check_vec(32'd0);                     // expect 0
            load_weights(2);                      // all -1
            check_vec({16{2'b01}});               // expect -16
            check_vec({16{2'b10}});               // expect +16

            // 3. original alternating test + alternating activations
            load_weights(3);
            check_vec({16{2'b01}});
            check_vec({8{2'b10, 2'b01}});
            check_vec({8{2'b01, 2'b10}});

            // 4. random ternary weights x random acts, all sparsity levels
            load_weights(4);
            for (s = 0; s <= 100; s = s + 10)
                for (n = 0; n < 200; n = n + 1)
                    check_vec(rand_act(s, 0));

            // 5. reload weights mid-test (write path), repeat
            load_weights(4);
            for (n = 0; n < 200; n = n + 1) check_vec(rand_act(40, 0));

            // 6. invalid codes (11) in weights and activations
            load_weights(5);
            for (n = 0; n < 300; n = n + 1) check_vec(rand_act(30, 1));

            if (errors == 0 && nvec > 0)
                $display("TB_RESULT: PASS  (%0d vectors x 16 columns, 0 errors)", nvec);
            else
                $display("TB_RESULT: FAIL  (%0d errors in %0d vectors)", errors, nvec);
            $finish;
        end
    endtask

    // ---------------- power / activity run ----------------
    integer cyc;
    task run_power;
        begin
            do_reset;
            load_weights(4);
            @(negedge clk);
`ifdef VCS
            $set_toggle_region(dut);
            $toggle_start;
`endif
            for (cyc = 0; cyc < 2000; cyc = cyc + 1) begin
                act_flat = rand_act(sp, 0);
                @(negedge clk);
            end
`ifdef VCS
            $toggle_stop;
            $toggle_report(saif_name, 1.0e-9, dut);
`endif
            $display("TB_RESULT: POWER_RUN_DONE sp=%0d", sp);
            $finish;
        end
    endtask

    integer tmp;
    initial begin
        if ($value$plusargs("SEED=%d", tmp)) seed = tmp;
        tmp = $urandom(seed);
        if ($value$plusargs("SP=%d", tmp)) sp = tmp;
        if (!$value$plusargs("SAIF=%s", saif_name)) saif_name = "tb_imc.saif";
        if ($test$plusargs("POWER")) run_power; else run_func;
    end

    initial begin   // watchdog
        #(`CLK_PERIOD * 400000);
        $display("TB_RESULT: FAIL (timeout)");
        $finish;
    end
endmodule
