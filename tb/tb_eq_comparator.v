// Unit test: eq_comparator (exhaustive 8-bit + random 16-bit)
`timescale 1ns/1ps
module tb_eq_comparator;
    reg  [7:0]  a8, b8;
    reg  [15:0] a16, b16;
    wire        eq8, eq16;
    integer i, j, errors = 0;

    eq_comparator #(.W(8))  u8  (.a(a8),  .b(b8),  .eq(eq8));
    eq_comparator #(.W(16)) u16 (.a(a16), .b(b16), .eq(eq16));

    initial begin
        for (i = 0; i < 256; i = i + 1)
            for (j = 0; j < 256; j = j + 1) begin
                a8 = i; b8 = j; #1;
                if (eq8 !== (a8 == b8)) errors = errors + 1;
            end
        for (i = 0; i < 2000; i = i + 1) begin
            a16 = $random;
            b16 = (i % 2) ? a16 : a16 ^ (16'h1 << (i % 16));   // equal / 1-bit diff
            #1;
            if (eq16 !== (a16 == b16)) errors = errors + 1;
        end
        $display("tb_eq_comparator    : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
