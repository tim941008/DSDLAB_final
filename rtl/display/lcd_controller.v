`timescale 1ns/1ps
// =============================================================================
// Module: lcd_controller
// Description:
//   Drives SMIMS VeriInstrument 12-bit 2x16 Text LCD display (High Active).
//   IMPORTANT: Not HD44780!
//     - Character encoding: LCD_CODE = ASCII - 8'h20 (space = 8'h00)
//     - Command: 8'hFC hides cursor (RS=0, RW=0)
//     - Write timing: EN falling edge (1 -> 0) latches DB[7:0]
//     - Reset: lcd_rst=1 clears screen and homes cursor to top-left
//
//   Anti-flicker dirty-flag refresh:
//     Refreshes full 32-char page only after reset or when visible content
//     changes (game_state, level, energy, battery banner, or low-energy warning toggle).
//     If content changes mid-refresh, `refresh_pending` triggers an immediate
//     follow-up refresh upon completion.
// Standard: Verilog-2001
// =============================================================================
module lcd_controller #(
    parameter integer BANNER_TICKS      = 12,
    parameter integer WARN_TOGGLE_TICKS = 16
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       ce_lcd,
    input  wire       ce_anim,
    input  wire [2:0] game_state,
    input  wire [35:0] level_bcd,
    input  wire [6:0] energy,
    input  wire       low_energy,
    input  wire       battery_picked_pulse,
    output reg  [7:0] lcd_db,
    output reg        lcd_rs,
    output wire       lcd_rw,
    output reg        lcd_en,
    output reg        lcd_rst
);

    localparam [2:0] TITLE      = 3'd0;
    localparam [2:0] PLAYING    = 3'd1;
    localparam [2:0] PAUSE      = 3'd2;
    localparam [2:0] GAME_OVER  = 3'd3;
    localparam [2:0] VICTORY    = 3'd4;
    localparam [2:0] GENERATING = 3'd5;
    localparam [2:0] PREVIEW    = 3'd6;

    localparam [2:0] S_IDLE      = 3'd0;
    localparam [2:0] S_RST_CLEAR = 3'd1;
    localparam [2:0] S_CMD_LOW   = 3'd2;
    localparam [2:0] S_CHAR_HIGH = 3'd3;
    localparam [2:0] S_CHAR_LOW  = 3'd4;

    localparam [7:0] CMD_HIDE_CURSOR = 8'hFC;

    assign lcd_rw = 1'b0; // Permanently write mode

    // -------------------------------------------------------------------------
    // Battery banner & low-energy warning alternation timers (driven by ce_anim)
    // -------------------------------------------------------------------------
    reg [7:0] bat_banner_cnt;
    reg [7:0] warn_cnt;
    reg       warn_page_sel;

    wire bat_banner_active;
    wire warn_page_active;

    assign bat_banner_active = (game_state == PLAYING) && (bat_banner_cnt != 8'd0);
    assign warn_page_active  = (game_state == PLAYING) && low_energy && !bat_banner_active && warn_page_sel;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            bat_banner_cnt <= 8'd0;
            warn_cnt       <= 8'd0;
            warn_page_sel  <= 1'b1;
        end else begin
            // Battery found banner timer
            if (game_state != PLAYING) begin
                bat_banner_cnt <= 8'd0;
            end else if (battery_picked_pulse) begin
                bat_banner_cnt <= BANNER_TICKS[7:0];
            end else if (ce_anim && (bat_banner_cnt != 8'd0)) begin
                bat_banner_cnt <= bat_banner_cnt - 8'd1;
            end

            // Low-energy warning alternation timer
            if ((game_state != PLAYING) || !low_energy) begin
                warn_cnt      <= 8'd0;
                warn_page_sel <= 1'b1; // Immediately warn upon entering low energy
            end else if (!bat_banner_active && ce_anim) begin
                if (WARN_TOGGLE_TICKS <= 1) begin
                    warn_cnt      <= 8'd0;
                    warn_page_sel <= ~warn_page_sel;
                end else if (warn_cnt >= (WARN_TOGGLE_TICKS[7:0] - 8'd1)) begin
                    warn_cnt      <= 8'd0;
                    warn_page_sel <= ~warn_page_sel;
                end else begin
                    warn_cnt <= warn_cnt + 8'd1;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Snapshot & Dirty-flag detection
    // -------------------------------------------------------------------------
    reg  [2:0] snap_state;
    reg  [35:0] snap_level_bcd;
    reg  [6:0] snap_energy;
    reg        snap_bat;
    reg        snap_warn;

    wire [47:0] cur_sig;
    wire [47:0] snap_sig;
    wire        sig_dirty;

    assign cur_sig   = {game_state, level_bcd, energy, bat_banner_active, warn_page_active};
    assign snap_sig  = {snap_state, snap_level_bcd, snap_energy, snap_bat, snap_warn};
    assign sig_dirty = (cur_sig != snap_sig);

    // -------------------------------------------------------------------------
    // Division-free 3-digit BCD conversion for snap_energy (0..100)
    // -------------------------------------------------------------------------
    reg [3:0] bcd_h;
    reg [3:0] bcd_t;
    reg [3:0] bcd_o;
    reg [6:0] bcd_rem;

    always @(*) begin
        bcd_h = 4'd0;
        if (snap_energy >= 7'd100) begin
            bcd_h   = 4'd1;
            bcd_t   = 4'd0;
            bcd_rem = snap_energy - 7'd100;
        end else if (snap_energy >= 7'd90) begin
            bcd_t   = 4'd9;
            bcd_rem = snap_energy - 7'd90;
        end else if (snap_energy >= 7'd80) begin
            bcd_t   = 4'd8;
            bcd_rem = snap_energy - 7'd80;
        end else if (snap_energy >= 7'd70) begin
            bcd_t   = 4'd7;
            bcd_rem = snap_energy - 7'd70;
        end else if (snap_energy >= 7'd60) begin
            bcd_t   = 4'd6;
            bcd_rem = snap_energy - 7'd60;
        end else if (snap_energy >= 7'd50) begin
            bcd_t   = 4'd5;
            bcd_rem = snap_energy - 7'd50;
        end else if (snap_energy >= 7'd40) begin
            bcd_t   = 4'd4;
            bcd_rem = snap_energy - 7'd40;
        end else if (snap_energy >= 7'd30) begin
            bcd_t   = 4'd3;
            bcd_rem = snap_energy - 7'd30;
        end else if (snap_energy >= 7'd20) begin
            bcd_t   = 4'd2;
            bcd_rem = snap_energy - 7'd20;
        end else if (snap_energy >= 7'd10) begin
            bcd_t   = 4'd1;
            bcd_rem = snap_energy - 7'd10;
        end else begin
            bcd_t   = 4'd0;
            bcd_rem = snap_energy;
        end
        bcd_o = bcd_rem[3:0];
    end

    // Helper: convert standard ASCII byte to VeriInstrument LCD code (ASCII - 0x20)
    function [7:0] enc;
        input [7:0] ascii_c;
        begin
            enc = ascii_c - 8'h20;
        end
    endfunction

    function [7:0] level_digit_code;
        input [35:0] bcd;
        input [3:0] digit_position;
        reg [35:0] shifted_digits;
        reg [3:0] digit;
        reg found_digit;
        integer most_significant;
        integer source_index;
        integer i;
        begin
            most_significant = 0;
            found_digit = 1'b0;
            for (i = 8; i >= 0; i = i - 1) begin
                shifted_digits = bcd >> (i * 4);
                if (!found_digit && (shifted_digits[3:0] != 4'd0)) begin
                    most_significant = i;
                    found_digit = 1'b1;
                end
            end
            if (most_significant < 1) begin
                most_significant = 1;
            end
            if (digit_position <= most_significant) begin
                source_index = most_significant - digit_position;
                shifted_digits = bcd >> (source_index * 4);
                digit = shifted_digits[3:0];
                level_digit_code = {4'h1, digit};
            end else begin
                level_digit_code = 8'h00;
            end
        end
    endfunction

    // -------------------------------------------------------------------------
    // Character ROM Mux (32 chars: 0..15 Line 1, 16..31 Line 2)
    // -------------------------------------------------------------------------
    reg [4:0] char_idx;
    reg [7:0] next_char_code;

    always @(*) begin
        next_char_code = 8'h00; // Space
        case (snap_state)
            TITLE: begin
                // Line 1: "THE LAST LIGHT  "
                // Line 2: "PRESS START     "
                case (char_idx)
                    5'd0:  next_char_code = enc("T");
                    5'd1:  next_char_code = enc("H");
                    5'd2:  next_char_code = enc("E");
                    5'd3:  next_char_code = enc(" ");
                    5'd4:  next_char_code = enc("L");
                    5'd5:  next_char_code = enc("A");
                    5'd6:  next_char_code = enc("S");
                    5'd7:  next_char_code = enc("T");
                    5'd8:  next_char_code = enc(" ");
                    5'd9:  next_char_code = enc("L");
                    5'd10: next_char_code = enc("I");
                    5'd11: next_char_code = enc("G");
                    5'd12: next_char_code = enc("H");
                    5'd13: next_char_code = enc("T");
                    5'd16: next_char_code = enc("P");
                    5'd17: next_char_code = enc("R");
                    5'd18: next_char_code = enc("E");
                    5'd19: next_char_code = enc("S");
                    5'd20: next_char_code = enc("S");
                    5'd21: next_char_code = enc(" ");
                    5'd22: next_char_code = enc("S");
                    5'd23: next_char_code = enc("T");
                    5'd24: next_char_code = enc("A");
                    5'd25: next_char_code = enc("R");
                    5'd26: next_char_code = enc("T");
                    default: next_char_code = 8'h00;
                endcase
            end

            PLAYING: begin
                if (snap_bat) begin
                    // Line 1: "BATTERY FOUND!  "
                    // Line 2: "ENERGY +20      "
                    case (char_idx)
                        5'd0:  next_char_code = enc("B");
                        5'd1:  next_char_code = enc("A");
                        5'd2:  next_char_code = enc("T");
                        5'd3:  next_char_code = enc("T");
                        5'd4:  next_char_code = enc("E");
                        5'd5:  next_char_code = enc("R");
                        5'd6:  next_char_code = enc("Y");
                        5'd7:  next_char_code = enc(" ");
                        5'd8:  next_char_code = enc("F");
                        5'd9:  next_char_code = enc("O");
                        5'd10: next_char_code = enc("U");
                        5'd11: next_char_code = enc("N");
                        5'd12: next_char_code = enc("D");
                        5'd13: next_char_code = enc("!");
                        5'd16: next_char_code = enc("E");
                        5'd17: next_char_code = enc("N");
                        5'd18: next_char_code = enc("E");
                        5'd19: next_char_code = enc("R");
                        5'd20: next_char_code = enc("G");
                        5'd21: next_char_code = enc("Y");
                        5'd22: next_char_code = enc(" ");
                        5'd23: next_char_code = enc("+");
                        5'd24: next_char_code = enc("2");
                        5'd25: next_char_code = enc("0");
                        default: next_char_code = 8'h00;
                    endcase
                end else if (snap_warn) begin
                    // Line 1: "WARNING!        "
                    // Line 2: "LOW ENERGY      "
                    case (char_idx)
                        5'd0:  next_char_code = enc("W");
                        5'd1:  next_char_code = enc("A");
                        5'd2:  next_char_code = enc("R");
                        5'd3:  next_char_code = enc("N");
                        5'd4:  next_char_code = enc("I");
                        5'd5:  next_char_code = enc("N");
                        5'd6:  next_char_code = enc("G");
                        5'd7:  next_char_code = enc("!");
                        5'd16: next_char_code = enc("L");
                        5'd17: next_char_code = enc("O");
                        5'd18: next_char_code = enc("W");
                        5'd19: next_char_code = enc(" ");
                        5'd20: next_char_code = enc("E");
                        5'd21: next_char_code = enc("N");
                        5'd22: next_char_code = enc("E");
                        5'd23: next_char_code = enc("R");
                        5'd24: next_char_code = enc("G");
                        5'd25: next_char_code = enc("Y");
                        default: next_char_code = 8'h00;
                    endcase
                end else begin
                    // Line 1: "LEVEL: 01       " (up to 9 digits)
                    // Line 2: "ENERGY: XXX     "
                    case (char_idx)
                        5'd0:  next_char_code = enc("L");
                        5'd1:  next_char_code = enc("E");
                        5'd2:  next_char_code = enc("V");
                        5'd3:  next_char_code = enc("E");
                        5'd4:  next_char_code = enc("L");
                        5'd5:  next_char_code = enc(":");
                        5'd6:  next_char_code = enc(" ");
                        5'd7:  next_char_code = level_digit_code(snap_level_bcd, 4'd0);
                        5'd8:  next_char_code = level_digit_code(snap_level_bcd, 4'd1);
                        5'd9:  next_char_code = level_digit_code(snap_level_bcd, 4'd2);
                        5'd10: next_char_code = level_digit_code(snap_level_bcd, 4'd3);
                        5'd11: next_char_code = level_digit_code(snap_level_bcd, 4'd4);
                        5'd12: next_char_code = level_digit_code(snap_level_bcd, 4'd5);
                        5'd13: next_char_code = level_digit_code(snap_level_bcd, 4'd6);
                        5'd14: next_char_code = level_digit_code(snap_level_bcd, 4'd7);
                        5'd15: next_char_code = level_digit_code(snap_level_bcd, 4'd8);
                        5'd16: next_char_code = enc("E");
                        5'd17: next_char_code = enc("N");
                        5'd18: next_char_code = enc("E");
                        5'd19: next_char_code = enc("R");
                        5'd20: next_char_code = enc("G");
                        5'd21: next_char_code = enc("Y");
                        5'd22: next_char_code = enc(":");
                        5'd23: next_char_code = enc(" ");
                        5'd24: next_char_code = {4'h1, bcd_h};
                        5'd25: next_char_code = {4'h1, bcd_t};
                        5'd26: next_char_code = {4'h1, bcd_o};
                        default: next_char_code = 8'h00;
                    endcase
                end
            end

            PAUSE: begin
                // Line 1: "PAUSED          "
                // Line 2: "PRESS RESUME    "
                case (char_idx)
                    5'd0:  next_char_code = enc("P");
                    5'd1:  next_char_code = enc("A");
                    5'd2:  next_char_code = enc("U");
                    5'd3:  next_char_code = enc("S");
                    5'd4:  next_char_code = enc("E");
                    5'd5:  next_char_code = enc("D");
                    5'd16: next_char_code = enc("P");
                    5'd17: next_char_code = enc("R");
                    5'd18: next_char_code = enc("E");
                    5'd19: next_char_code = enc("S");
                    5'd20: next_char_code = enc("S");
                    5'd21: next_char_code = enc(" ");
                    5'd22: next_char_code = enc("R");
                    5'd23: next_char_code = enc("E");
                    5'd24: next_char_code = enc("S");
                    5'd25: next_char_code = enc("U");
                    5'd26: next_char_code = enc("M");
                    5'd27: next_char_code = enc("E");
                    default: next_char_code = 8'h00;
                endcase
            end

            VICTORY: begin
                // Line 1: "LEVEL CLEAR!    "
                // Line 2: "PRESS START NEXT"
                case (char_idx)
                    5'd0:  next_char_code = enc("L");
                    5'd1:  next_char_code = enc("E");
                    5'd2:  next_char_code = enc("V");
                    5'd3:  next_char_code = enc("E");
                    5'd4:  next_char_code = enc("L");
                    5'd5:  next_char_code = enc(" ");
                    5'd6:  next_char_code = enc("C");
                    5'd7:  next_char_code = enc("L");
                    5'd8:  next_char_code = enc("E");
                    5'd9:  next_char_code = enc("A");
                    5'd10: next_char_code = enc("R");
                    5'd11: next_char_code = enc("!");
                    5'd16: next_char_code = enc("P");
                    5'd17: next_char_code = enc("R");
                    5'd18: next_char_code = enc("E");
                    5'd19: next_char_code = enc("S");
                    5'd20: next_char_code = enc("S");
                    5'd21: next_char_code = enc(" ");
                    5'd22: next_char_code = enc("S");
                    5'd23: next_char_code = enc("T");
                    5'd24: next_char_code = enc("A");
                    5'd25: next_char_code = enc("R");
                    5'd26: next_char_code = enc("T");
                    5'd27: next_char_code = enc(" ");
                    5'd28: next_char_code = enc("N");
                    5'd29: next_char_code = enc("E");
                    5'd30: next_char_code = enc("X");
                    5'd31: next_char_code = enc("T");
                    default: next_char_code = 8'h00;
                endcase
            end

            GAME_OVER: begin
                // Line 1: "OUT OF ENERGY!  "
                // Line 2: "GAME OVER       "
                case (char_idx)
                    5'd0:  next_char_code = enc("O");
                    5'd1:  next_char_code = enc("U");
                    5'd2:  next_char_code = enc("T");
                    5'd3:  next_char_code = enc(" ");
                    5'd4:  next_char_code = enc("O");
                    5'd5:  next_char_code = enc("F");
                    5'd6:  next_char_code = enc(" ");
                    5'd7:  next_char_code = enc("E");
                    5'd8:  next_char_code = enc("N");
                    5'd9:  next_char_code = enc("E");
                    5'd10: next_char_code = enc("R");
                    5'd11: next_char_code = enc("G");
                    5'd12: next_char_code = enc("Y");
                    5'd13: next_char_code = enc("!");
                    5'd16: next_char_code = enc("G");
                    5'd17: next_char_code = enc("A");
                    5'd18: next_char_code = enc("M");
                    5'd19: next_char_code = enc("E");
                    5'd20: next_char_code = enc(" ");
                    5'd21: next_char_code = enc("O");
                    5'd22: next_char_code = enc("V");
                    5'd23: next_char_code = enc("E");
                    5'd24: next_char_code = enc("R");
                    default: next_char_code = 8'h00;
                endcase
            end

            GENERATING: begin
                // Line 1: "GENERATING MAZE "
                // Line 2: "PLEASE WAIT...  "
                case (char_idx)
                    5'd0:  next_char_code = enc("G");
                    5'd1:  next_char_code = enc("E");
                    5'd2:  next_char_code = enc("N");
                    5'd3:  next_char_code = enc("E");
                    5'd4:  next_char_code = enc("R");
                    5'd5:  next_char_code = enc("A");
                    5'd6:  next_char_code = enc("T");
                    5'd7:  next_char_code = enc("I");
                    5'd8:  next_char_code = enc("N");
                    5'd9:  next_char_code = enc("G");
                    5'd10: next_char_code = enc(" ");
                    5'd11: next_char_code = enc("M");
                    5'd12: next_char_code = enc("A");
                    5'd13: next_char_code = enc("Z");
                    5'd14: next_char_code = enc("E");
                    5'd16: next_char_code = enc("P");
                    5'd17: next_char_code = enc("L");
                    5'd18: next_char_code = enc("E");
                    5'd19: next_char_code = enc("A");
                    5'd20: next_char_code = enc("S");
                    5'd21: next_char_code = enc("E");
                    5'd22: next_char_code = enc(" ");
                    5'd23: next_char_code = enc("W");
                    5'd24: next_char_code = enc("A");
                    5'd25: next_char_code = enc("I");
                    5'd26: next_char_code = enc("T");
                    5'd27: next_char_code = enc(".");
                    5'd28: next_char_code = enc(".");
                    5'd29: next_char_code = enc(".");
                    default: next_char_code = 8'h00;
                endcase
            end

            PREVIEW: begin
                // Line 1: "BATTERY PREVIEW "
                // Line 2: "MEMORIZE SPOTS! "
                case (char_idx)
                    5'd0:  next_char_code = enc("B");
                    5'd1:  next_char_code = enc("A");
                    5'd2:  next_char_code = enc("T");
                    5'd3:  next_char_code = enc("T");
                    5'd4:  next_char_code = enc("E");
                    5'd5:  next_char_code = enc("R");
                    5'd6:  next_char_code = enc("Y");
                    5'd7:  next_char_code = enc(" ");
                    5'd8:  next_char_code = enc("P");
                    5'd9:  next_char_code = enc("R");
                    5'd10: next_char_code = enc("E");
                    5'd11: next_char_code = enc("V");
                    5'd12: next_char_code = enc("I");
                    5'd13: next_char_code = enc("E");
                    5'd14: next_char_code = enc("W");
                    5'd16: next_char_code = enc("M");
                    5'd17: next_char_code = enc("E");
                    5'd18: next_char_code = enc("M");
                    5'd19: next_char_code = enc("O");
                    5'd20: next_char_code = enc("R");
                    5'd21: next_char_code = enc("I");
                    5'd22: next_char_code = enc("Z");
                    5'd23: next_char_code = enc("E");
                    5'd24: next_char_code = enc(" ");
                    5'd25: next_char_code = enc("S");
                    5'd26: next_char_code = enc("P");
                    5'd27: next_char_code = enc("O");
                    5'd28: next_char_code = enc("T");
                    5'd29: next_char_code = enc("S");
                    5'd30: next_char_code = enc("!");
                    default: next_char_code = 8'h00;
                endcase
            end

            default: begin
                next_char_code = 8'h00;
            end
        endcase
    end

    // -------------------------------------------------------------------------
    // Full-page write FSM (driven by ce_lcd)
    // -------------------------------------------------------------------------
    reg [2:0] lcd_fsm;
    reg       refresh_pending;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lcd_fsm         <= S_IDLE;
            refresh_pending <= 1'b1; // Force initial draw after reset
            snap_state      <= TITLE;
            snap_level_bcd  <= 36'h000000001;
            snap_energy     <= 7'd60;
            snap_bat        <= 1'b0;
            snap_warn       <= 1'b0;
            char_idx        <= 5'd0;
            lcd_db          <= 8'h00;
            lcd_rs          <= 1'b0;
            lcd_en          <= 1'b0;
            lcd_rst         <= 1'b0;
        end else begin
            // Latch any change immediately on any clock cycle
            if (sig_dirty) begin
                refresh_pending <= 1'b1;
            end

            if (ce_lcd) begin
                case (lcd_fsm)
                    S_IDLE: begin
                        lcd_en  <= 1'b0;
                        lcd_rst <= 1'b0;
                        if (refresh_pending || sig_dirty) begin
                            snap_state      <= game_state;
                            snap_level_bcd  <= level_bcd;
                            snap_energy     <= energy;
                            snap_bat        <= bat_banner_active;
                            snap_warn       <= warn_page_active;
                            refresh_pending <= 1'b0;
                            lcd_rs          <= 1'b0;
                            lcd_db          <= 8'h00;
                            lcd_en          <= 1'b0;
                            lcd_rst         <= 1'b1; // 1 ce_lcd tick clear + home
                            lcd_fsm         <= S_RST_CLEAR;
                        end
                    end

                    S_RST_CLEAR: begin
                        lcd_rst <= 1'b0;
                        lcd_rs  <= 1'b0;
                        lcd_db  <= CMD_HIDE_CURSOR;
                        lcd_en  <= 1'b1; // Setup hide-cursor command
                        lcd_fsm <= S_CMD_LOW;
                    end

                    S_CMD_LOW: begin
                        lcd_en   <= 1'b0; // Falling edge latches 0xFC
                        char_idx <= 5'd0;
                        lcd_fsm  <= S_CHAR_HIGH;
                    end

                    S_CHAR_HIGH: begin
                        lcd_rs  <= 1'b1;
                        lcd_db  <= next_char_code;
                        lcd_en  <= 1'b1; // Setup character data
                        lcd_fsm <= S_CHAR_LOW;
                    end

                    S_CHAR_LOW: begin
                        lcd_en <= 1'b0; // Falling edge latches character
                        if (char_idx == 5'd31) begin
                            lcd_fsm <= S_IDLE;
                        end else begin
                            char_idx <= char_idx + 5'd1;
                            lcd_fsm  <= S_CHAR_HIGH;
                        end
                    end

                    default: begin
                        lcd_fsm <= S_IDLE;
                        lcd_en  <= 1'b0;
                        lcd_rst <= 1'b0;
                    end
                endcase
            end
        end
    end

endmodule
