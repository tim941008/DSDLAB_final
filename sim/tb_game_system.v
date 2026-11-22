`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_game_system
// Description:
//   Self-checking Phase 7 full-system testbench covering:
//     1. Full FSM path: TITLE -> PLAYING -> PAUSE -> PLAYING -> GAME_OVER ->
//        TITLE -> PLAYING -> VICTORY -> TITLE (verifying move_allow, explore_en,
//        energy_en, display_en, game_init)
//     2. Last-1-energy onto exit priority: VICTORY beats GAME_OVER
//     3. Built-in Virtual 2x16 VeriInstrument LCD Monitor:
//        - Asserts lcd_rw == 0 always
//        - Verifies 8'hFC hide-cursor command on every refresh
//        - Decodes (lcd_db + 8'h20) -> ASCII and checks ALL 7 screens exact
//          character-by-character (32 chars each)
//     4. Mid-refresh `refresh_pending`: changing energy mid-write triggers an
//        automatic follow-up refresh with the latest value
// Standard: Verilog-2001 (0 errors / 0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_game_system;

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    localparam [2:0] TITLE     = 3'd0;
    localparam [2:0] PLAYING   = 3'd1;
    localparam [2:0] PAUSE     = 3'd2;
    localparam [2:0] GAME_OVER = 3'd3;
    localparam [2:0] VICTORY   = 3'd4;

    reg        clk;
    reg        rst;
    reg        ce_lcd;
    reg        ce_anim;
    reg        move_valid;
    reg  [1:0] move_dir;
    reg        cmd_start;
    reg        cmd_pause;
    reg        cmd_restart;

    wire [2:0] game_state;
    wire       game_init;
    wire       is_playing;
    wire       move_allow;
    wire       explore_en;
    wire       item_en;
    wire       energy_en;
    wire       display_en;

    wire [3:0] player_x;
    wire [3:0] player_y;
    wire [3:0] cand_x;
    wire [3:0] cand_y;
    wire       out_of_bounds;
    wire       target_is_wall;
    wire       step_valid;
    wire [3:0] next_x;
    wire [3:0] next_y;

    wire [2:0]  battery_collected;
    wire        battery_pickup_now;
    wire        battery_picked_pulse;
    wire        at_exit;
    wire        next_at_exit;
    wire [15:0] bat_row_mask;
    wire [15:0] exit_row_mask;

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
    game_fsm u_fsm (
        .clk           (clk),
        .rst           (rst),
        .cmd_start     (cmd_start),
        .cmd_pause     (cmd_pause),
        .cmd_restart   (cmd_restart),
        .at_exit       (at_exit),
        .out_of_energy (out_of_energy),
        .game_state    (game_state),
        .game_init     (game_init),
        .is_playing    (is_playing),
        .move_allow    (move_allow),
        .explore_en    (explore_en),
        .item_en       (item_en),
        .energy_en     (energy_en),
        .display_en    (display_en)
    );

    map_manager u_map (
        .query_x  (cand_x),
        .query_y  (cand_y),
        .is_wall  (target_is_wall),
        .scan_row (4'd0),
        .row_wall ()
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
        .scan_row             (4'd0),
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
        .energy_en          (energy_en),
        .step_valid         (step_valid),
        .battery_pickup_now (battery_pickup_now),
        .energy             (energy),
        .out_of_energy      (out_of_energy),
        .low_energy         (low_energy)
    );

    lcd_controller #(
        .BANNER_TICKS      (3),
        .WARN_TOGGLE_TICKS (3)
    ) u_lcd (
        .clk                  (clk),
        .rst                  (rst),
        .ce_lcd               (ce_lcd),
        .ce_anim              (ce_anim),
        .game_state           (game_state),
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
    wire [2:0]  p_state;
    wire        p_init;
    wire        p_is_play;
    wire        p_allow;
    wire        p_exp_en;
    wire        p_item_en;
    wire        p_en_en;
    wire        p_disp_en;
    wire [3:0]  p_x, p_y, p_cx, p_cy, p_nx, p_ny;
    wire        p_oob, p_wall, p_step;
    wire [2:0]  p_bat_col;
    wire        p_bat_now, p_bat_pls, p_exit, p_nexit;
    wire [6:0]  p_energy;
    wire        p_ooe, p_low;

    game_fsm u_prio_fsm (
        .clk(clk), .rst(rst), .cmd_start(p_start), .cmd_pause(1'b0), .cmd_restart(1'b0),
        .at_exit(p_exit), .out_of_energy(p_ooe),
        .game_state(p_state), .game_init(p_init), .is_playing(p_is_play),
        .move_allow(p_allow), .explore_en(p_exp_en), .item_en(p_item_en),
        .energy_en(p_en_en), .display_en(p_disp_en)
    );
    map_manager u_prio_map (
        .query_x(p_cx), .query_y(p_cy), .is_wall(p_wall), .scan_row(4'd0), .row_wall()
    );
    collision_detector u_prio_col (
        .player_x(p_x), .player_y(p_y), .move_valid(p_move), .move_dir(DIR_DOWN),
        .target_is_wall(p_wall), .move_allow(p_allow),
        .cand_x(p_cx), .cand_y(p_cy), .out_of_bounds(p_oob),
        .step_valid(p_step), .next_x(p_nx), .next_y(p_ny)
    );
    player_controller #(.INIT_X(4'd14), .INIT_Y(4'd13)) u_prio_player (
        .clk(clk), .rst(rst), .game_init(p_init), .step_valid(p_step),
        .next_x(p_nx), .next_y(p_ny), .player_x(p_x), .player_y(p_y)
    );
    item_manager u_prio_item (
        .clk(clk), .rst(rst), .game_init(p_init), .item_en(p_item_en), .step_valid(p_step),
        .next_x(p_nx), .next_y(p_ny), .player_x(p_x), .player_y(p_y), .scan_row(4'd0),
        .battery_collected(p_bat_col), .battery_pickup_now(p_bat_now),
        .battery_picked_pulse(p_bat_pls), .at_exit(p_exit), .next_at_exit(p_nexit),
        .bat_row_mask(), .exit_row_mask()
    );
    energy_manager #(.INIT_ENERGY(7'd1)) u_prio_energy (
        .clk(clk), .rst(rst), .game_init(p_init), .energy_en(p_en_en),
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
            // Falling edge of lcd_en (1 -> 0) latches command or character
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

    // Pack virtual LCD lines for easy string comparison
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
    integer i;

    task wait_lcd_refresh;
        begin
            // Up to 1 in-progress page (68) + 1 pending page (68) + margin = 150 cycles
            repeat (150) @(posedge clk);
            #1;
        end
    endtask

    task check_lcd;
        input [127:0] exp_l1;
        input [127:0] exp_l2;
        input [159:0] label;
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

    task do_steps;
        input [1:0] dir;
        input integer cnt;
        integer k;
        begin
            for (k = 0; k < cnt; k = k + 1) do_step(dir);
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
        p_start     = 1'b0;
        p_move      = 1'b0;

        repeat (2) @(posedge clk);
        rst = 1'b0;

        // ---------------------------------------------------------------------
        // 1. TITLE state & LCD check
        // ---------------------------------------------------------------------
        wait_lcd_refresh();
        if (game_state !== TITLE || display_en !== 1'b0 || move_allow !== 1'b0) begin
            $display("[FAIL] TITLE state flags wrong");
            errors = errors + 1;
        end
        // Attempt move in TITLE -> blocked
        do_step(DIR_RIGHT);
        if (player_x !== 4'd1 || energy !== 7'd60) begin
            $display("[FAIL] Moved during TITLE!");
            errors = errors + 1;
        end
        check_lcd("THE LAST LIGHT  ", "PRESS START     ", "TITLE");

        // ---------------------------------------------------------------------
        // 2. TITLE -> PLAYING (cmd_start) & LCD ENERGY: 060
        // ---------------------------------------------------------------------
        pulse_start();
        wait_lcd_refresh();
        if (game_state !== PLAYING || display_en !== 1'b1 || move_allow !== 1'b1) begin
            $display("[FAIL] PLAYING state flags wrong");
            errors = errors + 1;
        end
        check_lcd("LEVEL: 01       ", "ENERGY: 060     ", "PLAYING_060");

        // ---------------------------------------------------------------------
        // 3. Mid-refresh `refresh_pending` test:
        //    Take 1 step (60->59), wait 20 cycles (mid-LCD write!), then take
        //    another step (59->58). After refresh completes, LCD MUST show 058!
        // ---------------------------------------------------------------------
        do_step(DIR_RIGHT); // 60 -> 59, starts LCD refresh
        repeat (20) @(posedge clk); // mid-write!
        do_step(DIR_RIGHT); // 59 -> 58, must latch refresh_pending!
        repeat (140) @(posedge clk); #1; // allow current page + pending page to finish
        check_lcd("LEVEL: 01       ", "ENERGY: 058     ", "REFRESH_PENDING_058");

        // ---------------------------------------------------------------------
        // 4. PLAYING -> PAUSE -> PLAYING (freeze verification + LCD)
        // ---------------------------------------------------------------------
        pulse_pause();
        wait_lcd_refresh();
        if (game_state !== PAUSE || move_allow !== 1'b0 || energy_en !== 1'b0) begin
            $display("[FAIL] PAUSE state flags wrong");
            errors = errors + 1;
        end
        do_step(DIR_RIGHT); // Must be frozen!
        if (player_x !== 4'd3 || energy !== 7'd58) begin
            $display("[FAIL] State changed during PAUSE!");
            errors = errors + 1;
        end
        check_lcd("PAUSED          ", "PRESS RESUME    ", "PAUSE");

        pulse_pause(); // Resume via cmd_pause
        wait_lcd_refresh();
        if (game_state !== PLAYING) begin
            $display("[FAIL] Failed to resume from PAUSE");
            errors = errors + 1;
        end

        // ---------------------------------------------------------------------
        // 5. Walk to Bat0 (14,1) -> verify BATTERY FOUND! banner & expiry
        // ---------------------------------------------------------------------
        // Currently at (3,1), energy 58
        do_steps(DIR_RIGHT, 1); // (4,1) E=57
        do_steps(DIR_DOWN,  2); // (4,3) E=55
        do_steps(DIR_RIGHT, 2); // (6,3) E=53
        do_steps(DIR_UP,    2); // (6,1) E=51
        do_steps(DIR_RIGHT, 4); // (10,1) E=47
        do_steps(DIR_DOWN,  2); // (10,3) E=45
        do_steps(DIR_RIGHT, 2); // (12,3) E=43
        do_steps(DIR_UP,    2); // (12,1) E=41
        do_steps(DIR_RIGHT, 2); // (14,1) Bat0! E: 40 - 1 + 20 = 59
        wait_lcd_refresh();
        check_lcd("BATTERY FOUND!  ", "ENERGY +20      ", "BATTERY_BANNER");

        // Expire banner (BANNER_TICKS = 3)
        pulse_anim(3);
        wait_lcd_refresh();
        check_lcd("LEVEL: 01       ", "ENERGY: 059     ", "POST_BANNER_059");

        // ---------------------------------------------------------------------
        // 6. Drain to Low Energy (15) -> verify WARNING! alternating with ENERGY: 015
        // ---------------------------------------------------------------------
        for (i = 0; i < 44; i = i + 1) begin
            do_step(i[0] ? DIR_RIGHT : DIR_LEFT);
        end
        if (energy !== 7'd15 || low_energy !== 1'b1) begin
            $display("[FAIL] Expected low energy 15, got %0d (low=%b)", energy, low_energy);
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("WARNING!        ", "LOW ENERGY      ", "LOW_ENERGY_WARN");

        // Toggle warning page after WARN_TOGGLE_TICKS (3) -> shows exact energy 015
        pulse_anim(3);
        wait_lcd_refresh();
        check_lcd("LEVEL: 01       ", "ENERGY: 015     ", "LOW_ENERGY_NUM");

        // ---------------------------------------------------------------------
        // 7. Drain to 0 -> GAME_OVER -> RESTART -> TITLE
        // ---------------------------------------------------------------------
        for (i = 0; i < 15; i = i + 1) begin
            do_step(i[0] ? DIR_RIGHT : DIR_LEFT);
        end
        @(posedge clk); #1;
        if (game_state !== GAME_OVER || energy !== 7'd0 || move_allow !== 1'b0) begin
            $display("[FAIL] Expected GAME_OVER, state=%0d energy=%0d", game_state, energy);
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("OUT OF ENERGY!  ", "GAME OVER       ", "GAME_OVER");

        pulse_restart();
        wait_lcd_refresh();
        if (game_state !== TITLE || energy !== 7'd60 || battery_collected !== 3'b000) begin
            $display("[FAIL] RESTART from GAME_OVER failed (state=%0d E=%0d bat=%b)",
                     game_state, energy, battery_collected);
            errors = errors + 1;
        end
        check_lcd("THE LAST LIGHT  ", "PRESS START     ", "RESTART_TO_TITLE");

        // ---------------------------------------------------------------------
        // 8. New Game -> Walk to Exit (14,14) -> VICTORY -> RESTART -> TITLE
        // ---------------------------------------------------------------------
        pulse_start();
        // Path (1,1) -> (14,1) [21 steps, Bat0] -> (14,14) [21 steps] = E=38
        do_steps(DIR_RIGHT, 3);
        do_steps(DIR_DOWN,  2);
        do_steps(DIR_RIGHT, 2);
        do_steps(DIR_UP,    2);
        do_steps(DIR_RIGHT, 4);
        do_steps(DIR_DOWN,  2);
        do_steps(DIR_RIGHT, 2);
        do_steps(DIR_UP,    2);
        do_steps(DIR_RIGHT, 2); // (14,1)
        do_steps(DIR_DOWN,  4); // (14,5)
        do_steps(DIR_LEFT,  4); // (10,5)
        do_steps(DIR_DOWN,  2); // (10,7)
        do_steps(DIR_RIGHT, 4); // (14,7)
        do_steps(DIR_DOWN,  7); // (14,14) Exit!
        @(posedge clk); #1;
        if (game_state !== VICTORY || at_exit !== 1'b1 || move_allow !== 1'b0) begin
            $display("[FAIL] Expected VICTORY, state=%0d at_exit=%b pos=(%0d,%0d)",
                     game_state, at_exit, player_x, player_y);
            errors = errors + 1;
        end
        wait_lcd_refresh();
        check_lcd("LEVEL CLEAR!    ", "THE LIGHT LIVES ", "VICTORY");

        pulse_restart();
        @(posedge clk); #1;
        if (game_state !== TITLE) begin
            $display("[FAIL] RESTART from VICTORY failed");
            errors = errors + 1;
        end else begin
            $display("[PASS] Full FSM path (TITLE->PLAY->PAUSE->PLAY->OVER->TITLE->PLAY->WIN->TITLE)");
        end

        // ---------------------------------------------------------------------
        // 9. Last-1-Energy onto Exit Priority Test (VICTORY > GAME_OVER)
        // ---------------------------------------------------------------------
        @(negedge clk); p_start = 1'b1; @(posedge clk); @(negedge clk); p_start = 1'b0;
        @(negedge clk); p_move  = 1'b1; @(posedge clk); @(negedge clk); p_move  = 1'b0;
        @(posedge clk); #1;
        if (p_state === VICTORY && p_exit === 1'b1 && p_energy === 7'd0) begin
            $display("[PASS] Last-1-Energy onto Exit -> VICTORY (priority over GAME_OVER)");
        end else begin
            $display("[FAIL] Priority check: state=%0d exit=%b energy=%0d",
                     p_state, p_exit, p_energy);
            errors = errors + 1;
        end

        // ---------------------------------------------------------------------
        // 10. Verify LCD protocol integrity (lcd_rw always 0, 0xFC commands only)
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
            $display("=== ALL PHASE 7 SYSTEM & LCD TESTS PASSED ===");
        end else begin
            $display("=== PHASE 7 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
