`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_led_matrix_driver
// Description:
//   Self-checking testbench for Phase 1 (16-bit row-query interface):
//     - reset_sync
//     - clock_divider
//     - led_pattern_gen
//     - led_matrix_driver (both High-Active/MSB-Left and Low-Active/LSB-Left)
// =============================================================================
module tb_led_matrix_driver;

    reg        clk;
    reg        rst_in;
    wire       rst_sync_out;

    wire       en_led_scan;
    wire       en_debounce;
    wire       en_anim;
    wire       en_lcd;

    reg  [2:0] pattern_sel;
    reg  [3:0] pixel_x;
    reg  [3:0] pixel_y;
    reg  [3:0] row_sel;

    // Instance 1: High-Active Row & Col, MSB Left (default)
    wire [3:0]  scan_row_hi;
    wire [15:0] row_pixels_hi;
    wire [15:0] row_out_hi;
    wire [15:0] col_out_hi;

    // Instance 2: Low-Active Row & Col, LSB Left (alternate polarity check)
    wire [3:0]  scan_row_lo;
    wire [15:0] row_pixels_lo;
    wire [15:0] row_out_lo;
    wire [15:0] col_out_lo;

    integer errors;
    integer anim_pulses;
    integer lcd_pulses;

    reset_sync #(
        .RST_ACTIVE_HIGH(1)
    ) u_reset_sync (
        .clk     (clk),
        .rst_in  (rst_in),
        .rst_out (rst_sync_out)
    );

    clock_divider #(
        .CLK_FREQ_HZ      (1000),
        .LED_SCAN_FREQ_HZ (1000),
        .DEBOUNCE_FREQ_HZ (1000),
        .ANIM_FREQ_HZ     (10),
        .LCD_FREQ_HZ      (100)
    ) u_clock_divider (
        .clk         (clk),
        .rst         (rst_sync_out),
        .en_led_scan (en_led_scan),
        .en_debounce (en_debounce),
        .en_anim     (en_anim),
        .en_lcd      (en_lcd)
    );

    led_pattern_gen u_pattern_gen_hi (
        .pattern_sel (pattern_sel),
        .pixel_x     (pixel_x),
        .pixel_y     (pixel_y),
        .row_sel     (row_sel),
        .scan_row    (scan_row_hi),
        .row_pixels  (row_pixels_hi)
    );

    led_matrix_driver #(
        .ROW_ACTIVE_HIGH (1),
        .COL_ACTIVE_HIGH (1),
        .COL_MSB_LEFT    (1)
    ) u_dut_hi (
        .clk        (clk),
        .rst        (rst_sync_out),
        .en_scan    (en_led_scan),
        .scan_row   (scan_row_hi),
        .row_pixels (row_pixels_hi),
        .row_out    (row_out_hi),
        .col_out    (col_out_hi)
    );

    led_pattern_gen u_pattern_gen_lo (
        .pattern_sel (pattern_sel),
        .pixel_x     (pixel_x),
        .pixel_y     (pixel_y),
        .row_sel     (row_sel),
        .scan_row    (scan_row_lo),
        .row_pixels  (row_pixels_lo)
    );

    led_matrix_driver #(
        .ROW_ACTIVE_HIGH (0),
        .COL_ACTIVE_HIGH (0),
        .COL_MSB_LEFT    (0)
    ) u_dut_lo (
        .clk        (clk),
        .rst        (rst_sync_out),
        .en_scan    (en_led_scan),
        .scan_row   (scan_row_lo),
        .row_pixels (row_pixels_lo),
        .row_out    (row_out_lo),
        .col_out    (col_out_lo)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Golden reference function for expected row pixels
    function [15:0] expected_row;
        input [2:0] pat;
        input [3:0] px;
        input [3:0] py;
        input [3:0] rsel;
        input [3:0] y;
        integer x;
        begin
            expected_row = 16'h0000;
            case (pat)
                3'd0: expected_row = 16'h0000;
                3'd1: expected_row = 16'hFFFF;
                3'd2: if (y == py) expected_row = (16'h0001 << px);
                3'd3: if (y == rsel) expected_row = 16'hFFFF;
                3'd4: begin
                    for (x = 0; x < 16; x = x + 1)
                        expected_row[x] = (x[0] ^ y[0]);
                end
                3'd5: begin
                    for (x = 0; x < 16; x = x + 1) begin
                        if (x == 0 || x == 15 || y == 4'd0 || y == 4'd15)
                            expected_row[x] = 1'b1;
                        else if (x <= 2 && y <= 4'd2)
                            expected_row[x] = 1'b1;
                        else if ((x == 5 && y >= 4'd4 && y <= 4'd11) || (y == 4'd11 && x >= 5 && x <= 10))
                            expected_row[x] = 1'b1;
                    end
                end
                default: expected_row = 16'h0000;
            endcase
        end
    endfunction

    task verify_full_frame;
        input [127:0] test_name;
        reg [15:0] seen_rows_hi;
        reg [15:0] seen_rows_lo;
        reg [15:0] active_row_lo;
        reg [15:0] active_col_lo;
        reg [15:0] got_row_hi;
        reg [15:0] got_row_lo;
        reg [15:0] exp_row;
        integer step;
        integer r;
        integer x;
        integer active_r_hi;
        integer active_r_lo;
        integer one_count_hi;
        integer one_count_lo;
        integer local_err;
        begin
            seen_rows_hi = 16'd0;
            seen_rows_lo = 16'd0;
            local_err    = 0;

            @(posedge clk);

            for (step = 0; step < 16; step = step + 1) begin
                @(posedge clk);
                #1;

                // Verify HI instance
                one_count_hi = 0;
                active_r_hi  = -1;
                for (r = 0; r < 16; r = r + 1) begin
                    if (row_out_hi[r] === 1'b1) begin
                        one_count_hi = one_count_hi + 1;
                        active_r_hi  = r;
                    end
                end
                if (one_count_hi != 1) begin
                    $display("[FAIL] %0s (HI): row_out not one-hot: %b", test_name, row_out_hi);
                    local_err = local_err + 1;
                end else begin
                    seen_rows_hi[active_r_hi] = 1'b1;
                    for (x = 0; x < 16; x = x + 1)
                        got_row_hi[x] = col_out_hi[15 - x];
                    exp_row = expected_row(pattern_sel, pixel_x, pixel_y, row_sel, active_r_hi[3:0]);
                    if (got_row_hi !== exp_row) begin
                        $display("[FAIL] %0s (HI) row %0d: exp=%b got=%b", test_name, active_r_hi, exp_row, got_row_hi);
                        local_err = local_err + 1;
                    end
                end

                // Verify LO instance
                active_row_lo = ~row_out_lo;
                active_col_lo = ~col_out_lo;
                one_count_lo  = 0;
                active_r_lo   = -1;
                for (r = 0; r < 16; r = r + 1) begin
                    if (active_row_lo[r] === 1'b1) begin
                        one_count_lo = one_count_lo + 1;
                        active_r_lo  = r;
                    end
                end
                if (one_count_lo != 1) begin
                    $display("[FAIL] %0s (LO): ~row_out not one-hot: %b", test_name, active_row_lo);
                    local_err = local_err + 1;
                end else begin
                    seen_rows_lo[active_r_lo] = 1'b1;
                    got_row_lo = active_col_lo;
                    exp_row    = expected_row(pattern_sel, pixel_x, pixel_y, row_sel, active_r_lo[3:0]);
                    if (got_row_lo !== exp_row) begin
                        $display("[FAIL] %0s (LO) row %0d: exp=%b got=%b", test_name, active_r_lo, exp_row, got_row_lo);
                        local_err = local_err + 1;
                    end
                end
            end

            if (seen_rows_hi !== 16'hFFFF || seen_rows_lo !== 16'hFFFF) begin
                $display("[FAIL] %0s: missed rows hi=%b lo=%b", test_name, seen_rows_hi, seen_rows_lo);
                local_err = local_err + 1;
            end

            if (local_err == 0) begin
                $display("[PASS] %0s", test_name);
            end else begin
                errors = errors + local_err;
            end
        end
    endtask

    integer cyc;

    initial begin
        $dumpfile("sim/tb_led_matrix_driver.vcd");
        $dumpvars(0, tb_led_matrix_driver);

        errors      = 0;
        pattern_sel = 3'd0;
        pixel_x     = 4'd0;
        pixel_y     = 4'd0;
        row_sel     = 4'd0;
        rst_in      = 1'b1;

        repeat (3) @(posedge clk);
        #1;
        if (rst_sync_out !== 1'b1 || row_out_hi !== 16'h0000 || col_out_hi !== 16'h0000) begin
            $display("[FAIL] Reset state check failed");
            errors = errors + 1;
        end else begin
            $display("[PASS] Reset state");
        end

        rst_in = 1'b0;
        repeat (3) @(posedge clk);
        #1;
        if (rst_sync_out !== 1'b0) begin
            $display("[FAIL] Reset release failed");
            errors = errors + 1;
        end else begin
            $display("[PASS] Reset synchronous release");
        end

        pattern_sel = 3'd0; verify_full_frame("All_OFF");
        pattern_sel = 3'd1; verify_full_frame("All_ON");

        pattern_sel = 3'd2;
        pixel_x = 4'd0;  pixel_y = 4'd0;  verify_full_frame("Pixel_0_0");
        pixel_x = 4'd15; pixel_y = 4'd0;  verify_full_frame("Pixel_15_0");
        pixel_x = 4'd0;  pixel_y = 4'd15; verify_full_frame("Pixel_0_15");
        pixel_x = 4'd15; pixel_y = 4'd15; verify_full_frame("Pixel_15_15");
        pixel_x = 4'd5;  pixel_y = 4'd9;  verify_full_frame("Pixel_5_9");

        pattern_sel = 3'd3;
        row_sel = 4'd0;  verify_full_frame("Row_0");
        row_sel = 4'd10; verify_full_frame("Row_10");

        pattern_sel = 3'd4; verify_full_frame("Checkerboard");
        pattern_sel = 3'd5; verify_full_frame("Custom_Pattern");

        // Verify clock divider pulse counts
        rst_in = 1'b1;
        repeat (2) @(posedge clk);
        rst_in = 1'b0;
        repeat (2) @(posedge clk);

        anim_pulses = 0;
        lcd_pulses  = 0;
        for (cyc = 0; cyc < 100; cyc = cyc + 1) begin
            @(posedge clk);
            #1;
            if (en_anim) anim_pulses = anim_pulses + 1;
            if (en_lcd)  lcd_pulses  = lcd_pulses + 1;
        end
        if (anim_pulses == 1 && lcd_pulses == 10) begin
            $display("[PASS] Clock_Divider (anim=%0d, lcd=%0d in 100 cycles)", anim_pulses, lcd_pulses);
        end else begin
            $display("[FAIL] Clock_Divider (expected anim=1, lcd=10; got anim=%0d, lcd=%0d)", anim_pulses, lcd_pulses);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("=== ALL PHASE 1 TESTS PASSED ===");
        end else begin
            $display("=== PHASE 1 TESTS FAILED: %0d error(s) ===", errors);
        end

        $finish;
    end

endmodule
