`timescale 1ns/1ps
// =============================================================================
// Module: top_phase1_led_test
// Description:
//   Phase 1 top-level test wrapper compatible with both SMIMS VLA-USB and
//   the Web FPGA Simulator (Verilator WASM).
//   Default port names match Web FPGA Simulator Preset 1:
//     - CLOCK_50   : System clock
//     - KEY[3:0]   : KEY[0] = Active-High Reset
//     - SW[9:0]    : SW[2:0] = pattern_sel (0:OFF, 1:ON, 2:Pixel, 3:Row,
//                                           4:Checkerboard, 5:Custom 'L')
//                    SW[6:3] = pixel_x / row_sel
//                    SW[9:7] = pixel_y[2:0]
//     - LEDR[9:0]  : Mirrors SW[9:0] for quick visual feedback
//     - HEX0/HEX1  : Blank (active-low all 1s) to satisfy Preset 1 mapping
//     - MATRIX_ROW : 16-bit Row select (Active-HIGH, Row[0] = Top)
//     - MATRIX_COL : 16-bit Column data (Active-HIGH, Col[15] = Left)
// Standard: Verilog-2001
// =============================================================================
module top_phase1_led_test #(
    parameter integer CLK_FREQ_HZ = 1000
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
    wire [3:0]  scan_row;
    wire [15:0] row_pixels;

    wire [2:0]  pattern_sel = SW[2:0];
    wire [3:0]  pixel_x     = SW[6:3];
    wire [3:0]  pixel_y     = {1'b0, SW[9:7]};
    wire [3:0]  row_sel     = SW[6:3];

    assign LEDR = SW;
    assign HEX0 = 7'b111_1111;
    assign HEX1 = 7'b111_1111;

    reset_sync #(
        .RST_ACTIVE_HIGH(1)
    ) u_reset_sync (
        .clk     (CLOCK_50),
        .rst_in  (KEY[0]),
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

    led_pattern_gen u_pattern_gen (
        .pattern_sel (pattern_sel),
        .pixel_x     (pixel_x),
        .pixel_y     (pixel_y),
        .row_sel     (row_sel),
        .scan_row    (scan_row),
        .row_pixels  (row_pixels)
    );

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
        .row_out    (MATRIX_ROW),
        .col_out    (MATRIX_COL)
    );

endmodule
