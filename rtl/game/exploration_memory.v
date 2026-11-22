`timescale 1ns/1ps
// =============================================================================
// Module: exploration_memory
// Description:
//   Maintains permanent 16x16 exploration state as 16 rows x 16-bit registers
//   (`reg [15:0] explored_row [0:15]`) so all signals remain <= 16 bits
//   (Verilator WASM compatible and low-area on Cyclone EP1C6).
//
//   Coordinate & bit order:
//     explored_row[y][15 - x] corresponds to cell (x, y), where
//     bit[15] = x=0 (leftmost) .. bit[0] = x=15 (rightmost).
//
//   Rules:
//     - On `rst` or synchronous `game_init`, clears all 16 rows and immediately
//       marks the 3x3 region around (INIT_X, INIT_Y) as explored (1).
//     - On `explore_en && update_valid`, bitwise-ORs the 3x3 region around
//       (update_x, update_y) into `explored_row`. Explored bits are permanent
//       and never cleared by movement.
//     - Strict boundary clipping prevents overflow or cross-row leakage
//       (corners illuminate strictly 2x2 = 4 cells).
// Standard: Verilog-2001
// =============================================================================
module exploration_memory #(
    parameter [3:0] INIT_X = 4'd1,
    parameter [3:0] INIT_Y = 4'd1
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        game_init,
    input  wire        explore_en,
    input  wire        update_valid,
    input  wire [3:0]  update_x,
    input  wire [3:0]  update_y,
    input  wire [3:0]  scan_row,
    output wire [15:0] explored_row_out
);

    reg [15:0] explored_row [0:15];
    integer    r;

    function [15:0] make_x_mask;
        input [3:0] cx;
        reg [15:0] m;
        begin
            m = (16'h8000 >> cx);
            if (cx > 4'd0) begin
                m = m | (16'h8000 >> (cx - 4'd1));
            end
            if (cx < 4'd15) begin
                m = m | (16'h8000 >> (cx + 4'd1));
            end
            make_x_mask = m;
        end
    endfunction

    wire [15:0] init_x_mask;
    wire [15:0] upd_x_mask;

    assign init_x_mask = make_x_mask(INIT_X);
    assign upd_x_mask  = make_x_mask(update_x);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (r = 0; r < 16; r = r + 1) begin
                if ((r[3:0] == INIT_Y) ||
                    (INIT_Y > 4'd0  && r[3:0] == (INIT_Y - 4'd1)) ||
                    (INIT_Y < 4'd15 && r[3:0] == (INIT_Y + 4'd1))) begin
                    explored_row[r] <= init_x_mask;
                end else begin
                    explored_row[r] <= 16'h0000;
                end
            end
        end else if (game_init) begin
            for (r = 0; r < 16; r = r + 1) begin
                if ((r[3:0] == INIT_Y) ||
                    (INIT_Y > 4'd0  && r[3:0] == (INIT_Y - 4'd1)) ||
                    (INIT_Y < 4'd15 && r[3:0] == (INIT_Y + 4'd1))) begin
                    explored_row[r] <= init_x_mask;
                end else begin
                    explored_row[r] <= 16'h0000;
                end
            end
        end else if (explore_en && update_valid) begin
            explored_row[update_y] <= explored_row[update_y] | upd_x_mask;
            if (update_y > 4'd0) begin
                explored_row[update_y - 4'd1] <= explored_row[update_y - 4'd1] | upd_x_mask;
            end
            if (update_y < 4'd15) begin
                explored_row[update_y + 4'd1] <= explored_row[update_y + 4'd1] | upd_x_mask;
            end
        end
    end

    assign explored_row_out = explored_row[scan_row];

endmodule
