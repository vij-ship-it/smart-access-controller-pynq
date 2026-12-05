// ============================================================================
// Unit test: keypad_scanner + keypad_encoder with a behavioural 4x4 matrix
// keypad model, including contact bounce on press and release.
// ============================================================================
`timescale 1ns/1ps
module tb_keypad_scanner;
    reg  clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // ---- keypad model: pressed key at (pr, pc) connects col pc to row pr ----
    reg       pressed = 0;
    reg [1:0] pr = 0, pc = 0;
    wire [3:0] col;
    wire [3:0] row = (pressed && col[pc]) ? (4'b0001 << pr) : 4'b0000;

    wire       key_valid;
    wire [3:0] key_idx, digit;
    wire       is_digit, is_enter, is_clear, is_admin, is_exit;

    keypad_scanner #(.SCAN_DIV(2), .DEBOUNCE(2)) dut (
        .clk(clk), .rst_n(rst_n), .row(row), .col(col),
        .key_valid(key_valid), .key_idx(key_idx));
    keypad_encoder u_enc (.key_idx(key_idx), .digit(digit), .is_digit(is_digit),
        .is_enter(is_enter), .is_clear(is_clear), .is_admin(is_admin), .is_exit(is_exit));

    integer strobes = 0, errors = 0, i;
    reg [3:0] last_idx;
    always @(posedge clk) if (key_valid) begin strobes = strobes + 1; last_idx = key_idx; end

    // press key 'idx' with bounce, hold, release with bounce
    task press(input [3:0] idx, input integer hold);
        integer b;
        begin
            pr = idx[3:2]; pc = idx[1:0];
            for (b = 0; b < 3; b = b + 1) begin      // bounce on press
                pressed = 1; repeat (2) @(negedge clk);
                pressed = 0; repeat (1) @(negedge clk);
            end
            pressed = 1; repeat (hold) @(negedge clk);
            for (b = 0; b < 3; b = b + 1) begin      // bounce on release
                pressed = 0; repeat (2) @(negedge clk);
                pressed = 1; repeat (1) @(negedge clk);
            end
            pressed = 0; repeat (40) @(negedge clk);
        end
    endtask

    task chk(input c, input [8*48-1:0] m);
        begin if (!c) begin errors = errors + 1; $display("  FAIL: %0s", m); end end
    endtask

    initial begin
        #12 rst_n = 1;
        // ring counter must stay one-hot
        for (i = 0; i < 20; i = i + 1) begin
            @(negedge clk); chk(col == 4'b0001 || col == 4'b0010 ||
                                col == 4'b0100 || col == 4'b1000, "ring counter one-hot");
        end
        // every key once: exactly one strobe with the right index
        for (i = 0; i < 16; i = i + 1) begin
            strobes = 0;
            press(i, 60);
            chk(strobes == 1, "one strobe per press (debounced)");
            chk(last_idx == i, "correct key index");
        end
        // long hold: no auto-repeat
        strobes = 0; press(4'd5, 300);
        chk(strobes == 1, "no auto-repeat on long hold");
        // encoder spot checks
        press(4'd13, 60); chk(is_digit && digit == 0, "key '0'");
        press(4'd10, 60); chk(is_digit && digit == 9, "key '9'");
        press(4'd14, 60); chk(is_enter, "key '#' = ENTER");
        press(4'd12, 60); chk(is_clear, "key '*' = CLEAR");
        press(4'd3,  60); chk(is_admin, "key 'A' = ADMIN");
        press(4'd15, 60); chk(is_exit,  "key 'D' = EXIT");
        $display("tb_keypad_scanner   : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
