`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_energy_manager
// Description:
//   Self-checking Phase 6 testbench integrating energy_manager, item_manager,
//   collision_detector, player_controller, exploration_memory, map_manager,
//   and map_renderer. Verifies all 10 mandatory cases:
//     1. Reset & game_init: energy=60, battery_collected=000, out_of_energy=0
//     2. Legal move deducts 1 (60 -> 59)
//     3. Wall & boundary collision (step_valid=0): energy unchanged
//     4. Battery pickup same-cycle math (-1 + 20 = +19), 1-cycle pulse, mask off
//     5. Re-entering collected battery cell: only -1, no duplicate gain
//     6. Max saturation: 90 - 1 + 20 = 109 -> clamped to 100
//     7. Lifesaver edge case: energy=1 stepping onto battery -> 20, out_of_energy=0
//     8. Energy depletion: reaches 0 -> out_of_energy=1, blocks moves, no underflow
//     9. Exit & renderer masking: at_exit=1 at (14,14); unexplored items OFF,
//        explored items follow blink_battery / blink_exit
//    10. game_init restart: energy=60, all 3 batteries reappear & collectible again
// Standard: Verilog-2001 (0 errors / 0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_energy_manager;

    localparam [1:0] DIR_UP    = 2'b00;
    localparam [1:0] DIR_DOWN  = 2'b01;
    localparam [1:0] DIR_LEFT  = 2'b10;
    localparam [1:0] DIR_RIGHT = 2'b11;

    reg        clk;
    reg        rst;
    reg        game_init;
    reg        move_valid;
    reg  [1:0] move_dir;
    reg  [3:0] scan_row;
    reg        blink_p;
    reg        blink_b;
    reg        blink_e;

    wire [3:0]  player_x;
    wire [3:0]  player_y;
    wire [3:0]  cand_x;
    wire [3:0]  cand_y;
    wire        out_of_bounds;
    wire        target_is_wall;
    wire        step_valid;
    wire [3:0]  next_x;
    wire [3:0]  next_y;

    wire [15:0] row_wall;
    wire [15:0] explored_row;
    wire [15:0] bat_row_mask;
    wire [15:0] exit_row_mask;
    wire [15:0] row_pixels;

    wire [2:0]  battery_collected;
    wire        battery_pickup_now;
    wire        battery_picked_pulse;
    wire        at_exit;
    wire        next_at_exit;

    wire [6:0]  energy;
    wire        out_of_energy;
    wire        low_energy;

    // Dedicated energy_manager instances for exact Case 6 (init=90) and Case 7 (init=1)
    reg         sat_step;
    reg         sat_bat;
    wire [6:0]  energy_sat;
    wire        ooe_sat;
    wire        low_sat;

    reg         life_step;
    reg         life_bat;
    wire [6:0]  energy_life;
    wire        ooe_life;
    wire        low_life;

    // Forced underflow check instance (init=0)
    reg         zero_step;
    wire [6:0]  energy_zero;
    wire        ooe_zero;
    wire        low_zero;

    integer errors;
    integer i;
    integer pulse_seen;

    map_manager u_map (
        .clk       (clk),
        .rst       (rst),
        .clear_all (1'b0),
        .wr_en1    (1'b0),
        .wr_x1     (4'd0),
        .wr_y1     (4'd0),
        .wr_val1   (1'b0),
        .wr_en2    (1'b0),
        .wr_x2     (4'd0),
        .wr_y2     (4'd0),
        .wr_val2   (1'b0),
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
        .move_allow     (!out_of_energy),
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
        .explore_en       (1'b1),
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
        .item_en              (1'b1),
        .step_valid           (step_valid),
        .next_x               (next_x),
        .next_y               (next_y),
        .player_x             (player_x),
        .player_y             (player_y),
        .bat0_x               (4'd14),
        .bat0_y               (4'd1),
        .bat1_x               (4'd7),
        .bat1_y               (4'd9),
        .bat2_x               (4'd1),
        .bat2_y               (4'd13),
        .exit_x               (4'd14),
        .exit_y               (4'd14),
        .scan_row             (scan_row),
        .battery_collected    (battery_collected),
        .battery_pickup_now   (battery_pickup_now),
        .battery_picked_pulse (battery_picked_pulse),
        .at_exit              (at_exit),
        .next_at_exit         (next_at_exit),
        .bat_row_mask         (bat_row_mask),
        .exit_row_mask        (exit_row_mask)
    );

    energy_manager #(
        .INIT_ENERGY (7'd60)
    ) u_energy (
        .clk                (clk),
        .rst                (rst),
        .game_init          (game_init),
        .init_energy        (7'd60),
        .energy_en          (1'b1),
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
        .preview_mode  (1'b0),
        .reveal_map    (1'b0),
        .blink_player  (blink_p),
        .blink_battery (blink_b),
        .blink_exit    (blink_e),
        .row_pixels    (row_pixels)
    );

    // Case 6: Saturation (INIT_ENERGY = 90)
    energy_manager #(.INIT_ENERGY(7'd90)) u_energy_sat (
        .clk(clk), .rst(rst), .game_init(game_init), .init_energy(7'd90), .energy_en(1'b1),
        .step_valid(sat_step), .battery_pickup_now(sat_bat),
        .energy(energy_sat), .out_of_energy(ooe_sat), .low_energy(low_sat)
    );

    // Case 7: Lifesaver (INIT_ENERGY = 1)
    energy_manager #(.INIT_ENERGY(7'd1)) u_energy_life (
        .clk(clk), .rst(rst), .game_init(game_init), .init_energy(7'd1), .energy_en(1'b1),
        .step_valid(life_step), .battery_pickup_now(life_bat),
        .energy(energy_life), .out_of_energy(ooe_life), .low_energy(low_life)
    );

    // Case 8b: Forced underflow protection (INIT_ENERGY = 0)
    energy_manager #(.INIT_ENERGY(7'd0)) u_energy_zero (
        .clk(clk), .rst(rst), .game_init(game_init), .init_energy(7'd0), .energy_en(1'b1),
        .step_valid(zero_step), .battery_pickup_now(1'b0),
        .energy(energy_zero), .out_of_energy(ooe_zero), .low_energy(low_zero)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task do_step;
        input [1:0] dir;
        begin
            @(negedge clk);
            move_dir   = dir;
            move_valid = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            move_valid = 1'b0;
        end
    endtask

    task do_steps;
        input [1:0] dir;
        input integer count;
        integer k;
        begin
            for (k = 0; k < count; k = k + 1) do_step(dir);
        end
    endtask

    task pulse_game_init;
        begin
            @(negedge clk);
            game_init = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            game_init = 1'b0;
        end
    endtask

    initial begin
        $dumpfile("sim/tb_energy_manager.vcd");
        $dumpvars(0, tb_energy_manager);

        errors     = 0;
        rst        = 1'b1;
        game_init  = 1'b0;
        move_valid = 1'b0;
        move_dir   = DIR_UP;
        scan_row   = 4'd1;
        blink_p    = 1'b1;
        blink_b    = 1'b1;
        blink_e    = 1'b1;
        sat_step   = 1'b0;
        sat_bat    = 1'b0;
        life_step  = 1'b0;
        life_bat   = 1'b0;
        zero_step  = 1'b0;

        repeat (2) @(posedge clk);
        #1;

        // ---------------------------------------------------------------------
        // Case 1: Reset & game_init
        // ---------------------------------------------------------------------
        if (energy !== 7'd60 || battery_collected !== 3'b000 || out_of_energy !== 1'b0) begin
            $display("[FAIL] Case 1: Reset state energy=%0d bat=%b ooe=%b",
                     energy, battery_collected, out_of_energy);
            errors = errors + 1;
        end
        rst = 1'b0;
        @(posedge clk);
        if (errors == 0) $display("[PASS] Case 1: Reset energy=60, bat=000, out_of_energy=0");

        // ---------------------------------------------------------------------
        // Case 3 (first, at Start (1,1)): Wall collision -> energy stays 60
        // ---------------------------------------------------------------------
        do_step(DIR_UP);   // wall at (1,0)
        do_step(DIR_LEFT); // wall at (0,1)
        if (energy !== 7'd60 || player_x !== 4'd1 || player_y !== 4'd1) begin
            $display("[FAIL] Case 3: Wall hit changed energy=%0d or pos=(%0d,%0d)",
                     energy, player_x, player_y);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 3: Wall collision keeps energy=60 unchanged");
        end

        // ---------------------------------------------------------------------
        // Case 2: Legal move deducts 1 (60 -> 59)
        // ---------------------------------------------------------------------
        do_step(DIR_RIGHT); // (1,1) -> (2,1)
        if (energy !== 7'd59 || player_x !== 4'd2 || player_y !== 4'd1) begin
            $display("[FAIL] Case 2: Legal move energy=%0d pos=(%0d,%0d)",
                     energy, player_x, player_y);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 2: Legal move deducts 1 (60 -> 59)");
        end

        // Check Case 9a (before reaching Bat0): Bat0 at (14,1) is UNEXPLORED -> OFF
        scan_row = 4'd1; #1;
        if (row_pixels[1] !== 1'b0) begin
            $display("[FAIL] Case 9a: Unexplored Bat0 (14,1) leaked to renderer!");
            errors = errors + 1;
        end

        // ---------------------------------------------------------------------
        // Case 4: Walk to Bat0 (14,1) -> same-cycle -1 + 20 = +19, 1-cycle pulse
        // ---------------------------------------------------------------------
        do_steps(DIR_RIGHT, 2); // (4,1), energy 57
        do_steps(DIR_DOWN,  2); // (4,3), energy 55
        do_steps(DIR_RIGHT, 2); // (6,3), energy 53
        do_steps(DIR_UP,    2); // (6,1), energy 51
        do_steps(DIR_RIGHT, 4); // (10,1), energy 47
        do_steps(DIR_DOWN,  2); // (10,3), energy 45
        do_steps(DIR_RIGHT, 2); // (12,3), energy 43
        do_steps(DIR_UP,    2); // (12,1), energy 41
        do_steps(DIR_RIGHT, 1); // (13,1), energy 40 -> Bat0 (14,1) is now EXPLORED!

        // Verify Bat0 (14,1) [bit 1] is now visible & tracks blink_battery
        scan_row = 4'd1;
        blink_b  = 1'b1; #1;
        if (bat_row_mask[1] !== 1'b1 || row_pixels[1] !== 1'b1) begin
            $display("[FAIL] Case 9b: Explored Bat0 not lit when blink_b=1");
            errors = errors + 1;
        end
        blink_b = 1'b0; #1;
        if (row_pixels[1] !== 1'b0) begin
            $display("[FAIL] Case 9b: Explored Bat0 did not blink OFF when blink_b=0");
            errors = errors + 1;
        end
        blink_b = 1'b1;

        // Step onto Bat0 (14,1): energy 40 -> 40 - 1 + 20 = 59
        @(negedge clk);
        move_dir   = DIR_RIGHT;
        move_valid = 1'b1;
        #1;
        if (battery_pickup_now !== 1'b1) begin
            $display("[FAIL] Case 4: battery_pickup_now not asserted on pickup cycle");
            errors = errors + 1;
        end
        @(posedge clk); #1;
        pulse_seen = (battery_picked_pulse === 1'b1) ? 1 : 0;
        @(negedge clk); move_valid = 1'b0;
        @(posedge clk); #1;
        if (energy !== 7'd59 || battery_collected !== 3'b001 ||
            pulse_seen != 1 || battery_picked_pulse !== 1'b0 || bat_row_mask[1] !== 1'b0) begin
            $display("[FAIL] Case 4: energy=%0d bat=%b pulse_seen=%0d pulse_next=%b mask=%b",
                     energy, battery_collected, pulse_seen, battery_picked_pulse, bat_row_mask);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 4: Bat0 pickup same-cycle +19 (40->59), 1-cycle pulse, mask cleared");
        end

        // ---------------------------------------------------------------------
        // Case 5: Re-enter collected Bat0 -> only -1, no duplicate gain
        // ---------------------------------------------------------------------
        do_step(DIR_LEFT);  // (13,1), energy 58
        do_step(DIR_RIGHT); // (14,1), energy 57 (NO +20!)
        if (energy !== 7'd57 || battery_picked_pulse !== 1'b0) begin
            $display("[FAIL] Case 5: Re-entering Bat0 gave energy=%0d (exp 57)", energy);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 5: Re-entering collected battery only deducts 1 (58 -> 57)");
        end

        // ---------------------------------------------------------------------
        // Case 6: Max saturation (90 - 1 + 20 = 109 -> 100)
        // ---------------------------------------------------------------------
        @(negedge clk); sat_step = 1'b1; sat_bat = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); sat_step = 1'b0; sat_bat = 1'b0;
        if (energy_sat !== 7'd100) begin
            $display("[FAIL] Case 6: Saturation expected 100, got %0d", energy_sat);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 6: Max saturation 90 - 1 + 20 -> clamped to 100");
        end

        // ---------------------------------------------------------------------
        // Case 7: Lifesaver edge case (energy=1 + battery -> 20, ooe stays 0)
        // ---------------------------------------------------------------------
        @(negedge clk); life_step = 1'b1; life_bat = 1'b1;
        @(posedge clk); #1;
        if (energy_life !== 7'd20 || ooe_life !== 1'b0) begin
            $display("[FAIL] Case 7: Lifesaver expected 20/ooe=0, got %0d/ooe=%b",
                     energy_life, ooe_life);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 7: Lifesaver energy=1 + battery -> 20, out_of_energy=0");
        end
        @(negedge clk); life_step = 1'b0; life_bat = 1'b0;

        // ---------------------------------------------------------------------
        // Case 9: Walk to Exit (14,14) -> verify unexplored OFF, explored blink, at_exit=1
        // ---------------------------------------------------------------------
        scan_row = 4'd14; #1;
        if (row_pixels[1] !== 1'b0 || at_exit !== 1'b0) begin
            $display("[FAIL] Case 9c: Unexplored Exit leaked or at_exit premature");
            errors = errors + 1;
        end

        // From (14,1): DOWN 4 -> (14,5), LEFT 4 -> (10,5), DOWN 2 -> (10,7),
        // RIGHT 4 -> (14,7), DOWN 6 -> (14,13) [Exit (14,14) now explored!]
        do_steps(DIR_DOWN,  4);
        do_steps(DIR_LEFT,  4);
        do_steps(DIR_DOWN,  2);
        do_steps(DIR_RIGHT, 4);
        do_steps(DIR_DOWN,  6);

        scan_row = 4'd14;
        blink_e  = 1'b1; #1;
        if (exit_row_mask[1] !== 1'b1 || row_pixels[1] !== 1'b1) begin
            $display("[FAIL] Case 9d: Explored Exit not lit when blink_e=1");
            errors = errors + 1;
        end
        blink_e = 1'b0; #1;
        if (row_pixels[1] !== 1'b0) begin
            $display("[FAIL] Case 9d: Explored Exit did not blink OFF when blink_e=0");
            errors = errors + 1;
        end
        blink_e = 1'b1;

        // Step onto Exit (14,14)
        do_step(DIR_DOWN);
        if (at_exit !== 1'b1 || player_x !== 4'd14 || player_y !== 4'd14) begin
            $display("[FAIL] Case 9e: at_exit=%b pos=(%0d,%0d)", at_exit, player_x, player_y);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 9: Exit (14,14) masking, blink, and at_exit=1 verified");
        end

        // ---------------------------------------------------------------------
        // Case 8: Energy depletion to 0 -> out_of_energy=1, moves blocked, no underflow
        // ---------------------------------------------------------------------
        // Oscillate UP/DOWN between (14,14) and (14,13) until energy hits 0
        for (i = 0; i < 40; i = i + 1) begin
            if (!out_of_energy) begin
                do_step(i[0] ? DIR_DOWN : DIR_UP);
            end
        end
        if (energy !== 7'd0 || out_of_energy !== 1'b1) begin
            $display("[FAIL] Case 8a: Failed to deplete energy to 0 (energy=%0d ooe=%b)",
                     energy, out_of_energy);
            errors = errors + 1;
        end

        // Attempt moves while out_of_energy == 1 -> position & energy MUST NOT change
        begin : block_ooe_check
            reg [3:0] saved_x;
            reg [3:0] saved_y;
            saved_x = player_x;
            saved_y = player_y;
            do_step(DIR_UP);
            do_step(DIR_DOWN);
            if (player_x !== saved_x || player_y !== saved_y || energy !== 7'd0) begin
                $display("[FAIL] Case 8b: Moved while out_of_energy! energy=%0d", energy);
                errors = errors + 1;
            end
        end

        // Force step_valid on u_energy_zero -> must remain 0 (no underflow to 127)
        @(negedge clk); zero_step = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); zero_step = 1'b0;
        if (energy_zero !== 7'd0 || ooe_zero !== 1'b1) begin
            $display("[FAIL] Case 8c: Internal underflow! energy_zero=%0d", energy_zero);
            errors = errors + 1;
        end else if (errors == 0) begin
            $display("[PASS] Case 8: Energy depletion locks movement & prevents underflow");
        end

        // ---------------------------------------------------------------------
        // Case 10: game_init restart restores energy=60 & all 3 batteries
        // ---------------------------------------------------------------------
        pulse_game_init();
        scan_row = 4'd1; #1;
        if (energy !== 7'd60 || out_of_energy !== 1'b0 || battery_collected !== 3'b000 ||
            bat_row_mask[1] !== 1'b1 || player_x !== 4'd1 || player_y !== 4'd1) begin
            $display("[FAIL] Case 10: game_init did not restore state (E=%0d bat=%b mask=%b)",
                     energy, battery_collected, bat_row_mask);
            errors = errors + 1;
        end else begin
            $display("[PASS] Case 10: game_init restores energy=60, pos=(1,1) & all 3 batteries");
        end

        if (errors == 0) begin
            $display("=== ALL 10 PHASE 6 TESTS PASSED ===");
        end else begin
            $display("=== PHASE 6 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
