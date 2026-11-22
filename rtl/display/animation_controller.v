`timescale 1ns/1ps
// =============================================================================
// Module: animation_controller
// Description:
//   Generates monochrome ON/OFF blink signals (no PWM, no multi-level
//   brightness) from an 8 Hz base clock enable (`ce_anim`, 125 ms per tick)
//   using a 3-bit phase counter `anim_phase[2:0]` (Plan B dark-path polarity):
//     1. blink_player  : ~4 Hz, 50% duty. Immediately resets to
//                        PLAYER_STEP_RESET_VAL (default 1'b1) when `step_valid`
//                        pulses so the player lights up immediately on move.
//     2. blink_battery : ~1 Hz slow bright blink (`anim_phase < 3'd4` -> 1, else 0).
//     3. blink_exit    : ~1 s bright double-flash beacon
//                        (`anim_phase == 3'd0 || anim_phase == 3'd2` -> 1, else 0).
// Standard: Verilog-2001
// =============================================================================
module animation_controller #(
    parameter PLAYER_STEP_RESET_VAL = 1'b1
) (
    input  wire clk,
    input  wire rst,
    input  wire ce_anim,
    input  wire step_valid,
    output wire blink_player,
    output wire blink_battery,
    output wire blink_exit
);

    reg [2:0] anim_phase;
    reg       player_blink_reg;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            anim_phase       <= 3'd0;
            player_blink_reg <= PLAYER_STEP_RESET_VAL;
        end else begin
            if (ce_anim) begin
                anim_phase <= anim_phase + 3'd1;
            end

            if (step_valid) begin
                player_blink_reg <= PLAYER_STEP_RESET_VAL;
            end else if (ce_anim) begin
                player_blink_reg <= ~player_blink_reg;
            end
        end
    end

    assign blink_player  = player_blink_reg;
    assign blink_battery = (anim_phase < 3'd4) ? 1'b1 : 1'b0;
    assign blink_exit    = (anim_phase == 3'd0 || anim_phase == 3'd2) ? 1'b1 : 1'b0;

endmodule
