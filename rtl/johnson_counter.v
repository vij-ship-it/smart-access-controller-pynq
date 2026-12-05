// ============================================================================
// johnson_counter.v
// 4-bit JOHNSON (twisted-ring) counter -- BEHAVIOURAL modelling.
// EC234AI Unit IV: Ring counters, Johnson counters.
// Sequence: 0000 -> 0001 -> 0011 -> 0111 -> 1111 -> 1110 -> 1100 -> 1000 -> 0000
// (2N = 8 states). Drives a 4-LED "chaser" pattern while the alarm is on.
// ============================================================================
module johnson_counter #(
    parameter N = 4
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire         clr,        // synchronous clear (LEDs off)
    input  wire         en,
    output reg  [N-1:0] q
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)      q <= {N{1'b0}};
        else if (clr)    q <= {N{1'b0}};
        else if (en)     q <= {q[N-2:0], ~q[N-1]};   // shift in inverted MSB
    end
endmodule
