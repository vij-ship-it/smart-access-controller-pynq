// ============================================================================
// decoder2to4.v
// 2-to-4 line DECODER with active-high enable -- DATAFLOW modelling.
// EC234AI Unit II: Decoders / De-multiplexers.
// Used in credential_store to produce one write-enable per user slot.
// ============================================================================
module decoder2to4 (
    input  wire       en,
    input  wire [1:0] sel,
    output wire [3:0] y
);
    assign y[0] = en & ~sel[1] & ~sel[0];
    assign y[1] = en & ~sel[1] &  sel[0];
    assign y[2] = en &  sel[1] & ~sel[0];
    assign y[3] = en &  sel[1] &  sel[0];
endmodule
