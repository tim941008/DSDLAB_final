`timescale 1ns/1ps
// =============================================================================
// Module: led_matrix_driver (PROVISIONAL - Polarity & Bit-Order Parameterized)
// Description:
//   Drives a 16x16 monochrome red LED matrix by scanning 16 rows sequentially.
//   Uses a 16-bit row-query interface (`scan_row` -> `row_pixels`) instead of
//   a 256-bit bus to reduce FPGA routing/mux area and keep all signals <= 64b
//   for Web FPGA Simulator (Verilator WASM) compatibility.
//
//   Coordinate convention:
//     - `scan_row` = 0..15 (0 = top row, 15 = bottom row)
//     - `row_pixels[x]` = pixel at column x (x = 0 is left, x = 15 is right)
//       1 = LED ON, 0 = LED OFF.
//
// NOTE (Provisional Hardware Parameters):
//   Defaults match both SMIMS VeriInstrument 8x8 Matrix LED convention and
//   Web FPGA Simulator 16x16 Matrix defaults:
//     ROW_ACTIVE_HIGH = 1, COL_ACTIVE_HIGH = 1, COL_MSB_LEFT = 1.
// Standard: Verilog-2001
// =============================================================================
module led_matrix_driver #(
    parameter ROW_ACTIVE_HIGH = 1,
    parameter COL_ACTIVE_HIGH = 1,
    parameter COL_MSB_LEFT    = 1
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        en_scan,
    output reg  [3:0]  scan_row,
    input  wire [15:0] row_pixels,
    output reg  [15:0] row_out,
    output reg  [15:0] col_out
);

    reg [15:0] raw_row;
    reg [15:0] raw_col;
    integer    x;

    // Combinational mapping of current scan_row and its 16 pixels
    always @(*) begin
        raw_row = (16'h0001 << scan_row);
        raw_col = 16'h0000;
        for (x = 0; x < 16; x = x + 1) begin
            if (COL_MSB_LEFT != 0) begin
                raw_col[15 - x] = row_pixels[x];
            end else begin
                raw_col[x] = row_pixels[x];
            end
        end
    end

    // Registered row/column outputs updated together to prevent ghosting
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            scan_row <= 4'd0;
            row_out  <= (ROW_ACTIVE_HIGH != 0) ? 16'h0000 : 16'hFFFF;
            col_out  <= (COL_ACTIVE_HIGH != 0) ? 16'h0000 : 16'hFFFF;
        end else if (en_scan) begin
            row_out  <= (ROW_ACTIVE_HIGH != 0) ? raw_row : ~raw_row;
            col_out  <= (COL_ACTIVE_HIGH != 0) ? raw_col : ~raw_col;
            scan_row <= scan_row + 4'd1;
        end
    end

endmodule
