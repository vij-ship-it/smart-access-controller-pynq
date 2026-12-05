// Unit test: seq_detector (Mealy, detects * * #, overlapping)
`timescale 1ns/1ps
module tb_seq_detector;
    reg clk = 0, rst_n = 0, key_valid = 0, is_star = 0, is_hash = 0;
    wire panic_pulse;
    integer hits = 0, errors = 0;

    seq_detector dut (.clk(clk), .rst_n(rst_n), .key_valid(key_valid),
                      .is_star(is_star), .is_hash(is_hash), .panic_pulse(panic_pulse));
    always #5 clk = ~clk;
    always @(posedge clk) if (panic_pulse) hits = hits + 1;

    // symbol: "*", "#", or "o" (other key)
    task key(input [7:0] c);
        begin
            @(negedge clk);
            key_valid = 1; is_star = (c == "*"); is_hash = (c == "#");
            @(negedge clk);
            key_valid = 0; is_star = 0; is_hash = 0;
            repeat (2) @(negedge clk);          // idle gap (no strobe)
        end
    endtask

    task expect_hits(input integer n, input [8*32-1:0] m);
        begin
            if (hits != n) begin errors = errors + 1; $display("  FAIL: %0s (hits=%0d)", m, hits); end
            hits = 0;
        end
    endtask

    initial begin
        #12 rst_n = 1;
        key("*"); key("*"); key("#");             expect_hits(1, "* * #");
        key("*"); key("#");                       expect_hits(0, "* # (too short)");
        key("*"); key("*"); key("*"); key("#");   expect_hits(1, "* * * # (overlap)");
        key("*"); key("*"); key("o"); key("#");   expect_hits(0, "* * 1 # (broken)");
        key("#"); key("*"); key("*"); key("#");
        key("*"); key("*"); key("#");             expect_hits(2, "two sequences back to back");
        $display("tb_seq_detector     : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
