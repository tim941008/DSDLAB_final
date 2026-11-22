`timescale 1ns/1ps
// =============================================================================
// Module: reset_sync
// Description:
//   Asynchronous-assert, synchronous-deassert reset synchronizer.
//   Outputs a clean Active-High internal reset (`rst_out`).
// Standard: Verilog-2001
// =============================================================================
module reset_sync #(
    parameter RST_ACTIVE_HIGH = 1
) (
    input  wire clk,
    input  wire rst_in,
    output wire rst_out
);

    wire rst_active;
    reg  [1:0] sync_ff;

    assign rst_active = (RST_ACTIVE_HIGH != 0) ? rst_in : ~rst_in;

    always @(posedge clk or posedge rst_active) begin
        if (rst_active) begin
            sync_ff <= 2'b11;
        end else begin
            sync_ff <= {sync_ff[0], 1'b0};
        end
    end

    assign rst_out = sync_ff[1];

endmodule
