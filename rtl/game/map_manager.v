`timescale 1ns/1ps
// =============================================================================
// Module: map_manager
// Description:
//   Writable 16x16 maze register array (`reg [15:0] maze_ram [0:15]`) with
//   dual combinational read ports (single-cell `is_wall` for collision_detector
//   and 16-bit `row_wall` for map_renderer) plus dual synchronous write ports
//   and synchronous `clear_all` for real-time hardware maze generation.
//
//   Encoding: 0 = PATH, 1 = WALL.
//   Bit order: bit[15] = x=0 (leftmost) .. bit[0] = x=15 (rightmost).
//   All signals <= 16-bit for Verilator WASM and Cyclone EP1C6 compatibility.
//
//   Reset behavior:
//     Initializes `maze_ram` to the default fallback 16x16 maze (for unit tests
//     and power-on safety). When `clear_all` is asserted by `maze_generator`,
//     all 256 cells are synchronously set to WALL (1) with optional simultaneous
//     carve via `wr_en1` (e.g., carving Start (1,1) to PATH(0) in 1 cycle).
// Standard: Verilog-2001
// =============================================================================
module map_manager (
    input  wire        clk,
    input  wire        rst,
    input  wire        clear_all,
    input  wire        wr_en1,
    input  wire [3:0]  wr_x1,
    input  wire [3:0]  wr_y1,
    input  wire        wr_val1,
    input  wire        wr_en2,
    input  wire [3:0]  wr_x2,
    input  wire [3:0]  wr_y2,
    input  wire        wr_val2,
    input  wire [3:0]  query_x,
    input  wire [3:0]  query_y,
    output wire        is_wall,
    input  wire [3:0]  scan_row,
    output wire [15:0] row_wall
);

    reg [15:0] maze_ram [0:15];

    wire [15:0] mask1;
    wire [15:0] mask2;

    assign mask1 = (16'h8000 >> wr_x1);
    assign mask2 = (16'h8000 >> wr_x2);

    integer r;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // Default fallback maze (x: 0123_4567_89AB_CDEF, bit[15]=x=0)
            maze_ram[0]  <= 16'b1111_1111_1111_1111;
            maze_ram[1]  <= 16'b1000_0100_0001_0001;
            maze_ram[2]  <= 16'b1011_0101_1101_0101;
            maze_ram[3]  <= 16'b1010_0001_0000_0101;
            maze_ram[4]  <= 16'b1010_1111_0111_0101;
            maze_ram[5]  <= 16'b1000_0000_0100_0001;
            maze_ram[6]  <= 16'b1110_1111_0101_1111;
            maze_ram[7]  <= 16'b1000_1000_0100_0001;
            maze_ram[8]  <= 16'b1011_1011_1111_1101;
            maze_ram[9]  <= 16'b1000_0010_0000_0101;
            maze_ram[10] <= 16'b1111_1011_1101_0101;
            maze_ram[11] <= 16'b1000_0000_0001_0001;
            maze_ram[12] <= 16'b1011_1111_0111_1101;
            maze_ram[13] <= 16'b1010_0000_0100_0001;
            maze_ram[14] <= 16'b1000_1111_0001_1101;
            maze_ram[15] <= 16'b1111_1111_1111_1111;
        end else if (clear_all) begin
            for (r = 0; r < 16; r = r + 1) begin
                if (wr_en1 && (wr_y1 == r[3:0])) begin
                    maze_ram[r] <= wr_val1 ? 16'hFFFF : (16'hFFFF & ~mask1);
                end else begin
                    maze_ram[r] <= 16'hFFFF;
                end
            end
        end else begin
            for (r = 0; r < 16; r = r + 1) begin
                if (wr_en1 && wr_en2 && (wr_y1 == r[3:0]) && (wr_y2 == r[3:0])) begin
                    maze_ram[r] <= (maze_ram[r] & ~(mask1 | mask2))
                                 | (wr_val1 ? mask1 : 16'h0000)
                                 | (wr_val2 ? mask2 : 16'h0000);
                end else if (wr_en1 && (wr_y1 == r[3:0])) begin
                    maze_ram[r] <= wr_val1 ? (maze_ram[r] | mask1) : (maze_ram[r] & ~mask1);
                end else if (wr_en2 && (wr_y2 == r[3:0])) begin
                    maze_ram[r] <= wr_val2 ? (maze_ram[r] | mask2) : (maze_ram[r] & ~mask2);
                end
            end
        end
    end

    wire [15:0] query_row_bits;

    assign query_row_bits = maze_ram[query_y];
    assign is_wall        = query_row_bits[4'd15 - query_x];
    assign row_wall       = maze_ram[scan_row];

endmodule
