`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_player_controller
// Description:
//   Self-checking Phase 3 testbench verifying:
//     1. Hardware reset and synchronous game_init return to (INIT_X, INIT_Y)
//     2. Single-cell 4-direction movement (UP, DOWN, LEFT, RIGHT)
//     3. All 4 edges and 4 corners continuous boundary collisions (no wrap)
//     4. target_is_wall == 1 and move_allow == 0 blocking
//     5. animation_controller waveforms & step_valid phase reset (0 and 1)
// Standard: Verilog-2001 (0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_player_controller;

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    localparam [3:0] TEST_INIT_X = 4'd1;
    localparam [3:0] TEST_INIT_Y = 4'd1;

    reg        clk;
    reg        rst;
    reg        game_init;
    reg        move_valid;
    reg  [1:0] move_dir;
    reg        target_is_wall;
    reg        move_allow;
    reg        ce_anim;

    wire [3:0] player_x;
    wire [3:0] player_y;
    wire [3:0] cand_x;
    wire [3:0] cand_y;
    wire       out_of_bounds;
    wire       step_valid;
    wire [3:0] next_x;
    wire [3:0] next_y;

    // Animation controller instance A: maze mode (reset player blink to 0)
    wire       blink_player_0;
    wire       blink_battery_0;
    wire       blink_exit_0;

    // Animation controller instance B: Phase 3 dark test mode (reset to 1)
    wire       blink_player_1;
    wire       blink_battery_1;
    wire       blink_exit_1;

    integer    errors;
    integer    i;

    collision_detector u_collision (
        .player_x       (player_x),
        .player_y       (player_y),
        .move_valid     (move_valid),
        .move_dir       (move_dir),
        .target_is_wall (target_is_wall),
        .move_allow     (move_allow),
        .cand_x         (cand_x),
        .cand_y         (cand_y),
        .out_of_bounds  (out_of_bounds),
        .step_valid     (step_valid),
        .next_x         (next_x),
        .next_y         (next_y)
    );

    player_controller #(
        .INIT_X (TEST_INIT_X),
        .INIT_Y (TEST_INIT_Y)
    ) u_player (
        .clk        (clk),
        .rst        (rst),
        .game_init  (game_init),
        .step_valid (step_valid),
        .next_x     (next_x),
        .next_y     (next_y),
        .player_x   (player_x),
        .player_y   (player_y)
    );

    animation_controller #(
        .PLAYER_STEP_RESET_VAL (1'b0)
    ) u_anim_0 (
        .clk           (clk),
        .rst           (rst),
        .ce_anim       (ce_anim),
        .step_valid    (step_valid),
        .blink_player  (blink_player_0),
        .blink_battery (blink_battery_0),
        .blink_exit    (blink_exit_0)
    );

    animation_controller #(
        .PLAYER_STEP_RESET_VAL (1'b1)
    ) u_anim_1 (
        .clk           (clk),
        .rst           (rst),
        .ce_anim       (ce_anim),
        .step_valid    (step_valid),
        .blink_player  (blink_player_1),
        .blink_battery (blink_battery_1),
        .blink_exit    (blink_exit_1)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Task: issue a 1-cycle directional move request
    task do_step;
        input [1:0] dir;
        begin
            @(negedge clk);
            move_dir   = dir;
            move_valid = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            move_valid = 1'b0;
        end
    endtask

    task check_pos;
        input [3:0] exp_x;
        input [3:0] exp_y;
        input [159:0] label;
        begin
            if (player_x !== exp_x || player_y !== exp_y) begin
                $display("[FAIL] %0s: expected (%0d,%0d), got (%0d,%0d)",
                         label, exp_x, exp_y, player_x, player_y);
                errors = errors + 1;
            end
        end
    endtask

    reg [7:0] exp_bat_wave;
    reg [7:0] exp_exit_wave;
    integer   anim_err;

    initial begin
        $dumpfile("sim/tb_player_controller.vcd");
        $dumpvars(0, tb_player_controller);

        errors         = 0;
        rst            = 1'b1;
        game_init      = 1'b0;
        move_valid     = 1'b0;
        move_dir       = DIR_UP;
        target_is_wall = 1'b0;
        move_allow     = 1'b1;
        ce_anim        = 1'b0;

        // ---------------------------------------------------------------------
        // Test 1: Reset & game_init
        // ---------------------------------------------------------------------
        repeat (2) @(posedge clk);
        #1;
        check_pos(TEST_INIT_X, TEST_INIT_Y, "Reset_Init");
        rst = 1'b0;
        @(posedge clk);
        if (errors == 0) $display("[PASS] Test 1a: Hardware Reset to (1,1)");

        // Move away, then assert synchronous game_init
        do_step(DIR_RIGHT);
        do_step(DIR_DOWN);
        check_pos(4'd2, 4'd2, "Move_Before_GameInit");

        @(negedge clk);
        game_init = 1'b1;
        @(posedge clk);
        #1;
        check_pos(TEST_INIT_X, TEST_INIT_Y, "GameInit_Return");
        @(negedge clk);
        game_init = 1'b0;
        if (errors == 0) $display("[PASS] Test 1b: Synchronous game_init returns to (1,1)");

        // ---------------------------------------------------------------------
        // Test 2: Single-cell 4-direction movement
        // ---------------------------------------------------------------------
        do_step(DIR_RIGHT); check_pos(4'd2, 4'd1, "Step_RIGHT");
        do_step(DIR_DOWN);  check_pos(4'd2, 4'd2, "Step_DOWN");
        do_step(DIR_LEFT);  check_pos(4'd1, 4'd2, "Step_LEFT");
        do_step(DIR_UP);    check_pos(4'd1, 4'd1, "Step_UP");
        if (errors == 0) $display("[PASS] Test 2: 4-direction single-cell movement");

        // ---------------------------------------------------------------------
        // Test 3: All 4 edges & 4 corners boundary collision (no wrap-around)
        // ---------------------------------------------------------------------
        // Move to Top-Left corner (0,0)
        do_step(DIR_LEFT);
        do_step(DIR_UP);
        check_pos(4'd0, 4'd0, "Corner_TL");

        // Repeatedly push UP and LEFT at (0,0) -> must stay (0,0), step_valid=0
        for (i = 0; i < 3; i = i + 1) begin
            @(negedge clk);
            move_dir   = DIR_UP;
            move_valid = 1'b1;
            #1;
            if (out_of_bounds !== 1'b1 || step_valid !== 1'b0) begin
                $display("[FAIL] TL_UP oob=%b step=%b", out_of_bounds, step_valid);
                errors = errors + 1;
            end
            @(posedge clk); #1;
            check_pos(4'd0, 4'd0, "TL_UP_Blocked");

            @(negedge clk);
            move_dir   = DIR_LEFT;
            move_valid = 1'b1;
            #1;
            if (out_of_bounds !== 1'b1 || step_valid !== 1'b0) begin
                $display("[FAIL] TL_LEFT oob=%b step=%b", out_of_bounds, step_valid);
                errors = errors + 1;
            end
            @(posedge clk); #1;
            check_pos(4'd0, 4'd0, "TL_LEFT_Blocked");
        end
        @(negedge clk); move_valid = 1'b0;

        // Walk to Top-Right corner (15,0) and hammer RIGHT & UP
        for (i = 0; i < 15; i = i + 1) do_step(DIR_RIGHT);
        check_pos(4'd15, 4'd0, "Corner_TR");
        for (i = 0; i < 3; i = i + 1) begin
            do_step(DIR_RIGHT); check_pos(4'd15, 4'd0, "TR_RIGHT_Blocked");
            do_step(DIR_UP);    check_pos(4'd15, 4'd0, "TR_UP_Blocked");
        end

        // Walk to Bottom-Right corner (15,15) and hammer RIGHT & DOWN
        for (i = 0; i < 15; i = i + 1) do_step(DIR_DOWN);
        check_pos(4'd15, 4'd15, "Corner_BR");
        for (i = 0; i < 3; i = i + 1) begin
            do_step(DIR_RIGHT); check_pos(4'd15, 4'd15, "BR_RIGHT_Blocked");
            do_step(DIR_DOWN);  check_pos(4'd15, 4'd15, "BR_DOWN_Blocked");
        end

        // Walk to Bottom-Left corner (0,15) and hammer LEFT & DOWN
        for (i = 0; i < 15; i = i + 1) do_step(DIR_LEFT);
        check_pos(4'd0, 4'd15, "Corner_BL");
        for (i = 0; i < 3; i = i + 1) begin
            do_step(DIR_LEFT); check_pos(4'd0, 4'd15, "BL_LEFT_Blocked");
            do_step(DIR_DOWN); check_pos(4'd0, 4'd15, "BL_DOWN_Blocked");
        end

        if (errors == 0) $display("[PASS] Test 3: All 4 edges & 4 corners boundary protection (no wrap)");

        // ---------------------------------------------------------------------
        // Test 4: target_is_wall == 1 and move_allow == 0 blocking
        // ---------------------------------------------------------------------
        // Move to (5,5)
        @(negedge clk); game_init = 1'b1; @(posedge clk); @(negedge clk); game_init = 1'b0;
        for (i = 0; i < 4; i = i + 1) do_step(DIR_RIGHT);
        for (i = 0; i < 4; i = i + 1) do_step(DIR_DOWN);
        check_pos(4'd5, 4'd5, "Center_5_5");

        // Block with target_is_wall = 1 -> cand_x must still be 6, step_valid = 0
        @(negedge clk);
        target_is_wall = 1'b1;
        move_dir       = DIR_RIGHT;
        move_valid     = 1'b1;
        #1;
        if (cand_x !== 4'd6 || cand_y !== 4'd5 || step_valid !== 1'b0) begin
            $display("[FAIL] Wall block check: cand=(%0d,%0d) step=%b", cand_x, cand_y, step_valid);
            errors = errors + 1;
        end
        @(posedge clk); #1;
        check_pos(4'd5, 4'd5, "Wall_Blocked_Pos");

        // Block with move_allow = 0 -> step_valid = 0, position stays (5,5)
        @(negedge clk);
        target_is_wall = 1'b0;
        move_allow     = 1'b0;
        move_dir       = DIR_DOWN;
        move_valid     = 1'b1;
        #1;
        if (cand_x !== 4'd5 || cand_y !== 4'd6 || step_valid !== 1'b0) begin
            $display("[FAIL] move_allow block check: cand=(%0d,%0d) step=%b", cand_x, cand_y, step_valid);
            errors = errors + 1;
        end
        @(posedge clk); #1;
        check_pos(4'd5, 4'd5, "Allow_Blocked_Pos");

        @(negedge clk);
        move_valid = 1'b0;
        move_allow = 1'b1;
        if (errors == 0) $display("[PASS] Test 4: target_is_wall=1 and move_allow=0 blocking");

        // ---------------------------------------------------------------------
        // Test 5: animation_controller waveforms & step_valid phase reset
        // ---------------------------------------------------------------------
        // Reset cleanly so anim_phase = 0, blink_player_0 = 0, blink_player_1 = 1
        rst = 1'b1;
        @(posedge clk); #1;
        rst = 1'b0;

        // Expected waveforms over anim_phase 0..7 (Plan B dark-path polarity):
        //   battery: phase 0..3 -> 1, phase 4..7 -> 0 => 8'b0000_1111
        //   exit   : phase 0,2 -> 1, others -> 0      => 8'b0000_0101
        exp_bat_wave  = 8'b0000_1111;
        exp_exit_wave = 8'b0000_0101;
        anim_err      = 0;

        for (i = 0; i < 8; i = i + 1) begin
            #1;
            if (blink_battery_0 !== exp_bat_wave[i] || blink_exit_0 !== exp_exit_wave[i]) begin
                $display("[FAIL] Anim phase %0d: bat=%b(exp %b) exit=%b(exp %b)",
                         i, blink_battery_0, exp_bat_wave[i], blink_exit_0, exp_exit_wave[i]);
                anim_err = anim_err + 1;
            end
            if (blink_player_0 !== i[0] || blink_player_1 !== ~i[0]) begin
                $display("[FAIL] Anim player toggle phase %0d: p0=%b p1=%b",
                         i, blink_player_0, blink_player_1);
                anim_err = anim_err + 1;
            end
            // Advance 1 ce_anim tick
            @(negedge clk); ce_anim = 1'b1;
            @(posedge clk);
            @(negedge clk); ce_anim = 1'b0;
        end

        // Advance 1 ce_anim tick so blink_player_0 == 1 and blink_player_1 == 0
        @(negedge clk); ce_anim = 1'b1; @(posedge clk); @(negedge clk); ce_anim = 1'b0;
        #1;
        if (blink_player_0 !== 1'b1 || blink_player_1 !== 1'b0) begin
            $display("[FAIL] Pre-step blink state unexpected: p0=%b p1=%b", blink_player_0, blink_player_1);
            anim_err = anim_err + 1;
        end

        // Trigger a valid step -> blink_player_0 MUST reset to 0, blink_player_1 MUST reset to 1
        do_step(DIR_RIGHT);
        #1;
        if (blink_player_0 !== 1'b0 || blink_player_1 !== 1'b1) begin
            $display("[FAIL] step_valid phase reset failed: p0=%b(exp 0) p1=%b(exp 1)",
                     blink_player_0, blink_player_1);
            anim_err = anim_err + 1;
        end

        if (anim_err == 0) begin
            $display("[PASS] Test 5: animation_controller waveforms & step_valid reset (0 & 1)");
        end else begin
            errors = errors + anim_err;
        end

        if (errors == 0) begin
            $display("=== ALL PHASE 3 TESTS PASSED ===");
        end else begin
            $display("=== PHASE 3 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
