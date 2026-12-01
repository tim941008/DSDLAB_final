`timescale 1ns/1ps
// =============================================================================
// Module: top_phase6_energy_test
// Description:
//   Phase 6 energy & item (battery + exit) integration test top module for
//   the Web FPGA Simulator (Verilator WASM, Preset 1 hardware mapping).
//
//   Controls:
//     - CLOCK_50 : System clock
//     - KEY[3]   : UP    (y - 1)
//     - KEY[2]   : DOWN  (y + 1)
//     - KEY[1]   : LEFT  (x - 1)
//     - KEY[0]   : RIGHT (x + 1)
//     - SW[0]    : Active-High Hardware Reset
//     - SW[1]    : Synchronous game_init / RESTART (resets player, fog, items, energy)
//
//   Outputs:
//     - MATRIX_ROW / MATRIX_COL : 16x16 LED Matrix (Plan B Maze Outline +
//       permanent 3x3 fog of war + blinking player, batteries, and exit)
//     - HEX1 / HEX0 : Decimal tens / ones of `energy` (00..99; 00 + LEDR[9] for 100)
//     - LEDR[9]     : energy == 100 (hundreds indicator)
//     - LEDR[8:6]   : battery_collected[2:0]
//     - LEDR[5]     : low_energy (1..15)
//     - LEDR[4]     : out_of_energy (energy == 0, movement locked)
//     - LEDR[3]     : at_exit
//     - LEDR[2]     : battery_picked_pulse
//     - LEDR[1]     : target_is_wall
//     - LEDR[0]     : step_valid
// Standard: Verilog-2001
// =============================================================================
module top_phase6_energy_test #(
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

    // Phase 6: movement locked when energy reaches 0
    collision_detector u_collision_detector (
        .player_x       (player_x),
        .player_y       (player_y),
        .move_valid     (move_valid),
        .move_dir       (move_dir),
        .target_is_wall (target_is_wall),
        .move_allow     (!out_of_energy),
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

    item_manager u_item_manager (
        .clk                  (CLOCK_50),
        .rst                  (rst_sync_w),
        .game_init            (cmd_restart),
        .item_en              (1'b1),
        .step_valid           (step_valid),
        .next_x               (next_x),
        .next_y               (next_y),
        .player_x             (player_x),
        .player_y             (player_y),
        .bat0_x               (4'd14),
        .bat0_y               (4'd1),
        .bat1_x               (4'd7),
        .bat1_y               (4'd9),
        .bat2_x               (4'd1),
        .bat2_y               (4'd13),
        .exit_x               (4'd14),
        .exit_y               (4'd14),
        .scan_row             (scan_row),
        .battery_collected    (battery_collected),
        .battery_pickup_now   (battery_pickup_now),
        .battery_picked_pulse (battery_picked_pulse),
        .at_exit              (at_exit),
        .next_at_exit         (next_at_exit),
        .bat_row_mask         (bat_row_mask),
        .exit_row_mask        (exit_row_mask)
    );

    energy_manager #(
        .INIT_ENERGY (7'd60)
    ) u_energy_manager (
        .clk                (CLOCK_50),
        .rst                (rst_sync_w),
        .game_init          (cmd_restart),
        .init_energy        (7'd60),
        .energy_en          (1'b1),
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

    // Decimal BCD conversion for 0..100 without division hardware
    reg [3:0] bcd_tens;
    reg [3:0] bcd_ones;
    reg [6:0] rem_val;

    always @(*) begin
        if (energy >= 7'd100) begin
            bcd_tens = 4'd0;
            rem_val  = energy - 7'd100;
        end else if (energy >= 7'd90) begin
            bcd_tens = 4'd9;
            rem_val  = energy - 7'd90;
        end else if (energy >= 7'd80) begin
            bcd_tens = 4'd8;
            rem_val  = energy - 7'd80;
        end else if (energy >= 7'd70) begin
            bcd_tens = 4'd7;
            rem_val  = energy - 7'd70;
        end else if (energy >= 7'd60) begin
            bcd_tens = 4'd6;
            rem_val  = energy - 7'd60;
        end else if (energy >= 7'd50) begin
            bcd_tens = 4'd5;
            rem_val  = energy - 7'd50;
        end else if (energy >= 7'd40) begin
            bcd_tens = 4'd4;
            rem_val  = energy - 7'd40;
        end else if (energy >= 7'd30) begin
            bcd_tens = 4'd3;
            rem_val  = energy - 7'd30;
        end else if (energy >= 7'd20) begin
            bcd_tens = 4'd2;
            rem_val  = energy - 7'd20;
        end else if (energy >= 7'd10) begin
            bcd_tens = 4'd1;
            rem_val  = energy - 7'd10;
        end else begin
            bcd_tens = 4'd0;
            rem_val  = energy;
        end
        bcd_ones = rem_val[3:0];
    end

    function [6:0] dec7seg;
        input [3:0] val;
        begin
            case (val)
                4'd0: dec7seg = 7'b100_0000;
                4'd1: dec7seg = 7'b111_1001;
                4'd2: dec7seg = 7'b010_0100;
                4'd3: dec7seg = 7'b011_0000;
                4'd4: dec7seg = 7'b001_1001;
                4'd5: dec7seg = 7'b001_0010;
                4'd6: dec7seg = 7'b000_0010;
                4'd7: dec7seg = 7'b111_1000;
                4'd8: dec7seg = 7'b000_0000;
                4'd9: dec7seg = 7'b001_0000;
                default: dec7seg = 7'b111_1111;
            endcase
        end
    endfunction

    assign HEX1 = dec7seg(bcd_tens);
    assign HEX0 = dec7seg(bcd_ones);
    assign LEDR = {
        (energy == 7'd100),
        battery_collected,
        low_energy,
        out_of_energy,
        at_exit,
        battery_picked_pulse,
        target_is_wall,
        step_valid
    };

endmodule
