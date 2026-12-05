// ============================================================================
// mag_comparator.v
// N-bit MAGNITUDE comparator -- DATAFLOW modelling (relational operators).
// EC234AI Unit II: Magnitude comparator.
// Used for: BCD-digit validity check (digit <= 9) in code_buffer and the
// lockout threshold check (count >= MAX_FAIL-1) in fail_counter.
// ============================================================================
module mag_comparator #(
    parameter W = 4
)(
    input  wire [W-1:0] a,
    input  wire [W-1:0] b,
    output wire         gt,     // a >  b
    output wire         eq,     // a == b
    output wire         lt      // a <  b
);
    assign gt = (a > b);
    assign eq = (a == b);
    assign lt = (a < b);
endmodule
