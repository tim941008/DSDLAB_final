`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_button_input
// Description:
//   Self-checking testbench for Phase 2 input subsystem:
//     - button_debounce (glitch filter, 1-cycle pulse, no hold repeat)
//     - move_decoder (4-direction encoding, simultaneous multi-key rejection)
//     - button_controller (full directional + START/PAUSE/RESTART integration)
// =============================================================================
module tb_button_input;

    localparam integer DEB_TICKS = 5;

    reg        clk;
    reg        rst;
    reg        en_debounce;

    reg        btn_up;
    reg        btn_down;
    reg        btn_left;
    reg        btn_right;
    reg        btn_start;
    reg        btn_pause;
    reg        btn_restart;

    wire       move_valid;
    wire [1:0] move_dir;
    wire       cmd_start;
    wire       cmd_pause;
    wire       cmd_restart;
    wire [6:0] btn_levels;

    // Counters that continuously track pulses
    integer move_pulse_cnt;
    reg [1:0] last_move_dir;
    integer start_pulse_cnt;
    integer pause_pulse_cnt;
    integer restart_pulse_cnt;
    integer errors;

    button_controller #(
        .BTN_ACTIVE_HIGH (1),
        .DEBOUNCE_TICKS  (DEB_TICKS)
    ) u_dut (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_up      (btn_up),
        .btn_down    (btn_down),
        .btn_left    (btn_left),
        .btn_right   (btn_right),
        .btn_start   (btn_start),
        .btn_pause   (btn_pause),
        .btn_restart (btn_restart),
        .move_valid  (move_valid),
        .move_dir    (move_dir),
        .cmd_start   (cmd_start),
        .cmd_pause   (cmd_pause),
        .cmd_restart (cmd_restart),
        .btn_levels  (btn_levels)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Pulse monitor (checks every clock cycle)
    always @(posedge clk) begin
        if (!rst) begin
            if (move_valid) begin
                move_pulse_cnt = move_pulse_cnt + 1;
                last_move_dir  = move_dir;
            end
            if (cmd_start)   start_pulse_cnt   = start_pulse_cnt + 1;
            if (cmd_pause)   pause_pulse_cnt   = pause_pulse_cnt + 1;
            if (cmd_restart) restart_pulse_cnt = restart_pulse_cnt + 1;
        end
    end

    task reset_counters;
        begin
            move_pulse_cnt    = 0;
            start_pulse_cnt   = 0;
            pause_pulse_cnt   = 0;
            restart_pulse_cnt = 0;
        end
    endtask

    task wait_cycles;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
            end
        end
    endtask

    initial begin
        $dumpfile("sim/tb_button_input.vcd");
        $dumpvars(0, tb_button_input);

        errors      = 0;
        en_debounce = 1'b1;
        btn_up      = 1'b0;
        btn_down    = 1'b0;
        btn_left    = 1'b0;
        btn_right   = 1'b0;
        btn_start   = 1'b0;
        btn_pause   = 1'b0;
        btn_restart = 1'b0;
        reset_counters();

        // 1. Reset test
        rst = 1'b1;
        wait_cycles(4);
        #1;
        if (move_valid !== 1'b0 || cmd_start !== 1'b0 || cmd_pause !== 1'b0 ||
            cmd_restart !== 1'b0 || btn_levels !== 7'd0) begin
            $display("[FAIL] Reset state non-zero");
            errors = errors + 1;
        end else begin
            $display("[PASS] Reset state");
        end
        rst = 1'b0;
        wait_cycles(2);

        // 2. Short glitch noise (< DEB_TICKS) must be rejected
        reset_counters();
        btn_up = 1'b1; wait_cycles(DEB_TICKS - 2);
        btn_up = 1'b0; wait_cycles(2);
        btn_up = 1'b1; wait_cycles(DEB_TICKS - 1);
        btn_up = 1'b0; wait_cycles(10);
        if (move_pulse_cnt == 0 && btn_levels == 7'd0) begin
            $display("[PASS] Glitch rejection");
        end else begin
            $display("[FAIL] Glitch rejection: pulses=%0d levels=%b", move_pulse_cnt, btn_levels);
            errors = errors + 1;
        end

        // 3. UP press with chatter + long hold (must emit strictly 1 pulse, dir=00)
        reset_counters();
        btn_up = 1'b1; wait_cycles(2);
        btn_up = 1'b0; wait_cycles(1);
        btn_up = 1'b1; wait_cycles(60); // long hold!
        if (move_pulse_cnt == 1 && last_move_dir == 2'b00 && btn_levels[0] == 1'b1) begin
            $display("[PASS] UP press + long hold (1 pulse, dir=00)");
        end else begin
            $display("[FAIL] UP press + long hold: pulses=%0d dir=%b level=%b",
                     move_pulse_cnt, last_move_dir, btn_levels[0]);
            errors = errors + 1;
        end

        // Release with bounce + second UP press
        btn_up = 1'b0; wait_cycles(2);
        btn_up = 1'b1; wait_cycles(1);
        btn_up = 1'b0; wait_cycles(DEB_TICKS + 4);
        reset_counters();
        btn_up = 1'b1; wait_cycles(DEB_TICKS + 5);
        btn_up = 1'b0; wait_cycles(DEB_TICKS + 4);
        if (move_pulse_cnt == 1 && last_move_dir == 2'b00) begin
            $display("[PASS] UP release + re-press");
        end else begin
            $display("[FAIL] UP release + re-press: pulses=%0d dir=%b", move_pulse_cnt, last_move_dir);
            errors = errors + 1;
        end

        // 4. DOWN (01), LEFT (10), RIGHT (11)
        reset_counters();
        btn_down = 1'b1; wait_cycles(DEB_TICKS + 5);
        btn_down = 1'b0; wait_cycles(DEB_TICKS + 4);
        if (move_pulse_cnt == 1 && last_move_dir == 2'b01) begin
            $display("[PASS] DOWN press (1 pulse, dir=01)");
        end else begin
            $display("[FAIL] DOWN press: pulses=%0d dir=%b", move_pulse_cnt, last_move_dir);
            errors = errors + 1;
        end

        reset_counters();
        btn_left = 1'b1; wait_cycles(DEB_TICKS + 5);
        btn_left = 1'b0; wait_cycles(DEB_TICKS + 4);
        if (move_pulse_cnt == 1 && last_move_dir == 2'b10) begin
            $display("[PASS] LEFT press (1 pulse, dir=10)");
        end else begin
            $display("[FAIL] LEFT press: pulses=%0d dir=%b", move_pulse_cnt, last_move_dir);
            errors = errors + 1;
        end

        reset_counters();
        btn_right = 1'b1; wait_cycles(DEB_TICKS + 5);
        btn_right = 1'b0; wait_cycles(DEB_TICKS + 4);
        if (move_pulse_cnt == 1 && last_move_dir == 2'b11) begin
            $display("[PASS] RIGHT press (1 pulse, dir=11)");
        end else begin
            $display("[FAIL] RIGHT press: pulses=%0d dir=%b", move_pulse_cnt, last_move_dir);
            errors = errors + 1;
        end

        // 5. Simultaneous UP + RIGHT must be rejected (no diagonal)
        reset_counters();
        btn_up    = 1'b1;
        btn_right = 1'b1;
        wait_cycles(DEB_TICKS + 8);
        btn_up    = 1'b0;
        btn_right = 1'b0;
        wait_cycles(DEB_TICKS + 5);
        if (move_pulse_cnt == 0) begin
            $display("[PASS] Simultaneous UP+RIGHT rejected");
        end else begin
            $display("[FAIL] Simultaneous UP+RIGHT produced %0d pulse(s)", move_pulse_cnt);
            errors = errors + 1;
        end

        // 6. System control buttons: START, PAUSE, RESTART
        reset_counters();
        btn_start = 1'b1; wait_cycles(DEB_TICKS + 10);
        btn_start = 1'b0; wait_cycles(DEB_TICKS + 4);
        btn_pause = 1'b1; wait_cycles(DEB_TICKS + 10);
        btn_pause = 1'b0; wait_cycles(DEB_TICKS + 4);
        btn_restart = 1'b1; wait_cycles(DEB_TICKS + 10);
        btn_restart = 1'b0; wait_cycles(DEB_TICKS + 4);
        if (start_pulse_cnt == 1 && pause_pulse_cnt == 1 && restart_pulse_cnt == 1 && move_pulse_cnt == 0) begin
            $display("[PASS] System commands (START/PAUSE/RESTART each 1 pulse)");
        end else begin
            $display("[FAIL] System commands: start=%0d pause=%0d restart=%0d move=%0d",
                     start_pulse_cnt, pause_pulse_cnt, restart_pulse_cnt, move_pulse_cnt);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("=== ALL PHASE 2 TESTS PASSED ===");
        end else begin
            $display("=== PHASE 2 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
