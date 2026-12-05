// Unit test: down_counter and fail_counter
`timescale 1ns/1ps
module tb_counters;
    reg         clk = 0, rst_n = 0;
    // down counter
    reg         load = 0, en = 0;
    reg  [7:0]  load_val = 8'd5;
    wire [7:0]  count;
    wire        zero;
    // fail counter
    reg         inc = 0, clr = 0;
    wire [2:0]  fcount;
    wire        last_chance;
    integer n, errors = 0;

    down_counter #(.W(8)) u_dc (.clk(clk), .rst_n(rst_n), .load(load), .en(en),
                                .load_val(load_val), .count(count), .zero(zero));
    fail_counter #(.MAX_FAIL(3)) u_fc (.clk(clk), .rst_n(rst_n), .inc(inc), .clr(clr),
                                       .count(fcount), .last_chance(last_chance));
    always #5 clk = ~clk;

    task chk(input c, input [8*40-1:0] m);
        begin if (!c) begin errors = errors + 1; $display("  FAIL: %0s", m); end end
    endtask

    initial begin
        #12 rst_n = 1;
        // ---- down counter ----
        chk(zero, "dc zero after reset");
        @(negedge clk) load = 1; @(negedge clk) load = 0;
        chk(count == 5, "dc loaded 5");
        en = 1; n = 0;
        while (!zero) begin @(negedge clk); n = n + 1; end
        chk(n == 5, "dc counted 5 clocks to zero");
        @(negedge clk);
        chk(count == 0, "dc holds at zero");
        en = 0;
        // ---- fail counter ----
        @(negedge clk) inc = 1; @(negedge clk) inc = 0;
        chk(fcount == 1 && !last_chance, "fc = 1");
        @(negedge clk) inc = 1; @(negedge clk) inc = 0;
        chk(fcount == 2 && last_chance, "fc = 2, last chance");
        @(negedge clk) inc = 1; repeat (3) @(negedge clk); inc = 0;
        chk(fcount == 3, "fc saturates at MAX_FAIL");
        @(negedge clk) clr = 1; @(negedge clk) clr = 0;
        chk(fcount == 0, "fc cleared");
        $display("tb_counters         : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
