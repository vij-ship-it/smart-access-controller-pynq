// ============================================================================
// tb_smart_access_controller.v
// Self-checking system testbench. Short timing parameters are used so the
// whole scenario runs in a few thousand clocks.
//   iverilog -g2005 -o sim rtl/*.v tb/tb_smart_access_controller.v && vvp sim
// ============================================================================
`timescale 1ns/1ps
module tb_smart_access_controller;

    localparam UNLOCK_T = 8, LOCK_T = 20, TEMP_T = 60;

    reg        clk = 0, rst_n = 0;
    reg  [3:0] digit = 0;
    reg        digit_valid = 0, enter = 0, clear = 0;
    reg        admin_req = 0, admin_exit = 0;
    reg  [1:0] admin_op = 0, slot_sel = 0;
    reg        tamper_raw = 0;

    wire       unlock, alarm, locked_out, admin_mode, deny;
    wire [2:0] granted_id, fail_cnt;
    wire [3:0] fsm_state;
    wire [15:0] temp_code_out;
    wire       temp_active;
    reg  [15:0] gen_code;

    integer pass_cnt = 0, fail_tot = 0, i;

    smart_access_controller #(
        .MAX_FAIL(3), .UNLOCK_TIME(UNLOCK_T), .LOCK_TIME(LOCK_T),
        .TEMP_LIFE(TEMP_T), .ADMIN_DEFAULT(16'h1234), .TAMPER_FILT(3)
    ) dut (
        .clk(clk), .rst_n(rst_n), .tick(1'b1), .digit(digit), .digit_valid(digit_valid),
        .enter(enter), .clear(clear), .admin_req(admin_req),
        .admin_exit(admin_exit), .admin_op(admin_op), .slot_sel(slot_sel),
        .tamper_raw(tamper_raw), .unlock(unlock), .alarm(alarm),
        .locked_out(locked_out), .admin_mode(admin_mode), .deny(deny),
        .granted_id(granted_id), .fail_cnt(fail_cnt), .fsm_state(fsm_state),
        .temp_code_out(temp_code_out), .temp_active(temp_active)
    );

    // four-value logic check (Unit I): after reset no output may be X or Z
    always @(negedge clk)
        if (rst_n && ^{unlock, alarm, locked_out, admin_mode, deny,
                       granted_id, fail_cnt, fsm_state, temp_active} === 1'bx) begin
            fail_tot = fail_tot + 1;
            $display("  ** FAIL @%0t: X/Z on an output", $time);
        end

    // readable state name for the console / waveform
    reg [8*10-1:0] state_name;
    always @(*) case (fsm_state)
        4'd0: state_name = "IDLE";      4'd1: state_name = "ADMIN_AUTH";
        4'd2: state_name = "CHECK";     4'd3: state_name = "GRANT";
        4'd4: state_name = "DENY";      4'd5: state_name = "LOCKOUT";
        4'd6: state_name = "ADMIN";     4'd7: state_name = "PROG";
        4'd8: state_name = "TAMPER";    default: state_name = "???";
    endcase

    always #5 clk = ~clk;   // 100 MHz sim clock

    // ------------------------------------------------------------ helpers
    task check(input cond, input [8*64-1:0] msg);
        begin
            if (cond) pass_cnt = pass_cnt + 1;
            else begin
                fail_tot = fail_tot + 1;
                $display("  ** FAIL @%0t: %0s (state=%0d unlock=%b id=%0d fails=%0d alarm=%b)",
                         $time, msg, fsm_state, unlock, granted_id, fail_cnt, alarm);
            end
        end
    endtask

    task tick(input integer n);
        begin repeat (n) @(negedge clk); end
    endtask

    task press_digit(input [3:0] d);
        begin
            @(negedge clk); digit = d; digit_valid = 1;
            @(negedge clk); digit_valid = 0;
        end
    endtask

    task type_code(input [15:0] c);
        begin
            press_digit(c[15:12]); press_digit(c[11:8]);
            press_digit(c[7:4]);   press_digit(c[3:0]);
        end
    endtask

    task pulse_enter;  begin @(negedge clk); enter = 1;      @(negedge clk); enter = 0;      end endtask
    task pulse_clear;  begin @(negedge clk); clear = 1;      @(negedge clk); clear = 0;      end endtask
    task pulse_admin;  begin @(negedge clk); admin_req = 1;  @(negedge clk); admin_req = 0;  end endtask
    task pulse_exit;   begin @(negedge clk); admin_exit = 1; @(negedge clk); admin_exit = 0; end endtask

    // type a code + ENTER; returns one clock after CHECK (in GRANT/DENY/ADMIN)
    task try_code(input [15:0] c);
        begin type_code(c); pulse_enter; tick(1); end
    endtask

    task admin_login(input [15:0] c);
        begin pulse_admin; try_code(c); end
    endtask

    // program one credential while in ADMIN state
    task admin_prog(input [1:0] op, input [1:0] slot, input [15:0] c);
        begin
            admin_op = op; slot_sel = slot;
            if (op != 2'b01) type_code(c);
            pulse_enter; tick(1);          // ADMIN -> PROG -> ADMIN
        end
    endtask

    task wait_idle;
        begin
            while (fsm_state != 4'd0 && fsm_state != 4'd8) @(negedge clk);
        end
    endtask

    // ------------------------------------------------------------ test
    initial begin
        $dumpfile("tb_smart_access_controller.vcd");
        $dumpvars(0, tb_smart_access_controller);

        tick(3); rst_n = 1; tick(2);
        $display("=== Smart Access Controller system test ===");

        // ---- T1: no users programmed -> any code denied ----
        $display("T1  empty credential store");
        try_code(16'h1111);
        check(deny && !unlock, "T1 unknown code must be denied");
        tick(1);
        check(fail_cnt == 1, "T1 fail count = 1");

        // ---- T2: admin login with factory code, program credentials ----
        $display("T2  admin login + programming");
        admin_login(16'h1234);
        check(admin_mode && granted_id == 3'd7, "T2 admin mode entered");
        tick(1);
        check(fail_cnt == 0, "T2 admin success clears fail count");
        admin_prog(2'b00, 2'd0, 16'h2580);           // user slot 0
        admin_prog(2'b00, 2'd1, 16'h1357);           // user slot 1
        admin_prog(2'b10, 2'd0, 16'h9999);           // temp code
        check(dut.user_valid == 4'b0011, "T2 two user slots valid");
        check(dut.temp_valid, "T2 temp code valid");
        pulse_exit; tick(1);
        check(fsm_state == 4'd0, "T2 back to IDLE");

        // ---- T3: valid user unlocks for exactly UNLOCK_T clocks ----
        $display("T3  valid user code");
        try_code(16'h2580);
        check(unlock && granted_id == 3'd1, "T3 user slot0 granted");
        i = 0;
        while (unlock) begin i = i + 1; @(negedge clk); end
        check(i == UNLOCK_T, "T3 unlock pulse width = UNLOCK_TIME");
        check(fsm_state == 4'd0, "T3 relocks to IDLE");
        try_code(16'h1357);
        check(unlock && granted_id == 3'd2, "T3 user slot1 granted");
        wait_idle;

        // ---- T4: temporary code is single-use ----
        $display("T4  temporary code single use");
        try_code(16'h9999);
        check(unlock && granted_id == 3'd5, "T4 temp code granted");
        check(!dut.temp_valid, "T4 temp code invalidated after use");
        wait_idle;
        try_code(16'h9999);
        check(deny, "T4 reused temp code denied");
        wait_idle;
        try_code(16'h2580); wait_idle;               // clears fail count

        // ---- T5: temporary code expires ----
        $display("T5  temporary code expiry");
        admin_login(16'h1234);
        admin_prog(2'b10, 2'd0, 16'h4444);
        pulse_exit;
        check(dut.temp_valid, "T5 new temp code valid");
        tick(TEMP_T + 2);
        check(!dut.temp_valid, "T5 temp code expired");
        try_code(16'h4444);
        check(deny, "T5 expired temp code denied");
        wait_idle;
        try_code(16'h2580); wait_idle;

        // ---- T6: lockout after 3 failures ----
        $display("T6  lockout after repeated failures");
        try_code(16'h0000); wait_idle;
        try_code(16'h0001); wait_idle;
        check(fail_cnt == 2, "T6 two failures counted");
        try_code(16'h0002); tick(1);
        check(locked_out, "T6 locked out after 3rd failure");
        try_code(16'h2580);                           // digits ignored
        check(!unlock && locked_out, "T6 valid code ignored during lockout");
        while (locked_out) @(negedge clk);
        check(fsm_state == 4'd0 && fail_cnt == 0, "T6 lockout expires, counter reset");
        try_code(16'h2580);
        check(unlock, "T6 valid code works after lockout");
        wait_idle;

        // ---- T7: incomplete code and CLEAR key ----
        $display("T7  partial code / clear key");
        press_digit(4'd2); press_digit(4'd5); pulse_enter; tick(1);
        check(deny, "T7 2-digit code denied");
        wait_idle;
        press_digit(4'd7); press_digit(4'd7); pulse_clear;
        try_code(16'h2580);
        check(unlock, "T7 CLEAR discards stale digits");
        wait_idle;

        // ---- T8: delete a user, change admin code ----
        $display("T8  delete user / change admin code");
        admin_login(16'h1234);
        admin_prog(2'b01, 2'd1, 16'h0000);           // delete slot 1
        admin_prog(2'b11, 2'd0, 16'h4321);           // new admin code
        pulse_exit; tick(1);
        try_code(16'h1357);
        check(deny, "T8 deleted user denied");
        wait_idle;
        admin_login(16'h1234);
        check(deny && !admin_mode, "T8 old admin code rejected");
        wait_idle;
        admin_login(16'h4321);
        check(admin_mode, "T8 new admin code accepted");
        pulse_exit; tick(1);

        // ---- T9: tamper glitch is filtered ----
        $display("T9  tamper glitch rejection");
        @(negedge clk); tamper_raw = 1; tick(2); tamper_raw = 0;
        tick(8);
        check(!alarm, "T9 2-cycle glitch ignored");

        // ---- T10: tamper during an unlock ----
        $display("T10 tamper while unlocked");
        try_code(16'h2580);
        check(unlock, "T10 door opened");
        @(negedge clk); tamper_raw = 1;
        tick(7);                 // 2 sync + 3 filter + latch + FSM
        check(alarm && !unlock, "T10 alarm set, door forced locked");
        check(fsm_state == 4'd8, "T10 FSM in TAMPER");
        try_code(16'h2580);
        check(!unlock && deny, "T10 user code refused in TAMPER");
        tick(1);
        @(negedge clk); tamper_raw = 0; tick(8);
        check(alarm, "T10 alarm stays latched after switch released");

        // ---- T11: admin clears tamper ----
        $display("T11 admin clears tamper");
        try_code(16'h4321);
        check(!alarm && admin_mode, "T11 admin code clears alarm");
        pulse_exit; tick(1);
        try_code(16'h2580);
        check(unlock, "T11 normal operation restored");
        wait_idle;

        // ---- T12: PRBS auto-generated temporary code ----
        $display("T12 PRBS auto-generated temp code");
        admin_login(16'h4321);
        admin_op = 2'b10; pulse_enter; tick(1);       // ENTER with no digits
        check(temp_active, "T12 temp code generated");
        gen_code = temp_code_out;                     // admin reads display
        check(gen_code[3:0] <= 9 && gen_code[7:4] <= 9 &&
              gen_code[11:8] <= 9 && gen_code[15:12] <= 9, "T12 generated code is BCD");
        $display("    generated temp code = %h", gen_code);
        pulse_exit; tick(1);
        check(temp_code_out == 16'h0000, "T12 code hidden outside admin mode");
        try_code(gen_code);
        check(unlock && granted_id == 3'd5, "T12 generated code opens door once");
        wait_idle;

        // ---- summary ----
        $display("===========================================");
        $display("  PASSED: %0d   FAILED: %0d", pass_cnt, fail_tot);
        if (fail_tot == 0) $display("  ALL TESTS PASSED");
        $display("===========================================");
        $finish;
    end

    // watchdog
    initial begin #200000; $display("TIMEOUT"); $finish; end
endmodule
