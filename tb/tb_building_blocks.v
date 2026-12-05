// ============================================================================
// Unit test: mag_comparator, decoder2to4, jk_ff, mod_n_counter,
//            johnson_counter, prbs_code_gen
// ============================================================================
`timescale 1ns/1ps
module tb_building_blocks;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    integer i, j, errors = 0, period;

    task chk(input c, input [8*48-1:0] m);
        begin if (!c) begin errors = errors + 1; $display("  FAIL: %0s", m); end end
    endtask

    // ---- magnitude comparator (exhaustive 4-bit) ----
    reg  [3:0] ma, mb;  wire gt, eq, lt;
    mag_comparator #(.W(4)) u_mag (.a(ma), .b(mb), .gt(gt), .eq(eq), .lt(lt));

    // ---- decoder ----
    reg en; reg [1:0] sel; wire [3:0] y;
    decoder2to4 u_dec (.en(en), .sel(sel), .y(y));

    // ---- JK flip-flop ----
    reg j_in = 0, k_in = 0; wire q;
    jk_ff u_jk (.clk(clk), .rst_n(rst_n), .j(j_in), .k(k_in), .q(q));

    // ---- programmable mod-n counter ----
    reg  [7:0] n = 8'd5; wire [7:0] mcount; wire tc;
    mod_n_counter #(.W(8)) u_mod (.clk(clk), .rst_n(rst_n), .en(1'b1), .n(n),
                                  .count(mcount), .tc(tc));

    // ---- Johnson counter ----
    reg jen = 0, jclr = 0; wire [3:0] jq;
    johnson_counter #(.N(4)) u_john (.clk(clk), .rst_n(rst_n), .clr(jclr), .en(jen), .q(jq));
    reg [3:0] jexp [0:7];

    // ---- PRBS ----
    wire [15:0] lfsr, bcd;
    prbs_code_gen u_prbs (.clk(clk), .rst_n(rst_n), .lfsr(lfsr), .bcd_code(bcd));
    reg [15:0] lfsr0;

    initial begin
        // combinational blocks
        for (i = 0; i < 16; i = i + 1)
            for (j = 0; j < 16; j = j + 1) begin
                ma = i; mb = j; #1;
                chk(gt == (i > j) && eq == (i == j) && lt == (i < j), "mag_comparator");
                chk((gt + eq + lt) == 1, "mag_comparator one-hot");
            end
        for (i = 0; i < 8; i = i + 1) begin
            {en, sel} = i; #1;
            chk(y == (en ? (4'b0001 << sel) : 4'b0000), "decoder2to4");
        end

        #12 rst_n = 1;

        // JK truth table
        @(negedge clk) {j_in, k_in} = 2'b10; @(negedge clk) chk(q == 1, "JK set");
        {j_in, k_in} = 2'b00;                @(negedge clk) chk(q == 1, "JK hold");
        {j_in, k_in} = 2'b11;                @(negedge clk) chk(q == 0, "JK toggle 1->0");
                                             @(negedge clk) chk(q == 1, "JK toggle 0->1");
        {j_in, k_in} = 2'b01;                @(negedge clk) chk(q == 0, "JK reset");
        {j_in, k_in} = 2'b00;

        // mod-n: measure period for n = 5, then reprogram n = 3
        @(posedge clk); while (!tc) @(posedge clk);
        period = 0; @(posedge clk); period = 1;
        while (!tc) begin @(posedge clk); period = period + 1; end
        chk(period == 5, "mod-5 period");
        n = 8'd3;
        @(posedge clk); while (!tc) @(posedge clk);
        period = 0; @(posedge clk); period = 1;
        while (!tc) begin @(posedge clk); period = period + 1; end
        chk(period == 3, "reprogrammed mod-3 period");

        // Johnson sequence
        jexp[0]=4'b0000; jexp[1]=4'b0001; jexp[2]=4'b0011; jexp[3]=4'b0111;
        jexp[4]=4'b1111; jexp[5]=4'b1110; jexp[6]=4'b1100; jexp[7]=4'b1000;
        @(negedge clk) jen = 1;
        for (i = 1; i <= 16; i = i + 1) begin
            @(negedge clk);
            chk(jq == jexp[i % 8], "Johnson 8-state sequence");
        end
        jclr = 1; @(negedge clk) jclr = 0; jen = 0;
        chk(jq == 0, "Johnson clear");

        // PRBS: maximal length (65535) and every digit is BCD
        @(negedge clk) lfsr0 = lfsr; period = 0;
        begin : prbs_loop
            forever begin
                @(negedge clk); period = period + 1;
                if (bcd[3:0] > 9 || bcd[7:4] > 9 || bcd[11:8] > 9 || bcd[15:12] > 9)
                    errors = errors + 1;
                if (lfsr == 16'h0000) begin errors = errors + 1; disable prbs_loop; end
                if (lfsr == lfsr0 || period > 70000) disable prbs_loop;
            end
        end
        chk(period == 65535, "PRBS maximal length 2^16-1");

        $display("tb_building_blocks  : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
