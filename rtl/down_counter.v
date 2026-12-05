// ============================================================================
// down_counter.v
// Loadable synchronous DOWN counter with terminal-count (zero) flag.
// ADDC topics: synchronous counters, parallel load, enable.
// Used three times: unlock-pulse timer, lockout timer, temp-code lifetime.
// Load has priority over count; the counter stops at zero.
// ============================================================================
module down_counter #(
    parameter W = 32
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire         load,
    input  wire         en,
    input  wire [W-1:0] load_val,
    output reg  [W-1:0] count,
    output wire         zero
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            count <= {W{1'b0}};
        else if (load)
            count <= load_val;
        else if (en && (count != {W{1'b0}}))
            count <= count - 1'b1;
    end

    assign zero = (count == {W{1'b0}});
endmodule
