`timescale 1ns/1ps
// =============================================================================
// Module: move_decoder
// Description:
//   Decodes 4 single-cycle direction button pulses into `move_valid` and
//   2-bit `move_dir`:
//     2'b00 = UP
//     2'b01 = DOWN
//     2'b10 = LEFT
//     2'b11 = RIGHT
//   Rejects simultaneous multi-direction pulses on the same clock cycle so
//   diagonal or ambiguous moves never occur.
// Standard: Verilog-2001
// =============================================================================
module move_decoder (
    input  wire       pulse_up,
    input  wire       pulse_down,
    input  wire       pulse_left,
    input  wire       pulse_right,
    output reg        move_valid,
    output reg  [1:0] move_dir
);

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    always @(*) begin
        move_valid = 1'b0;
        move_dir   = DIR_UP;

        case ({pulse_up, pulse_down, pulse_left, pulse_right})
            4'b1000: begin
                move_valid = 1'b1;
                move_dir   = DIR_UP;
            end
            4'b0100: begin
                move_valid = 1'b1;
                move_dir   = DIR_DOWN;
            end
            4'b0010: begin
                move_valid = 1'b1;
                move_dir   = DIR_LEFT;
            end
            4'b0001: begin
                move_valid = 1'b1;
                move_dir   = DIR_RIGHT;
            end
            default: begin
                move_valid = 1'b0;
                move_dir   = DIR_UP;
            end
        endcase
    end

endmodule
