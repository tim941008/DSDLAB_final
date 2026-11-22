`timescale 1ns/1ps
// =============================================================================
// Module: map_manager
// Description:
//   Fixed 16x16 maze combinational ROM with dual read ports (single-cell query
//   for collision_detector + 16-bit row query for map_renderer).
//   Encoding: 0 = PATH, 1 = WALL.
//   Bit order: bit[15] = x=0 (leftmost) .. bit[0] = x=15 (rightmost),
//   so the binary literals below directly match the visual maze layout.
//
//   Confirmed PATH (0) coordinates:
//     Start   : (1, 1)  [open RIGHT (2,1) & DOWN (1,2); WALL UP (1,0) & LEFT (0,1)]
//     Bat 0   : (14, 1) [reserved for Phase 6]
//     Bat 1   : (7, 9)  [reserved for Phase 6]
//     Bat 2   : (1, 13) [reserved for Phase 6]
//     Exit    : (14,14) [reserved for Phase 6/7]
// Standard: Verilog-2001
// =============================================================================
module map_manager (
    input  wire [3:0]  query_x,
    input  wire [3:0]  query_y,
    output wire        is_wall,
    input  wire [3:0]  scan_row,
    output wire [15:0] row_wall
);

    function [15:0] get_maze_row;
        input [3:0] y;
        begin
            case (y)
                //                  x: 0123_4567_89AB_CDEF
                4'd0:  get_maze_row = 16'b1111_1111_1111_1111;
                4'd1:  get_maze_row = 16'b1000_0100_0001_0001; // Start=(1,1), Bat0=(14,1)
                4'd2:  get_maze_row = 16'b1011_0101_1101_0101;
                4'd3:  get_maze_row = 16'b1010_0001_0000_0101;
                4'd4:  get_maze_row = 16'b1010_1111_0111_0101;
                4'd5:  get_maze_row = 16'b1000_0000_0100_0001;
                4'd6:  get_maze_row = 16'b1110_1111_0101_1111;
                4'd7:  get_maze_row = 16'b1000_1000_0100_0001;
                4'd8:  get_maze_row = 16'b1011_1011_1111_1101;
                4'd9:  get_maze_row = 16'b1000_0010_0000_0101; // Bat1=(7,9)
                4'd10: get_maze_row = 16'b1111_1011_1101_0101;
                4'd11: get_maze_row = 16'b1000_0000_0001_0001;
                4'd12: get_maze_row = 16'b1011_1111_0111_1101;
                4'd13: get_maze_row = 16'b1010_0000_0100_0001; // Bat2=(1,13)
                4'd14: get_maze_row = 16'b1000_1111_0001_1101; // Exit=(14,14)
                4'd15: get_maze_row = 16'b1111_1111_1111_1111;
                default: get_maze_row = 16'b1111_1111_1111_1111;
            endcase
        end
    endfunction

    wire [15:0] query_row_bits;

    assign query_row_bits = get_maze_row(query_y);
    assign is_wall        = query_row_bits[4'd15 - query_x];
    assign row_wall       = get_maze_row(scan_row);

endmodule
