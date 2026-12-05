// ============================================================================
// fail_counter.v
// Saturating UP counter for consecutive failed attempts.
// ADDC topics: synchronous counters with clear and saturation.
// 'last_chance' is high when the next failure must trigger lockout
// (count >= MAX_FAIL-1, from a 3-bit magnitude comparator, Unit II).
// ============================================================================
module fail_counter #(
    parameter MAX_FAIL = 3          // 1..7
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       inc,
    input  wire       clr,
    output reg  [2:0] count,
    output wire       last_chance
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            count <= 3'd0;
        else if (clr)
            count <= 3'd0;
        else if (inc && (count < MAX_FAIL))
            count <= count + 3'd1;
    end

    wire gt, eq, lt;
    mag_comparator #(.W(3)) u_cmp (
        .a(count), .b(MAX_FAIL[2:0] - 3'd1), .gt(gt), .eq(eq), .lt(lt)
    );
    assign last_chance = ~lt;          // count >= MAX_FAIL-1
endmodule
