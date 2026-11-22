`timescale 1ns/1ps
// =============================================================================
// Module: player_controller
// Description:
//   Stores and updates the player's (x, y) coordinates.
//   Resets to parameterized (INIT_X, INIT_Y) on hardware `rst` (Active-High)
//   or synchronous `game_init` (Active-High, for game restart in Phase 7/8).
//   Updates coordinates only when `step_valid` is asserted.
// Standard: Verilog-2001
// =============================================================================
module player_controller #(
    parameter [3:0] INIT_X = 4'd1,
    parameter [3:0] INIT_Y = 4'd1
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       game_init,
    input  wire       step_valid,
    input  wire [3:0] next_x,
    input  wire [3:0] next_y,
    output reg  [3:0] player_x,
    output reg  [3:0] player_y
);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            player_x <= INIT_X;
            player_y <= INIT_Y;
        end else if (game_init) begin
            player_x <= INIT_X;
            player_y <= INIT_Y;
        end else if (step_valid) begin
            player_x <= next_x;
            player_y <= next_y;
        end
    end

endmodule
