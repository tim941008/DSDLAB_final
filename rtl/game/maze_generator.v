`timescale 1ns/1ps
// =============================================================================
// Module: maze_generator
// Description:
//   Hardware real-time 16x16 random maze generator using:
//     - Free-running 16-bit maximal-length LFSR (x^16 + x^14 + x^13 + x^11 + 1)
//       continuously advancing every clk so player start-press timing seeds it.
//     - Iterative 7x7 odd-cell DFS backtracker (cx, cy in 0..6 -> mx=2*cx+1,
//       my=2*cy+1) guaranteeing a 100% connected spanning tree over all 49
//       odd-coordinate rooms. Start (1,1) and Exit (13,13) are guaranteed
//       PATH(0) and reachable. Outer borders x=0,14,15 and y=0,14,15 stay WALL.
//     - BRAID_COUNT (default 8) random internal wall removals between adjacent
//       odd rooms to create loops, path variety, and energy-feasible routes.
//     - Collision-free 3-quadrant random battery placement on odd coordinates
//       (guaranteed distinct from each other, Start (1,1), and Exit (13,13)).
//
//   Timing: 1 (CLEAR) + 97 (DFS) + BRAID_COUNT (8) + 1 (DONE) = 107 cycles.
// Standard: Verilog-2001 (Quartus II 9.0 & Verilator WASM <=64-bit compatible)
// =============================================================================
module maze_generator #(
    parameter [15:0]  LFSR_SEED   = 16'hACE1,
    parameter integer BRAID_COUNT = 8
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       gen_start,
    output wire       gen_done,
    output reg        maze_clear_all,
    output reg        maze_wr_en1,
    output reg  [3:0] maze_wr_x1,
    output reg  [3:0] maze_wr_y1,
    output reg        maze_wr_val1,
    output reg        maze_wr_en2,
    output reg  [3:0] maze_wr_x2,
    output reg  [3:0] maze_wr_y2,
    output reg        maze_wr_val2,
    output reg  [3:0] bat0_x,
    output reg  [3:0] bat0_y,
    output reg  [3:0] bat1_x,
    output reg  [3:0] bat1_y,
    output reg  [3:0] bat2_x,
    output reg  [3:0] bat2_y
);

    // Generator FSM states
    localparam [2:0] GEN_IDLE  = 3'd0;
    localparam [2:0] GEN_CLEAR = 3'd1;
    localparam [2:0] GEN_DFS   = 3'd2;
    localparam [2:0] GEN_BRAID = 3'd3;
    localparam [2:0] GEN_DONE  = 3'd4;

    // -------------------------------------------------------------------------
    // Free-running 16-bit maximal-length LFSR
    // -------------------------------------------------------------------------
    reg [15:0] lfsr;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lfsr <= LFSR_SEED;
        end else begin
            lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
        end
    end

    // -------------------------------------------------------------------------
    // DFS state, visited 7x7 bitmap, explicit stack (49 entries), braid counter
    // -------------------------------------------------------------------------
    reg [2:0] state;
    reg [6:0] visited [0:6];
    reg [2:0] stack_x [0:48];
    reg [2:0] stack_y [0:48];
    reg [5:0] sp;
    reg [2:0] cur_x;
    reg [2:0] cur_y;
    reg [3:0] braid_cnt;

    assign gen_done = (state == GEN_DONE);

    // -------------------------------------------------------------------------
    // Combinational neighbor availability & clockwise selection from lfsr[1:0]
    // -------------------------------------------------------------------------
    wire [6:0] vis_cur_row;
    wire [6:0] vis_up_row;
    wire [6:0] vis_dn_row;

    assign vis_cur_row = visited[cur_y];
    assign vis_up_row  = (cur_y > 3'd0) ? visited[cur_y - 3'd1] : 7'b111_1111;
    assign vis_dn_row  = (cur_y < 3'd6) ? visited[cur_y + 3'd1] : 7'b111_1111;

    wire can_up;
    wire can_right;
    wire can_down;
    wire can_left;

    assign can_up    = (cur_y > 3'd0) && !vis_up_row[cur_x];
    assign can_right = (cur_x < 3'd6) && !vis_cur_row[cur_x + 3'd1];
    assign can_down  = (cur_y < 3'd6) && !vis_dn_row[cur_x];
    assign can_left  = (cur_x > 3'd0) && !vis_cur_row[cur_x - 3'd1];

    wire [3:0] can_vec;
    assign can_vec = {can_left, can_down, can_right, can_up};

    wire [1:0] d0;
    wire [1:0] d1;
    wire [1:0] d2;
    wire [1:0] d3;

    assign d0 = lfsr[1:0];
    assign d1 = lfsr[1:0] + 2'd1;
    assign d2 = lfsr[1:0] + 2'd2;
    assign d3 = lfsr[1:0] + 2'd3;

    reg       has_unvisited;
    reg [1:0] chosen_dir;

    always @(*) begin
        if (can_vec[d0]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d0;
        end else if (can_vec[d1]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d1;
        end else if (can_vec[d2]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d2;
        end else if (can_vec[d3]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d3;
        end else begin
            has_unvisited = 1'b0;
            chosen_dir    = 2'd0;
        end
    end

    // Target room & 16x16 wall/room coordinates for DFS step
    reg  [2:0] nxt_x;
    reg  [2:0] nxt_y;
    wire [3:0] cur_mx;
    wire [3:0] cur_my;
    reg  [3:0] dfs_wall_x;
    reg  [3:0] dfs_wall_y;
    reg  [3:0] dfs_targ_x;
    reg  [3:0] dfs_targ_y;

    assign cur_mx = {cur_x, 1'b1};
    assign cur_my = {cur_y, 1'b1};

    always @(*) begin
        nxt_x      = cur_x;
        nxt_y      = cur_y;
        dfs_wall_x = cur_mx;
        dfs_wall_y = cur_my;
        dfs_targ_x = cur_mx;
        dfs_targ_y = cur_my;
        case (chosen_dir)
            2'd0: begin // UP
                nxt_y      = cur_y - 3'd1;
                dfs_wall_y = cur_my - 4'd1;
                dfs_targ_y = cur_my - 4'd2;
            end
            2'd1: begin // RIGHT
                nxt_x      = cur_x + 3'd1;
                dfs_wall_x = cur_mx + 4'd1;
                dfs_targ_x = cur_mx + 4'd2;
            end
            2'd2: begin // DOWN
                nxt_y      = cur_y + 3'd1;
                dfs_wall_y = cur_my + 4'd1;
                dfs_targ_y = cur_my + 4'd2;
            end
            2'd3: begin // LEFT
                nxt_x      = cur_x - 3'd1;
                dfs_wall_x = cur_mx - 4'd1;
                dfs_targ_x = cur_mx - 4'd2;
            end
            default: begin
                nxt_x = cur_x;
                nxt_y = cur_y;
            end
        endcase
    end

    // -------------------------------------------------------------------------
    // Division-free braid wall coordinate generation (strictly inside 1..13)
    // -------------------------------------------------------------------------
    wire [2:0] braid_raw_a;
    wire [2:0] braid_raw_b;
    wire [2:0] braid_a; // 0..5 -> even coordinate 2,4,6,8,10,12
    wire [2:0] braid_b; // 0..6 -> odd  coordinate 1,3,5,7,9,11,13
    wire [3:0] braid_even_coord;
    wire [3:0] braid_odd_coord;
    wire [3:0] braid_wx;
    wire [3:0] braid_wy;

    assign braid_raw_a      = lfsr[3:1];
    assign braid_raw_b      = lfsr[6:4];
    assign braid_a          = (braid_raw_a >= 3'd6) ? (braid_raw_a - 3'd6) : braid_raw_a;
    assign braid_b          = (braid_raw_b == 3'd7) ? {1'b0, lfsr[8:7]} : braid_raw_b;
    assign braid_even_coord = {braid_a, 1'b0} + 4'd2;
    assign braid_odd_coord  = {braid_b, 1'b1};
    assign braid_wx         = lfsr[0] ? braid_odd_coord  : braid_even_coord;
    assign braid_wy         = lfsr[0] ? braid_even_coord : braid_odd_coord;

    // -------------------------------------------------------------------------
    // Combinational write interface to map_manager
    // -------------------------------------------------------------------------
    always @(*) begin
        maze_clear_all = 1'b0;
        maze_wr_en1    = 1'b0;
        maze_wr_x1     = 4'd0;
        maze_wr_y1     = 4'd0;
        maze_wr_val1   = 1'b0;
        maze_wr_en2    = 1'b0;
        maze_wr_x2     = 4'd0;
        maze_wr_y2     = 4'd0;
        maze_wr_val2   = 1'b0;

        case (state)
            GEN_CLEAR: begin
                // Clear all 256 cells to WALL(1) and carve Start (1,1) to PATH(0)
                maze_clear_all = 1'b1;
                maze_wr_en1    = 1'b1;
                maze_wr_x1     = 4'd1;
                maze_wr_y1     = 4'd1;
                maze_wr_val1   = 1'b0;
            end

            GEN_DFS: begin
                if (has_unvisited) begin
                    maze_wr_en1  = 1'b1;
                    maze_wr_x1   = dfs_wall_x;
                    maze_wr_y1   = dfs_wall_y;
                    maze_wr_val1 = 1'b0;
                    maze_wr_en2  = 1'b1;
                    maze_wr_x2   = dfs_targ_x;
                    maze_wr_y2   = dfs_targ_y;
                    maze_wr_val2 = 1'b0;
                end
            end

            GEN_BRAID: begin
                maze_wr_en1  = 1'b1;
                maze_wr_x1   = braid_wx;
                maze_wr_y1   = braid_wy;
                maze_wr_val1 = 1'b0;
            end

            default: begin
                maze_clear_all = 1'b0;
            end
        endcase
    end

    // -------------------------------------------------------------------------
    // Three-quadrant collision-free random battery coordinate mapping
    // -------------------------------------------------------------------------
    wire [2:0] next_bat0_cx;
    wire [2:0] next_bat0_cy;
    wire [2:0] next_bat1_cx;
    wire [2:0] next_bat1_cy;
    wire [2:0] next_bat2_cx;
    wire [2:0] next_bat2_cy;

    assign next_bat0_cx = 3'd3 + {1'b0, lfsr[1:0]};  // 3..6 -> x in {7,9,11,13}
    assign next_bat0_cy = {2'b00, lfsr[2]};          // 0..1 -> y in {1,3}
    assign next_bat1_cx = 3'd2 + {1'b0, lfsr[4:3]};  // 2..5 -> x in {5,7,9,11}
    assign next_bat1_cy = 3'd2 + {2'b00, lfsr[5]};   // 2..3 -> y in {5,7}
    assign next_bat2_cx = {1'b0, lfsr[7:6]};         // 0..3 -> x in {1,3,5,7}
    assign next_bat2_cy = 3'd4 + {2'b00, lfsr[8]};   // 4..5 -> y in {9,11}

    // -------------------------------------------------------------------------
    // Sequential Generator FSM
    // -------------------------------------------------------------------------
    integer vy;
    wire [6:0] nxt_x_mask;
    assign nxt_x_mask = (7'b000_0001 << nxt_x);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state     <= GEN_IDLE;
            sp        <= 6'd0;
            cur_x     <= 3'd0;
            cur_y     <= 3'd0;
            braid_cnt <= 4'd0;
            bat0_x    <= 4'd13;
            bat0_y    <= 4'd1;
            bat1_x    <= 4'd7;
            bat1_y    <= 4'd7;
            bat2_x    <= 4'd1;
            bat2_y    <= 4'd11;
            for (vy = 0; vy < 7; vy = vy + 1) begin
                visited[vy] <= 7'b000_0000;
            end
        end else begin
            case (state)
                GEN_IDLE: begin
                    if (gen_start) begin
                        state <= GEN_CLEAR;
                    end
                end

                GEN_CLEAR: begin
                    // Initialize 7x7 visited bitmap with Start (0,0) visited
                    for (vy = 0; vy < 7; vy = vy + 1) begin
                        if (vy == 0) begin
                            visited[vy] <= 7'b000_0001;
                        end else begin
                            visited[vy] <= 7'b000_0000;
                        end
                    end
                    cur_x      <= 3'd0;
                    cur_y      <= 3'd0;
                    stack_x[0] <= 3'd0;
                    stack_y[0] <= 3'd0;
                    sp         <= 6'd0;
                    braid_cnt  <= 4'd0;

                    // Latch 3 collision-free odd-coordinate battery spots
                    bat0_x     <= {next_bat0_cx, 1'b1};
                    bat0_y     <= {next_bat0_cy, 1'b1};
                    bat1_x     <= {next_bat1_cx, 1'b1};
                    bat1_y     <= {next_bat1_cy, 1'b1};
                    bat2_x     <= {next_bat2_cx, 1'b1};
                    bat2_y     <= {next_bat2_cy, 1'b1};

                    state      <= GEN_DFS;
                end

                GEN_DFS: begin
                    if (has_unvisited) begin
                        for (vy = 0; vy < 7; vy = vy + 1) begin
                            if (nxt_y == vy[2:0]) begin
                                visited[vy] <= visited[vy] | nxt_x_mask;
                            end
                        end
                        stack_x[sp + 6'd1] <= nxt_x;
                        stack_y[sp + 6'd1] <= nxt_y;
                        sp                 <= sp + 6'd1;
                        cur_x              <= nxt_x;
                        cur_y              <= nxt_y;
                    end else if (sp > 6'd0) begin
                        sp    <= sp - 6'd1;
                        cur_x <= stack_x[sp - 6'd1];
                        cur_y <= stack_y[sp - 6'd1];
                    end else begin
                        braid_cnt <= 4'd0;
                        if (BRAID_COUNT <= 0) begin
                            state <= GEN_DONE;
                        end else begin
                            state <= GEN_BRAID;
                        end
                    end
                end

                GEN_BRAID: begin
                    if (braid_cnt >= (BRAID_COUNT[3:0] - 4'd1)) begin
                        state <= GEN_DONE;
                    end else begin
                        braid_cnt <= braid_cnt + 4'd1;
                    end
                end

                GEN_DONE: begin
                    state <= GEN_IDLE;
                end

                default: begin
                    state <= GEN_IDLE;
                end
            endcase
        end
    end

endmodule
