`timescale 1ns/1ps
// =============================================================================
// Module: main
// Description:
//   Phase 7 complete game FSM + VeriInstrument 12-bit LCD controller + full
//   game logic integration top module (Pure individual button inputs).
//
//   Controls (Pure Button Inputs):
//     - CLOCK_50 : System clock
//     - up       : UP    (y - 1)
//     - down     : DOWN  (y + 1)
//     - left     : LEFT  (x - 1)
//     - right    : RIGHT (x + 1)
//     - rst      : Hardware Reset button (returns to TITLE from any state)
//     - start    : START / RESUME button
//     - pause    : PAUSE / RESUME button
//
//   Outputs (44 bits total, 100% mapped to VeriInstrument output0..output43):
//     - M_C[15:0] / M_R[15:0] : 16x16 LED Matrix (OFF in TITLE via display_en)
//     - lcd_db[7:0], lcd_rs, lcd_rw, lcd_en, lcd_rst : 12-bit Text LCD bus
// Standard: Verilog-2001
// =============================================================================
module main #(
    parameter integer CLK_FREQ_HZ       = 1000,
    parameter integer DEBOUNCE_TICKS    = 2,
    parameter integer BANNER_TICKS      = 12,
    parameter integer WARN_TOGGLE_TICKS = 16,
    parameter integer PREVIEW_TICKS     = 16,
    parameter [3:0]   INIT_X            = 4'd1,
    parameter [3:0]   INIT_Y            = 4'd1
) (
    input  wire        CLOCK_50,
    input  wire        up,
    input  wire        down,
    input  wire        left,
    input  wire        right,
    input  wire        rst,
    input  wire        start,
    input  wire        pause,
    output wire [15:0] M_R,
    output wire [15:0] M_C,
    output wire [7:0]  lcd_db,
    output wire        lcd_rs,
    output wire        lcd_rw,
    output wire        lcd_en,
    output wire        lcd_rst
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

    wire [2:0]  game_state;
    wire        gen_start;
    wire        gen_done;
    wire        game_init;
    wire        preview_mode;
    wire        is_playing;
    wire        move_allow;
    wire        explore_en;
    wire        item_en;
    wire        energy_en;
    wire [7:0]  level_bcd;
    wire [6:0]  init_energy;
    wire        reveal_map;
    wire        display_en;

    wire        maze_clear_all;
    wire        maze_wr_en1;
    wire [3:0]  maze_wr_x1;
    wire [3:0]  maze_wr_y1;
    wire        maze_wr_val1;
    wire        maze_wr_en2;
    wire [3:0]  maze_wr_x2;
    wire [3:0]  maze_wr_y2;
    wire        maze_wr_val2;
    wire [3:0]  bat0_x;
    wire [3:0]  bat0_y;
    wire [3:0]  bat1_x;
    wire [3:0]  bat1_y;
    wire [3:0]  bat2_x;
    wire [3:0]  bat2_y;
    wire [3:0]  exit_x;
    wire [3:0]  exit_y;

    wire [3:0]  player_x;
    wire [3:0]  player_y;
    wire [3:0]  cand_x;
    wire [3:0]  cand_y;
    wire        out_of_bounds;
    wire        target_is_wall;
    wire        step_valid;
    wire [3:0]  next_x;
    wire [3:0]  next_y;

    wire [2:0]  battery_collected;
    wire        battery_pickup_now;
    wire        battery_picked_pulse;
    wire        at_exit;
    wire        next_at_exit;

    wire [6:0]  energy;
    wire        out_of_energy;
    wire        low_energy;

    wire        blink_player;
    wire        blink_battery;
    wire        blink_exit;

    wire [3:0]  scan_row;
    wire [15:0] row_wall;
    wire [15:0] explored_row;
    wire [15:0] bat_row_mask;
    wire [15:0] exit_row_mask;
    wire [15:0] row_pixels_raw;
    wire [15:0] row_pixels;

    reset_sync #(
        .RST_ACTIVE_HIGH(1)
    ) u_reset_sync (
        .clk     (CLOCK_50),
        .rst_in  (rst),
        .rst_out (rst_sync_w)
    );

    clock_divider #(
        .CLK_FREQ_HZ      (CLK_FREQ_HZ),
        .LED_SCAN_FREQ_HZ (CLK_FREQ_HZ),
        .DEBOUNCE_FREQ_HZ (CLK_FREQ_HZ),
        .ANIM_FREQ_HZ     (8),
        .LCD_FREQ_HZ      (CLK_FREQ_HZ)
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
        .btn_up      (up),
        .btn_down    (down),
        .btn_left    (left),
        .btn_right   (right),
        .btn_start   (start),
        .btn_pause   (pause),
        .btn_restart (1'b0),
        .move_valid  (move_valid),
        .move_dir    (move_dir),
        .cmd_start   (cmd_start),
        .cmd_pause   (cmd_pause),
        .cmd_restart (cmd_restart),
        .btn_levels  (btn_levels)
    );

    game_fsm #(
        .PREVIEW_TICKS (PREVIEW_TICKS)
    ) u_game_fsm (
        .clk           (CLOCK_50),
        .rst           (rst_sync_w),
        .ce_anim       (en_anim),
        .cmd_start     (cmd_start),
        .cmd_pause     (cmd_pause),
        .cmd_restart   (cmd_restart),
        .gen_done      (gen_done),
        .at_exit       (at_exit),
        .out_of_energy (out_of_energy),
        .game_state    (game_state),
        .gen_start     (gen_start),
        .game_init     (game_init),
        .preview_mode  (preview_mode),
        .is_playing    (is_playing),
        .move_allow    (move_allow),
        .explore_en    (explore_en),
        .item_en       (item_en),
        .energy_en     (energy_en),
        .level_bcd     (level_bcd),
        .init_energy   (init_energy),
        .reveal_map    (reveal_map),
        .display_en    (display_en)
    );

    maze_generator u_maze_generator (
        .clk            (CLOCK_50),
        .rst            (rst_sync_w),
        .gen_start      (gen_start),
        .gen_done       (gen_done),
        .maze_clear_all (maze_clear_all),
        .maze_wr_en1    (maze_wr_en1),
        .maze_wr_x1     (maze_wr_x1),
        .maze_wr_y1     (maze_wr_y1),
        .maze_wr_val1   (maze_wr_val1),
        .maze_wr_en2    (maze_wr_en2),
        .maze_wr_x2     (maze_wr_x2),
        .maze_wr_y2     (maze_wr_y2),
        .maze_wr_val2   (maze_wr_val2),
        .bat0_x         (bat0_x),
        .bat0_y         (bat0_y),
        .bat1_x         (bat1_x),
        .bat1_y         (bat1_y),
        .bat2_x         (bat2_x),
        .bat2_y         (bat2_y),
        .exit_x         (exit_x),
        .exit_y         (exit_y)
    );

    map_manager u_map_manager (
        .clk       (CLOCK_50),
        .rst       (rst_sync_w),
        .clear_all (maze_clear_all),
        .wr_en1    (maze_wr_en1),
        .wr_x1     (maze_wr_x1),
        .wr_y1     (maze_wr_y1),
        .wr_val1   (maze_wr_val1),
        .wr_en2    (maze_wr_en2),
        .wr_x2     (maze_wr_x2),
        .wr_y2     (maze_wr_y2),
        .wr_val2   (maze_wr_val2),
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
        .move_allow     (move_allow),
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
        .game_init  (game_init),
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
        .game_init        (game_init),
        .explore_en       (explore_en),
        .update_valid     (step_valid),
        .update_x         (next_x),
        .update_y         (next_y),
        .scan_row         (scan_row),
        .explored_row_out (explored_row)
    );

    item_manager u_item_manager (
        .clk                  (CLOCK_50),
        .rst                  (rst_sync_w),
        .game_init            (game_init),
        .item_en              (item_en),
        .step_valid           (step_valid),
        .next_x               (next_x),
        .next_y               (next_y),
        .player_x             (player_x),
        .player_y             (player_y),
        .bat0_x               (bat0_x),
        .bat0_y               (bat0_y),
        .bat1_x               (bat1_x),
        .bat1_y               (bat1_y),
        .bat2_x               (bat2_x),
        .bat2_y               (bat2_y),
        .exit_x               (exit_x),
        .exit_y               (exit_y),
        .scan_row             (scan_row),
        .battery_collected    (battery_collected),
        .battery_pickup_now   (battery_pickup_now),
        .battery_picked_pulse (battery_picked_pulse),
        .at_exit              (at_exit),
        .next_at_exit         (next_at_exit),
        .bat_row_mask         (bat_row_mask),
        .exit_row_mask        (exit_row_mask)
    );

    energy_manager u_energy_manager (
        .clk                (CLOCK_50),
        .rst                (rst_sync_w),
        .game_init          (game_init),
        .init_energy        (init_energy),
        .energy_en          (energy_en),
        .step_valid         (step_valid),
        .battery_pickup_now (battery_pickup_now),
        .energy             (energy),
        .out_of_energy      (out_of_energy),
        .low_energy         (low_energy)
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
        .bat_row_mask  (bat_row_mask),
        .exit_row_mask (exit_row_mask),
        .player_x      (player_x),
        .player_y      (player_y),
        .preview_mode  (preview_mode),
        .reveal_map    (reveal_map),
        .blink_player  (blink_player),
        .blink_battery (blink_battery),
        .blink_exit    (blink_exit),
        .row_pixels    (row_pixels_raw)
    );

    // Gate LED Matrix completely OFF during TITLE and GENERATING states
    assign row_pixels = display_en ? row_pixels_raw : 16'h0000;

    led_matrix_driver #(
        .ROW_ACTIVE_HIGH (1),
        .COL_ACTIVE_HIGH (1),
        .COL_MSB_LEFT    (1)
    ) u_led_matrix_driver (
        .clk        (CLOCK_50),
        .rst        (rst_sync_w),
        .en_scan    (en_led_scan),
        .scan_row   (scan_row),
        .row_pixels (row_pixels),
        .row_out    (M_R),
        .col_out    (M_C)
    );

    lcd_controller #(
        .BANNER_TICKS      (BANNER_TICKS),
        .WARN_TOGGLE_TICKS (WARN_TOGGLE_TICKS)
    ) u_lcd_controller (
        .clk                  (CLOCK_50),
        .rst                  (rst_sync_w),
        .ce_lcd               (en_lcd),
        .ce_anim              (en_anim),
        .game_state           (game_state),
        .level_bcd            (level_bcd),
        .energy               (energy),
        .low_energy           (low_energy),
        .battery_picked_pulse (battery_picked_pulse),
        .lcd_db               (lcd_db),
        .lcd_rs               (lcd_rs),
        .lcd_rw               (lcd_rw),
        .lcd_en               (lcd_en),
        .lcd_rst              (lcd_rst)
    );

endmodule