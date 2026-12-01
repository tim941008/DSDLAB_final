`timescale 1ns/1ps
// =============================================================================
// Module: map_renderer
// Description:
//   Row-based 16-pixel renderer for the 16x16 monochrome red LED matrix.
//   Bit order for all 16-bit row buses: bit[15] = x=0 (leftmost) .. bit[0] = x=15.
//
//   PREVIEW mode (`preview_mode == 1`, overrides normal fog-of-war):
//     - Player start cell (player_x, player_y) : solid ON (1'b1) spatial anchor
//     - Battery cells (bat_row_mask[bit])      : 4 Hz fast blink (blink_player)
//     - All walls, paths, and exit             : strictly OFF (1'b0)
//
//   Normal mode (`preview_mode == 0`) per-cell display priority (highest to lowest):
//     1. Unexplored (unless reveal_map)       : 1'b0 (OFF)
//     2. Player cell                         : blink_player
//     3. Battery cell (bat_row_mask[bit])    : blink_battery
//     4. Exit cell (exit_row_mask[bit])      : blink_exit
//     5. Terrain                             : is_wall ? 1'b1 : PATH_EXPLORED_ON
//
//   PATH_EXPLORED_ON defaults to 1'b0 (Plan B Maze Outline mode: explored
//   walls ON, explored paths OFF, unexplored strictly OFF).
// Standard: Verilog-2001
// =============================================================================
module map_renderer #(
    parameter PATH_EXPLORED_ON = 1'b0
) (
    input  wire [3:0]  scan_row,
    input  wire [15:0] row_wall,
    input  wire [15:0] explored_row,
    input  wire [15:0] bat_row_mask,
    input  wire [15:0] exit_row_mask,
    input  wire [3:0]  player_x,
    input  wire [3:0]  player_y,
    input  wire        preview_mode,
    input  wire        reveal_map,
    input  wire        blink_player,
    input  wire        blink_battery,
    input  wire        blink_exit,
    output reg  [15:0] row_pixels
);

    integer x;
    integer bit_idx;

    always @(*) begin
        row_pixels = 16'h0000;
        for (x = 0; x < 16; x = x + 1) begin
            bit_idx = 15 - x;
            if (preview_mode) begin
                if (scan_row == player_y && x[3:0] == player_x) begin
                    // Spatial anchor at Start: solid ON
                    row_pixels[bit_idx] = 1'b1;
                end else if (bat_row_mask[bit_idx]) begin
                    // 3 random batteries: 4 Hz fast blink for clear visibility
                    row_pixels[bit_idx] = blink_player;
                end else begin
                    // Walls, paths, and exit stay OFF (no maze spoiler)
                    row_pixels[bit_idx] = 1'b0;
                end
            end else if (!reveal_map && !explored_row[bit_idx]) begin
                // Unexplored area stays hidden except after a terminal state
                row_pixels[bit_idx] = 1'b0;
            end else if (scan_row == player_y && x[3:0] == player_x) begin
                // Priority 2: Player
                row_pixels[bit_idx] = blink_player;
            end else if (bat_row_mask[bit_idx]) begin
                // Priority 3: Uncollected battery
                row_pixels[bit_idx] = blink_battery;
            end else if (exit_row_mask[bit_idx]) begin
                // Priority 4: Exit
                row_pixels[bit_idx] = blink_exit;
            end else begin
                // Priority 5: Explored wall / path
                row_pixels[bit_idx] = row_wall[bit_idx] ? 1'b1 : PATH_EXPLORED_ON;
            end
        end
    end

endmodule
