// ============================================================================
// tb_sac_overlay.v
// System test of the PYNQ-Z2 dashboard build: board buttons, PC key
// injection over AXI4-Lite, admin command picker, event logger, glitch
// injector, duress, BTN0 long-press reset.
// The clock is scaled (CLK_HZ = 10 kHz -> one 1 ms tick every 10 clocks) and
// the timers are shortened so the test runs quickly.
// ============================================================================
`timescale 1ns/1ps
module tb_sac_overlay;
    reg         clk = 0, rst_n = 0;
    reg  [7:0]  awaddr = 0, araddr = 0;
    reg         awvalid = 0, wvalid = 0, bready = 1, arvalid = 0, rready = 1;
    reg  [31:0] wdata = 0;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;
    reg  [3:0]  btn = 0;
    reg  [1:0]  sw  = 0;
    wire [3:0]  led;
    wire        l4r, l4g, l4b, l5r, l5g, l5b;

    integer pass = 0, fail = 0;
    reg [31:0] r, ts_prev, n;
    integer i, k;

    sac_overlay_top #(.CLK_HZ(32'd10_000), .UNLOCK_MS(32'd50), .LOCK_MS(32'd100),
                      .TEMP_MS(32'd300)) dut (
        .s_axi_aclk(clk), .s_axi_aresetn(rst_n),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(4'hF), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .btn(btn), .sw(sw), .led(led),
        .led4_r(l4r), .led4_g(l4g), .led4_b(l4b), .led5_r(l5r), .led5_g(l5g), .led5_b(l5b));

    always #5 clk = ~clk;

    // ---------------- AXI master tasks ----------------
    task axi_write(input [7:0] a, input [31:0] d);
        begin
            @(negedge clk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1;
            @(posedge clk); while (!(awready && wready)) @(posedge clk);
            @(negedge clk); awvalid = 0; wvalid = 0;
            while (!bvalid) @(posedge clk);
            @(negedge clk);
        end
    endtask
    task axi_read(input [7:0] a, output [31:0] d);
        begin
            @(negedge clk); araddr = a; arvalid = 1;
            @(posedge clk); while (!arready) @(posedge clk);
            @(negedge clk); arvalid = 0;
            while (!rvalid) @(posedge clk);
            d = rdata;
            @(negedge clk);
        end
    endtask

    task ms(input integer n); begin repeat (n * 10) @(posedge clk); end endtask
    task chk(input c, input [8*48-1:0] m);
        begin
            if (c) pass = pass + 1;
            else begin fail = fail + 1; $display("  FAIL: %0s", m); end
        end
    endtask

    // board button: hold 30 ms, release 30 ms (debounce is 20 ms)
    task press(input integer b); begin btn[b] = 1; ms(30); btn[b] = 0; ms(30); end endtask
    task dial_digit(input integer d);
        begin for (k = 0; k < d; k = k + 1) press(1); press(2); end
    endtask
    // PC key
    task key(input [3:0] c); begin axi_write(8'h48, c); ms(2); end endtask
    task pc_code(input [15:0] c);
        begin key(c[15:12]); key(c[11:8]); key(c[7:4]); key(c[3:0]); key(4'd11); ms(2); end
    endtask
    task state_is(input [3:0] s, input [8*48-1:0] m);
        begin axi_read(8'h18, r); chk(r[3:0] == s, m); end
    endtask
    task admin_login; begin key(4'd12); pc_code(16'h1234); end endtask

    initial begin
        $dumpfile("tb_sac_overlay.vcd");
        $dumpvars(0, tb_sac_overlay);
        repeat (5) @(posedge clk); rst_n = 1; ms(2);

        $display("=== PYNQ-Z2 overlay system test ===");
        $display("O1  register interface");
        axi_read(8'h00, r); chk(r == 32'h5AC20261, "design ID");
        axi_read(8'h0C, r); chk(r == 100, "LOCK_MS readback");
        axi_write(8'h54, 32'hCAFEF00D); axi_read(8'h54, r); chk(r == 32'hCAFEF00D, "scratch");
        axi_read(8'h28, r); n = r; ms(10); axi_read(8'h28, r);
        chk(r >= n + 9 && r <= n + 11, "uptime counts ms");

        $display("O2  board buttons: dial and next");
        press(1); press(1); press(1);
        axi_read(8'h1C, r); chk(r[17:14] == 3, "dial shows 3 after 3 presses");
        chk(led == 4'd3, "LD0-3 show the dial digit in BCD");
        press(2);
        axi_read(8'h18, r); chk(r[17:15] == 1, "NEXT enters one digit");
        press(0);
        axi_read(8'h18, r); chk(r[17:15] == 0, "BTN0 (*) clears");

        $display("O3  PC admin: add user 1 = 2580");
        admin_login; state_is(4'd6, "admin mode after A 1234 #");
        key(4'd1); key(4'd11);
        axi_read(8'h18, r); chk(r[24] == 1 && r[26:25] == 2'b00 && r[28:27] == 0, "command 1 = add slot 0");
        pc_code(16'h2580);
        axi_read(8'h1C, r); chk(r[13:10] == 4'b0001, "user slot 1 stored");
        axi_read(8'h18, r); chk(r[24] == 0, "picker back to PICK");
        key(4'd13); state_is(4'd0, "D exits admin");

        $display("O4  board buttons: user enters 2580 #");
        dial_digit(2); dial_digit(5); dial_digit(8); dial_digit(0);
        axi_read(8'h18, r); chk(r[17:15] == 4, "4 digits typed");
        btn[3] = 1; ms(25);
        axi_read(8'h18, r); chk(r[3:0] == 3 && r[10] && r[6:4] == 1, "GRANT, relay on, user 1");
        axi_read(8'h20, r); chk(r == 32'h002800, "LD4 green while granted");
        btn[3] = 0; ms(60);
        state_is(4'd0, "door relocks after UNLOCK_MS");

        $display("O5  lockout after 3 wrong PC codes");
        pc_code(16'h1111); pc_code(16'h2222);
        axi_read(8'h18, r); chk(r[9:7] == 2, "fail count 2");
        pc_code(16'h3333); state_is(4'd5, "LOCKOUT");
        axi_read(8'h1C, r); chk(r[9:6] == 4'b1111, "LD0-3 full countdown bar");
        ms(60); chk(led == 4'b0011, "bar drops as lockout runs");
        axi_read(8'h30, r); chk(r > 0 && r <= 100, "lockout time left readable");
        pc_code(16'h2580); state_is(4'd5, "valid code ignored in lockout");
        ms(50); state_is(4'd0, "lockout ends");

        $display("O6  temp code (PRBS) via board-style dial + PC");
        admin_login; key(4'd9); key(4'd11); key(4'd11);
        axi_read(8'h18, r); chk(r[13], "temp code active");
        axi_read(8'h1C, r); chk(r[22], "LED readout of the temp code running");
        axi_read(8'h38, n); chk(n != 0, "temp code visible to admin");
        key(4'd13);
        axi_read(8'h38, r); chk(r == 0, "temp code hidden outside admin");
        pc_code(n[15:0]);
        axi_read(8'h18, r); chk(r[3:0] == 3 && r[6:4] == 5, "temp code grants (id 5)");
        ms(60);
        axi_read(8'h18, r); chk(!r[13], "temp code single use");

        $display("O7  delete user 1 (command 5)");
        admin_login; key(4'd5); key(4'd11);
        axi_read(8'h1C, r); chk(r[13:10] == 4'b0000, "slot 1 deleted at once");
        key(4'd10);                                   // * in PICK = leave admin
        state_is(4'd0, "* in admin menu exits");

        $display("O8  tamper glitch injector");
        axi_write(8'h50, 32'd3); ms(20);
        axi_read(8'h18, r); chk(!r[11], "3 ms glitch rejected by filter");
        axi_write(8'h50, 32'd20); ms(30);
        axi_read(8'h18, r); chk(r[11] && r[3:0] == 8, "20 ms pulse latches alarm, TAMPER");
        ms(400); chk(led != 0, "Johnson chaser runs on LD0-3");
        pc_code(16'h1234);
        axi_read(8'h18, r); chk(!r[11], "admin code clears alarm");
        key(4'd13); state_is(4'd0, "back to IDLE");

        $display("O9  board SW1 lid + SW0 admin key");
        sw[1] = 1; ms(30);
        axi_read(8'h18, r); chk(r[11] && r[30], "SW1 opens lid -> alarm");
        sw[1] = 0; ms(30);
        pc_code(16'h1234);
        state_is(4'd6, "admin code in TAMPER -> admin");
        sw[0] = 1; ms(30); sw[0] = 0; ms(30);
        state_is(4'd0, "SW0 up then down exits admin");
        sw[0] = 1; ms(30);
        state_is(4'd1, "SW0 up = admin login prompt");
        sw[0] = 0; ms(30);
        state_is(4'd0, "SW0 down cancels");

        $display("O10 duress * * # on the board");
        press(0); press(0); press(3);
        axi_read(8'h18, r); chk(r[12], "panic latched silently");
        admin_login;
        axi_read(8'h18, r); chk(!r[12], "admin login clears panic");
        axi_read(8'h1C, r); chk(r[21], "LD5 warns the admin");
        key(4'd13);

        $display("O11 event logger");
        axi_read(8'h3C, r); chk(r[6:0] == 64 && r[31:16] > 0, "undrained FIFO full, losses counted");
        axi_write(8'h4C, 32'h4);                      // clear FIFO
        axi_read(8'h3C, r); chk(r[6:0] == 0, "FIFO cleared");
        press(1);                                      // board key
        key(4'd14);                                    // PC key (dial)
        axi_read(8'h3C, r); chk(r[6:0] >= 2, "key events logged");
        axi_read(8'h40, ts_prev); axi_read(8'h44, r);
        chk(r[18] && !r[19] && r[23:20] == 14, "1st event: board dial key");
        axi_read(8'h40, n); axi_read(8'h44, r);
        chk(n >= ts_prev, "timestamps in order");
        chk(r[18] && r[19] && r[23:20] == 14, "2nd event: PC dial key");
        axi_read(8'h58, r); chk(r[15:0] > 0 && r[31:16] > 0, "press counters");

        $display("O12 resets");
        admin_login; key(4'd2); key(4'd11); pc_code(16'h4444); key(4'd13);
        axi_read(8'h1C, r); chk(r[13:10] == 4'b0010, "slot 2 stored");
        btn[0] = 1; ms(3050);
        axi_read(8'h1C, r); chk(r[24], "holding BTN0 3 s resets the core");
        btn[0] = 0; ms(40);
        axi_read(8'h1C, r); chk(!r[24] && r[13:10] == 0, "after release: store cleared");
        axi_write(8'h4C, 32'h2); ms(1);
        axi_read(8'h28, r); chk(r > 3000, "soft reset keeps the uptime counter");

        $display("===========================================");
        $display("  PASSED: %0d   FAILED: %0d", pass, fail);
        if (fail == 0) $display("  ALL TESTS PASSED");
        $display("===========================================");
        $display("tb_sac_overlay      : %0s (%0d errors)", fail ? "FAIL" : "PASS", fail);
        $finish;
    end
endmodule
