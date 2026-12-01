`timescale 1ns/1ps
// =============================================================================
// Module: maze_generator
// Description:
//   Hardware real-time 16x16 random maze generator using:
//     - Free-running 16-bit maximal-length LFSR (x^16 + x^14 + x^13 + x^11 + 1)
//       stepped 4 bits per clock (gcd(4, 65535)=1 -> full 65,535-state period
//       with decorrelated consecutive outputs) seeded by player START timing.
//     - Iterative 7x7 odd-cell Growing-Tree generator (cx, cy in 0..6 ->
//       mx=2*cx+1, my=2*cy+1) with turn preference & 50% branch switching to
//       prevent long corridors while guaranteeing 100% spanning-tree
//       connectivity across all 49 odd rooms.
//     - Smart random wall-breaking (GEN_BRAID): tracks all 84 internal walls
//       (42 horizontal-passage + 42 vertical-passage) and breaks up to
//       BRAID_COUNT (default 10) intact walls, prioritizing long wall strips
//       while rejecting any break forming >= 3 collinear straight segments.
//     - Rim expansion (GEN_RIM, 27 cycles): carves navigable detours & alcoves
//       into x=14 and y=14 so outer borders (x=0,15 and y=0,15) are a uniform
//       1-cell-thick wall with zero 2x2 open blobs and 100% reachability.
//     - Lower-right triangle random Exit placement (9 odd-coordinate candidates
//       with x+y >= 20, strictly excluding (13,13), pairwise disjoint from
//       Start (1,1) and all 3 random batteries).
//     - Collision-free 3-quadrant random battery placement on odd coordinates.
//
//   Timing: 1 (CLEAR) + 97 (GT) + <=64 (BRAID) + 27 (RIM) + 1 (DONE) <= 190 cyc.
// Standard: Verilog-2001 (Quartus II 9.0 & Verilator WASM <=64-bit compatible)
// =============================================================================
module maze_generator #(
    parameter [15:0]  LFSR_SEED       = 16'hACE1,
    parameter integer BRAID_COUNT     = 10,
    parameter integer MAX_BRAID_TRIES = 64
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
    output reg  [3:0] bat2_y,
    output reg  [3:0] exit_x,
    output reg  [3:0] exit_y
);

    // Generator FSM states
    localparam [2:0] GEN_IDLE  = 3'd0;
    localparam [2:0] GEN_CLEAR = 3'd1;
    localparam [2:0] GEN_DFS   = 3'd2;
    localparam [2:0] GEN_BRAID = 3'd3;
    localparam [2:0] GEN_RIM   = 3'd4;
    localparam [2:0] GEN_DONE  = 3'd5;

    // -------------------------------------------------------------------------
    // Free-running 16-bit maximal-length LFSR (4-bit parallel advance per clk)
    // -------------------------------------------------------------------------
    reg  [15:0] lfsr;
    wire        lfsr_f0;
    wire        lfsr_f1;
    wire        lfsr_f2;
    wire        lfsr_f3;

    assign lfsr_f0 = lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10];
    assign lfsr_f1 = lfsr[14] ^ lfsr[12] ^ lfsr[11] ^ lfsr[9];
    assign lfsr_f2 = lfsr[13] ^ lfsr[11] ^ lfsr[10] ^ lfsr[8];
    assign lfsr_f3 = lfsr[12] ^ lfsr[10] ^ lfsr[9]  ^ lfsr[7];

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lfsr <= LFSR_SEED;
        end else begin
            lfsr <= {lfsr[11:0], lfsr_f0, lfsr_f1, lfsr_f2, lfsr_f3};
        end
    end

    // -------------------------------------------------------------------------
    // DFS state, visited 7x7 bitmap, explicit stack (49 entries),
    // internal wall bitmaps (84 bits total), and braiding counters
    // -------------------------------------------------------------------------
    reg [2:0] state;
    reg [6:0] visited [0:6];
    reg [5:0] wall_e  [0:6]; // 1 = intact vertical wall between (cx,cy) and (cx+1,cy)
    reg [6:0] wall_s  [0:5]; // 1 = intact horizontal wall between (cx,cy) and (cx,cy+1)
    reg [2:0] stack_x [0:48];
    reg [2:0] stack_y [0:48];
    reg [5:0] sp;
    reg [2:0] cur_x;
    reg [2:0] cur_y;
    reg [3:0] braid_cnt;
    reg [6:0] braid_try_cnt;
    reg [4:0] rim_step;
    reg       prev_rim_carved;
    reg [6:0] rim_r_odd;
    reg [6:0] rim_b_odd;

    assign gen_done = (state == GEN_DONE);

    // -------------------------------------------------------------------------
    // Combinational neighbor availability & anti-long-corridor turn preference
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

    // Check whether carving each direction extends an already-open collinear passage
    wire [5:0] cur_we_row;
    wire [6:0] cur_ws_dn_row;
    wire [6:0] cur_ws_up_row;
    wire       ext_up;
    wire       ext_right;
    wire       ext_down;
    wire       ext_left;
    wire [3:0] can_turn_vec;
    wire [3:0] sel_vec;

    assign cur_we_row    = wall_e[cur_y];
    assign cur_ws_dn_row = (cur_y < 3'd6) ? wall_s[cur_y]        : 7'b111_1111;
    assign cur_ws_up_row = (cur_y > 3'd0) ? wall_s[cur_y - 3'd1] : 7'b111_1111;

    assign ext_up    = (cur_y < 3'd6) && !cur_ws_dn_row[cur_x];
    assign ext_down  = (cur_y > 3'd0) && !cur_ws_up_row[cur_x];
    assign ext_right = (cur_x > 3'd0) && !cur_we_row[cur_x - 3'd1];
    assign ext_left  = (cur_x < 3'd6) && !cur_we_row[cur_x];

    // Prefer non-collinear (turning) neighbors whenever available to avoid long corridors
    assign can_turn_vec = can_vec & ~{ext_left, ext_down, ext_right, ext_up};
    assign sel_vec      = (can_turn_vec != 4'b0000) ? can_turn_vec : can_vec;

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
        if (sel_vec[d0]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d0;
        end else if (sel_vec[d1]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d1;
        end else if (sel_vec[d2]) begin
            has_unvisited = 1'b1;
            chosen_dir    = d2;
        end else if (sel_vec[d3]) begin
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
    // Smart anti-long-strip braid wall selection (strictly inside 1..13)
    // Rejects already-open walls and any break creating >=3 collinear segments.
    // -------------------------------------------------------------------------
    wire       braid_orient; // 0 = break wall_e[b][a], 1 = break wall_s[a][b]
    wire [2:0] braid_raw_a;
    wire [2:0] braid_raw_b;
    wire [2:0] braid_a;      // 0..5 -> even coordinate 2,4,6,8,10,12
    wire [2:0] braid_b;      // 0..6 -> odd  coordinate 1,3,5,7,9,11,13
    wire [3:0] braid_even_coord;
    wire [3:0] braid_odd_coord;
    wire [3:0] braid_wx;
    wire [3:0] braid_wy;

    assign braid_orient     = lfsr[0];
    assign braid_raw_a      = lfsr[3:1];
    assign braid_raw_b      = lfsr[6:4];
    assign braid_a          = (braid_raw_a >= 3'd6) ? (braid_raw_a - 3'd6) : braid_raw_a;
    assign braid_b          = (braid_raw_b == 3'd7) ? {1'b0, lfsr[8:7]} : braid_raw_b;
    assign braid_even_coord = {braid_a, 1'b0} + 4'd2;
    assign braid_odd_coord  = {braid_b, 1'b1};
    assign braid_wx         = braid_orient ? braid_odd_coord  : braid_even_coord;
    assign braid_wy         = braid_orient ? braid_even_coord : braid_odd_coord;

    // Horizontal-passage wall check (wall_e[braid_b][braid_a])
    // Visually a vertical wall segment; also check if part of a vertical wall strip
    wire [5:0] we_row;
    wire [5:0] we_up_row;
    wire [5:0] we_dn_row;
    wire       we_intact;
    wire       we_l1_open;
    wire       we_l2_open;
    wire       we_r1_open;
    wire       we_r2_open;
    wire       we_makes_long;
    wire       we_in_wall_strip;

    assign we_row           = wall_e[braid_b];
    assign we_up_row        = (braid_b > 3'd0) ? wall_e[braid_b - 3'd1] : 6'b11_1111;
    assign we_dn_row        = (braid_b < 3'd6) ? wall_e[braid_b + 3'd1] : 6'b11_1111;
    assign we_intact        = we_row[braid_a];
    assign we_l1_open       = (braid_a > 3'd0) ? !we_row[braid_a - 3'd1] : 1'b0;
    assign we_l2_open       = (braid_a > 3'd1) ? !we_row[braid_a - 3'd2] : 1'b0;
    assign we_r1_open       = (braid_a < 3'd5) ? !we_row[braid_a + 3'd1] : 1'b0;
    assign we_r2_open       = (braid_a < 3'd4) ? !we_row[braid_a + 3'd2] : 1'b0;
    assign we_makes_long    = (we_l1_open && we_r1_open) ||
                              (we_l1_open && we_l2_open) ||
                              (we_r1_open && we_r2_open);
    assign we_in_wall_strip = we_up_row[braid_a] && we_dn_row[braid_a];

    // Vertical-passage wall check (wall_s[braid_a][braid_b])
    // Visually a horizontal wall segment; also check if part of a horizontal wall strip
    wire [6:0] ws_cur_row;
    wire [6:0] ws_u1_row;
    wire [6:0] ws_u2_row;
    wire [6:0] ws_d1_row;
    wire [6:0] ws_d2_row;
    wire       ws_intact;
    wire       ws_u1_open;
    wire       ws_u2_open;
    wire       ws_d1_open;
    wire       ws_d2_open;
    wire       ws_makes_long;
    wire       ws_in_wall_strip;

    assign ws_cur_row       = wall_s[braid_a];
    assign ws_u1_row        = (braid_a > 3'd0) ? wall_s[braid_a - 3'd1] : 7'b111_1111;
    assign ws_u2_row        = (braid_a > 3'd1) ? wall_s[braid_a - 3'd2] : 7'b111_1111;
    assign ws_d1_row        = (braid_a < 3'd5) ? wall_s[braid_a + 3'd1] : 7'b111_1111;
    assign ws_d2_row        = (braid_a < 3'd4) ? wall_s[braid_a + 3'd2] : 7'b111_1111;
    assign ws_intact        = ws_cur_row[braid_b];
    assign ws_u1_open       = !ws_u1_row[braid_b];
    assign ws_u2_open       = !ws_u2_row[braid_b];
    assign ws_d1_open       = !ws_d1_row[braid_b];
    assign ws_d2_open       = !ws_d2_row[braid_b];
    assign ws_makes_long    = (ws_u1_open && ws_d1_open) ||
                              (ws_u1_open && ws_u2_open) ||
                              (ws_d1_open && ws_d2_open);
    assign ws_in_wall_strip = ((braid_b > 3'd0) ? ws_cur_row[braid_b - 3'd1] : 1'b1) &&
                              ((braid_b < 3'd6) ? ws_cur_row[braid_b + 3'd1] : 1'b1);

    // First half of braid tries specifically shatter long wall strips;
    // second half allows any intact wall that does not form a long corridor.
    wire braid_strip_only;
    wire braid_valid;
    assign braid_strip_only = (braid_try_cnt < 7'd36);
    assign braid_valid      = braid_orient
                              ? (ws_intact && !ws_makes_long && (!braid_strip_only || ws_in_wall_strip))
                              : (we_intact && !we_makes_long && (!braid_strip_only || we_in_wall_strip));

    // -------------------------------------------------------------------------
    // Rim expansion helpers (carves x=14 and y=14 so outer wall is 1-cell thick
    // on all 4 sides x=0,15 / y=0,15, with zero 2x2 open blobs & no long strips)
    // -------------------------------------------------------------------------
    wire [2:0] rim_k_re; // 0..5 for steps 0..5  (right edge even y = 2k+2)
    wire [2:0] rim_k_ro; // 0..6 for steps 6..12 (right edge odd  y = 2k+1)
    wire [2:0] rim_k_be; // 0..5 for steps 13..18 (bottom edge even x = 2k+2)
    wire [2:0] rim_k_bo; // 0..6 for steps 19..25 (bottom edge odd  x = 2k+1)

    assign rim_k_re = rim_step[2:0];
    assign rim_k_ro = rim_step - 5'd6;
    assign rim_k_be = rim_step - 5'd13;
    assign rim_k_bo = rim_step - 5'd19;

    wire [6:0] rim_ws_row;
    wire       rim_re_wall_adj;
    wire       rim_re_carve;
    wire       rim_ro_carve;
    wire       rim_be_wall_adj;
    wire       rim_be_carve;
    wire       rim_bo_carve;
    wire       rim_corner_carve;

    assign rim_ws_row       = (rim_k_re < 3'd6) ? wall_s[rim_k_re] : 7'b000_0000;
    assign rim_re_wall_adj  = rim_ws_row[6]; // wall at (13, 2k+2)
    assign rim_re_carve     = rim_re_wall_adj && !prev_rim_carved;
    assign rim_ro_carve     = rim_r_odd[rim_k_ro] || lfsr[0];

    assign rim_be_wall_adj  = (rim_k_be < 3'd6) ? wall_e[6][rim_k_be] : 1'b0; // wall at (2k+2, 13)
    assign rim_be_carve     = rim_be_wall_adj && !prev_rim_carved;
    assign rim_bo_carve     = rim_b_odd[rim_k_bo] || lfsr[0];

    assign rim_corner_carve = rim_r_odd[6] ^ rim_b_odd[6];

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
                // Clear all 256 cells to WALL(1) and carve center seed (7,7) to PATH(0)
                maze_clear_all = 1'b1;
                maze_wr_en1    = 1'b1;
                maze_wr_x1     = 4'd7;
                maze_wr_y1     = 4'd7;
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
                if (braid_valid) begin
                    maze_wr_en1  = 1'b1;
                    maze_wr_x1   = braid_wx;
                    maze_wr_y1   = braid_wy;
                    maze_wr_val1 = 1'b0;
                end
            end

            GEN_RIM: begin
                if (rim_step <= 5'd5) begin
                    if (rim_re_carve) begin
                        maze_wr_en1  = 1'b1;
                        maze_wr_x1   = 4'd14;
                        maze_wr_y1   = {rim_k_re, 1'b0} + 4'd2;
                        maze_wr_val1 = 1'b0;
                        maze_wr_en2  = 1'b1;
                        maze_wr_x2   = 4'd14;
                        maze_wr_y2   = {rim_k_re, 1'b1};
                        maze_wr_val2 = 1'b0;
                    end
                end else if (rim_step <= 5'd12) begin
                    if (rim_ro_carve) begin
                        maze_wr_en1  = 1'b1;
                        maze_wr_x1   = 4'd14;
                        maze_wr_y1   = {rim_k_ro, 1'b1};
                        maze_wr_val1 = 1'b0;
                    end
                end else if (rim_step <= 5'd18) begin
                    if (rim_be_carve) begin
                        maze_wr_en1  = 1'b1;
                        maze_wr_x1   = {rim_k_be, 1'b0} + 4'd2;
                        maze_wr_y1   = 4'd14;
                        maze_wr_val1 = 1'b0;
                        maze_wr_en2  = 1'b1;
                        maze_wr_x2   = {rim_k_be, 1'b1};
                        maze_wr_y2   = 4'd14;
                        maze_wr_val2 = 1'b0;
                    end
                end else if (rim_step <= 5'd25) begin
                    if (rim_bo_carve) begin
                        maze_wr_en1  = 1'b1;
                        maze_wr_x1   = {rim_k_bo, 1'b1};
                        maze_wr_y1   = 4'd14;
                        maze_wr_val1 = 1'b0;
                    end
                end else if (rim_step == 5'd26) begin
                    if (rim_corner_carve) begin
                        maze_wr_en1  = 1'b1;
                        maze_wr_x1   = 4'd14;
                        maze_wr_y1   = 4'd14;
                        maze_wr_val1 = 1'b0;
                    end
                end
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
    // Lower-right triangle random Exit mapping (9 odd-cell candidates:
    // cx + cy >= 9, strictly excluding (6,6) = (13,13), disjoint from Start & Bats)
    // -------------------------------------------------------------------------
    wire [3:0] exit_raw;
    wire [3:0] exit_idx;
    reg  [3:0] next_exit_x;
    reg  [3:0] next_exit_y;

    assign exit_raw = lfsr[15:12];
    assign exit_idx = (exit_raw >= 4'd9) ? (exit_raw - 4'd9) : exit_raw;

    always @(*) begin
        case (exit_idx)
            4'd0: begin next_exit_x = 4'd13; next_exit_y = 4'd7;  end // (cx=6, cy=3)
            4'd1: begin next_exit_x = 4'd11; next_exit_y = 4'd9;  end // (cx=5, cy=4)
            4'd2: begin next_exit_x = 4'd13; next_exit_y = 4'd9;  end // (cx=6, cy=4)
            4'd3: begin next_exit_x = 4'd9;  next_exit_y = 4'd11; end // (cx=4, cy=5)
            4'd4: begin next_exit_x = 4'd11; next_exit_y = 4'd11; end // (cx=5, cy=5)
            4'd5: begin next_exit_x = 4'd13; next_exit_y = 4'd11; end // (cx=6, cy=5)
            4'd6: begin next_exit_x = 4'd7;  next_exit_y = 4'd13; end // (cx=3, cy=6)
            4'd7: begin next_exit_x = 4'd9;  next_exit_y = 4'd13; end // (cx=4, cy=6)
            default: begin next_exit_x = 4'd11; next_exit_y = 4'd13; end // (cx=5, cy=6)
        endcase
    end

    // -------------------------------------------------------------------------
    // Sequential Generator FSM
    // -------------------------------------------------------------------------
    integer    vy;
    wire [6:0] nxt_x_mask;
    wire [5:0] cur_x_e_mask;
    wire [5:0] prev_x_e_mask;
    wire [6:0] cur_x_s_mask;
    wire [5:0] braid_a_e_mask;
    wire [6:0] braid_b_s_mask;

    assign nxt_x_mask     = (7'b000_0001 << nxt_x);
    assign cur_x_e_mask   = (6'b00_0001  << cur_x);
    assign prev_x_e_mask  = (6'b00_0001  << (cur_x - 3'd1));
    assign cur_x_s_mask   = (7'b000_0001 << cur_x);
    assign braid_a_e_mask = (6'b00_0001  << braid_a);
    assign braid_b_s_mask = (7'b000_0001 << braid_b);

    wire [5:0] gt_rand_idx;
    wire       gt_do_switch;

    assign gt_rand_idx  = (lfsr[9:4] <= sp) ? lfsr[9:4] : {1'b0, sp[5:1]};
    assign gt_do_switch = lfsr[3] && (sp >= 6'd2);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state         <= GEN_IDLE;
            sp            <= 6'd0;
            cur_x         <= 3'd0;
            cur_y         <= 3'd0;
            braid_cnt       <= 4'd0;
            braid_try_cnt   <= 7'd0;
            rim_step        <= 5'd0;
            prev_rim_carved <= 1'b0;
            rim_r_odd       <= 7'b000_0000;
            rim_b_odd       <= 7'b000_0000;
            bat0_x          <= 4'd13;
            bat0_y        <= 4'd1;
            bat1_x        <= 4'd7;
            bat1_y        <= 4'd7;
            bat2_x        <= 4'd1;
            bat2_y        <= 4'd11;
            exit_x        <= 4'd11;
            exit_y        <= 4'd11;
            for (vy = 0; vy < 7; vy = vy + 1) begin
                visited[vy] <= 7'b000_0000;
                wall_e[vy]  <= 6'b11_1111;
            end
            for (vy = 0; vy < 6; vy = vy + 1) begin
                wall_s[vy]  <= 7'b111_1111;
            end
        end else begin
            case (state)
                GEN_IDLE: begin
                    if (gen_start) begin
                        state <= GEN_CLEAR;
                    end
                end

                GEN_CLEAR: begin
                    // Initialize 7x7 visited bitmap with center room (3,3) visited & all walls intact
                    for (vy = 0; vy < 7; vy = vy + 1) begin
                        if (vy == 3) begin
                            visited[vy] <= 7'b000_1000;
                        end else begin
                            visited[vy] <= 7'b000_0000;
                        end
                        wall_e[vy] <= 6'b11_1111;
                    end
                    for (vy = 0; vy < 6; vy = vy + 1) begin
                        wall_s[vy] <= 7'b111_1111;
                    end
                    cur_x         <= 3'd3;
                    cur_y         <= 3'd3;
                    stack_x[0]    <= 3'd3;
                    stack_y[0]    <= 3'd3;
                    sp            <= 6'd0;
                    braid_cnt       <= 4'd0;
                    braid_try_cnt   <= 7'd0;
                    rim_step        <= 5'd0;
                    prev_rim_carved <= 1'b0;
                    rim_r_odd       <= 7'b000_0000;
                    rim_b_odd       <= 7'b000_0000;

                    // Latch 3 collision-free batteries & lower-right triangle Exit
                    bat0_x        <= {next_bat0_cx, 1'b1};
                    bat0_y        <= {next_bat0_cy, 1'b1};
                    bat1_x        <= {next_bat1_cx, 1'b1};
                    bat1_y        <= {next_bat1_cy, 1'b1};
                    bat2_x        <= {next_bat2_cx, 1'b1};
                    bat2_y        <= {next_bat2_cy, 1'b1};
                    exit_x        <= next_exit_x;
                    exit_y        <= next_exit_y;

                    state         <= GEN_DFS;
                end

                GEN_DFS: begin
                    if (has_unvisited) begin
                        for (vy = 0; vy < 7; vy = vy + 1) begin
                            if (nxt_y == vy[2:0]) begin
                                visited[vy] <= visited[vy] | nxt_x_mask;
                            end
                            if (cur_y == vy[2:0]) begin
                                if (chosen_dir == 2'd1) begin
                                    wall_e[vy] <= wall_e[vy] & ~cur_x_e_mask;
                                end else if (chosen_dir == 2'd3) begin
                                    wall_e[vy] <= wall_e[vy] & ~prev_x_e_mask;
                                end
                            end
                        end
                        for (vy = 0; vy < 6; vy = vy + 1) begin
                            if ((chosen_dir == 2'd0) && ((cur_y - 3'd1) == vy[2:0])) begin
                                wall_s[vy] <= wall_s[vy] & ~cur_x_s_mask;
                            end else if ((chosen_dir == 2'd2) && (cur_y == vy[2:0])) begin
                                wall_s[vy] <= wall_s[vy] & ~cur_x_s_mask;
                            end
                        end

                        if (gt_do_switch) begin
                            // Growing-Tree branch switch: stash new room at gt_rand_idx
                            // and resume from the older active room to prevent long corridors
                            stack_x[gt_rand_idx] <= nxt_x;
                            stack_y[gt_rand_idx] <= nxt_y;
                            stack_x[sp + 6'd1]   <= stack_x[gt_rand_idx];
                            stack_y[sp + 6'd1]   <= stack_y[gt_rand_idx];
                            cur_x                <= stack_x[gt_rand_idx];
                            cur_y                <= stack_y[gt_rand_idx];
                        end else begin
                            stack_x[sp + 6'd1] <= nxt_x;
                            stack_y[sp + 6'd1] <= nxt_y;
                            cur_x              <= nxt_x;
                            cur_y              <= nxt_y;
                        end
                        sp <= sp + 6'd1;
                    end else if (sp > 6'd0) begin
                        sp    <= sp - 6'd1;
                        cur_x <= stack_x[sp - 6'd1];
                        cur_y <= stack_y[sp - 6'd1];
                    end else begin
                        braid_cnt     <= 4'd0;
                        braid_try_cnt <= 7'd0;
                        if (BRAID_COUNT <= 0) begin
                            rim_step        <= 5'd0;
                            prev_rim_carved <= 1'b0;
                            rim_r_odd       <= 7'b000_0000;
                            rim_b_odd       <= 7'b000_0000;
                            state           <= GEN_RIM;
                        end else begin
                            state <= GEN_BRAID;
                        end
                    end
                end

                GEN_BRAID: begin
                    if (braid_valid) begin
                        if (!braid_orient) begin
                            for (vy = 0; vy < 7; vy = vy + 1) begin
                                if (braid_b == vy[2:0]) begin
                                    wall_e[vy] <= wall_e[vy] & ~braid_a_e_mask;
                                end
                            end
                        end else begin
                            for (vy = 0; vy < 6; vy = vy + 1) begin
                                if (braid_a == vy[2:0]) begin
                                    wall_s[vy] <= wall_s[vy] & ~braid_b_s_mask;
                                end
                            end
                        end
                    end

                    if ((braid_valid && (braid_cnt >= (BRAID_COUNT[3:0] - 4'd1))) ||
                        (braid_try_cnt >= (MAX_BRAID_TRIES[6:0] - 7'd1))) begin
                        rim_step        <= 5'd0;
                        prev_rim_carved <= 1'b0;
                        rim_r_odd       <= 7'b000_0000;
                        rim_b_odd       <= 7'b000_0000;
                        state           <= GEN_RIM;
                    end else begin
                        if (braid_valid) begin
                            braid_cnt <= braid_cnt + 4'd1;
                        end
                        braid_try_cnt <= braid_try_cnt + 7'd1;
                    end
                end

                GEN_RIM: begin
                    if (rim_step <= 5'd5) begin
                        if (rim_re_carve) begin
                            rim_r_odd       <= rim_r_odd | (7'b000_0001 << rim_k_re)
                                                         | (7'b000_0001 << (rim_k_re + 3'd1));
                            prev_rim_carved <= 1'b1;
                        end else begin
                            prev_rim_carved <= 1'b0;
                        end
                        rim_step <= rim_step + 5'd1;
                    end else if (rim_step <= 5'd12) begin
                        if (rim_ro_carve) begin
                            rim_r_odd <= rim_r_odd | (7'b000_0001 << rim_k_ro);
                        end
                        if (rim_step == 5'd12) begin
                            prev_rim_carved <= 1'b0;
                        end
                        rim_step <= rim_step + 5'd1;
                    end else if (rim_step <= 5'd18) begin
                        if (rim_be_carve) begin
                            rim_b_odd       <= rim_b_odd | (7'b000_0001 << rim_k_be)
                                                         | (7'b000_0001 << (rim_k_be + 3'd1));
                            prev_rim_carved <= 1'b1;
                        end else begin
                            prev_rim_carved <= 1'b0;
                        end
                        rim_step <= rim_step + 5'd1;
                    end else if (rim_step <= 5'd25) begin
                        if (rim_bo_carve) begin
                            rim_b_odd <= rim_b_odd | (7'b000_0001 << rim_k_bo);
                        end
                        rim_step <= rim_step + 5'd1;
                    end else begin
                        state <= GEN_DONE;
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
