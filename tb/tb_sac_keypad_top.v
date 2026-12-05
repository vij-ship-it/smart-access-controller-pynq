// ============================================================================
// tb_sac_keypad_top.v
// Board-level end-to-end test: a behavioural 4x4 keypad is "pressed" by the
// testbench, exactly as a person would, and the relay / LEDs are checked.
// ============================================================================
`timescale 1ns/1ps
module tb_sac_keypad_top;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // ---- keypad model ----
    reg       pressed = 0;
    reg [1:0] pr = 0, pc = 0;
    wire [3:0] kp_col;
    wire [3:0] kp_row = (pressed && kp_col[pc]) ? (4'b0001 << pr) : 4'b0000;

    reg  [1:0] sw_op = 0, sw_slot = 0;
    reg        tamper_raw = 0;
    wire       relay, buzzer, led_locked, led_admin, led_deny, panic;
    wire [3:0] led_alarm;
    wire [15:0] temp_code_out;

    sac_keypad_top #(
        .UNLOCK_TIME(60), .LOCK_TIME(400), .TEMP_LIFE(100000),
        .SCAN_DIV(2), .DEBOUNCE(2), .BLINK_DIV(4)
    ) dut (
        .clk(clk), .rst_n(rst_n), .kp_row(kp_row), .kp_col(kp_col),
        .sw_op(sw_op), .sw_slot(sw_slot), .tamper_raw(tamper_raw),
        .relay(relay), .buzzer(buzzer), .led_alarm(led_alarm),
        .led_locked(led_locked), .led_admin(led_admin), .led_deny(led_deny),
        .panic(panic), .temp_code_out(temp_code_out));

    integer errors = 0, relay_seen = 0, deny_seen = 0, i;
    always @(posedge clk) begin
        if (relay)    relay_seen = 1;
        if (led_deny) deny_seen  = 1;
    end

    // keypad legend -> matrix index (row*4 + col)
    function [3:0] kidx(input [7:0] c);
        case (c)
            "1": kidx = 0;  "2": kidx = 1;  "3": kidx = 2;  "A": kidx = 3;
            "4": kidx = 4;  "5": kidx = 5;  "6": kidx = 6;  "B": kidx = 7;
            "7": kidx = 8;  "8": kidx = 9;  "9": kidx = 10; "C": kidx = 11;
            "*": kidx = 12; "0": kidx = 13; "#": kidx = 14; "D": kidx = 15;
            default: kidx = 7;
        endcase
    endfunction

    task press(input [7:0] c);
        reg [3:0] k;
        begin
            k = kidx(c); pr = k[3:2]; pc = k[1:0];
            pressed = 1; repeat (40) @(negedge clk);
            pressed = 0; repeat (30) @(negedge clk);
        end
    endtask

    // type a string of up to 8 keys, left to right
    task keys(input [8*8-1:0] s);
        integer n;
        begin
            for (n = 7; n >= 0; n = n - 1)
                if (s[8*n +: 8] != 8'h00) press(s[8*n +: 8]);
        end
    endtask

    task chk(input c, input [8*48-1:0] m);
        begin if (!c) begin errors = errors + 1; $display("  FAIL @%0t: %0s", $time, m); end end
    endtask

    initial begin
        $dumpfile("tb_sac_keypad_top.vcd");
        $dumpvars(0, tb_sac_keypad_top);
        repeat (3) @(negedge clk); rst_n = 1;
        $display("=== Board-level keypad test ===");

        // admin login: A 1 2 3 4 #
        keys("A1234#");
        chk(led_admin, "admin LED on after A1234#");

        // program user slot 0 = 2580, then exit with D
        sw_op = 2'b00; sw_slot = 2'd0;
        keys("2580#");
        keys("D");
        chk(!led_admin, "admin LED off after D");

        // user opens door with 2580#
        relay_seen = 0;
        keys("2580#");
        chk(relay_seen, "relay energised by 2580#");
        repeat (100) @(negedge clk);
        chk(!relay, "relay released after unlock time");

        // wrong code
        deny_seen = 0;
        keys("1111#");
        chk(deny_seen && !relay, "wrong code denied");

        // duress sequence * * #  -> silent panic, door stays shut
        relay_seen = 0;
        keys("**#");
        chk(panic, "panic latched by * * #");
        chk(!relay_seen, "duress does not open the door");
        keys("A1234#");
        chk(!panic, "admin login acknowledges panic");
        keys("D");

        // tamper: buzzer + Johnson LED chaser
        tamper_raw = 1;
        repeat (20) @(negedge clk);
        chk(buzzer, "buzzer on tamper");
        begin : chase
            reg [3:0] prev; integer changes;
            prev = led_alarm; changes = 0;
            for (i = 0; i < 80; i = i + 1) begin
                @(negedge clk);
                if (led_alarm != prev) changes = changes + 1;
                prev = led_alarm;
            end
            chk(changes >= 8, "alarm LEDs chase (Johnson counter)");
        end
        tamper_raw = 0; repeat (20) @(negedge clk);
        relay_seen = 0;
        keys("2580#");
        chk(!relay_seen && buzzer, "user code refused during tamper");
        keys("1234#");
        chk(!buzzer && led_alarm == 4'b0000, "admin code clears alarm and LEDs");
        keys("D");

        $display("tb_sac_keypad_top   : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
    initial begin #3000000; $display("TIMEOUT"); $finish; end
endmodule
