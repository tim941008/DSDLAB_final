`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_map_manager
// Description:
//   Self-checking Phase 4 testbench integrating:
//     - map_manager
//     - collision_detector
//     - player_controller
//     - map_renderer (both PATH_EXPLORED_ON=1 and PATH_EXPLORED_ON=0)
//
//   Mandatory checks:
//     1. Exhaustive 256-cell consistency: is_wall === row_wall[15 - x]
//     2. Start (1,1), Bat0 (14,1), Bat1 (7,9), Bat2 (1,13), Exit (14,14) are PATH
//     3. Player moves along corridors and is blocked by walls (step_valid == 0)
//     4. map_renderer priority (unexplored masks everything) & PATH_EXPLORED_ON
// Standard: Verilog-2001 (0 errors / 0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_map_manager;

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    reg        clk;
    reg        rst;
    reg        game_init;
    reg        move_valid;
    reg  [1:0] move_dir;

    // Direct map query signals for exhaustive 256-cell check
    reg  [3:0] direct_qx;
    reg  [3:0] direct_qy;
    wire       direct_is_wall;
    reg  [3:0] direct_scan_row;
    wire [15:0] direct_row_wall;

    // Integrated player + collision + map signals
    wire [3:0]  player_x;
    wire [3:0]  player_y;
    wire [3:0]  cand_x;
    wire [3:0]  cand_y;
    wire        out_of_bounds;
    wire        target_is_wall;
    wire        step_valid;
    wire [3:0]  next_x;
    wire [3:0]  next_y;
    wire [15:0] maze_row_wall;

    // Renderer test signals
    reg  [3:0]  rend_scan_row;
    reg  [15:0] rend_explored;
    reg  [15:0] rend_bat_mask;
    reg  [15:0] rend_exit_mask;
    reg         rend_reveal_map;
    reg         rend_blink_p;
    reg         rend_blink_b;
    reg         rend_blink_e;
    wire [15:0] rend_pixels_on;
    wire [15:0] rend_pixels_off;

    integer errors;
    integer x;
    integer y;

    // Instance 1: standalone map_manager for 256-cell exhaustive check
    map_manager u_map_direct (
        .clk       (clk),
        .rst       (rst),
        .clear_all (1'b0),
        .wr_en1    (1'b0),
        .wr_x1     (4'd0),
        .wr_y1     (4'd0),
        .wr_val1   (1'b0),
        .wr_en2    (1'b0),
        .wr_x2     (4'd0),
        .wr_y2     (4'd0),
        .wr_val2   (1'b0),
        .query_x   (direct_qx),
        .query_y   (direct_qy),
        .is_wall   (direct_is_wall),
        .scan_row  (direct_scan_row),
        .row_wall  (direct_row_wall)
    );

    // Instance 2: integrated map + collision + player + renderer
    map_manager u_map_game (
        .clk       (clk),
        .rst       (rst),
        .clear_all (1'b0),
        .wr_en1    (1'b0),
        .wr_x1     (4'd0),
        .wr_y1     (4'd0),
        .wr_val1   (1'b0),
        .wr_en2    (1'b0),
        .wr_x2     (4'd0),
        .wr_y2     (4'd0),
        .wr_val2   (1'b0),
        .query_x   (cand_x),
        .query_y   (cand_y),
        .is_wall   (target_is_wall),
        .scan_row  (rend_scan_row),
        .row_wall  (maze_row_wall)
    );

    collision_detector u_collision (
        .player_x       (player_x),
        .player_y       (player_y),
        .move_valid     (move_valid),
        .move_dir       (move_dir),
        .target_is_wall (target_is_wall),
        .move_allow     (1'b1),
        .cand_x         (cand_x),
        .cand_y         (cand_y),
        .out_of_bounds  (out_of_bounds),
        .step_valid     (step_valid),
        .next_x         (next_x),
        .next_y         (next_y)
    );

    player_controller #(
        .INIT_X (4'd1),
        .INIT_Y (4'd1)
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

    map_renderer #(
        .PATH_EXPLORED_ON (1'b1)
    ) u_renderer_on (
        .scan_row      (rend_scan_row),
        .row_wall      (maze_row_wall),
        .explored_row  (rend_explored),
        .bat_row_mask  (rend_bat_mask),
        .exit_row_mask (rend_exit_mask),
        .player_x      (player_x),
        .player_y      (player_y),
        .preview_mode  (1'b0),
        .reveal_map    (rend_reveal_map),
        .blink_player  (rend_blink_p),
        .blink_battery (rend_blink_b),
        .blink_exit    (rend_blink_e),
        .row_pixels    (rend_pixels_on)
    );

    map_renderer #(
        .PATH_EXPLORED_ON (1'b0)
    ) u_renderer_off (
        .scan_row      (rend_scan_row),
        .row_wall      (maze_row_wall),
        .explored_row  (rend_explored),
        .bat_row_mask  (rend_bat_mask),
        .exit_row_mask (rend_exit_mask),
        .player_x      (player_x),
        .player_y      (player_y),
        .preview_mode  (1'b0),
        .reveal_map    (rend_reveal_map),
        .blink_player  (rend_blink_p),
        .blink_battery (rend_blink_b),
        .blink_exit    (rend_blink_e),
        .row_pixels    (rend_pixels_off)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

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

    task check_cell_path;
        input [3:0] cx;
        input [3:0] cy;
        input [127:0] name;
        begin
            direct_qx       = cx;
            direct_qy       = cy;
            direct_scan_row = cy;
            #1;
            if (direct_is_wall !== 1'b0) begin
                $display("[FAIL] %0s (%0d,%0d) is WALL, expected PATH(0)", name, cx, cy);
                errors = errors + 1;
            end
        end
    endtask

    task check_pos;
        input [3:0] exp_x;
        input [3:0] exp_y;
        input [127:0] label;
        begin
            if (player_x !== exp_x || player_y !== exp_y) begin
                $display("[FAIL] %0s: expected (%0d,%0d), got (%0d,%0d)",
                         label, exp_x, exp_y, player_x, player_y);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("sim/tb_map_manager.vcd");
        $dumpvars(0, tb_map_manager);

        errors          = 0;
        rst             = 1'b1;
        game_init       = 1'b0;
        move_valid      = 1'b0;
        move_dir        = DIR_UP;
        direct_qx       = 4'd0;
        direct_qy       = 4'd0;
        direct_scan_row = 4'd0;
        rend_scan_row   = 4'd1;
        rend_explored   = 16'hFFFF;
        rend_bat_mask   = 16'h0000;
        rend_exit_mask  = 16'h0000;
        rend_reveal_map = 1'b0;
        rend_blink_p    = 1'b1;
        rend_blink_b    = 1'b1;
        rend_blink_e    = 1'b1;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);

        // ---------------------------------------------------------------------
        // Test 1: Exhaustive 256-cell consistency (is_wall === row_wall[15 - x])
        // ---------------------------------------------------------------------
        for (y = 0; y < 16; y = y + 1) begin
            direct_qy       = y[3:0];
            direct_scan_row = y[3:0];
            for (x = 0; x < 16; x = x + 1) begin
                direct_qx = x[3:0];
                #1;
                if (direct_is_wall !== direct_row_wall[15 - x]) begin
                    $display("[FAIL] Mismatch at (%0d,%0d): is_wall=%b row_wall[%0d]=%b",
                             x, y, direct_is_wall, 15 - x, direct_row_wall[15 - x]);
                    errors = errors + 1;
                end
            end
        end
        if (errors == 0) $display("[PASS] Test 1: 256-cell single-query vs row-query 100%% consistent");

        // ---------------------------------------------------------------------
        // Test 2: Start, reserved batteries, and reserved exit are all PATH (0)
        // ---------------------------------------------------------------------
        check_cell_path(4'd1,  4'd1,  "Start");
        check_cell_path(4'd2,  4'd1,  "Start_Right");
        check_cell_path(4'd1,  4'd2,  "Start_Down");
        check_cell_path(4'd14, 4'd1,  "Reserved_Bat0");
        check_cell_path(4'd7,  4'd9,  "Reserved_Bat1");
        check_cell_path(4'd1,  4'd13, "Reserved_Bat2");
        check_cell_path(4'd14, 4'd14, "Reserved_Exit");
        if (errors == 0) $display("[PASS] Test 2: Start, adjacent paths, reserved batteries & exit all PATH(0)");

        // ---------------------------------------------------------------------
        // Test 3: Maze navigation & wall blocking
        // ---------------------------------------------------------------------
        check_pos(4'd1, 4'd1, "Init_Start");

        // Hit top wall (1,0) and left wall (0,1) -> must remain (1,1), step_valid == 0
        @(negedge clk); move_dir = DIR_UP; move_valid = 1'b1; #1;
        if (target_is_wall !== 1'b1 || step_valid !== 1'b0) begin
            $display("[FAIL] UP into wall (1,0) not blocked");
            errors = errors + 1;
        end
        @(posedge clk); #1; check_pos(4'd1, 4'd1, "Blocked_TopWall");

        @(negedge clk); move_dir = DIR_LEFT; move_valid = 1'b1; #1;
        if (target_is_wall !== 1'b1 || step_valid !== 1'b0) begin
            $display("[FAIL] LEFT into wall (0,1) not blocked");
            errors = errors + 1;
        end
        @(posedge clk); #1; check_pos(4'd1, 4'd1, "Blocked_LeftWall");
        @(negedge clk); move_valid = 1'b0;

        // Walk RIGHT along row 1: (1,1) -> (2,1) -> (3,1) -> (4,1), then hit wall at (5,1)
        do_step(DIR_RIGHT); check_pos(4'd2, 4'd1, "Move_2_1");
        do_step(DIR_RIGHT); check_pos(4'd3, 4'd1, "Move_3_1");
        do_step(DIR_RIGHT); check_pos(4'd4, 4'd1, "Move_4_1");
        do_step(DIR_RIGHT); check_pos(4'd4, 4'd1, "Blocked_Wall_5_1");

        // Turn DOWN into corridor: (4,1) -> (4,2) -> (4,3), then RIGHT to (5,3) -> (6,3)
        do_step(DIR_DOWN);  check_pos(4'd4, 4'd2, "Move_4_2");
        do_step(DIR_DOWN);  check_pos(4'd4, 4'd3, "Move_4_3");
        do_step(DIR_RIGHT); check_pos(4'd5, 4'd3, "Move_5_3");
        do_step(DIR_RIGHT); check_pos(4'd6, 4'd3, "Move_6_3");
        // Hit wall at (7,3)
        do_step(DIR_RIGHT); check_pos(4'd6, 4'd3, "Blocked_Wall_7_3");
        if (errors == 0) $display("[PASS] Test 3: Maze movement & wall collision blocking");

        // ---------------------------------------------------------------------
        // Test 4: map_renderer priority & PATH_EXPLORED_ON behavior
        // ---------------------------------------------------------------------
        // Player is currently at (6, 3) -> bit_idx = 15 - 6 = 9 on scan_row = 3
        // Row 3 wall pattern: 16'b1010_0001_0000_0101
        rend_scan_row  = 4'd3;
        rend_bat_mask  = 16'b0000_0000_0010_0000; // bit 5 (x=10)
        rend_exit_mask = 16'b0000_0000_0000_1000; // bit 3 (x=12)

        // 4a. Unexplored row (16'h0000) MUST mask walls, player, battery, exit
        rend_explored = 16'h0000;
        rend_blink_p  = 1'b1;
        rend_blink_b  = 1'b1;
        rend_blink_e  = 1'b1;
        #1;
        if (rend_pixels_on !== 16'h0000 || rend_pixels_off !== 16'h0000) begin
            $display("[FAIL] Test 4a: Unexplored leaked! on=%b off=%b", rend_pixels_on, rend_pixels_off);
            errors = errors + 1;
        end else begin
            $display("[PASS] Test 4a: Unexplored masks walls, player, battery, and exit");
        end

        // 4b. Fully explored row: verify priority & PATH_EXPLORED_ON=1 vs 0
        rend_explored = 16'hFFFF;
        rend_blink_p  = 1'b0; // Player OFF -> bit 9 must be 0 in BOTH modes
        rend_blink_b  = 1'b1; // Battery ON -> bit 5 must be 1 in BOTH modes
        rend_blink_e  = 1'b0; // Exit OFF   -> bit 3 must be 0 in BOTH modes
        #1;
        // For PATH_EXPLORED_ON=1: all bits 1 EXCEPT player (bit 9 = 0) and exit (bit 3 = 0)
        //   Expected = 16'b1111_1101_1111_0111
        if (rend_pixels_on !== 16'b1111_1101_1111_0111) begin
            $display("[FAIL] Test 4b (PATH_ON=1): exp=%b got=%b",
                     16'b1111_1101_1111_0111, rend_pixels_on);
            errors = errors + 1;
        end
        // For PATH_EXPLORED_ON=0: walls (16'b1010_0001_0000_0101) OR battery (bit 5 = 1)
        //   Expected = 16'b1010_0001_0010_0101
        if (rend_pixels_off !== 16'b1010_0001_0010_0101) begin
            $display("[FAIL] Test 4b (PATH_ON=0): exp=%b got=%b",
                     16'b1010_0001_0010_0101, rend_pixels_off);
            errors = errors + 1;
        end

        // 4c. Terminal reveal shows the complete maze despite an unexplored row.
        rend_explored   = 16'h0000;
        rend_reveal_map = 1'b1;
        rend_blink_p    = 1'b0;
        rend_blink_b    = 1'b1;
        rend_blink_e    = 1'b0;
        #1;
        if (rend_pixels_off !== 16'b1010_0001_0010_0101) begin
            $display("[FAIL] Test 4c: Terminal reveal hid maze walls: exp=%b got=%b",
                     16'b1010_0001_0010_0101, rend_pixels_off);
            errors = errors + 1;
        end else begin
            $display("[PASS] Test 4c: Terminal reveal displays unexplored maze walls");
        end
        rend_reveal_map = 1'b0;

        // 4d. Player takes priority over battery/exit on the same cell
        rend_explored  = 16'hFFFF;
        rend_bat_mask  = 16'b0000_0010_0000_0000; // bit 9 (same cell as player!)
        rend_blink_p   = 1'b1;
        rend_blink_b   = 1'b0;
        #1;
        if (rend_pixels_off[9] !== 1'b1 || rend_pixels_on[9] !== 1'b1) begin
            $display("[FAIL] Test 4d: Player priority over battery failed");
            errors = errors + 1;
        end else if (errors == 0) begin
            $display("[PASS] Test 4b/4d: Priority order & PATH_EXPLORED_ON (0 & 1) verified");
        end

        if (errors == 0) begin
            $display("=== ALL PHASE 4 TESTS PASSED ===");
        end else begin
            $display("=== PHASE 4 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
