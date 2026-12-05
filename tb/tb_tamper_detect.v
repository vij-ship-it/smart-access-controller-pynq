// Unit test: tamper_detect (glitch filter, latch, clear rules)
`timescale 1ns/1ps
module tb_tamper_detect;
    reg  clk = 0, rst_n = 0, tamper_raw = 0, clr = 0;
    wire alarm, tamper_now;
    integer errors = 0;

    tamper_detect #(.FILT(3)) dut (.clk(clk), .rst_n(rst_n), .tamper_raw(tamper_raw), .ce(1'b1),
                                   .clr(clr), .alarm(alarm), .tamper_now(tamper_now));
    always #5 clk = ~clk;

    task chk(input c, input [8*40-1:0] m);
        begin if (!c) begin errors = errors + 1; $display("  FAIL: %0s", m); end end
    endtask

    initial begin
        #12 rst_n = 1;
        // asynchronous glitch shorter than the filter
        #3 tamper_raw = 1; #17 tamper_raw = 0;
        repeat (8) @(negedge clk);
        chk(!alarm, "short glitch rejected");
        // sustained tamper
        @(negedge clk) tamper_raw = 1;
        repeat (7) @(negedge clk);
        chk(alarm, "sustained tamper sets alarm");
        // clear while still tampered -> must stay set
        @(negedge clk) clr = 1; @(negedge clk) clr = 0;
        chk(alarm, "clear ignored while tamper active");
        // release, alarm latched
        tamper_raw = 0; repeat (6) @(negedge clk);
        chk(alarm, "alarm latched after release");
        // clear after release
        @(negedge clk) clr = 1; @(negedge clk) clr = 0;
        chk(!alarm, "alarm cleared");
        $display("tb_tamper_detect    : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
