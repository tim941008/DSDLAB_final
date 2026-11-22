`timescale 1ns/1ps
// =============================================================================
// Module: button_debounce
// Description:
//   Synchronizes an asynchronous button input (2-FF), filters mechanical/input
//   bounce using `en_debounce`, and generates a single-cycle `btn_pulse` on
//   each valid press (0 -> 1 transition of debounced state).
//   Holding the button does NOT generate repeated pulses.
// Standard: Verilog-2001
// =============================================================================
module button_debounce #(
    parameter BTN_ACTIVE_HIGH = 1,
    parameter integer DEBOUNCE_TICKS = 20
) (
    input  wire clk,
    input  wire rst,
    input  wire en_debounce,
    input  wire btn_in,
    output reg  btn_level,
    output reg  btn_pulse
);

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

    localparam integer CNT_W = clog2(DEBOUNCE_TICKS + 1);

    reg [1:0]       sync_ff;
    reg [CNT_W-1:0] cnt;

    wire btn_norm;
    assign btn_norm = (BTN_ACTIVE_HIGH != 0) ? sync_ff[1] : ~sync_ff[1];

    // 2-FF synchronizer for asynchronous input
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            sync_ff <= (BTN_ACTIVE_HIGH != 0) ? 2'b00 : 2'b11;
        end else begin
            sync_ff <= {sync_ff[0], btn_in};
        end
    end

    // Debounce counter + single-cycle rising-edge event generator
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            cnt       <= {CNT_W{1'b0}};
            btn_level <= 1'b0;
            btn_pulse <= 1'b0;
        end else begin
            btn_pulse <= 1'b0; // Default: pulse lasts strictly 1 clk cycle

            if (en_debounce) begin
                if (btn_norm == btn_level) begin
                    cnt <= {CNT_W{1'b0}};
                end else if (DEBOUNCE_TICKS <= 1) begin
                    cnt       <= {CNT_W{1'b0}};
                    btn_level <= btn_norm;
                    if (btn_norm == 1'b1) begin
                        btn_pulse <= 1'b1;
                    end
                end else if (cnt == DEBOUNCE_TICKS - 1) begin
                    cnt       <= {CNT_W{1'b0}};
                    btn_level <= btn_norm;
                    if (btn_norm == 1'b1) begin
                        btn_pulse <= 1'b1;
                    end
                end else begin
                    cnt <= cnt + 1'b1;
                end
            end
        end
    end

endmodule
