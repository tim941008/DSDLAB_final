`timescale 1ns/1ps
// =============================================================================
// Module: energy_manager
// Description:
//   Manages finite player energy (0..100) using 8-bit intermediate arithmetic
//   to prevent overflow and underflow.
//   Rules:
//     - Resets to INIT_ENERGY (default 100) on `rst`, and loads `init_energy`
//       (per-level starting energy from game_fsm) on synchronous `game_init`.
//     - Updates only when `energy_en && step_valid && (energy >= STEP_COST)`.
//     - Single-cycle settlement order:
//         1. Deduct STEP_COST (1)
//         2. If `battery_pickup_now`, add BATTERY_GAIN (20)
//         3. Clamp to MAX_ENERGY (100)
//     - When `energy == 1` and stepping onto an uncollected battery:
//       1 - 1 + 20 = 20, `out_of_energy` remains 0.
//     - When `energy == 0`, `out_of_energy == 1` and further deductions are
//       blocked internally (never underflows).
// Standard: Verilog-2001
// =============================================================================
module energy_manager #(
    parameter [6:0] INIT_ENERGY       = 7'd100,
    parameter [6:0] MAX_ENERGY        = 7'd100,
    parameter [6:0] STEP_COST         = 7'd1,
    parameter [6:0] BATTERY_GAIN      = 7'd20,
    parameter [6:0] LOW_ENERGY_THRESH = 7'd15
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       game_init,
    input  wire [6:0] init_energy,
    input  wire       energy_en,
    input  wire       step_valid,
    input  wire       battery_pickup_now,
    output reg  [6:0] energy,
    output wire       out_of_energy,
    output wire       low_energy
);

    wire [7:0] after_move;
    wire [7:0] after_bat;
    wire [6:0] next_energy;

    assign after_move  = {1'b0, energy} - {1'b0, STEP_COST};
    assign after_bat   = battery_pickup_now ? (after_move + {1'b0, BATTERY_GAIN}) : after_move;
    assign next_energy = (after_bat > {1'b0, MAX_ENERGY}) ? MAX_ENERGY : after_bat[6:0];

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            energy <= INIT_ENERGY;
        end else if (game_init) begin
            energy <= init_energy;
        end else if (energy_en && step_valid && (energy >= STEP_COST)) begin
            energy <= next_energy;
        end
    end

    assign out_of_energy = (energy == 7'd0);
    assign low_energy    = (energy > 7'd0) && (energy <= LOW_ENERGY_THRESH);

endmodule
