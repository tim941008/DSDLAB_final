`timescale 1ns/1ps
// =============================================================================
// Module: item_manager
// Description:
//   Manages 3 dynamically placed batteries (from maze_generator) and 1 fixed
//   exit at (EXIT_X, EXIT_Y) = (13, 13) in the 16x16 maze.
//   Provides:
//     - Combinational `battery_pickup_now` when `item_en && step_valid` lands
//       on an uncollected battery (aligned with energy_manager single-cycle math)
//     - Synchronous `battery_collected[2:0]` latch (prevents duplicate pickup)
//     - Synchronous 1-cycle `battery_picked_pulse` (for LCD banner)
//     - `at_exit` and combinational `next_at_exit` (for FSM priority)
//     - Row masks `bat_row_mask[15:0]` and `exit_row_mask[15:0]` using
//       bit[15] = x=0 .. bit[0] = x=15 (`16'h8000 >> x`).
// Standard: Verilog-2001
// =============================================================================
module item_manager #(
    parameter [3:0] EXIT_X = 4'd13,
    parameter [3:0] EXIT_Y = 4'd13
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        game_init,
    input  wire        item_en,
    input  wire        step_valid,
    input  wire [3:0]  next_x,
    input  wire [3:0]  next_y,
    input  wire [3:0]  player_x,
    input  wire [3:0]  player_y,
    input  wire [3:0]  bat0_x,
    input  wire [3:0]  bat0_y,
    input  wire [3:0]  bat1_x,
    input  wire [3:0]  bat1_y,
    input  wire [3:0]  bat2_x,
    input  wire [3:0]  bat2_y,
    input  wire [3:0]  scan_row,
    output reg  [2:0]  battery_collected,
    output wire        battery_pickup_now,
    output reg         battery_picked_pulse,
    output wire        at_exit,
    output wire        next_at_exit,
    output reg  [15:0] bat_row_mask,
    output reg  [15:0] exit_row_mask
);

    wire hit_bat0;
    wire hit_bat1;
    wire hit_bat2;

    assign hit_bat0 = (!battery_collected[0]) && (next_x == bat0_x) && (next_y == bat0_y);
    assign hit_bat1 = (!battery_collected[1]) && (next_x == bat1_x) && (next_y == bat1_y);
    assign hit_bat2 = (!battery_collected[2]) && (next_x == bat2_x) && (next_y == bat2_y);

    assign battery_pickup_now = item_en && step_valid && (hit_bat0 || hit_bat1 || hit_bat2);
    assign at_exit            = (player_x == EXIT_X) && (player_y == EXIT_Y);
    assign next_at_exit       = item_en && step_valid && (next_x == EXIT_X) && (next_y == EXIT_Y);

    // Synchronous battery collection state + 1-cycle pickup pulse
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            battery_collected    <= 3'b000;
            battery_picked_pulse <= 1'b0;
        end else if (game_init) begin
            battery_collected    <= 3'b000;
            battery_picked_pulse <= 1'b0;
        end else begin
            battery_picked_pulse <= 1'b0;
            if (item_en && step_valid) begin
                if (hit_bat0) battery_collected[0] <= 1'b1;
                if (hit_bat1) battery_collected[1] <= 1'b1;
                if (hit_bat2) battery_collected[2] <= 1'b1;
                if (hit_bat0 || hit_bat1 || hit_bat2) begin
                    battery_picked_pulse <= 1'b1;
                end
            end
        end
    end

    // Combinational 16-bit row masks (bit[15] = x=0 .. bit[0] = x=15)
    always @(*) begin
        bat_row_mask  = 16'h0000;
        exit_row_mask = 16'h0000;

        if (!battery_collected[0] && (scan_row == bat0_y)) begin
            bat_row_mask = bat_row_mask | (16'h8000 >> bat0_x);
        end
        if (!battery_collected[1] && (scan_row == bat1_y)) begin
            bat_row_mask = bat_row_mask | (16'h8000 >> bat1_x);
        end
        if (!battery_collected[2] && (scan_row == bat2_y)) begin
            bat_row_mask = bat_row_mask | (16'h8000 >> bat2_x);
        end

        if (scan_row == EXIT_Y) begin
            exit_row_mask = (16'h8000 >> EXIT_X);
        end
    end

endmodule
