// ============================================================================
// sac_board_core.v
// Everything that runs on the PYNQ-Z2 programmable logic, shared by the
// standalone build (sac_pynq_top) and the dashboard build (sac_overlay_top).
//
//   BTN0-3, SW0-1 --> btn_conditioner x6 --> button_keypad --+
//   PC key strobes (AXI) -----------------------------------/ |
//                                                             v
//   tick_gen (1 kHz enable) --> smart_access_controller (unchanged FSM core)
//                                   |            \--> seq_detector + panic latch
//                                   v
//                status_display --> rgb_pwm --> LD0-3, LD4, LD5
//
// All logic runs on one clock (125 MHz standalone, 100 MHz with the PS);
// timers use the 1 kHz clock-enable, so time parameters are in milliseconds.
// ============================================================================
module sac_board_core #(
    parameter [31:0] CLK_HZ        = 32'd125_000_000,
    parameter        MAX_FAIL      = 3,
    parameter [31:0] UNLOCK_MS     = 32'd5000,
    parameter [31:0] LOCK_MS       = 32'd15000,
    parameter [31:0] TEMP_MS       = 32'd60000,
    parameter [15:0] ADMIN_DEFAULT = 16'h1234,
    parameter        DEBOUNCE_MS   = 20,
    parameter        TAMPER_FILT   = 8,          // ms the lid must stay open
    parameter [15:0] RESET_HOLD_MS = 16'd3000    // hold BTN0 this long = reset
)(
    input  wire        clk,
    input  wire        rst_n,                    // power-on / system reset
    // board
    input  wire [3:0]  btn,
    input  wire [1:0]  sw,
    output wire [3:0]  led,
    output wire        led4_r, led4_g, led4_b,
    output wire        led5_r, led5_g, led5_b,
    // PC dashboard (tie to 0 in the standalone build)
    input  wire        host_key_valid,
    input  wire [3:0]  host_key_code,
    input  wire        host_tamper,
    input  wire        host_soft_reset,
    // status for the dashboard
    output wire        tick,
    output wire [3:0]  fsm_state,
    output wire [2:0]  granted_id,
    output wire [2:0]  fail_cnt,
    output wire        relay,
    output wire        alarm,
    output reg         panic,
    output wire        temp_active,
    output wire        locked_out,
    output wire        admin_mode,
    output wire [2:0]  digit_count,
    output wire [3:0]  dial,
    output wire        cmd_phase,
    output wire [1:0]  admin_op,
    output wire [1:0]  slot_sel,
    output wire        tamper_live,
    output wire [3:0]  user_slots,
    output wire [3:0]  btn_level,
    output wire [1:0]  sw_level,
    output wire [31:0] unlock_left,
    output wire [31:0] lock_left,
    output wire [31:0] temp_left,
    output wire [15:0] temp_code_out,
    output wire        key_valid,
    output wire [3:0]  key_code,
    output wire        key_host,
    output wire        deny_flash,
    output wire        panic_warn,
    output wire        readout_active,
    output wire [23:0] rgb4,
    output wire [23:0] rgb5,
    output wire        core_rst_n
);
    // ---------------- 1 kHz clock enable (programmable mod-n counter) ----------------
    wire [31:0] tick_cnt;
    mod_n_counter #(.W(32)) u_tick (
        .clk(clk), .rst_n(rst_n), .en(1'b1), .n(CLK_HZ / 32'd1000),
        .count(tick_cnt), .tc(tick)
    );

    // ---------------- buttons and switches ----------------
    wire [3:0] b_rise, b_fall;
    wire [1:0] s_rise, s_fall;
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_btn
            btn_conditioner #(.DEBOUNCE_TICKS(DEBOUNCE_MS)) u_b (
                .clk(clk), .rst_n(rst_n), .tick(tick), .raw(btn[i]),
                .level(btn_level[i]), .rise(b_rise[i]), .fall(b_fall[i]));
        end
        for (i = 0; i < 2; i = i + 1) begin : g_sw
            btn_conditioner #(.DEBOUNCE_TICKS(DEBOUNCE_MS)) u_s (
                .clk(clk), .rst_n(rst_n), .tick(tick), .raw(sw[i]),
                .level(sw_level[i]), .rise(s_rise[i]), .fall(s_fall[i]));
        end
    endgenerate

    // ---------------- reset: power-on, hold BTN0 for 3 s, or the dashboard ----------------
    reg [15:0] hold;
    reg        rst_core_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hold       <= 16'd0;
            rst_core_r <= 1'b0;
        end else begin
            if (!btn_level[0])                 hold <= 16'd0;
            else if (tick && hold != RESET_HOLD_MS) hold <= hold + 16'd1;
            rst_core_r <= ~((hold == RESET_HOLD_MS) | host_soft_reset);
        end
    end
    assign core_rst_n = rst_core_r;

    // ---------------- button keypad (replaces the 4x4 keypad) ----------------
    wire [3:0] k_digit;
    wire       k_digit_valid, k_enter, k_clear, k_admin, k_exit;
    wire       k_star, k_hash;
    button_keypad u_keys (
        .clk(clk), .rst_n(core_rst_n),
        .p_star(b_rise[0]), .p_dial(b_rise[1]), .p_next(b_rise[2]), .p_hash(b_rise[3]),
        .p_admin(s_rise[0]), .p_exit(s_fall[0]),
        .h_valid(host_key_valid), .h_code(host_key_code),
        .fsm_state(fsm_state),
        .digit(k_digit), .digit_valid(k_digit_valid), .enter(k_enter), .clear(k_clear),
        .admin_req(k_admin), .admin_exit(k_exit),
        .admin_op(admin_op), .slot_sel(slot_sel),
        .dial(dial), .cmd_phase(cmd_phase),
        .key_valid(key_valid), .key_code(key_code), .key_host(key_host),
        .is_star(k_star), .is_hash(k_hash)
    );

    // ---------------- the access controller core ----------------
    wire temp_prog;
    smart_access_controller #(
        .MAX_FAIL(MAX_FAIL), .UNLOCK_TIME(UNLOCK_MS), .LOCK_TIME(LOCK_MS),
        .TEMP_LIFE(TEMP_MS), .ADMIN_DEFAULT(ADMIN_DEFAULT), .TAMPER_FILT(TAMPER_FILT)
    ) u_core (
        .clk(clk), .rst_n(core_rst_n), .tick(tick),
        .digit(k_digit), .digit_valid(k_digit_valid), .enter(k_enter), .clear(k_clear),
        .admin_req(k_admin), .admin_exit(k_exit),
        .admin_op(admin_op), .slot_sel(slot_sel),
        .tamper_raw(sw[1] | host_tamper),      // raw: the core's own filter debounces it
        .unlock(relay), .alarm(alarm), .locked_out(locked_out),
        .admin_mode(admin_mode), .deny(),
        .granted_id(granted_id), .fail_cnt(fail_cnt), .fsm_state(fsm_state),
        .temp_code_out(temp_code_out), .temp_active(temp_active),
        .digit_count(digit_count), .user_slots(user_slots), .tamper_live(tamper_live),
        .temp_prog(temp_prog),
        .unlock_left(unlock_left), .lock_left(lock_left), .temp_left(temp_left)
    );

    // ---------------- duress detector (* * #) and silent panic latch ----------------
    wire panic_pulse;
    seq_detector u_seq (
        .clk(clk), .rst_n(core_rst_n), .key_valid(key_valid),
        .is_star(k_star), .is_hash(k_hash), .panic_pulse(panic_pulse)
    );

    reg admin_d;
    always @(posedge clk or negedge core_rst_n) begin
        if (!core_rst_n) begin
            panic   <= 1'b0;
            admin_d <= 1'b0;
        end else begin
            admin_d <= admin_mode;
            if (panic_pulse)     panic <= 1'b1;
            else if (admin_mode) panic <= 1'b0;     // admin acknowledges
        end
    end
    wire admin_rise = admin_mode & ~admin_d;

    // ---------------- make short events visible ----------------
    reg state_deny_d;
    always @(posedge clk or negedge core_rst_n)
        if (!core_rst_n) state_deny_d <= 1'b0;
        else             state_deny_d <= (fsm_state == 4'd4);

    pulse_stretch #(.LEN(16'd1000)) u_deny_vis (
        .clk(clk), .rst_n(core_rst_n), .tick(tick),
        .trig((fsm_state == 4'd4) & ~state_deny_d), .active(deny_flash));
    pulse_stretch #(.LEN(16'd1500)) u_panic_vis (
        .clk(clk), .rst_n(core_rst_n), .tick(tick),
        .trig(admin_rise & panic), .active(panic_warn));

    // ---------------- LEDs ----------------
    status_display #(.LOCK_TIME(LOCK_MS)) u_disp (
        .clk(clk), .rst_n(core_rst_n), .tick(tick),
        .fsm_state(fsm_state), .alarm(alarm), .temp_active(temp_active),
        .digit_count(digit_count), .dial(dial), .fail_cnt(fail_cnt),
        .lock_left(lock_left), .cmd_phase(cmd_phase), .admin_op(admin_op),
        .deny_flash(deny_flash), .panic_warn(panic_warn), .temp_prog(temp_prog),
        .temp_code(temp_code_out),
        .led(led), .rgb4(rgb4), .rgb5(rgb5), .readout_active(readout_active)
    );

    rgb_pwm u_pwm4 (.clk(clk), .rst_n(core_rst_n),
                    .duty_r(rgb4[23:16]), .duty_g(rgb4[15:8]), .duty_b(rgb4[7:0]),
                    .pin_r(led4_r), .pin_g(led4_g), .pin_b(led4_b));
    rgb_pwm u_pwm5 (.clk(clk), .rst_n(core_rst_n),
                    .duty_r(rgb5[23:16]), .duty_g(rgb5[15:8]), .duty_b(rgb5[7:0]),
                    .pin_r(led5_r), .pin_g(led5_g), .pin_b(led5_b));
endmodule
