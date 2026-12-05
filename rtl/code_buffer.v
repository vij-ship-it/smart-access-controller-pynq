// ============================================================================
// code_buffer.v
// Keypad entry buffer: a 4-digit (16-bit BCD) SHIFT-LEFT REGISTER with a
// digit counter. ADDC topics: shift registers (SIPO, nibble-wide), counters.
//
// - Each valid key press shifts one BCD digit in from the right.
// - Non-BCD keys (A-F) are ignored (4-bit magnitude comparator: digit <= 9).
// - Once 4 digits are stored, further digits are ignored until cleared.
// - 'full' tells the comparators that a complete code is present.
// ============================================================================
module code_buffer #(
    parameter DIGITS = 4
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  clr,          // synchronous clear
    input  wire                  digit_en,     // FSM allows entry
    input  wire                  digit_valid,  // one-cycle key strobe
    input  wire [3:0]            digit,
    output reg  [4*DIGITS-1:0]   code,
    output wire                  full,
    output wire                  empty,
    output wire [2:0]            count_o       // digits typed (for the LED display)
);
    reg [2:0] count;

    // BCD validity check: digit > 9 is rejected (Unit II magnitude comparator)
    wire dig_gt9, dig_eq9, dig_lt9;
    mag_comparator #(.W(4)) u_bcd_chk (
        .a(digit), .b(4'd9), .gt(dig_gt9), .eq(dig_eq9), .lt(dig_lt9)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            code  <= {4*DIGITS{1'b0}};
            count <= 3'd0;
        end else if (clr) begin
            code  <= {4*DIGITS{1'b0}};
            count <= 3'd0;
        end else if (digit_en && digit_valid && !dig_gt9 && (count < DIGITS)) begin
            code  <= {code[4*DIGITS-5:0], digit};   // shift left by one nibble
            count <= count + 3'd1;
        end
    end

    assign count_o = count;
    assign full  = (count == DIGITS);
    assign empty = (count == 3'd0);
endmodule
