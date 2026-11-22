`timescale 1ns/1ps
// =============================================================================
// Module: clock_divider
// Description:
//   Generates single-cycle Clock Enable pulses from a single system clock.
//   No derived clocks are created. Parameterized for VeriInstrument's
//   adjustable clock frequency (`CLK_FREQ_HZ`, default 1000 Hz).
// Standard: Verilog-2001
// =============================================================================
module clock_divider #(
    parameter integer CLK_FREQ_HZ      = 1000,
    parameter integer LED_SCAN_FREQ_HZ = 1000,
    parameter integer DEBOUNCE_FREQ_HZ = 1000,
    parameter integer ANIM_FREQ_HZ     = 8,
    parameter integer LCD_FREQ_HZ      = 100
) (
    input  wire clk,
    input  wire rst,
    output reg  en_led_scan,
    output reg  en_debounce,
    output reg  en_anim,
    output reg  en_lcd
);

    localparam integer LED_DIV  = (CLK_FREQ_HZ > LED_SCAN_FREQ_HZ) ? (CLK_FREQ_HZ / LED_SCAN_FREQ_HZ) : 1;
    localparam integer DEB_DIV  = (CLK_FREQ_HZ > DEBOUNCE_FREQ_HZ) ? (CLK_FREQ_HZ / DEBOUNCE_FREQ_HZ) : 1;
    localparam integer ANIM_DIV = (CLK_FREQ_HZ > ANIM_FREQ_HZ)     ? (CLK_FREQ_HZ / ANIM_FREQ_HZ)     : 1;
    localparam integer LCD_DIV  = (CLK_FREQ_HZ > LCD_FREQ_HZ)      ? (CLK_FREQ_HZ / LCD_FREQ_HZ)      : 1;

    function integer clog2;
        input integer value;
        integer v;
        begin
            v = value - 1;
            for (clog2 = 0; v > 0; clog2 = clog2 + 1) begin
                v = v >> 1;
            end
            if (clog2 == 0) begin
                clog2 = 1;
            end
        end
    endfunction

    localparam integer LED_W  = clog2(LED_DIV);
    localparam integer DEB_W  = clog2(DEB_DIV);
    localparam integer ANIM_W = clog2(ANIM_DIV);
    localparam integer LCD_W  = clog2(LCD_DIV);

    reg [LED_W-1:0]  led_cnt;
    reg [DEB_W-1:0]  deb_cnt;
    reg [ANIM_W-1:0] anim_cnt;
    reg [LCD_W-1:0]  lcd_cnt;

    // LED scan clock enable
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            led_cnt     <= {LED_W{1'b0}};
            en_led_scan <= 1'b0;
        end else if (LED_DIV <= 1) begin
            led_cnt     <= {LED_W{1'b0}};
            en_led_scan <= 1'b1;
        end else if (led_cnt == LED_DIV - 1) begin
            led_cnt     <= {LED_W{1'b0}};
            en_led_scan <= 1'b1;
        end else begin
            led_cnt     <= led_cnt + 1'b1;
            en_led_scan <= 1'b0;
        end
    end

    // Debounce sample clock enable
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            deb_cnt     <= {DEB_W{1'b0}};
            en_debounce <= 1'b0;
        end else if (DEB_DIV <= 1) begin
            deb_cnt     <= {DEB_W{1'b0}};
            en_debounce <= 1'b1;
        end else if (deb_cnt == DEB_DIV - 1) begin
            deb_cnt     <= {DEB_W{1'b0}};
            en_debounce <= 1'b1;
        end else begin
            deb_cnt     <= deb_cnt + 1'b1;
            en_debounce <= 1'b0;
        end
    end

    // Animation tick clock enable
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            anim_cnt <= {ANIM_W{1'b0}};
            en_anim  <= 1'b0;
        end else if (ANIM_DIV <= 1) begin
            anim_cnt <= {ANIM_W{1'b0}};
            en_anim  <= 1'b1;
        end else if (anim_cnt == ANIM_DIV - 1) begin
            anim_cnt <= {ANIM_W{1'b0}};
            en_anim  <= 1'b1;
        end else begin
            anim_cnt <= anim_cnt + 1'b1;
            en_anim  <= 1'b0;
        end
    end

    // LCD step clock enable
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lcd_cnt <= {LCD_W{1'b0}};
            en_lcd  <= 1'b0;
        end else if (LCD_DIV <= 1) begin
            lcd_cnt <= {LCD_W{1'b0}};
            en_lcd  <= 1'b1;
        end else if (lcd_cnt == LCD_DIV - 1) begin
            lcd_cnt <= {LCD_W{1'b0}};
            en_lcd  <= 1'b1;
        end else begin
            lcd_cnt <= lcd_cnt + 1'b1;
            en_lcd  <= 1'b0;
        end
    end

endmodule
