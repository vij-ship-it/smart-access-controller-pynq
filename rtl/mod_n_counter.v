// ============================================================================
// mod_n_counter.v
// PROGRAMMABLE MOD-N synchronous up counter -- BEHAVIOURAL modelling.
// EC234AI Unit III: Design of synchronous counter, programmable mod-n counter.
// Counts 0 .. n-1 and wraps; 'tc' (terminal count) is high on count n-1.
// n is an input, so the modulus can be changed at run time.
// Used as the keypad scan-rate divider and the alarm-blink divider.
// ============================================================================
module mod_n_counter #(
    parameter W = 8
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire         en,
    input  wire [W-1:0] n,          // modulus (n >= 1)
    output reg  [W-1:0] count,
    output wire         tc
);
    assign tc = en && (count == n - 1'b1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)       count <= {W{1'b0}};
        else if (tc)      count <= {W{1'b0}};
        else if (en)      count <= count + 1'b1;
    end
endmodule
