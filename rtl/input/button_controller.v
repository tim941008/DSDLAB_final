`timescale 1ns/1ps
// =============================================================================
// Module: button_controller
// Description:
//   Integrates debouncing for 4 directional buttons (UP, DOWN, LEFT, RIGHT)
//   and 3 system control buttons (START, PAUSE, RESTART), and decodes
//   directional events into `move_valid` and `move_dir`.
// Standard: Verilog-2001
// =============================================================================
module button_controller #(
    parameter BTN_ACTIVE_HIGH        = 1,
    parameter integer DEBOUNCE_TICKS = 20
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       en_debounce,
    input  wire       btn_up,
    input  wire       btn_down,
    input  wire       btn_left,
    input  wire       btn_right,
    input  wire       btn_start,
    input  wire       btn_pause,
    input  wire       btn_restart,
    output wire       move_valid,
    output wire [1:0] move_dir,
    output wire       cmd_start,
    output wire       cmd_pause,
    output wire       cmd_restart,
    output wire [6:0] btn_levels
);

    wire pulse_up;
    wire pulse_down;
    wire pulse_left;
    wire pulse_right;

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_up (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_up),
        .btn_level   (btn_levels[0]),
        .btn_pulse   (pulse_up)
    );

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_down (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_down),
        .btn_level   (btn_levels[1]),
        .btn_pulse   (pulse_down)
    );

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_left (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_left),
        .btn_level   (btn_levels[2]),
        .btn_pulse   (pulse_left)
    );

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_right (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_right),
        .btn_level   (btn_levels[3]),
        .btn_pulse   (pulse_right)
    );

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_start (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_start),
        .btn_level   (btn_levels[4]),
        .btn_pulse   (cmd_start)
    );

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_pause (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_pause),
        .btn_level   (btn_levels[5]),
        .btn_pulse   (cmd_pause)
    );

    button_debounce #(
        .BTN_ACTIVE_HIGH (BTN_ACTIVE_HIGH),
        .DEBOUNCE_TICKS  (DEBOUNCE_TICKS)
    ) u_db_restart (
        .clk         (clk),
        .rst         (rst),
        .en_debounce (en_debounce),
        .btn_in      (btn_restart),
        .btn_level   (btn_levels[6]),
        .btn_pulse   (cmd_restart)
    );

    move_decoder u_move_decoder (
        .pulse_up    (pulse_up),
        .pulse_down  (pulse_down),
        .pulse_left  (pulse_left),
        .pulse_right (pulse_right),
        .move_valid  (move_valid),
        .move_dir    (move_dir)
    );

endmodule
