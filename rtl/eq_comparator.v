// ============================================================================
// eq_comparator.v
// N-bit equality (identity) comparator -- GATE-LEVEL / STRUCTURAL modelling.
// ADDC topic: magnitude/identity comparators, XNOR-based equality detection.
//
//   eq = (a[0] XNOR b[0]) . (a[1] XNOR b[1]) . ... . (a[W-1] XNOR b[W-1])
// ============================================================================
module eq_comparator #(
    parameter W = 16
)(
    input  wire [W-1:0] a,
    input  wire [W-1:0] b,
    output wire         eq
);
    wire [W-1:0] bit_eq;

    genvar i;
    generate
        for (i = 0; i < W; i = i + 1) begin : g_xnor
            xnor u_xnor (bit_eq[i], a[i], b[i]);   // gate primitive
        end
    endgenerate

    assign eq = &bit_eq;                          // W-input AND (reduction)
endmodule
