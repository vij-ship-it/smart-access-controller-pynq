// ============================================================================
// sac_keypad_top.v
// BOARD-LEVEL TOP (top-down design, nested modules -- EC234AI Unit II).
//
//   4x4 keypad --> keypad_scanner (ring counter) --> keypad_encoder
//                     |                                  |
//                     |                        key strobes / digits
//                     v                                  v
//               seq_detector (Mealy, * * #)     smart_access_controller
//                     |                                  |
//                 panic latch                 relay, alarm, status LEDs
//                                                        |
//                     alarm --> johnson_counter --> 4-LED chaser
//
// Switches select the admin operation and slot. Timing parameters are in
// clock cycles; for a 1 kHz system tick, SCAN_DIV=2 gives an 8 ms scan.
// ============================================================================
module sac_keypad_top #(
    parameter        MAX_FAIL      = 3,
    parameter [31:0] UNLOCK_TIME   = 32'd5000,
    parameter [31:0] LOCK_TIME     = 32'd30000,
    parameter [31:0] TEMP_LIFE     = 32'd600000,
    parameter [15:0] ADMIN_DEFAULT = 16'h1234,
    parameter [7:0]  SCAN_DIV      = 8'd2,
    parameter        DEBOUNCE      = 2,
    parameter [15:0] BLINK_DIV     = 16'd125
)(
    input  wire        clk,
    input  wire        rst_n,
    // keypad matrix
    input  wire [3:0]  kp_row,
    output wire [3:0]  kp_col,
    // switches
    input  wire [1:0]  sw_op,
    input  wire [1:0]  sw_slot,
    // sensor
    input  wire        tamper_raw,
    // outputs
    output wire        relay,          // door strike
    output wire        buzzer,         // tamper alarm
    output wire [3:0]  led_alarm,      // Johnson chaser while alarm is on
    output wire        led_locked,
    output wire        led_admin,
    output wire        led_deny,
    output reg         panic,          // silent duress output (latched)
    output wire [15:0] temp_code_out
);
    // ---------------- keypad front end ----------------
    wire       key_valid;
    wire [3:0] key_idx, digit;
    wire       is_digit, is_enter, is_clear, is_admin, is_exit;

    keypad_scanner #(.SCAN_DIV(SCAN_DIV), .DEBOUNCE(DEBOUNCE)) u_scan (
        .clk(clk), .rst_n(rst_n), .row(kp_row), .col(kp_col),
        .key_valid(key_valid), .key_idx(key_idx)
    );

    keypad_encoder u_kenc (
        .key_idx(key_idx), .digit(digit), .is_digit(is_digit),
        .is_enter(is_enter), .is_clear(is_clear),
        .is_admin(is_admin), .is_exit(is_exit)
    );

    // ---------------- core controller ----------------
    wire       alarm, admin_mode;
    wire [2:0] granted_id, fail_cnt;
    wire [3:0] fsm_state;
    wire       temp_active;

    smart_access_controller #(
        .MAX_FAIL(MAX_FAIL), .UNLOCK_TIME(UNLOCK_TIME), .LOCK_TIME(LOCK_TIME),
        .TEMP_LIFE(TEMP_LIFE), .ADMIN_DEFAULT(ADMIN_DEFAULT)
    ) u_core (
        .clk(clk), .rst_n(rst_n), .tick(1'b1),
        .digit(digit),
        .digit_valid(key_valid & is_digit),
        .enter      (key_valid & is_enter),
        .clear      (key_valid & is_clear),
        .admin_req  (key_valid & is_admin),
        .admin_exit (key_valid & is_exit),
        .admin_op(sw_op), .slot_sel(sw_slot),
        .tamper_raw(tamper_raw),
        .unlock(relay), .alarm(alarm), .locked_out(led_locked),
        .admin_mode(admin_mode), .deny(led_deny),
        .granted_id(granted_id), .fail_cnt(fail_cnt), .fsm_state(fsm_state),
        .temp_code_out(temp_code_out), .temp_active(temp_active)
    );

    assign buzzer    = alarm;
    assign led_admin = admin_mode;

    // ---------------- duress sequence detector ----------------
    wire panic_pulse;
    seq_detector u_seq (
        .clk(clk), .rst_n(rst_n), .key_valid(key_valid),
        .is_star(is_clear), .is_hash(is_enter), .panic_pulse(panic_pulse)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)           panic <= 1'b0;
        else if (panic_pulse) panic <= 1'b1;
        else if (admin_mode)  panic <= 1'b0;   // admin acknowledges
    end

    // ---------------- alarm LED chaser ----------------
    wire [15:0] blink_cnt;
    wire        blink_tick;
    mod_n_counter #(.W(16)) u_blink (
        .clk(clk), .rst_n(rst_n), .en(alarm), .n(BLINK_DIV),
        .count(blink_cnt), .tc(blink_tick)
    );

    johnson_counter #(.N(4)) u_chaser (
        .clk(clk), .rst_n(rst_n), .clr(~alarm), .en(blink_tick), .q(led_alarm)
    );
endmodule
