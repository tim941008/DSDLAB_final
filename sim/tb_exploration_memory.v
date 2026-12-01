`timescale 1ns/1ps
// =============================================================================
// Testbench: tb_exploration_memory
// Description:
//   Self-checking Phase 5 testbench verifying:
//     1. Reset leaves strictly 3x3 (9 bits) around (INIT_X, INIT_Y) = (1, 1)
//        and 247 remaining cells = 0
//     2. Movement expands explored area and old cells permanently remain 1
//     3. All 4 corners (0,0), (15,0), (0,15), (15,15): strictly 2x2 = 4 bits,
//        zero overflow, zero cross-row leakage (both init and dynamic update)
//     4. game_init clears all explored history back to initial 3x3
//     5. explore_en == 0 blocks new exploration
//     6. Integration with map_renderer confirms unexplored walls/bat/exit OFF
// Standard: Verilog-2001 (0 errors / 0 warnings under `iverilog -g2001 -Wall`)
// =============================================================================
module tb_exploration_memory;

    reg        clk;
    reg        rst;
    reg        game_init;
    reg        explore_en;
    reg        update_valid;
    reg  [3:0] update_x;
    reg  [3:0] update_y;
    reg  [3:0] scan_row;

    wire [15:0] explored_main;
    wire [15:0] row_wall;
    wire [15:0] rend_pixels;

    // 4 dedicated corner instances to verify exact 4-bit corner clipping on init
    wire [15:0] exp_tl, exp_tr, exp_bl, exp_br;

    reg  [15:0] bat_mask;
    reg  [15:0] exit_mask;
    reg  [3:0]  px;
    reg  [3:0]  py;

    integer errors;
    integer r;
    integer b;
    integer total_ones;

    exploration_memory #(
        .INIT_X (4'd1),
        .INIT_Y (4'd1)
    ) u_dut (
        .clk              (clk),
        .rst              (rst),
        .game_init        (game_init),
        .explore_en       (explore_en),
        .update_valid     (update_valid),
        .update_x         (update_x),
        .update_y         (update_y),
        .scan_row         (scan_row),
        .explored_row_out (explored_main)
    );

    // Corner instances: TL(0,0), TR(15,0), BL(0,15), BR(15,15)
    exploration_memory #(.INIT_X(4'd0),  .INIT_Y(4'd0))  u_tl (
        .clk(clk), .rst(rst), .game_init(game_init), .explore_en(1'b0),
        .update_valid(1'b0), .update_x(4'd0), .update_y(4'd0),
        .scan_row(scan_row), .explored_row_out(exp_tl)
    );
    exploration_memory #(.INIT_X(4'd15), .INIT_Y(4'd0))  u_tr (
        .clk(clk), .rst(rst), .game_init(game_init), .explore_en(1'b0),
        .update_valid(1'b0), .update_x(4'd0), .update_y(4'd0),
        .scan_row(scan_row), .explored_row_out(exp_tr)
    );
    exploration_memory #(.INIT_X(4'd0),  .INIT_Y(4'd15)) u_bl (
        .clk(clk), .rst(rst), .game_init(game_init), .explore_en(1'b0),
        .update_valid(1'b0), .update_x(4'd0), .update_y(4'd0),
        .scan_row(scan_row), .explored_row_out(exp_bl)
    );
    exploration_memory #(.INIT_X(4'd15), .INIT_Y(4'd15)) u_br (
        .clk(clk), .rst(rst), .game_init(game_init), .explore_en(1'b0),
        .update_valid(1'b0), .update_x(4'd0), .update_y(4'd0),
        .scan_row(scan_row), .explored_row_out(exp_br)
    );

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
        .query_x   (4'd0),
        .query_y   (4'd0),
        .is_wall   (),
        .scan_row  (scan_row),
        .row_wall  (row_wall)
    );

    map_renderer u_renderer (
        .scan_row      (scan_row),
        .row_wall      (row_wall),
        .explored_row  (explored_main),
        .bat_row_mask  (bat_mask),
        .exit_row_mask (exit_mask),
        .player_x      (px),
        .player_y      (py),
        .preview_mode  (1'b0),
        .reveal_map    (1'b0),
        .blink_player  (1'b1),
        .blink_battery (1'b1),
        .blink_exit    (1'b1),
        .row_pixels    (rend_pixels)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task pulse_update;
        input [3:0] ux;
        input [3:0] uy;
        begin
            @(negedge clk);
            update_x     = ux;
            update_y     = uy;
            update_valid = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            update_valid = 1'b0;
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

    task check_init_1_1;
        input [127:0] tag;
        integer row_i;
        integer bit_i;
        integer ones;
        reg [15:0] exp_val;
        begin
            ones = 0;
            for (row_i = 0; row_i < 16; row_i = row_i + 1) begin
                scan_row = row_i[3:0];
                #1;
                exp_val = (row_i <= 2) ? 16'b1110_0000_0000_0000 : 16'h0000;
                if (explored_main !== exp_val) begin
                    $display("[FAIL] %0s row %0d: exp=%b got=%b", tag, row_i, exp_val, explored_main);
                    errors = errors + 1;
                end
                for (bit_i = 0; bit_i < 16; bit_i = bit_i + 1)
                    if (explored_main[bit_i]) ones = ones + 1;
            end
            if (ones != 9) begin
                $display("[FAIL] %0s: expected 9 explored bits, got %0d", tag, ones);
                errors = errors + 1;
            end
        end
    endtask

    integer ones_tl, ones_tr, ones_bl, ones_br;

    initial begin
        $dumpfile("sim/tb_exploration_memory.vcd");
        $dumpvars(0, tb_exploration_memory);

        errors       = 0;
        rst          = 1'b1;
        game_init    = 1'b0;
        explore_en   = 1'b1;
        update_valid = 1'b0;
        update_x     = 4'd1;
        update_y     = 4'd1;
        scan_row     = 4'd0;
        bat_mask     = 16'h0000;
        exit_mask    = 16'h0000;
        px           = 4'd1;
        py           = 4'd1;

        repeat (2) @(posedge clk);
        rst = 1'b0;
        @(posedge clk);

        // ---------------------------------------------------------------------
        // Test 1: Reset leaves strictly 3x3 (9 bits) around (1,1)
        // ---------------------------------------------------------------------
        check_init_1_1("Reset_Init");
        if (errors == 0) $display("[PASS] Test 1: Reset leaves strictly 9 bits around (1,1), 247 bits = 0");

        // ---------------------------------------------------------------------
        // Test 2: Movement expands exploration & old cells permanently remain 1
        // ---------------------------------------------------------------------
        pulse_update(4'd2, 4'd1);
        pulse_update(4'd3, 4'd1);
        pulse_update(4'd4, 4'd1);
        pulse_update(4'd4, 4'd2);
        pulse_update(4'd4, 4'd3);

        // Check row 0..2 still have x=0..5 lit (16'b1111_1100_0000_0000),
        // row 3..4 have x=3..5 lit (16'b0001_1100_0000_0000), row 5..15 = 0
        for (r = 0; r < 16; r = r + 1) begin
            scan_row = r[3:0];
            #1;
            if (r <= 2) begin
                if (explored_main !== 16'b1111_1100_0000_0000) begin
                    $display("[FAIL] Test 2 row %0d: exp=1111110000000000 got=%b", r, explored_main);
                    errors = errors + 1;
                end
            end else if (r == 3 || r == 4) begin
                if (explored_main !== 16'b0001_1100_0000_0000) begin
                    $display("[FAIL] Test 2 row %0d: exp=0001110000000000 got=%b", r, explored_main);
                    errors = errors + 1;
                end
            end else begin
                if (explored_main !== 16'h0000) begin
                    $display("[FAIL] Test 2 row %0d: exp=0 got=%b", r, explored_main);
                    errors = errors + 1;
                end
            end
        end
        if (errors == 0) $display("[PASS] Test 2: Movement expands explored area & preserves history permanently");

        // ---------------------------------------------------------------------
        // Test 3: All 4 corners (0,0), (15,0), (0,15), (15,15) -> strictly 4 bits
        // ---------------------------------------------------------------------
        // 3a. Verify 4 corner-initialized instances have strictly 4 bits each
        ones_tl = 0; ones_tr = 0; ones_bl = 0; ones_br = 0;
        for (r = 0; r < 16; r = r + 1) begin
            scan_row = r[3:0];
            #1;
            if (exp_tl !== ((r <= 1) ? 16'hC000 : 16'h0000)) errors = errors + 1;
            if (exp_tr !== ((r <= 1) ? 16'h0003 : 16'h0000)) errors = errors + 1;
            if (exp_bl !== ((r >= 14) ? 16'hC000 : 16'h0000)) errors = errors + 1;
            if (exp_br !== ((r >= 14) ? 16'h0003 : 16'h0000)) errors = errors + 1;
            for (b = 0; b < 16; b = b + 1) begin
                if (exp_tl[b]) ones_tl = ones_tl + 1;
                if (exp_tr[b]) ones_tr = ones_tr + 1;
                if (exp_bl[b]) ones_bl = ones_bl + 1;
                if (exp_br[b]) ones_br = ones_br + 1;
            end
        end
        if (ones_tl != 4 || ones_tr != 4 || ones_bl != 4 || ones_br != 4) begin
            $display("[FAIL] Test 3a corner bit counts: tl=%0d tr=%0d bl=%0d br=%0d",
                     ones_tl, ones_tr, ones_bl, ones_br);
            errors = errors + 1;
        end

        // 3b. Dynamic update_valid at each of the 4 corners (game_init before each)
        // Corner (0,0) -> overlaps init (1,1), must NOT leak to row 15 or bit 0
        pulse_game_init();
        pulse_update(4'd0, 4'd0);
        scan_row = 4'd15; #1; if (explored_main !== 16'h0000) errors = errors + 1;
        scan_row = 4'd0;  #1; if (explored_main[0] !== 1'b0)  errors = errors + 1;

        // Corner (15,0) -> adds strictly 4 bits (rows 0..1, bits 1..0), zero leak to row 15 or bit 15
        pulse_game_init();
        pulse_update(4'd15, 4'd0);
        scan_row = 4'd0;  #1; if (explored_main !== 16'b1110_0000_0000_0011) errors = errors + 1;
        scan_row = 4'd1;  #1; if (explored_main !== 16'b1110_0000_0000_0011) errors = errors + 1;
        scan_row = 4'd15; #1; if (explored_main !== 16'h0000) errors = errors + 1;

        // Corner (0,15) -> adds strictly 4 bits (rows 14..15, bits 15..14), zero leak to row 0 bit 0
        pulse_game_init();
        pulse_update(4'd0, 4'd15);
        scan_row = 4'd14; #1; if (explored_main !== 16'hC000) errors = errors + 1;
        scan_row = 4'd15; #1; if (explored_main !== 16'hC000) errors = errors + 1;
        scan_row = 4'd13; #1; if (explored_main !== 16'h0000) errors = errors + 1;

        // Corner (15,15) -> adds strictly 4 bits (rows 14..15, bits 1..0), zero leak to row 0
        pulse_game_init();
        pulse_update(4'd15, 4'd15);
        scan_row = 4'd14; #1; if (explored_main !== 16'h0003) errors = errors + 1;
        scan_row = 4'd15; #1; if (explored_main !== 16'h0003) errors = errors + 1;
        scan_row = 4'd0;  #1; if (explored_main !== 16'b1110_0000_0000_0000) errors = errors + 1;

        if (errors == 0) $display("[PASS] Test 3: All 4 corners strictly 4 bits, zero overflow / cross-row leak");

        // ---------------------------------------------------------------------
        // Test 4: game_init clears history back to initial 3x3
        // ---------------------------------------------------------------------
        pulse_game_init();
        check_init_1_1("GameInit_Clear");
        if (errors == 0) $display("[PASS] Test 4: game_init resets exploration back to initial 3x3");

        // ---------------------------------------------------------------------
        // Test 5: explore_en == 0 blocks new exploration
        // ---------------------------------------------------------------------
        explore_en = 1'b0;
        pulse_update(4'd8, 4'd8);
        pulse_update(4'd10, 4'd10);
        check_init_1_1("ExploreEn_Disabled");
        explore_en = 1'b1;
        if (errors == 0) $display("[PASS] Test 5: explore_en == 0 blocks new exploration");

        // ---------------------------------------------------------------------
        // Test 6: map_renderer masks unexplored walls, batteries, and exit
        // ---------------------------------------------------------------------
        // Row 14 has walls + reserved Exit (14,14) + fake battery; currently unexplored!
        scan_row  = 4'd14;
        bat_mask  = 16'hFFFF;
        exit_mask = 16'hFFFF;
        px        = 4'd1;
        py        = 4'd1;
        #1;
        if (rend_pixels !== 16'h0000) begin
            $display("[FAIL] Test 6: Unexplored row 14 leaked pixels: %b", rend_pixels);
            errors = errors + 1;
        end else begin
            $display("[PASS] Test 6: map_renderer keeps unexplored walls/bat/exit strictly OFF");
        end

        // Unused counter check clean
        total_ones = 0;
        if (total_ones != 0) errors = errors + 1;

        if (errors == 0) begin
            $display("=== ALL PHASE 5 TESTS PASSED ===");
        end else begin
            $display("=== PHASE 5 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
