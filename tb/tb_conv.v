//==============================================================
// tb_conv : self-checking testbench for conv_top (variable latency)
//  Default : functional regression -> prints TB_RESULT PASS/FAIL
//  +POWER +SP=<0..100> +SAIF=<file> : activity run (20 vectors)
//  +SEED=<n>  ;  +define+CLK_PERIOD=2.0 ; +define+INJECT_BUG (must FAIL)
// Reference model is independent of the RTL: counts (+1) and (-1)
// products separately instead of using the XOR sign trick.
//==============================================================
`timescale 1ns/1ps
`ifndef CLK_PERIOD
 `define CLK_PERIOD 2.0
`endif

module tb_conv;
    localparam EXP_LAT = 257;

    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    reg         we = 1'b0;
    reg         start = 1'b0;
    reg  [3:0]  w_addr = 4'd0, col_sel = 4'd0;
    reg  [1:0]  w_data = 2'd0;
    reg  [31:0] act_flat = 32'd0;
    wire [95:0] out_flat;
    wire        busy, done;

    conv_top dut (
        .clk(clk), .rst_n(rst_n), .we(we), .w_addr(w_addr),
        .w_data(w_data), .col_sel(col_sel), .act_flat(act_flat),
        .start(start), .out_flat(out_flat), .busy(busy), .done(done)
    );

    always #(`CLK_PERIOD/2.0) clk = ~clk;

    reg [1:0] wmodel [0:255];            // [col*16+row]
    integer errors = 0, nvec = 0;
    integer seed = 1;
    integer sp = 50;
    integer tmp;
    reg [8*128-1:0] saif_name;

    function integer urand(input integer n);
        begin
            urand = ($random(seed) & 32'h7fffffff) % n;
        end
    endfunction

    function integer expected(input integer c, input [31:0] a);
        integer r, np, nn;
        reg [1:0] w, x;
        begin
            np = 0; nn = 0;
            for (r = 0; r < 16; r = r + 1) begin
                w = wmodel[c*16+r];
                x = a[2*r +: 2];
                if      ((w == 2'b01 && x == 2'b01) || (w == 2'b10 && x == 2'b10)) np = np + 1;
                else if ((w == 2'b01 && x == 2'b10) || (w == 2'b10 && x == 2'b01)) nn = nn + 1;
            end
            expected = np - nn;
        end
    endfunction

    function [31:0] rand_act(input integer spct, input integer inv);
        integer i;
        reg [31:0] v;
        reg [1:0] code;
        begin
            v = 32'd0;
            for (i = 0; i < 16; i = i + 1) begin
                if (urand(100) < spct) code = 2'b00;
                else code = (urand(2) == 0) ? 2'b01 : 2'b10;
                if (inv && (urand(20) == 0)) code = 2'b11;
                v[2*i +: 2] = code;
            end
            rand_act = v;
        end
    endfunction

    function integer sp_of(input integer k);
        begin
            case (k)
                0: sp_of = 0;
                1: sp_of = 25;
                2: sp_of = 50;
                3: sp_of = 75;
                default: sp_of = 90;
            endcase
        end
    endfunction

    task flag(input [8*40-1:0] msg);
        begin
            errors = errors + 1;
            if (errors <= 10) $display("ERROR: %0s (t=%0t)", msg, $time);
        end
    endtask

    task wr(input integer c, input integer r, input [1:0] d);
        begin
            @(negedge clk);
            we = 1; col_sel = c; w_addr = r; w_data = d;
            wmodel[c*16+r] = d;
            @(negedge clk);
            we = 0;
        end
    endtask

    // 0 zeros, 1 all +1, 2 all -1, 3 alternating +1/-1,
    // 4 random ternary (0,+1,-1), 5 random incl. invalid 11
    task load_weights(input integer mode);
        integer c, r;
        reg [1:0] d;
        begin
            for (c = 0; c < 16; c = c + 1)
                for (r = 0; r < 16; r = r + 1) begin
                    case (mode)
                        0: d = 2'b00;
                        1: d = 2'b01;
                        2: d = 2'b10;
                        3: d = (r % 2 == 0) ? 2'b01 : 2'b10;
                        4: d = urand(3);
                        default: d = urand(4);
                    endcase
                    wr(c, r, d);
                end
        end
    endtask

    task do_reset;
        integer q;
        begin
            for (q = 0; q < 256; q = q + 1) wmodel[q] = 2'b00;
            rst_n = 0; we = 0; start = 0;
            repeat (4) @(posedge clk);
            @(negedge clk); rst_n = 1;
            @(negedge clk);
        end
    endtask

    // pulse start for one cycle; scramble act_flat afterwards to prove latching
    task launch(input [31:0] a);
        begin
            @(negedge clk);
            act_flat = a; start = 1;
            @(negedge clk);
            start = 0; act_flat = ~a;       // we are now just after edge E0
        end
    endtask

    // wait for done (cnt = clock edges since E0), check latency + outputs
    task finish_check(input [31:0] a, input integer already);
        integer c, got, exp_v, cnt;
        begin
            cnt = already;
            if (!busy) flag("busy low right after start");
            while (!done && cnt < 1000) begin
                @(negedge clk);
                cnt = cnt + 1;
                if (!busy) flag("busy dropped before done");
            end
            nvec = nvec + 1;
            if (!done) flag("TIMEOUT waiting for done");
            else begin
                if (cnt != EXP_LAT) begin
                    errors = errors + 1;
                    if (errors <= 10) $display("ERROR: latency %0d, expected %0d", cnt, EXP_LAT);
                end
                for (c = 0; c < 16; c = c + 1) begin
                    got   = $signed(out_flat[6*c +: 6]);
                    exp_v = expected(c, a);
                    if (got !== exp_v) begin
                        errors = errors + 1;
                        if (errors <= 10)
                            $display("MISMATCH col %0d act=%h got=%0d exp=%0d (t=%0t)",
                                     c, a, got, exp_v, $time);
                    end
                end
                @(negedge clk);
                if (done)  flag("done longer than 1 cycle");
                if (busy)  flag("busy stuck high after done");
            end
        end
    endtask

    task run_vec(input [31:0] a);
        begin
            launch(a);
            finish_check(a, 0);
        end
    endtask

    // illegal write + illegal start during busy must be ignored
    task test_busy_protect;
        reg [31:0] a;
        begin
            a = rand_act(20, 0);
            launch(a);
            repeat (50) @(negedge clk);          // now after edge E50
            we = 1; col_sel = 4'd3; w_addr = 4'd5;
            w_data = (wmodel[3*16+5] == 2'b01) ? 2'b10 : 2'b01;   // differs from stored
            start = 1;
            act_flat = rand_act(0, 0);
            @(negedge clk);                      // after E51
            we = 0; start = 0;
            finish_check(a, 51);                 // model NOT updated -> write must be ignored
            run_vec(rand_act(30, 0));            // weights still intact
        end
    endtask

    // asynchronous reset in the middle of a computation
    task test_reset_mid;
        integer n;
        begin
            launch(rand_act(10, 0));
            repeat (100) @(negedge clk);
            if (!busy) flag("not busy before mid-run reset");
            rst_n = 0;
            #1;
            if (busy)             flag("busy not cleared by reset");
            if (done)             flag("done set during reset");
            if (out_flat !== 96'd0) flag("out_flat not cleared by reset");
            repeat (3) @(negedge clk);
            for (n = 0; n < 256; n = n + 1) wmodel[n] = 2'b00;   // reset clears weights
            rst_n = 1;
            @(negedge clk);
            run_vec(rand_act(0, 0));             // weights are 0 -> expect all zeros
            load_weights(4);
            for (n = 0; n < 5; n = n + 1) run_vec(rand_act(25, 0));
        end
    endtask

    integer s, n, k;
    task run_func;
        begin
            // 1. all weights zero
            do_reset;
            load_weights(0);
            for (n = 0; n < 10; n = n + 1) run_vec(rand_act(0, 0));

            // 2. all +1
            load_weights(1);
            run_vec({16{2'b01}}); run_vec({16{2'b10}}); run_vec(32'd0);
            for (n = 0; n < 10; n = n + 1) run_vec(rand_act(30, 0));

            // 3. all -1
            load_weights(2);
            run_vec({16{2'b01}}); run_vec({16{2'b10}}); run_vec(32'd0);
            for (n = 0; n < 10; n = n + 1) run_vec(rand_act(30, 0));

            // 4. alternating +1/-1
            load_weights(3);
            run_vec({16{2'b01}}); run_vec({8{2'b10, 2'b01}}); run_vec({8{2'b01, 2'b10}});
            for (n = 0; n < 10; n = n + 1) run_vec(rand_act(30, 0));

            // 5/6/7. random weights, random acts, sparsity 0/25/50/75/90 %
            load_weights(4);
            for (k = 0; k < 5; k = k + 1)
                for (n = 0; n < 50; n = n + 1)
                    run_vec(rand_act(sp_of(k), 0));

            // 8. invalid code 11 in weights and activations
            load_weights(5);
            for (n = 0; n < 100; n = n + 1) run_vec(rand_act(30, 1));

            // 9. weight reload (full) + partial overwrites
            load_weights(4);
            for (n = 0; n < 40; n = n + 1) run_vec(rand_act(40, 0));
            for (n = 0; n < 20; n = n + 1) wr(urand(16), urand(16), urand(4));
            for (n = 0; n < 20; n = n + 1) run_vec(rand_act(40, 1));

            // busy protection
            test_busy_protect;

            // 10. reset during operation
            test_reset_mid;

            $display("Latency per vector : %0d clocks (start edge -> out_flat valid)", EXP_LAT);
            $display("Vectors tested     : %0d (x16 outputs each)", nvec);
            $display("Errors             : %0d", errors);
            if (errors == 0 && nvec > 0)
                $display("TB_RESULT: PASS  (%0d vectors x 16 columns, 0 errors)", nvec);
            else
                $display("TB_RESULT: FAIL  (%0d errors in %0d vectors)", errors, nvec);
            $finish;
        end
    endtask

    // activity run: 20 complete vectors, SAIF over compute window only
    integer v;
    task run_power;
        begin
            do_reset;
            load_weights(4);
            @(negedge clk);
`ifdef VCS
            $set_toggle_region(dut);
            $toggle_start;
`endif
            for (v = 0; v < 20; v = v + 1) begin
                act_flat = rand_act(sp, 0);
                start = 1;
                @(negedge clk);
                start = 0;
                while (!done) @(negedge clk);
                @(negedge clk);
            end
`ifdef VCS
            $toggle_stop;
            $toggle_report(saif_name, 1.0e-9, dut);
`endif
            $display("TB_RESULT: POWER_RUN_DONE sp=%0d vectors=20", sp);
            $finish;
        end
    endtask

    initial begin
        if ($value$plusargs("SEED=%d", tmp)) seed = tmp;
        if ($value$plusargs("SP=%d", tmp))   sp   = tmp;
        if (!$value$plusargs("SAIF=%s", saif_name)) saif_name = "tb_conv.saif";
        if ($test$plusargs("POWER")) run_power; else run_func;
    end

    initial begin   // watchdog
        #(`CLK_PERIOD * 3000000);
        $display("TB_RESULT: FAIL (timeout)");
        $finish;
    end
endmodule
