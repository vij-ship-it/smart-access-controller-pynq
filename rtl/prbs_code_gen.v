// ============================================================================
// prbs_code_gen.v
// PRBS SEQUENCE GENERATOR for automatic temporary codes.
// EC234AI Unit IV: Sequence generators (PRBS) using shift registers;
//                  Unit II: code converters.
//
// 16-bit Fibonacci LFSR, polynomial x^16 + x^14 + x^13 + x^11 + 1
// (maximal length: 65535 states). It runs freely every clock, so the value
// captured when the admin presses ENTER depends on human timing.
// Each nibble is converted to a BCD digit:  n > 9 ? n - 6 : n
// (10..15 -> 4..9), so the result is always a valid 4-digit keypad code.
// NOTE: an LFSR is predictable; fine for a lab design, not for real security.
// ============================================================================
module prbs_code_gen #(
    parameter [15:0] SEED = 16'hACE1      // must be non-zero
)(
    input  wire        clk,
    input  wire        rst_n,
    output reg  [15:0] lfsr,
    output wire [15:0] bcd_code
);
    wire feedback = lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) lfsr <= SEED;
        else        lfsr <= {lfsr[14:0], feedback};
    end

    // nibble -> BCD digit code converter (dataflow)
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_bcd
            wire [3:0] nib = lfsr[4*i +: 4];
            assign bcd_code[4*i +: 4] = (nib > 4'd9) ? (nib - 4'd6) : nib;
        end
    endgenerate
endmodule
