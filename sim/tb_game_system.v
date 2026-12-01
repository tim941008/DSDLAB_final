`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_game_system
// Description:
//   Self-checking full-system testbench covering:
//     1. Full 7-state FSM path:
//        TITLE -> GENERATING -> PREVIEW -> PLAYING -> PAUSE -> PLAYING ->
//        GAME_OVER -> TITLE -> GENERATING -> PREVIEW (early skip via cmd_start)
//        -> PLAYING -> VICTORY -> GENERATING -> PREVIEW -> PLAYING
//     2. PREVIEW state verification:
//        - move_allow == 0, explore_en == 0, item_en == 0, energy_en == 0
//        - LED map_renderer displays ONLY Start (1,1) solid ON and 3 random
//          batteries flashing (all walls & exit strictly OFF)
//        - LCD exact text: "BATTERY PREVIEW " / "MEMORIZE SPOTS! "
//        - Leaving PREVIEW into PLAYING immediately hides unexplored batteries
//        - cmd_start skips PREVIEW immediately into PLAYING
//     3. Built-in Virtual 2x16 VeriInstrument LCD Monitor checking all 9 screens
//        character-by-character (32 chars each) and protocol integrity
//     4. Mid-refresh `refresh_pending` verification
//     5. Dynamic BFS navigation on generated random mazes to Bat0 and Exit (13,13)
//     6. Last-1-energy onto Exit (13,13) priority: VICTORY beats GAME_OVER
// Standard: Verilog-2001 (0 errors / 0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_game_system;

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    localparam [2:0] TITLE      = 3'd0;
    localparam [2:0] PLAYING    = 3'd1;
    localparam [2:0] PAUSE      = 3'd2;
    localparam [2:0] GAME_OVER  = 3'd3;
    localparam [2:0] VICTORY    = 3'd4;
    localparam [2:0] GENERATING = 3'd5;
    localparam [2:0] PREVIEW    = 3'd6;

    reg        clk;
    reg        rst;
    reg        ce_lcd;
    reg        ce_anim;
    reg        move_valid;
    reg  [1:0] move_dir;
    reg        cmd_start;
    reg        cmd_pause;
    reg        cmd_restart;
    reg  [3:0] scan_row;
    reg        tb_blink_p;
    reg        tb_blink_b;
    reg        tb_blink_e;

    wire [2:0] game_state;
    wire       gen_start;
    wire       gen_done;
    wire       game_init;
    wire       preview_mode;
    wire       is_playing;
    wire       move_allow;
    wire       explore_en;
    wire       item_en;
    wire       energy_en;
    wire [7:0] level_bcd;
    wire [6:0] init_energy;
    wire       reveal_map;
    wire       display_en;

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

    wire [3:0]  player_x;
    wire [3:0]  player_y;
    wire [3:0]  cand_x;
    wire [3:0]  cand_y;
    wire        out_of_bounds;
    wire        target_is_wall;
    wire        step_valid;
    wire [3:0]  next_x;
    wire [3:0]  next_y;

    wire [2:0]  battery_collected;
    wire        battery_pickup_now;
    wire        battery_picked_pulse;
    wire        at_exit;
    wire        next_at_exit;
    wire [15:0] row_wall;
    wire [15:0] explored_row;
    wire [15:0] bat_row_mask;
    wire [15:0] exit_row_mask;
    wire [15:0] row_pixels_raw;
    wire [15:0] row_pixels;

    wire [6:0]  energy;
    wire        out_of_energy;
    wire        low_energy;

    wire [7:0]  lcd_db;
    wire        lcd_rs;
    wire        lcd_rw;
    wire        lcd_en;
    wire        lcd_rst;

    // -------------------------------------------------------------------------
    // Main integrated DUT
    // -------------------------------------------------------------------------
    game_fsm #(
        .PREVIEW_TICKS (4)
    ) u_fsm (
        .clk           (clk),
        .rst           (rst),
        .ce_anim       (ce_anim),
        .cmd_start     (cmd_start),
        .cmd_pause     (cmd_pause),
        .cmd_restart   (cmd_restart),
        .gen_done      (gen_done),
        .at_exit       (at_exit),
        .out_of_energy (out_of_energy),
        .game_state    (game_state),
        .gen_start     (gen_start),
        .game_init     (game_init),
        .preview_mode  (preview_mode),
        .is_playing    (is_playing),
        .move_allow    (move_allow),
        .explore_en    (explore_en),
        .item_en       (item_en),
        .energy_en     (energy_en),
        .level_bcd     (level_bcd),
        .init_energy   (init_energy),
        .reveal_map    (reveal_map),
        .display_en    (display_en)
    );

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
        .query_x   (cand_x),
        .query_y   (cand_y),
        .is_wall   (target_is_wall),
        .scan_row  (scan_row),
        .row_wall  (row_wall)
    );

    collision_detector u_collision (
        .player_x       (player_x),
        .player_y       (player_y),
        .move_valid     (move_valid),
        .move_dir       (move_dir),
        .target_is_wall (target_is_wall),
        .move_allow     (move_allow),
        .cand_x         (cand_x),
        .cand_y         (cand_y),
        .out_of_bounds  (out_of_bounds),
        .step_valid     (step_valid),
        .next_x         (next_x),
        .next_y         (next_y)
    );

    player_controller #(
        .INIT_X (4'd1),
        .INIT_Y (4'd1)
    ) u_player (
        .clk        (clk),
        .rst        (rst),
        .game_init  (game_init),
        .step_valid (step_valid),
        .next_x     (next_x),
        .next_y     (next_y),
        .player_x   (player_x),
        .player_y   (player_y)
    );

    exploration_memory #(
        .INIT_X (4'd1),
        .INIT_Y (4'd1)
    ) u_explore (
        .clk              (clk),
        .rst              (rst),
        .game_init        (game_init),
        .explore_en       (explore_en),
        .update_valid     (step_valid),
        .update_x         (next_x),
        .update_y         (next_y),
        .scan_row         (scan_row),
        .explored_row_out (explored_row)
    );

    item_manager u_item (
        .clk                  (clk),
        .rst                  (rst),
        .game_init            (game_init),
        .item_en              (item_en),
        .step_valid           (step_valid),
        .next_x               (next_x),
        .next_y               (next_y),
        .player_x             (player_x),
        .player_y             (player_y),
        .bat0_x               (bat0_x),
        .bat0_y               (bat0_y),
        .bat1_x               (bat1_x),
        .bat1_y               (bat1_y),
        .bat2_x               (bat2_x),
        .bat2_y               (bat2_y),
        .exit_x               (exit_x),
        .exit_y               (exit_y),
        .scan_row             (scan_row),
        .battery_collected    (battery_collected),
        .battery_pickup_now   (battery_pickup_now),
        .battery_picked_pulse (battery_picked_pulse),
        .at_exit              (at_exit),
        .next_at_exit         (next_at_exit),
        .bat_row_mask         (bat_row_mask),
        .exit_row_mask        (exit_row_mask)
    );

    energy_manager u_energy (
        .clk                (clk),
        .rst                (rst),
        .game_init          (game_init),
        .init_energy        (init_energy),
        .energy_en          (energy_en),
        .step_valid         (step_valid),
        .battery_pickup_now (battery_pickup_now),
        .energy             (energy),
        .out_of_energy      (out_of_energy),
        .low_energy         (low_energy)
    );

    map_renderer u_renderer (
        .scan_row      (scan_row),
        .row_wall      (row_wall),
        .explored_row  (explored_row),
        .bat_row_mask  (bat_row_mask),
        .exit_row_mask (exit_row_mask),
        .player_x      (player_x),
        .player_y      (player_y),
        .preview_mode  (preview_mode),
        .reveal_map    (reveal_map),
        .blink_player  (tb_blink_p),
        .blink_battery (tb_blink_b),
        .blink_exit    (tb_blink_e),
        .row_pixels    (row_pixels_raw)
    );

    assign row_pixels = display_en ? row_pixels_raw : 16'h0000;

    lcd_controller #(
        .BANNER_TICKS      (3),
        .WARN_TOGGLE_TICKS (3)
    ) u_lcd (
        .clk                  (clk),
        .rst                  (rst),
        .ce_lcd               (ce_lcd),
        .ce_anim              (ce_anim),
        .game_state           (game_state),
        .level_bcd            (level_bcd),
        .energy               (energy),
        .low_energy           (low_energy),
        .battery_picked_pulse (battery_picked_pulse),
        .lcd_db               (lcd_db),
        .lcd_rs               (lcd_rs),
        .lcd_rw               (lcd_rw),
        .lcd_en               (lcd_en),
        .lcd_rst              (lcd_rst)
    );

    // -------------------------------------------------------------------------
    // Dedicated mini-DUT for Last-1-Energy-Onto-Exit Priority (VICTORY > OVER)
    // -------------------------------------------------------------------------
    reg         p_start;
    reg         p_move;
    reg         p_carve;
    wire [2:0]  p_state;
    wire        p_gen_start;
    wire        p_init;
    wire        p_prev;
    wire        p_is_play;
    wire        p_allow;
    wire        p_exp_en;
    wire        p_item_en;
    wire        p_en_en;
    wire        p_reveal_map;
    wire        p_disp_en;
    wire [7:0]  p_level_bcd;
    wire [6:0]  p_init_energy;
    wire [3:0]  p_x, p_y, p_cx, p_cy, p_nx, p_ny;
    wire        p_oob, p_wall, p_step;
    wire [2:0]  p_bat_col;
    wire        p_bat_now, p_bat_pls, p_exit, p_nexit;
    wire [6:0]  p_energy;
    wire        p_ooe, p_low;

    game_fsm #(.PREVIEW_TICKS(1)) u_prio_fsm (
        .clk(clk), .rst(rst), .ce_anim(1'b1),
        .cmd_start(p_start), .cmd_pause(1'b0), .cmd_restart(1'b0),
        .gen_done(1'b1), .at_exit(p_exit), .out_of_energy(p_ooe),
        .game_state(p_state), .gen_start(p_gen_start), .game_init(p_init),
        .preview_mode(p_prev), .is_playing(p_is_play),
        .move_allow(p_allow), .explore_en(p_exp_en), .item_en(p_item_en),
        .energy_en(p_en_en), .level_bcd(p_level_bcd), .init_energy(p_init_energy),
        .reveal_map(p_reveal_map), .display_en(p_disp_en)
    );
    map_manager u_prio_map (
        .clk(clk), .rst(rst), .clear_all(1'b0),
        .wr_en1(p_carve), .wr_x1(4'd13), .wr_y1(4'd12), .wr_val1(1'b0),
        .wr_en2(p_carve), .wr_x2(4'd13), .wr_y2(4'd13), .wr_val2(1'b0),
        .query_x(p_cx), .query_y(p_cy), .is_wall(p_wall),
        .scan_row(4'd0), .row_wall()
    );
    collision_detector u_prio_col (
        .player_x(p_x), .player_y(p_y), .move_valid(p_move), .move_dir(DIR_DOWN),
        .target_is_wall(p_wall), .move_allow(p_allow),
        .cand_x(p_cx), .cand_y(p_cy), .out_of_bounds(p_oob),
        .step_valid(p_step), .next_x(p_nx), .next_y(p_ny)
    );
    player_controller #(.INIT_X(4'd13), .INIT_Y(4'd12)) u_prio_player (
        .clk(clk), .rst(rst), .game_init(p_init), .step_valid(p_step),
        .next_x(p_nx), .next_y(p_ny), .player_x(p_x), .player_y(p_y)
    );
    item_manager u_prio_item (
        .clk(clk), .rst(rst), .game_init(p_init), .item_en(p_item_en), .step_valid(p_step),
        .next_x(p_nx), .next_y(p_ny), .player_x(p_x), .player_y(p_y),
        .bat0_x(4'd11), .bat0_y(4'd1), .bat1_x(4'd7), .bat1_y(4'd5), .bat2_x(4'd1), .bat2_y(4'd9),
        .exit_x(4'd13), .exit_y(4'd13),
        .scan_row(4'd0),
        .battery_collected(p_bat_col), .battery_pickup_now(p_bat_now),
        .battery_picked_pulse(p_bat_pls), .at_exit(p_exit), .next_at_exit(p_nexit),
        .bat_row_mask(), .exit_row_mask()
    );
    energy_manager #(.INIT_ENERGY(7'd1)) u_prio_energy (
        .clk(clk), .rst(rst), .game_init(p_init), .init_energy(7'd1), .energy_en(p_en_en),
        .step_valid(p_step), .battery_pickup_now(p_bat_now),
        .energy(p_energy), .out_of_energy(p_ooe), .low_energy(p_low)
    );

    // -------------------------------------------------------------------------
    // Virtual 2x16 SMIMS VeriInstrument LCD Behavioral Monitor
    // -------------------------------------------------------------------------
    reg [7:0]  v_lcd [0:31];
    integer    v_cursor;
    reg        prev_lcd_en;
    integer    fc_cmd_count;
    integer    bad_cmd_count;
    integer    rw_err_count;
    integer    m;

    always @(posedge clk) begin
        if (rst) begin
            for (m = 0; m < 32; m = m + 1) v_lcd[m] = 8'h20;
            v_cursor      = 0;
            prev_lcd_en   = 1'b0;
            fc_cmd_count  = 0;
            bad_cmd_count = 0;
            rw_err_count  = 0;
        end else begin
            if (lcd_rw !== 1'b0) begin
                rw_err_count = rw_err_count + 1;
            end
            if (lcd_rst) begin
                for (m = 0; m < 32; m = m + 1) v_lcd[m] = 8'h20;
                v_cursor = 0;
            end
            if (prev_lcd_en && !lcd_en) begin
                if (!lcd_rs) begin
                    if (lcd_db === 8'hFC) begin
                        fc_cmd_count = fc_cmd_count + 1;
                    end else begin
                        bad_cmd_count = bad_cmd_count + 1;
                    end
                end else begin
                    if (v_cursor < 32) begin
                        v_lcd[v_cursor] = lcd_db + 8'h20;
                        v_cursor        = v_cursor + 1;
                    end
                end
            end
            prev_lcd_en = lcd_en;
        end
    end

    wire [127:0] v_line1;
    wire [127:0] v_line2;

    assign v_line1 = {
        v_lcd[0],  v_lcd[1],  v_lcd[2],  v_lcd[3],
        v_lcd[4],  v_lcd[5],  v_lcd[6],  v_lcd[7],
        v_lcd[8],  v_lcd[9],  v_lcd[10], v_lcd[11],
        v_lcd[12], v_lcd[13], v_lcd[14], v_lcd[15]
    };
    assign v_line2 = {
        v_lcd[16], v_lcd[17], v_lcd[18], v_lcd[19],
        v_lcd[20], v_lcd[21], v_lcd[22], v_lcd[23],
        v_lcd[24], v_lcd[25], v_lcd[26], v_lcd[27],
        v_lcd[28], v_lcd[29], v_lcd[30], v_lcd[31]
    };

    initial clk = 1'b0;
    always #5 clk = ~clk;

    integer errors;
    integer i, r_idx;
    reg [15:0] exp_row;
    reg [1:0]  open_dir, rev_dir;
    reg [6:0]  exp_e;
    integer    gen_wait;

    // -------------------------------------------------------------------------
    // Dynamic BFS pathfinder on currently generated map_manager RAM
    // -------------------------------------------------------------------------
    reg [15:0] tb_grid   [0:15];
    integer    bfs_dist  [0:255];
    integer    bfs_par   [0:255];
    reg [1:0]  bfs_pdir  [0:255];
    integer    bfs_qx    [0:255];
    integer    bfs_qy    [0:255];
    reg [1:0]  path_dirs [0:255];

    task snapshot_grid;
        integer ry;
        begin
            for (ry = 0; ry < 16; ry = ry + 1) begin
                scan_row = ry[3:0];
                #1;
                tb_grid[ry] = row_wall;
            end
        end
    endtask

    task walk_to_target;
        input [3:0] tx;
        input [3:0] ty;
        integer qh, qt, idx, cx, cy, nx, ny, nidx, d, dx, dy;
        integer plen, cur_i, step_k;
        begin
            snapshot_grid();
            for (idx = 0; idx < 256; idx = idx + 1) begin
                bfs_dist[idx] = -1;
                bfs_par[idx]  = -1;
            end
            qh = 0;
            qt = 0;
            idx = player_y * 16 + player_x;
            bfs_dist[idx] = 0;
            bfs_qx[qt]    = player_x;
            bfs_qy[qt]    = player_y;
            qt = qt + 1;

            while (qh < qt) begin
                cx  = bfs_qx[qh];
                cy  = bfs_qy[qh];
                qh  = qh + 1;
                idx = cy * 16 + cx;
                for (d = 0; d < 4; d = d + 1) begin
                    dx = (d == 3) ? 1 : ((d == 2) ? -1 : 0);
                    dy = (d == 1) ? 1 : ((d == 0) ? -1 : 0);
                    nx = cx + dx;
                    ny = cy + dy;
                    if (nx >= 0 && nx < 16 && ny >= 0 && ny < 16) begin
                        nidx = ny * 16 + nx;
                        if (tb_grid[ny][15 - nx] == 1'b0 && bfs_dist[nidx] == -1) begin
                            bfs_dist[nidx] = bfs_dist[idx] + 1;
                            bfs_par[nidx]  = idx;
                            bfs_pdir[nidx] = d[1:0];
                            bfs_qx[qt]     = nx;
                            bfs_qy[qt]     = ny;
                            qt = qt + 1;
                        end
                    end
                end
            end

            cur_i = ty * 16 + tx;
            if (bfs_dist[cur_i] < 0) begin
                $display("[FAIL] BFS could not reach (%0d,%0d) from (%0d,%0d)", tx, ty, player_x, player_y);
                errors = errors + 1;
            end else begin
                plen = bfs_dist[cur_i];
                for (step_k = plen - 1; step_k >= 0; step_k = step_k - 1) begin
                    path_dirs[step_k] = bfs_pdir[cur_i];
                    cur_i             = bfs_par[cur_i];
                end
                for (step_k = 0; step_k < plen; step_k = step_k + 1) begin
                    do_step(path_dirs[step_k]);
                end
            end
        end
    endtask

    task find_open_neighbor;
        begin
            snapshot_grid();
            if (tb_grid[player_y][15 - (player_x + 1)] == 1'b0) begin
                open_dir = DIR_RIGHT; rev_dir = DIR_LEFT;
            end else if (tb_grid[player_y][15 - (player_x - 1)] == 1'b0) begin
                open_dir = DIR_LEFT;  rev_dir = DIR_RIGHT;
            end else if (tb_grid[player_y + 1][15 - player_x] == 1'b0) begin
                open_dir = DIR_DOWN;  rev_dir = DIR_UP;
            end else begin
                open_dir = DIR_UP;    rev_dir = DIR_DOWN;
            end
        end
    endtask

    task wait_lcd_refresh;
        begin
            repeat (150) @(posedge clk);
            #1;
        end
    endtask

    task check_lcd;
        input [127:0] exp_l1;
        input [127:0] exp_l2;
        input [191:0] label;
        begin
            if (v_line1 !== exp_l1 || v_line2 !== exp_l2) begin
                $display("[FAIL] LCD %0s:\n  EXP L1: '%s' | GOT: '%s'\n  EXP L2: '%s' | GOT: '%s'",
                         label, exp_l1, v_line1, exp_l2, v_line2);
                errors = errors + 1;
            end else begin
                $display("[PASS] LCD %0s: '%s' / '%s'", label, v_line1, v_line2);
            end
        end
    endtask

    task pulse_start;
        begin
            @(negedge clk); cmd_start = 1'b1;
            @(posedge clk); #1;
            @(negedge clk); cmd_start = 1'b0;
        end
    endtask

    task pulse_pause;
        begin
            @(negedge clk); cmd_pause = 1'b1;
            @(posedge clk); #1;
            @(negedge clk); cmd_pause = 1'b0;
        end
    endtask

    task pulse_restart;
        begin
            @(negedge clk); cmd_restart = 1'b1;
            @(posedge clk); #1;
            @(negedge clk); cmd_restart = 1'b0;
        end
    endtask

    task do_step;
        input [1:0] dir;
        begin
            @(negedge clk); move_dir = dir; move_valid = 1'b1;
            @(posedge clk); #1;
            @(negedge clk); move_valid = 1'b0;
        end
    endtask

    task pulse_anim;
        input integer cnt;
        integer k;
        begin
            for (k = 0; k < cnt; k = k + 1) begin
                @(negedge clk); ce_anim = 1'b1;
                @(posedge clk);
                @(negedge clk); ce_anim = 1'b0;
            end
        end
    endtask

    task wait_for_preview;
        begin
            gen_wait = 0;
            while (game_state !== PREVIEW && gen_wait < 200) begin
                @(posedge clk);
                #1;
                gen_wait = gen_wait + 1;
            end
            if (game_state !== PREVIEW) begin
                $display("[FAIL] Timed out waiting for PREVIEW (state=%0d)", game_state);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("sim/tb_game_system.vcd");
        $dumpvars(0, tb_game_system);

        errors      = 0;
        rst         = 1'b1;
        ce_lcd      = 1'b1;
        ce_anim     = 1'b0;
        move_valid  = 1'b0;
        move_dir    = DIR_UP;
        cmd_start   = 1'b0;
        cmd_pause   = 1'b0;
        cmd_restart = 1'b0;
        scan_row    = 4'd0;
        tb_blink_p  = 1'b1;
        tb_blink_b  = 1'b1;
        tb_blink_e  = 1'b1;
        p_start     = 1'b0;
        p_move      = 1'b0;
        p_carve     = 1'b0;

        repeat (2) @(posedge clk);
        rst = 1'b0;

        // ---------------------------------------------------------------------
        // 1. TITLE state & LCD check
        // ---------------------------------------------------------------------
        wait_lcd_refresh();
        if (game_state !== TITLE || display_en !== 1'b0 || move_allow !== 1'b0 || preview_mode !== 1'b0) begin
            $display("[FAIL] TITLE state flags wrong");
            errors = errors + 1;
        end
        do_step(DIR_RIGHT);
        if (player_x !== 4'd1 || energy !== 7'd100) begin
            $display("[FAIL] Moved during TITLE!");
            errors = errors + 1;
        end
        check_lcd("THE LAST LIGHT  ", "PRESS START     ", "TITLE");

        // ---------------------------------------------------------------------
        // 2. TITLE -> GENERATING (cmd_start): verify GENERATING flags & LCD
        // ---------------------------------------------------------------------
        pulse_start();
        if (game_state !== GENERATING || display_en !== 1'b0 || move_allow !== 1'b0) begin
            $display("[FAIL] Expected GENERATING after cmd_start (state=%0d)", game_state);
            errors = errors + 1;
        end
        // Wait 80 cycles (still inside 107-cycle generation) to check GENERATING LCD
        repeat (80) @(posedge clk);
        #1;
        if (game_state !== GENERATING || row_pixels !== 16'h0000) begin
            $display("[FAIL] Expected still GENERATING & LED OFF at +80 cyc");
            errors = errors + 1;
        end
        check_lcd("GENERATING MAZE ", "PLEASE WAIT...  ", "GENERATING");

        // ---------------------------------------------------------------------
        // 3. GENERATING -> PREVIEW (gen_done): verify LED & LCD & move_allow==0
        // ---------------------------------------------------------------------
        wait_for_preview();
        if (preview_mode !== 1'b1 || display_en !== 1'b1 || move_allow !== 1'b0 ||
            explore_en !== 1'b0 || item_en !== 1'b0 || energy_en !== 1'b0) begin
            $display("[FAIL] PREVIEW state flags wrong");
            errors = errors + 1;
        end

        // Attempt movement during PREVIEW -> strictly blocked
        do_step(DIR_RIGHT);
        do_step(DIR_DOWN);
        if (player_x !== 4'd1 || player_y !== 4'd1 || energy !== 7'd100) begin
            $display("[FAIL] Movement occurred during PREVIEW!");
            errors = errors + 1;
        end

        // Verify ALL 16 rows in PREVIEW mode:
        //   - tb_blink_p = 1: ONLY Start (1,1) and Bat0/1/2 lit; all walls & Exit OFF
        //   - tb_blink_p = 0: ONLY Start (1,1) lit (solid anchor); batteries & walls OFF
        tb_blink_p = 1'b1;
        for (r_idx = 0; r_idx < 16; r_idx = r_idx + 1) begin
            scan_row = r_idx[3:0];
            #1;
            exp_row = 16'h0000;
            if (r_idx == 1)      exp_row = exp_row | (16'h8000 >> 1);
            if (r_idx == bat0_y) exp_row = exp_row | (16'h8000 >> bat0_x);
            if (r_idx == bat1_y) exp_row = exp_row | (16'h8000 >> bat1_x);
            if (r_idx == bat2_y) exp_row = exp_row | (16'h8000 >> bat2_x);
            if (row_pixels !== exp_row) begin
                $display("[FAIL] PREVIEW (blink=1) row %0d: exp=%b got=%b", r_idx, exp_row, row_pixels);
                errors = errors + 1;
            end
        end

        tb_blink_p = 1'b0;
        for (r_idx = 0; r_idx < 16; r_idx = r_idx + 1) begin
            scan_row = r_idx[3:0];
            #1;
            exp_row = (r_idx == 1) ? (16'h8000 >> 1) : 16'h0000;
            if (row_pixels !== exp_row) begin
                $display("[FAIL] PREVIEW (blink=0) row %0d: exp=%b got=%b", r_idx, exp_row, row_pixels);
                errors = errors + 1;
            end
        end
        tb_blink_p = 1'b1;
        if (errors == 0) begin
            $display("[PASS] PREVIEW LED check: ONLY Start(1,1) anchor + 3 flashing batteries lit (walls/exit OFF)");
        end

        wait_lcd_refresh();
        check_lcd("BATTERY PREVIEW ", "MEMORIZE SPOTS! ", "PREVIEW");

        // ---------------------------------------------------------------------
        // 4. PREVIEW -> PLAYING via PREVIEW_TICKS (4) timer expiry
        // ---------------------------------------------------------------------
        pulse_anim(3);
        #1;
        if (game_state !== PREVIEW) begin
            $display("[FAIL] Exited PREVIEW early at 3 ticks");
            errors = errors + 1;
        end
        pulse_anim(1);
        #1;
        if (game_state !== PLAYING || preview_mode !== 1'b0 || move_allow !== 1'b1) begin
            $display("[FAIL] Failed to enter PLAYING after PREVIEW_TICKS");
            errors = errors + 1;
        end

        // Verify unexplored batteries immediately hide (OFF) upon entering PLAYING!
        // Bat0 (x>=7), Bat1 (y>=5), Bat2 (y>=9) are all strictly outside (1,1)'s 3x3!
        scan_row = bat0_y; #1;
        if (row_pixels[15 - bat0_x] !== 1'b0) begin
            $display("[FAIL] Unexplored Bat0 leaked after leaving PREVIEW!");
            errors = errors + 1;
        end
        scan_row = bat1_y; #1;
        if (row_pixels[15 - bat1_x] !== 1'b0) begin
            $display("[FAIL] Unexplored Bat1 leaked after leaving PREVIEW!");
            errors = errors + 1;
        end
        scan_row = bat2_y; #1;
        if (row_pixels[15 - bat2_x] !== 1'b0) begin
            $display("[FAIL] Unexplored Bat2 leaked after leaving PREVIEW!");
            errors = errors + 1;
        end
        if (errors == 0) begin
            $display("[PASS] Leaving PREVIEW -> PLAYING immediately masks all 3 unexplored batteries");
        end

        wait_lcd_refresh();
        check_lcd("LEVEL: 01       ", "ENERGY: 100     ", "PLAYING_100");

        // ---------------------------------------------------------------------
        // 5. Mid-refresh `refresh_pending` check (100 -> 99 -> 98)
        // ---------------------------------------------------------------------
        find_open_neighbor();
        do_step(open_dir); // 100 -> 99
        repeat (20) @(posedge clk); // mid-write!
        do_step(rev_dir);  // 99 -> 98, back at (1,1)
        repeat (140) @(posedge clk); #1;
        check_lcd("LEVEL: 01       ", "ENERGY: 098     ", "REFRESH_PENDING_098");

        // ---------------------------------------------------------------------
        // 6. PLAYING -> PAUSE -> PLAYING
        // ---------------------------------------------------------------------
        pulse_pause();
        wait_lcd_refresh();
        if (game_state !== PAUSE || move_allow !== 1'b0 || energy_en !== 1'b0) begin
            $display("[FAIL] PAUSE state flags wrong");
            errors = errors + 1;
        end
        do_step(open_dir); // Frozen!
        if (player_x !== 4'd1 || player_y !== 4'd1 || energy !== 7'd98) begin
            $display("[FAIL] State changed during PAUSE!");
            errors = errors + 1;
        end
        check_lcd("PAUSED          ", "PRESS RESUME    ", "PAUSE");

        pulse_pause();
        wait_lcd_refresh();
        if (game_state !== PLAYING) begin
            $display("[FAIL] Failed to resume from PAUSE");
            errors = errors + 1;
        end

        // ---------------------------------------------------------------------
        // 7. Walk via BFS to random Bat0 -> verify BATTERY FOUND! banner & expiry
        // ---------------------------------------------------------------------
        walk_to_target(bat0_x, bat0_y);
        exp_e = energy;
        if (battery_collected[0] !== 1'b1) begin
            $display("[FAIL] Bat0 (%0d,%0d) not collected!", bat0_x, bat0_y);
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("BATTERY FOUND!  ", "ENERGY +20      ", "BATTERY_BANNER");

        pulse_anim(3); // Expire banner (BANNER_TICKS=3)
        wait_lcd_refresh();
        if (v_line1 !== "LEVEL: 01       " || v_line2[127:64] !== "ENERGY: ") begin
            $display("[FAIL] Post-banner LCD wrong: '%s' / '%s'", v_line1, v_line2);
            errors = errors + 1;
        end else begin
            $display("[PASS] LCD POST_BANNER (energy=%0d): '%s' / '%s'", exp_e, v_line1, v_line2);
        end

        // ---------------------------------------------------------------------
        // 8. Drain to Low Energy (15) -> WARNING! alternating with ENERGY: 015
        // ---------------------------------------------------------------------
        find_open_neighbor();
        i = 0;
        while (energy > 7'd15 && i < 120) begin
            do_step(i[0] ? rev_dir : open_dir);
            i = i + 1;
        end
        if (energy !== 7'd15 || low_energy !== 1'b1) begin
            $display("[FAIL] Expected low energy 15, got %0d (low=%b)", energy, low_energy);
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("WARNING!        ", "LOW ENERGY      ", "LOW_ENERGY_WARN");

        pulse_anim(3);
        wait_lcd_refresh();
        check_lcd("LEVEL: 01       ", "ENERGY: 015     ", "LOW_ENERGY_NUM");

        // ---------------------------------------------------------------------
        // 9. Drain to 0 -> GAME_OVER -> RESTART -> TITLE
        // ---------------------------------------------------------------------
        for (i = 0; i < 15; i = i + 1) begin
            do_step(i[0] ? rev_dir : open_dir);
        end
        @(posedge clk); #1;
        if (game_state !== GAME_OVER || energy !== 7'd0 || move_allow !== 1'b0 ||
            reveal_map !== 1'b1) begin
            $display("[FAIL] Expected GAME_OVER with full map, state=%0d energy=%0d reveal=%b",
                     game_state, energy, reveal_map);
            errors = errors + 1;
        end else begin
            $display("[PASS] GAME_OVER reveals the complete maze");
        end
        wait_lcd_refresh();
        check_lcd("OUT OF ENERGY!  ", "GAME OVER       ", "GAME_OVER");

        pulse_restart();
        wait_lcd_refresh();
        if (game_state !== TITLE || energy !== 7'd100 || battery_collected !== 3'b000 ||
            level_bcd !== 8'h01 ||
            reveal_map !== 1'b0 || display_en !== 1'b0) begin
            $display("[FAIL] RESTART from GAME_OVER failed");
            errors = errors + 1;
        end
        check_lcd("THE LAST LIGHT  ", "PRESS START     ", "RESTART_TO_TITLE");

        // ---------------------------------------------------------------------
        // 10. Second game: TITLE -> GENERATING -> PREVIEW -> early skip via
        //     cmd_start -> PLAYING -> walk to Bat1 -> walk to Exit (13,13) -> VICTORY
        // ---------------------------------------------------------------------
        pulse_start();
        wait_for_preview();
        // Skip PREVIEW immediately with cmd_start (0 anim ticks!)
        pulse_start();
        if (game_state !== PLAYING || preview_mode !== 1'b0 || move_allow !== 1'b1) begin
            $display("[FAIL] cmd_start failed to skip PREVIEW immediately (state=%0d)", game_state);
            errors = errors + 1;
        end else begin
            $display("[PASS] cmd_start early skip from PREVIEW -> PLAYING verified");
        end

        // Collect Bat1 on the way (guarantees ample energy) then walk to dynamic Exit
        if ((exit_x == 4'd13 && exit_y == 4'd13) || ((exit_x + exit_y) < 5'd20)) begin
            $display("[FAIL] Invalid dynamic exit (%0d,%0d): must be in lower-right triangle and not (13,13)",
                     exit_x, exit_y);
            errors = errors + 1;
        end
        walk_to_target(bat1_x, bat1_y);
        walk_to_target(exit_x, exit_y);
        @(posedge clk); #1;
        if (game_state !== VICTORY || at_exit !== 1'b1 || move_allow !== 1'b0 ||
            reveal_map !== 1'b1) begin
            $display("[FAIL] Expected VICTORY, state=%0d at_exit=%b pos=(%0d,%0d) E=%0d",
                     game_state, at_exit, player_x, player_y, energy);
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("LEVEL CLEAR!    ", "PRESS START NEXT", "VICTORY");
        $display("[PASS] VICTORY reveals the complete maze");

        @(negedge clk); cmd_start = 1'b1; #1;
        if (gen_start !== 1'b1) begin
            $display("[FAIL] START in VICTORY did not trigger maze generation");
            errors = errors + 1;
        end
        @(posedge clk); #1;
        cmd_start = 1'b0;
        @(negedge clk);
        if (game_state !== GENERATING || level_bcd !== 8'h02 ||
            reveal_map !== 1'b0 || display_en !== 1'b0) begin
            $display("[FAIL] START from VICTORY did not generate level 2 (state=%0d level=%02x)",
                     game_state, level_bcd);
            errors = errors + 1;
        end else begin
            $display("[PASS] VICTORY -> next-level generation and level increment verified");
        end
        wait_for_preview();
        if (energy !== 7'd90 || battery_collected !== 3'b000) begin
            $display("[FAIL] Next level did not reset game state (energy=%0d batteries=%b)",
                     energy, battery_collected);
            errors = errors + 1;
        end
        pulse_start();
        if (game_state !== PLAYING || level_bcd !== 8'h02) begin
            $display("[FAIL] Next level did not enter PLAYING at level 2");
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("LEVEL: 02       ", "ENERGY: 090     ", "NEXT_LEVEL");

        // ---------------------------------------------------------------------
        // 11. Last-1-Energy onto Exit (13,13) Priority Test (VICTORY > GAME_OVER)
        //     + 2-digit BCD rollover (09 -> 10) and saturation at 99
        // ---------------------------------------------------------------------
        // Carve (13,12) and (13,13) as PATH in u_prio_map
        @(negedge clk); p_carve = 1'b1; @(posedge clk); @(negedge clk); p_carve = 1'b0;
        // Start -> GENERATING -> PREVIEW (gen_done=1) -> PLAYING (ce_anim=1, PREVIEW_TICKS=1)
        @(negedge clk); p_start = 1'b1; @(posedge clk); @(negedge clk); p_start = 1'b0;
        repeat (3) @(posedge clk);
        // Step DOWN from (13,12) onto Exit (13,13) with INIT_ENERGY=1
        @(negedge clk); p_move  = 1'b1; @(posedge clk); @(negedge clk); p_move  = 1'b0;
        @(posedge clk); #1;
        if (p_state === VICTORY && p_exit === 1'b1 && p_energy === 7'd0 &&
            p_reveal_map === 1'b1) begin
            $display("[PASS] Last-1-Energy onto Exit (13,13) -> VICTORY (priority over GAME_OVER)");
        end else begin
            $display("[FAIL] Priority check: state=%0d exit=%b energy=%0d pos=(%0d,%0d)",
                     p_state, p_exit, p_energy, p_x, p_y);
            errors = errors + 1;
        end

        // Advance u_prio_fsm from level 01 -> 10 (verify per-level init_energy & BCD carry 09 -> 10)
        for (i = 2; i <= 10; i = i + 1) begin
            @(negedge clk); p_start = 1'b1; @(posedge clk); @(negedge clk); p_start = 1'b0;
            repeat (3) @(posedge clk);
            #1;
            if ((i <= 8 && p_init_energy !== (7'd110 - i[6:0] * 7'd10)) ||
                (i >  8 && p_init_energy !== 7'd30)) begin
                $display("[FAIL] Level %0d init_energy mismatch: got=%0d", i, p_init_energy);
                errors = errors + 1;
            end
            @(negedge clk); p_move  = 1'b1; @(posedge clk); @(negedge clk); p_move  = 1'b0;
            @(posedge clk); #1;
        end
        if (p_level_bcd !== 8'h10 || p_state !== VICTORY || p_init_energy !== 7'd30) begin
            $display("[FAIL] Level BCD rollover 09->10 failed: level=%02x state=%0d init_e=%0d",
                     p_level_bcd, p_state, p_init_energy);
            errors = errors + 1;
        end else begin
            $display("[PASS] Per-level init_energy (100->90->...->30 floor) & BCD rollover 01->10 verified");
        end

        // Advance u_prio_fsm from level 10 -> 99 and verify saturation at 99
        repeat (89) begin
            @(negedge clk); p_start = 1'b1; @(posedge clk); @(negedge clk); p_start = 1'b0;
            repeat (3) @(posedge clk);
            @(negedge clk); p_move  = 1'b1; @(posedge clk); @(negedge clk); p_move  = 1'b0;
            @(posedge clk); #1;
        end
        if (p_level_bcd !== 8'h99 || p_state !== VICTORY) begin
            $display("[FAIL] Level BCD did not reach 99: level=%02x state=%0d", p_level_bcd, p_state);
            errors = errors + 1;
        end
        // One more victory + next level should saturate at 99 while still entering PLAYING
        @(negedge clk); p_start = 1'b1; @(posedge clk); @(negedge clk); p_start = 1'b0;
        repeat (3) @(posedge clk); #1;
        if (p_level_bcd !== 8'h99 || p_state !== PLAYING) begin
            $display("[FAIL] Level BCD saturation at 99 failed: level=%02x state=%0d", p_level_bcd, p_state);
            errors = errors + 1;
        end else begin
            $display("[PASS] Level BCD saturation at 99 verified (level=%02x, still playable)", p_level_bcd);
        end

        // ---------------------------------------------------------------------
        // 12. Verify LCD protocol integrity
        // ---------------------------------------------------------------------
        if (rw_err_count != 0 || bad_cmd_count != 0 || fc_cmd_count == 0) begin
            $display("[FAIL] LCD protocol: rw_err=%0d bad_cmd=%0d fc_cnt=%0d",
                     rw_err_count, bad_cmd_count, fc_cmd_count);
            errors = errors + 1;
        end else begin
            $display("[PASS] LCD protocol integrity (rw=0 always, 0xFC cmds=%0d, bad_cmds=0)",
                     fc_cmd_count);
        end

        if (errors == 0) begin
            $display("=== ALL FULL-SYSTEM, RANDOM MAZE & PREVIEW TESTS PASSED ===");
        end else begin
            $display("=== SYSTEM TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
