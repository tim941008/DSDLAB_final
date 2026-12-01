`timescale 1ns/1ps
// =============================================================================
// Module: top_phase5_explore_test
// Description:
//   Phase 5 permanent exploration memory + Plan B Maze Outline test top module
//   for the Web FPGA Simulator (Verilator WASM, Preset 1 hardware mapping).
//
//   Controls:
//     - CLOCK_50 : System clock
//     - KEY[3]   : UP    (y - 1)
//     - KEY[2]   : DOWN  (y + 1)
//     - KEY[1]   : LEFT  (x - 1)
//     - KEY[0]   : RIGHT (x + 1)
//     - SW[0]    : Active-High Hardware Reset
//     - SW[1]    : Synchronous game_init / RESTART (resets player & fog of war)
//
//   Outputs:
//     - MATRIX_ROW / MATRIX_COL : 16x16 LED Matrix showing explored maze walls
//       (ON), explored paths (OFF), unexplored fog of war (OFF), and blinking
//       player (Plan B defaults: PATH_EXPLORED_ON=0, PLAYER_STEP_RESET_VAL=1).
//     - HEX1 / HEX0 : Hex display of player_y (HEX1) and player_x (HEX0)
//     - LEDR[9:6]   : player_y, LEDR[5:2] : player_x,
//       LEDR[1]     : target_is_wall, LEDR[0] : step_valid
// Standard: Verilog-2001
// =============================================================================
module top_phase5_explore_test #(
    parameter integer CLK_FREQ_HZ    = 100,
    parameter integer DEBOUNCE_TICKS = 2,
    parameter [3:0]   INIT_X         = 4'd1,
    parameter [3:0]   INIT_Y         = 4'd1
) (
    input  wire        CLOCK_50,
    input  wire [3:0]  KEY,
    input  wire [9:0]  SW,
    output wire [9:0]  LEDR,
    output wire [6:0]  HEX0,
    output wire [6:0]  HEX1,
    output wire [15:0] MATRIX_ROW,
    output wire [15:0] MATRIX_COL
);

    wire        rst_sync_w;
    wire        en_led_scan;
    wire        en_debounce;
    wire        en_anim;
    wire        en_lcd;

    wire        move_valid;
    wire [1:0]  move_dir;
    wire        cmd_start;
    wire        cmd_pause;
    wire        cmd_restart;
    wire [6:0]  btn_levels;

    wire [3:0]  player_x;
    wire [3:0]  player_y;
    wire [3:0]  cand_x;
    wire [3:0]  cand_y;
    wire        out_of_bounds;
    wire        target_is_wall;
    wire        step_valid;
    wire [3:0]  next_x;
    wire [3:0]  next_y;

    wire        blink_player;
    wire        blink_battery;
    wire        blink_exit;

    wire [3:0]  scan_row;
    wire [15:0] row_wall;
    wire [15:0] explored_row;
    wire [15:0] row_pixels;

    reset_sync #(
        .RST_ACTIVE_HIGH(1)
    ) u_reset_sync (
        .clk     (CLOCK_50),
        .rst_in  (SW[0]),
        .rst_out (rst_sync_w)
    );

    clock_divider #(
        .CLK_FREQ_HZ      (CLK_FREQ_HZ),
        .LED_SCAN_FREQ_HZ (CLK_FREQ_HZ),
        .DEBOUNCE_FREQ_HZ (CLK_FREQ_HZ),
        .ANIM_FREQ_HZ     (8),
        .LCD_FREQ_HZ      (100)
    ) u_clock_divider (
        .clk         (CLOCK_50),
        .rst         (rst_sync_w),
        .en_led_scan (en_led_scan),
        .en_debounce (en_debounce),
        .en_anim     (en_anim),
        .en_lcd      (en_lcd)
    );

    button_controller #(
        .BTN_ACTIVE_HIGH (1),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_button_controller (
        .clk         (CLOCK_50),
        .rst         (rst_sync_w),
        .en_debounce (en_debounce),
        .btn_up      (KEY[3]),
        .btn_down    (KEY[2]),
        .btn_left    (KEY[1]),
        .btn_right   (KEY[0]),
        .btn_start   (1'b0),
        .btn_pause   (1'b0),
        .btn_restart (SW[1]),
        .move_valid  (move_valid),
        .move_dir    (move_dir),
        .cmd_start   (cmd_start),
        .cmd_pause   (cmd_pause),
        .cmd_restart (cmd_restart),
        .btn_levels  (btn_levels)
    );

    map_manager u_map_manager (
        .clk       (CLOCK_50),
        .rst       (rst_sync_w),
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
        .scan_row  (scan_row),
        .row_wall  (row_wall)
    );

    collision_detector u_collision_detector (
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
        .INIT_X (INIT_X),
        .INIT_Y (INIT_Y)
    ) u_player_controller (
        .clk        (CLOCK_50),
        .rst        (rst_sync_w),
        .game_init  (cmd_restart),
        .step_valid (step_valid),
        .next_x     (next_x),
        .next_y     (next_y),
        .player_x   (player_x),
        .player_y   (player_y)
    );

    exploration_memory #(
        .INIT_X (INIT_X),
        .INIT_Y (INIT_Y)
    ) u_exploration_memory (
        .clk              (CLOCK_50),
        .rst              (rst_sync_w),
        .game_init        (cmd_restart),
        .explore_en       (1'b1),
        .update_valid     (step_valid),
        .update_x         (next_x),
        .update_y         (next_y),
        .scan_row         (scan_row),
        .explored_row_out (explored_row)
    );

    animation_controller u_animation_controller (
        .clk           (CLOCK_50),
        .rst           (rst_sync_w),
        .ce_anim       (en_anim),
        .step_valid    (step_valid),
        .blink_player  (blink_player),
        .blink_battery (blink_battery),
        .blink_exit    (blink_exit)
    );

    map_renderer u_map_renderer (
        .scan_row      (scan_row),
        .row_wall      (row_wall),
        .explored_row  (explored_row),
        .bat_row_mask  (16'h0000),
        .exit_row_mask (16'h0000),
        .player_x      (player_x),
        .player_y      (player_y),
        .preview_mode  (1'b0),
        .reveal_map    (1'b0),
        .blink_player  (blink_player),
        .blink_battery (blink_battery),
        .blink_exit    (blink_exit),
        .row_pixels    (row_pixels)
    );

    led_matrix_driver #(
        .ROW_ACTIVE_HIGH (1),
        .COL_ACTIVE_HIGH (1),
        .COL_MSB_LEFT    (0)
    ) u_led_matrix_driver (
        .clk        (CLOCK_50),
        .rst        (rst_sync_w),
        .en_scan    (en_led_scan),
        .scan_row   (scan_row),
        .row_pixels (row_pixels),
        .row_out    (MATRIX_ROW),
        .col_out    (MATRIX_COL)
    );

    function [6:0] hex7seg;
        input [3:0] val;
        begin
            case (val)
                4'h0: hex7seg = 7'b100_0000;
                4'h1: hex7seg = 7'b111_1001;
                4'h2: hex7seg = 7'b010_0100;
                4'h3: hex7seg = 7'b011_0000;
                4'h4: hex7seg = 7'b001_1001;
                4'h5: hex7seg = 7'b001_0010;
                4'h6: hex7seg = 7'b000_0010;
                4'h7: hex7seg = 7'b111_1000;
                4'h8: hex7seg = 7'b000_0000;
                4'h9: hex7seg = 7'b001_0000;
                4'hA: hex7seg = 7'b000_1000;
                4'hB: hex7seg = 7'b000_0011;
                4'hC: hex7seg = 7'b100_0110;
                4'hD: hex7seg = 7'b010_0001;
                4'hE: hex7seg = 7'b000_0110;
                4'hF: hex7seg = 7'b000_1110;
            endcase
        end
    endfunction

    assign HEX1 = hex7seg(player_y);
    assign HEX0 = hex7seg(player_x);
    assign LEDR = {player_y, player_x, target_is_wall, step_valid};

endmodule
