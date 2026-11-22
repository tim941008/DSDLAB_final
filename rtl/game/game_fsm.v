`timescale 1ns/1ps
// =============================================================================
// Module: game_fsm
// Description:
//   Single authoritative 5-state game controller for THE LAST LIGHT.
//   States:
//     3'd0 = TITLE
//     3'd1 = PLAYING
//     3'd2 = PAUSE
//     3'd3 = GAME_OVER
//     3'd4 = VICTORY
//
//   Transition priority:
//     - TITLE -> PLAYING      : cmd_start (asserts 1-cycle game_init)
//     - PLAYING -> VICTORY    : at_exit (takes priority over out_of_energy!)
//     - PLAYING -> GAME_OVER  : !at_exit && out_of_energy
//     - PLAYING -> PAUSE      : cmd_pause
//     - PAUSE -> PLAYING      : cmd_pause || cmd_start
//     - GAME_OVER/VICTORY -> TITLE : cmd_restart (asserts 1-cycle game_init)
// Standard: Verilog-2001
// =============================================================================
module game_fsm (
    input  wire       clk,
    input  wire       rst,
    input  wire       cmd_start,
    input  wire       cmd_pause,
    input  wire       cmd_restart,
    input  wire       at_exit,
    input  wire       out_of_energy,
    output reg  [2:0] game_state,
    output wire       game_init,
    output wire       is_playing,
    output wire       move_allow,
    output wire       explore_en,
    output wire       item_en,
    output wire       energy_en,
    output wire       display_en
);

    localparam [2:0] TITLE     = 3'd0;
    localparam [2:0] PLAYING   = 3'd1;
    localparam [2:0] PAUSE     = 3'd2;
    localparam [2:0] GAME_OVER = 3'd3;
    localparam [2:0] VICTORY   = 3'd4;

    // 1-cycle synchronous initialization pulse aligned with state entry/restart
    assign game_init = ((game_state == TITLE) && cmd_start) ||
                       (((game_state == GAME_OVER) || (game_state == VICTORY)) && cmd_restart);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            game_state <= TITLE;
        end else begin
            case (game_state)
                TITLE: begin
                    if (cmd_start) begin
                        game_state <= PLAYING;
                    end
                end
                PLAYING: begin
                    if (at_exit) begin
                        // VICTORY strictly takes priority over GAME_OVER
                        game_state <= VICTORY;
                    end else if (out_of_energy) begin
                        game_state <= GAME_OVER;
                    end else if (cmd_pause) begin
                        game_state <= PAUSE;
                    end
                end
                PAUSE: begin
                    if (cmd_pause || cmd_start) begin
                        game_state <= PLAYING;
                    end
                end
                GAME_OVER: begin
                    if (cmd_restart) begin
                        game_state <= TITLE;
                    end
                end
                VICTORY: begin
                    if (cmd_restart) begin
                        game_state <= TITLE;
                    end
                end
                default: begin
                    game_state <= TITLE;
                end
            endcase
        end
    end

    assign is_playing = (game_state == PLAYING);
    assign move_allow = is_playing && !out_of_energy && !at_exit;
    assign explore_en = is_playing;
    assign item_en    = is_playing;
    assign energy_en  = is_playing;
    assign display_en = (game_state != TITLE);

endmodule
