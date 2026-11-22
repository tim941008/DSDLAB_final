`timescale 1ns/1ps
// =============================================================================
// Module: led_pattern_gen
// Description:
//   Phase 1 test pattern generator for verifying 16x16 LED Matrix Driver.
//   Outputs 16 pixels (`row_pixels[15:0]`, bit x = column x, x=0 is left)
//   for the requested `scan_row` (0 = top, 15 = bottom).
//
//   Patterns:
//     3'd0: All OFF
//     3'd1: All ON
//     3'd2: Single Pixel at (pixel_x, pixel_y)
//     3'd3: Single Row at row_sel
//     3'd4: Checkerboard
//     3'd5: Custom orientation pattern (border + top-left marker + 'L')
// Standard: Verilog-2001
// =============================================================================
module led_pattern_gen (
    input  wire [2:0]  pattern_sel,
    input  wire [3:0]  pixel_x,
    input  wire [3:0]  pixel_y,
    input  wire [3:0]  row_sel,
    input  wire [3:0]  scan_row,
    output reg  [15:0] row_pixels
);

    integer x;

    always @(*) begin
        row_pixels = 16'h0000;
        case (pattern_sel)
            3'd0: begin
                // All OFF
                row_pixels = 16'h0000;
            end
            3'd1: begin
                // All ON
                row_pixels = 16'hFFFF;
            end
            3'd2: begin
                // Single Pixel at (pixel_x, pixel_y)
                if (scan_row == pixel_y) begin
                    row_pixels = (16'h0001 << pixel_x);
                end
            end
            3'd3: begin
                // Single Row at row_sel
                if (scan_row == row_sel) begin
                    row_pixels = 16'hFFFF;
                end
            end
            3'd4: begin
                // Checkerboard: bit x lit when (x[0] ^ scan_row[0])
                for (x = 0; x < 16; x = x + 1) begin
                    row_pixels[x] = (x[0] ^ scan_row[0]);
                end
            end
            3'd5: begin
                // Custom pattern: outer border + top-left 3x3 marker + center 'L'
                for (x = 0; x < 16; x = x + 1) begin
                    if (x == 0 || x == 15 || scan_row == 4'd0 || scan_row == 4'd15) begin
                        row_pixels[x] = 1'b1;
                    end else if (x <= 2 && scan_row <= 4'd2) begin
                        row_pixels[x] = 1'b1;
                    end else if ((x == 5 && scan_row >= 4'd4 && scan_row <= 4'd11) ||
                                 (scan_row == 4'd11 && x >= 5 && x <= 10)) begin
                        row_pixels[x] = 1'b1;
                    end
                end
            end
            default: begin
                row_pixels = 16'h0000;
            end
        endcase
    end

endmodule
