`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_maze_generator
// Description:
//   Self-checking mathematical verification for hardware real-time random maze
//   generator (`maze_generator` + `map_manager`):
//     - Triggers 10 random maze generations at different LFSR timestamps
//     - For EVERY maze verifies:
//       1. Completes in < 220 clocks with 1-cycle `gen_done`
//       2. Outer borders (x=0,15 and y=0,15) are 100% 1-cell-thick WALL (1),
//          and rim cells x=14 / y=14 contain navigable paths (no double-thick wall)
//       3. Zero 2x2 open blobs anywhere in the 16x16 maze
//       4. All 256 cells satisfy `is_wall === row_wall[15 - x]` (no mirroring)
//       5. Start (1,1), Exit (exit_x,exit_y), Bat0, Bat1, Bat2 are all PATH (0)
//          and all 5 coordinates are pairwise distinct
//       6. Exit is strictly inside lower-right triangle (odd x,y in 7..13,
//          x + y >= 20) and NEVER at (13,13)
//       7. Real BFS from (1,1) proves 100% reachability of EVERY open cell
//          (including x=14/y=14 rim cells), dynamic Exit, and all 3 batteries
//     - Verifies generated mazes and exit positions vary across runs
// Standard: Verilog-2001 (0 errors / 0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_maze_generator;

    localparam integer NUM_MAZES = 10;

    reg         clk;
    reg         rst;
    reg         gen_start;
    wire        gen_done;

    wire        maze_clear_all;
    wire        maze_wr_en1;
    wire [3:0]  maze_wr_x1;
    wire [3:0]  maze_wr_y1;
    wire        maze_wr_val1;
    wire        maze_wr_en2;
    wire [3:0]  maze_wr_x2;
    wire [3:0]  maze_wr_y2;
    wire        maze_wr_val2;

    wire [3:0]  bat0_x, bat0_y;
    wire [3:0]  bat1_x, bat1_y;
    wire [3:0]  bat2_x, bat2_y;
    wire [3:0]  exit_x, exit_y;

    reg  [3:0]  query_x;
    reg  [3:0]  query_y;
    wire        is_wall;
    reg  [3:0]  scan_row;
    wire [15:0] row_wall;

    maze_generator u_gen (
        .clk            (clk),
        .rst            (rst),
        .gen_start      (gen_start),
        .gen_done       (gen_done),
        .maze_clear_all (maze_clear_all),
        .maze_wr_en1    (maze_wr_en1),
        .maze_wr_x1     (maze_wr_x1),
        .maze_wr_y1     (maze_wr_y1),
        .maze_wr_val1   (maze_wr_val1),
        .maze_wr_en2    (maze_wr_en2),
        .maze_wr_x2     (maze_wr_x2),
        .maze_wr_y2     (maze_wr_y2),
        .maze_wr_val2   (maze_wr_val2),
        .bat0_x         (bat0_x),
        .bat0_y         (bat0_y),
        .bat1_x         (bat1_x),
        .bat1_y         (bat1_y),
        .bat2_x         (bat2_x),
        .bat2_y         (bat2_y),
        .exit_x         (exit_x),
        .exit_y         (exit_y)
    );

    map_manager u_map (
        .clk       (clk),
        .rst       (rst),
        .clear_all (maze_clear_all),
        .wr_en1    (maze_wr_en1),
        .wr_x1     (maze_wr_x1),
        .wr_y1     (maze_wr_y1),
        .wr_val1   (maze_wr_val1),
        .wr_en2    (maze_wr_en2),
        .wr_x2     (maze_wr_x2),
        .wr_y2     (maze_wr_y2),
        .wr_val2   (maze_wr_val2),
        .query_x   (query_x),
        .query_y   (query_y),
        .is_wall   (is_wall),
        .scan_row  (scan_row),
        .row_wall  (row_wall)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Snapshots for randomness comparison across runs
    reg [15:0] maze_snap [0:NUM_MAZES-1][0:15];
    reg [3:0]  exit_snap_x [0:NUM_MAZES-1];
    reg [3:0]  exit_snap_y [0:NUM_MAZES-1];

    // BFS buffers
    reg [15:0] cur_grid [0:15];
    integer    dist_arr [0:255];
    integer    q_x      [0:255];
    integer    q_y      [0:255];
    integer    q_head;
    integer    q_tail;

    integer    errors;
    integer    run_idx;
    integer    cyc;
    integer    x, y;
    integer    cx, cy, nx, ny, d;
    integer    dx, dy;
    integer    idx_cur, idx_nxt;
    integer    d_exit, d_b0, d_b1, d_b2;
    integer    open_cells, rim_r_open, rim_b_open, blob_count, unreachable_open;
    integer    cur_run, max_run, worst_run_all;
    integer    a, b, r, diff_found, distinct_pairs, distinct_exits;
    integer    wait_gaps [0:NUM_MAZES-1];

    task run_bfs;
        begin
            for (idx_cur = 0; idx_cur < 256; idx_cur = idx_cur + 1) begin
                dist_arr[idx_cur] = -1;
            end
            q_head = 0;
            q_tail = 0;

            if (cur_grid[1][14] == 1'b0) begin
                dist_arr[1 * 16 + 1] = 0;
                q_x[q_tail] = 1;
                q_y[q_tail] = 1;
                q_tail = q_tail + 1;
            end

            while (q_head < q_tail) begin
                cx = q_x[q_head];
                cy = q_y[q_head];
                q_head = q_head + 1;
                idx_cur = cy * 16 + cx;

                for (d = 0; d < 4; d = d + 1) begin
                    dx = (d == 1) ? 1 : ((d == 3) ? -1 : 0);
                    dy = (d == 2) ? 1 : ((d == 0) ? -1 : 0);
                    nx = cx + dx;
                    ny = cy + dy;
                    if (nx >= 0 && nx < 16 && ny >= 0 && ny < 16) begin
                        idx_nxt = ny * 16 + nx;
                        if (cur_grid[ny][15 - nx] == 1'b0 && dist_arr[idx_nxt] == -1) begin
                            dist_arr[idx_nxt] = dist_arr[idx_cur] + 1;
                            q_x[q_tail] = nx;
                            q_y[q_tail] = ny;
                            q_tail = q_tail + 1;
                        end
                    end
                end
            end
        end
    endtask

    initial begin
        $dumpfile("sim/tb_maze_generator.vcd");
        $dumpvars(0, tb_maze_generator);

        errors        = 0;
        worst_run_all = 0;
        rst           = 1'b1;
        gen_start     = 1'b0;
        query_x       = 4'd0;
        query_y       = 4'd0;
        scan_row      = 4'd0;

        wait_gaps[0] = 3;
        wait_gaps[1] = 19;
        wait_gaps[2] = 61;
        wait_gaps[3] = 137;
        wait_gaps[4] = 283;
        wait_gaps[5] = 47;
        wait_gaps[6] = 89;
        wait_gaps[7] = 173;
        wait_gaps[8] = 229;
        wait_gaps[9] = 311;

        repeat (2) @(posedge clk);
        rst = 1'b0;

        for (run_idx = 0; run_idx < NUM_MAZES; run_idx = run_idx + 1) begin
            // Advance free-running LFSR by varied prime cycle counts
            repeat (wait_gaps[run_idx]) @(posedge clk);

            // Pulse gen_start for 1 cycle
            @(negedge clk);
            gen_start = 1'b1;
            @(posedge clk);
            @(negedge clk);
            gen_start = 1'b0;

            // Count cycles until gen_done (must be < 220)
            cyc = 0;
            while (!gen_done && cyc < 220) begin
                @(posedge clk);
                #1;
                cyc = cyc + 1;
            end

            if (!gen_done || cyc >= 220) begin
                $display("[FAIL] Maze #%0d: gen_done timeout (cyc=%0d)", run_idx + 1, cyc);
                errors = errors + 1;
            end

            // Verify gen_done is a 1-cycle pulse
            @(posedge clk);
            #1;
            if (gen_done !== 1'b0) begin
                $display("[FAIL] Maze #%0d: gen_done stayed high > 1 cycle", run_idx + 1);
                errors = errors + 1;
            end

            exit_snap_x[run_idx] = exit_x;
            exit_snap_y[run_idx] = exit_y;

            // Read all 256 cells and check single-cell vs row-query consistency
            open_cells = 0;
            rim_r_open = 0;
            rim_b_open = 0;
            for (y = 0; y < 16; y = y + 1) begin
                scan_row = y[3:0];
                query_y  = y[3:0];
                #1;
                cur_grid[y]           = row_wall;
                maze_snap[run_idx][y] = row_wall;
                for (x = 0; x < 16; x = x + 1) begin
                    query_x = x[3:0];
                    #1;
                    if (is_wall !== row_wall[15 - x]) begin
                        $display("[FAIL] Maze #%0d: mirror mismatch at (%0d,%0d)", run_idx + 1, x, y);
                        errors = errors + 1;
                    end
                    if (is_wall == 1'b0) begin
                        open_cells = open_cells + 1;
                        if (x == 14) rim_r_open = rim_r_open + 1;
                        if (y == 14) rim_b_open = rim_b_open + 1;
                    end
                    // Outer 1-cell borders x=0,15 and y=0,15 MUST be WALL (1)
                    if (x == 0 || x == 15 || y == 0 || y == 15) begin
                        if (is_wall !== 1'b1) begin
                            $display("[FAIL] Maze #%0d: border (%0d,%0d) not WALL!", run_idx + 1, x, y);
                            errors = errors + 1;
                        end
                    end
                end
            end

            // Verify x=14 and y=14 have carved paths (no solid double-thick outer wall)
            if (rim_r_open == 0 || rim_b_open == 0) begin
                $display("[FAIL] Maze #%0d: rim not expanded (rim_r=%0d, rim_b=%0d)",
                         run_idx + 1, rim_r_open, rim_b_open);
                errors = errors + 1;
            end

            // Verify ZERO 2x2 open blobs anywhere in the 16x16 maze
            blob_count = 0;
            for (y = 0; y < 15; y = y + 1) begin
                for (x = 0; x < 15; x = x + 1) begin
                    if (cur_grid[y][15 - x] == 1'b0 &&
                        cur_grid[y][14 - x] == 1'b0 &&
                        cur_grid[y + 1][15 - x] == 1'b0 &&
                        cur_grid[y + 1][14 - x] == 1'b0) begin
                        blob_count = blob_count + 1;
                    end
                end
            end
            if (blob_count != 0) begin
                $display("[FAIL] Maze #%0d: found %0d 2x2 open blob(s)!", run_idx + 1, blob_count);
                errors = errors + 1;
            end

            // Measure max consecutive horizontal/vertical open straight corridor length
            max_run = 0;
            for (y = 1; y <= 13; y = y + 2) begin
                cur_run = 0;
                for (x = 1; x <= 13; x = x + 1) begin
                    if (cur_grid[y][15 - x] == 1'b0) begin
                        cur_run = cur_run + 1;
                        if (cur_run > max_run) max_run = cur_run;
                    end else begin
                        cur_run = 0;
                    end
                end
            end
            for (x = 1; x <= 13; x = x + 2) begin
                cur_run = 0;
                for (y = 1; y <= 13; y = y + 1) begin
                    if (cur_grid[y][15 - x] == 1'b0) begin
                        cur_run = cur_run + 1;
                        if (cur_run > max_run) max_run = cur_run;
                    end else begin
                        cur_run = 0;
                    end
                end
            end
            if (max_run > worst_run_all) worst_run_all = max_run;

            // Check Exit is strictly in lower-right triangle (odd x,y in 7..13, x+y>=20) and != (13,13)
            if ((exit_x == 4'd13 && exit_y == 4'd13) ||
                (exit_x[0] !== 1'b1) || (exit_y[0] !== 1'b1) ||
                (exit_x < 4'd7) || (exit_x > 4'd13) ||
                (exit_y < 4'd7) || (exit_y > 4'd13) ||
                ((exit_x + exit_y) < 5'd20)) begin
                $display("[FAIL] Maze #%0d: Exit (%0d,%0d) outside lower-right triangle or at (13,13)!",
                         run_idx + 1, exit_x, exit_y);
                errors = errors + 1;
            end

            // Check Start (1,1), dynamic Exit, Bat0, Bat1, Bat2 are PATH (0)
            if (cur_grid[1][15 - 1] !== 1'b0) begin
                $display("[FAIL] Maze #%0d: Start (1,1) is WALL", run_idx + 1);
                errors = errors + 1;
            end
            if (cur_grid[exit_y][15 - exit_x] !== 1'b0) begin
                $display("[FAIL] Maze #%0d: Exit (%0d,%0d) is WALL", run_idx + 1, exit_x, exit_y);
                errors = errors + 1;
            end
            if (cur_grid[bat0_y][15 - bat0_x] !== 1'b0) begin
                $display("[FAIL] Maze #%0d: Bat0 (%0d,%0d) is WALL", run_idx + 1, bat0_x, bat0_y);
                errors = errors + 1;
            end
            if (cur_grid[bat1_y][15 - bat1_x] !== 1'b0) begin
                $display("[FAIL] Maze #%0d: Bat1 (%0d,%0d) is WALL", run_idx + 1, bat1_x, bat1_y);
                errors = errors + 1;
            end
            if (cur_grid[bat2_y][15 - bat2_x] !== 1'b0) begin
                $display("[FAIL] Maze #%0d: Bat2 (%0d,%0d) is WALL", run_idx + 1, bat2_x, bat2_y);
                errors = errors + 1;
            end

            // Check all 5 key coordinates are pairwise distinct
            if ((bat0_x == 4'd1   && bat0_y == 4'd1)   || (bat0_x == exit_x && bat0_y == exit_y) ||
                (bat1_x == 4'd1   && bat1_y == 4'd1)   || (bat1_x == exit_x && bat1_y == exit_y) ||
                (bat2_x == 4'd1   && bat2_y == 4'd1)   || (bat2_x == exit_x && bat2_y == exit_y) ||
                (exit_x == 4'd1   && exit_y == 4'd1)   ||
                (bat0_x == bat1_x && bat0_y == bat1_y) ||
                (bat0_x == bat2_x && bat0_y == bat2_y) ||
                (bat1_x == bat2_x && bat1_y == bat2_y)) begin
                $display("[FAIL] Maze #%0d: Key coordinate collision!", run_idx + 1);
                errors = errors + 1;
            end

            // Run real BFS from Start (1,1) and verify EVERY open cell is reachable
            run_bfs();

            unreachable_open = 0;
            for (y = 0; y < 16; y = y + 1) begin
                for (x = 0; x < 16; x = x + 1) begin
                    if (cur_grid[y][15 - x] == 1'b0 && dist_arr[y * 16 + x] < 0) begin
                        unreachable_open = unreachable_open + 1;
                    end
                end
            end

            d_exit = dist_arr[exit_y * 16 + exit_x];
            d_b0   = dist_arr[bat0_y * 16 + bat0_x];
            d_b1   = dist_arr[bat1_y * 16 + bat1_x];
            d_b2   = dist_arr[bat2_y * 16 + bat2_x];

            if (unreachable_open != 0 || d_exit < 0 || d_b0 < 0 || d_b1 < 0 || d_b2 < 0) begin
                $display("[FAIL] Maze #%0d: Unreachable open=%0d exit=%0d b0=%0d b1=%0d b2=%0d",
                         run_idx + 1, unreachable_open, d_exit, d_b0, d_b1, d_b2);
                errors = errors + 1;
            end else begin
                $display("[PASS] Maze #%0d (%0d cyc, %0d open, rimR=%0d rimB=%0d, blobs=0): Exit(%0d,%0d)=%0d steps | Bat0(%0d,%0d)=%0d | Bat1(%0d,%0d)=%0d | Bat2(%0d,%0d)=%0d",
                         run_idx + 1, cyc, open_cells, rim_r_open, rim_b_open,
                         exit_x, exit_y, d_exit,
                         bat0_x, bat0_y, d_b0,
                         bat1_x, bat1_y, d_b1,
                         bat2_x, bat2_y, d_b2);
            end
        end

        // Verify randomness: generated mazes and exits vary across runs
        distinct_pairs = 0;
        distinct_exits = 0;
        for (a = 0; a < NUM_MAZES; a = a + 1) begin
            for (b = a + 1; b < NUM_MAZES; b = b + 1) begin
                diff_found = 0;
                for (r = 0; r < 16; r = r + 1) begin
                    if (maze_snap[a][r] !== maze_snap[b][r]) begin
                        diff_found = 1;
                    end
                end
                if (diff_found) begin
                    distinct_pairs = distinct_pairs + 1;
                end
                if ((exit_snap_x[a] !== exit_snap_x[b]) || (exit_snap_y[a] !== exit_snap_y[b])) begin
                    distinct_exits = distinct_exits + 1;
                end
            end
        end

        if (distinct_pairs == 0) begin
            $display("[FAIL] All %0d generated mazes are identical!", NUM_MAZES);
            errors = errors + 1;
        end else begin
            $display("[PASS] Randomness check: %0d / %0d maze pairs distinct, %0d / %0d exit pairs distinct, worst_straight=%0d",
                     distinct_pairs, (NUM_MAZES * (NUM_MAZES - 1)) / 2,
                     distinct_exits, (NUM_MAZES * (NUM_MAZES - 1)) / 2,
                     worst_run_all);
        end

        if (distinct_exits == 0) begin
            $display("[FAIL] Exit coordinate never varied across %0d runs!", NUM_MAZES);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("=== ALL MAZE GENERATOR & BFS CONNECTIVITY TESTS PASSED ===");
        end else begin
            $display("=== MAZE GENERATOR TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
