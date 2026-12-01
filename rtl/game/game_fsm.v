`timescale 1ns/1ps
// =============================================================================
// Module: game_fsm
// Description:
//   Single authoritative 7-state game controller for THE LAST LIGHT.
//   States (3-bit encoding):
//     3'd0 = TITLE
//     3'd1 = PLAYING
//     3'd2 = PAUSE
//     3'd3 = GAME_OVER
//     3'd4 = VICTORY
//     3'd5 = GENERATING (real-time hardware random maze generation)
//     3'd6 = PREVIEW    (initial battery position preview in darkness)
//
//   Transition priority:
//     - TITLE -> GENERATING        : cmd_start (asserts 1-cycle gen_start)
//     - GENERATING -> PREVIEW      : gen_done  (asserts 1-cycle game_init)
//     - PREVIEW -> PLAYING         : cmd_start OR PREVIEW_TICKS of ce_anim
//     - PLAYING -> VICTORY         : at_exit (takes priority over out_of_energy!)
//     - PLAYING -> GAME_OVER       : !at_exit && out_of_energy
//     - PLAYING -> PAUSE           : cmd_pause
//     - PAUSE -> PLAYING           : cmd_pause || cmd_start
//     - GAME_OVER/VICTORY -> TITLE : cmd_restart (asserts 1-cycle game_init)
//     - GAME_OVER/VICTORY          : reveal the complete maze until restart
// Standard: Verilog-2001
// =============================================================================
module game_fsm #(
    parameter integer PREVIEW_TICKS = 16
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       ce_anim,
    input  wire       cmd_start,
    input  wire       cmd_pause,
    input  wire       cmd_restart,
    input  wire       gen_done,
    input  wire       at_exit,
    input  wire       out_of_energy,
    output reg  [2:0] game_state,
    output wire       gen_start,
    output wire       game_init,
    output wire       preview_mode,
    output wire       is_playing,
    output wire       move_allow,
    output wire       explore_en,
    output wire       item_en,
    output wire       energy_en,
    output wire       reveal_map,
    output wire       display_en
);

    localparam [2:0] TITLE      = 3'd0;
    localparam [2:0] PLAYING    = 3'd1;
    localparam [2:0] PAUSE      = 3'd2;
    localparam [2:0] GAME_OVER  = 3'd3;
    localparam [2:0] VICTORY    = 3'd4;
    localparam [2:0] GENERATING = 3'd5;
    localparam [2:0] PREVIEW    = 3'd6;

    reg [7:0] preview_cnt;

    // 1-cycle trigger pulses aligned with state transitions
    assign gen_start = (game_state == TITLE) && cmd_start;
    assign game_init = ((game_state == GENERATING) && gen_done) ||
                       (((game_state == GAME_OVER) || (game_state == VICTORY)) && cmd_restart);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            game_state  <= TITLE;
            preview_cnt <= 8'd0;
        end else begin
            case (game_state)
                TITLE: begin
                    preview_cnt <= 8'd0;
                    if (cmd_start) begin
                        game_state <= GENERATING;
                    end
                end

                GENERATING: begin
                    preview_cnt <= 8'd0;
                    if (gen_done) begin
                        game_state <= PREVIEW;
                    end
                end

                PREVIEW: begin
                    if (cmd_start) begin
                        game_state  <= PLAYING;
                        preview_cnt <= 8'd0;
                    end else if (ce_anim) begin
                        if (PREVIEW_TICKS <= 1) begin
                            game_state  <= PLAYING;
                            preview_cnt <= 8'd0;
                        end else if (preview_cnt >= (PREVIEW_TICKS[7:0] - 8'd1)) begin
                            game_state  <= PLAYING;
                            preview_cnt <= 8'd0;
                        end else begin
                            preview_cnt <= preview_cnt + 8'd1;
                        end
                    end
                end

                PLAYING: begin
                    preview_cnt <= 8'd0;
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
                    game_state  <= TITLE;
                    preview_cnt <= 8'd0;
                end
            endcase
        end
    end

    assign preview_mode = (game_state == PREVIEW);
    assign is_playing   = (game_state == PLAYING);
    assign move_allow   = is_playing && !out_of_energy && !at_exit;
    assign explore_en   = is_playing;
    assign item_en      = is_playing;
    assign energy_en    = is_playing;
    assign reveal_map   = (game_state == GAME_OVER) || (game_state == VICTORY);
    assign display_en   = (game_state != TITLE) && (game_state != GENERATING);

endmodule
