`timescale 1ns/1ps
// =============================================================================
// Module: collision_detector
// Description:
//   Pure combinational next-coordinate calculation, boundary check, and
//   wall/permission gating. Prevents 4-bit coordinate wrap-around and latches.
//
//   Coordinate system (top-left origin):
//     2'b00 = UP    (y - 1, blocked when y == 0)
//     2'b01 = DOWN  (y + 1, blocked when y == 15)
//     2'b10 = LEFT  (x - 1, blocked when x == 0)
//     2'b11 = RIGHT (x + 1, blocked when x == 15)
//
//   Expansion ports for Phase 4 / Phase 6:
//     - cand_x, cand_y : candidate target coordinate for map_manager query
//     - target_is_wall : wall query result (bind 1'b0 in Phase 3)
//     - move_allow     : FSM/energy gate   (bind 1'b1 in Phase 3)
// Standard: Verilog-2001
// =============================================================================
module collision_detector (
    input  wire [3:0] player_x,
    input  wire [3:0] player_y,
    input  wire       move_valid,
    input  wire [1:0] move_dir,
    input  wire       target_is_wall,
    input  wire       move_allow,
    output reg  [3:0] cand_x,
    output reg  [3:0] cand_y,
    output reg        out_of_bounds,
    output wire       step_valid,
    output wire [3:0] next_x,
    output wire [3:0] next_y
);

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    always @(*) begin
        cand_x        = player_x;
        cand_y        = player_y;
        out_of_bounds = 1'b0;

        case (move_dir)
            DIR_UP: begin
                if (player_y == 4'd0) begin
                    out_of_bounds = 1'b1;
                end else begin
                    cand_y = player_y - 4'd1;
                end
            end
            DIR_DOWN: begin
                if (player_y == 4'd15) begin
                    out_of_bounds = 1'b1;
                end else begin
                    cand_y = player_y + 4'd1;
                end
            end
            DIR_LEFT: begin
                if (player_x == 4'd0) begin
                    out_of_bounds = 1'b1;
                end else begin
                    cand_x = player_x - 4'd1;
                end
            end
            DIR_RIGHT: begin
                if (player_x == 4'd15) begin
                    out_of_bounds = 1'b1;
                end else begin
                    cand_x = player_x + 4'd1;
                end
            end
            default: begin
                out_of_bounds = 1'b1;
            end
        endcase
    end

    assign step_valid = move_valid && move_allow && !out_of_bounds && !target_is_wall;
    assign next_x     = step_valid ? cand_x : player_x;
    assign next_y     = step_valid ? cand_y : player_y;

endmodule
