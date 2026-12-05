// ============================================================================
// smart_access_controller.v
// TOP LEVEL -- structural interconnection of all blocks.
//
//  keypad --> code_buffer --+--> 4x eq_comparator (users) --+--> priority_encoder
//                           +--> eq_comparator (temp) ------+        |
//                           +--> eq_comparator (admin) ------------> access_fsm
//  tamper_raw --> tamper_detect ----------------------------------->    |
//  fail_counter, 3x down_counter, credential_store  <---------------- control
//  prbs_code_gen --> credential_store (auto-generated temporary codes)
//
// Timing parameters are in clock cycles. In hardware, drive 'clk' from a
// 1 kHz tick (prescaler) so the defaults mean 5 s unlock, 30 s lockout,
// 10 min temporary-code lifetime.
// ============================================================================
module smart_access_controller #(
    parameter        MAX_FAIL      = 3,
    parameter [31:0] UNLOCK_TIME   = 32'd5000,
    parameter [31:0] LOCK_TIME     = 32'd30000,
    parameter [31:0] TEMP_LIFE     = 32'd600000,
    parameter [15:0] ADMIN_DEFAULT = 16'h1234,
    parameter        TAMPER_FILT   = 3
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick,          // timer clock enable: tie to 1 in simulation,
                                      // 1 kHz pulse on the board (timers in ms)
    // keypad
    input  wire [3:0]  digit,
    input  wire        digit_valid,   // one-cycle strobe per key press
    input  wire        enter,
    input  wire        clear,
    input  wire        admin_req,
    input  wire        admin_exit,
    // admin programming selectors
    input  wire [1:0]  admin_op,      // 00 add, 01 delete, 10 temp, 11 admin code
    input  wire [1:0]  slot_sel,
    // sensor
    input  wire        tamper_raw,
    // outputs
    output wire        unlock,        // door strike / relay
    output wire        alarm,         // tamper alarm (latched)
    output wire        locked_out,
    output wire        admin_mode,
    output wire        deny,          // one-cycle pulse per failed attempt
    output reg  [2:0]  granted_id,    // 1-4 user, 5 temp, 7 admin, 0 none
    output wire [2:0]  fail_cnt,
    output wire [3:0]  fsm_state,
    output wire [15:0] temp_code_out, // for a 7-segment display in admin mode
    output wire        temp_active,
    // extra status for the PYNQ-Z2 LED display and the PC dashboard
    output wire [2:0]  digit_count,   // digits typed so far
    output wire [3:0]  user_slots,    // which user slots hold a code
    output wire        tamper_live,   // filtered tamper level (before the latch)
    output wire        temp_prog,     // pulse: a temporary code was just programmed
    output wire [31:0] unlock_left,   // remaining unlock time  (ticks)
    output wire [31:0] lock_left,     // remaining lockout time (ticks)
    output wire [31:0] temp_left      // remaining temp-code life (ticks)
);
    localparam W = 16;

    // ---------------- internal nets ----------------
    wire [W-1:0]   code;
    wire           full, empty;
    wire [15:0]    lfsr, prbs_code;
    wire [4*W-1:0] user_codes;
    wire [3:0]     user_valid;
    wire [W-1:0]   admin_code, temp_code;
    wire           temp_valid, temp_load;
    wire [3:0]     user_eq;
    wire           temp_eq, admin_eq;
    wire [4:0]     match;
    wire [2:0]     enc_id;
    wire           enc_valid;
    wire           chk_admin, digit_en, buf_clr, fail_inc, fail_clr, prog_we;
    wire           tamper_clr, temp_consume, unlock_tmr_en, lock_tmr_en;
    wire           last_chance, unlock_done, lock_done, temp_zero, tamper_now;
    wire [31:0]    unlock_cnt, lock_cnt, temp_cnt;

    // ---------------- keypad buffer ----------------
    code_buffer u_buf (
        .clk(clk), .rst_n(rst_n),
        .clr(buf_clr | clear), .digit_en(digit_en),
        .digit_valid(digit_valid), .digit(digit),
        .code(code), .full(full), .empty(empty), .count_o(digit_count)
    );

    // ---------------- PRBS temp-code generator ----------------
    prbs_code_gen u_prbs (
        .clk(clk), .rst_n(rst_n), .lfsr(lfsr), .bcd_code(prbs_code)
    );

    // ---------------- credential storage ----------------
    credential_store #(.W(W), .ADMIN_DEFAULT(ADMIN_DEFAULT)) u_store (
        .clk(clk), .rst_n(rst_n),
        .we(prog_we), .op(admin_op), .slot(slot_sel),
        .wdata(code), .wfull(full), .wempty(empty), .gen_code(prbs_code),
        .temp_consume(temp_consume),
        .temp_expired(temp_valid & temp_zero),
        .user_codes(user_codes), .user_valid(user_valid),
        .admin_code(admin_code), .temp_code(temp_code),
        .temp_valid(temp_valid), .temp_load(temp_load)
    );

    // ---------------- comparators ----------------
    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g_ucmp
            eq_comparator #(.W(W)) u_cmp (
                .a(code), .b(user_codes[W*k +: W]), .eq(user_eq[k])
            );
        end
    endgenerate
    eq_comparator #(.W(W)) u_tcmp (.a(code), .b(temp_code),  .eq(temp_eq));
    eq_comparator #(.W(W)) u_acmp (.a(code), .b(admin_code), .eq(admin_eq));

    // a match only counts for a complete code on an enabled credential
    assign match = {temp_eq & temp_valid, user_eq & user_valid} & {5{full}};

    priority_encoder u_enc (.req(match), .id(enc_id), .valid(enc_valid));

    // ---------------- failure counter ----------------
    fail_counter #(.MAX_FAIL(MAX_FAIL)) u_fail (
        .clk(clk), .rst_n(rst_n), .inc(fail_inc), .clr(fail_clr),
        .count(fail_cnt), .last_chance(last_chance)
    );

    // ---------------- timers ----------------
    // unlock / lockout timers reload while idle, count down inside their state
    down_counter #(.W(32)) u_unlock_tmr (
        .clk(clk), .rst_n(rst_n), .load(~unlock_tmr_en), .en(unlock_tmr_en & tick),
        .load_val(UNLOCK_TIME - 32'd1), .count(unlock_cnt), .zero(unlock_done)
    );
    down_counter #(.W(32)) u_lock_tmr (
        .clk(clk), .rst_n(rst_n), .load(~lock_tmr_en), .en(lock_tmr_en & tick),
        .load_val(LOCK_TIME - 32'd1), .count(lock_cnt), .zero(lock_done)
    );
    // temp-code lifetime: loaded when the code is programmed
    down_counter #(.W(32)) u_temp_tmr (
        .clk(clk), .rst_n(rst_n), .load(temp_load), .en(temp_valid & tick),
        .load_val(TEMP_LIFE), .count(temp_cnt), .zero(temp_zero)
    );

    // ---------------- tamper ----------------
    tamper_detect #(.FILT(TAMPER_FILT)) u_tamper (
        .clk(clk), .rst_n(rst_n), .tamper_raw(tamper_raw), .ce(tick),
        .clr(tamper_clr), .alarm(alarm), .tamper_now(tamper_now)
    );

    // ---------------- controller ----------------
    access_fsm u_fsm (
        .clk(clk), .rst_n(rst_n),
        .enter(enter), .admin_req(admin_req), .admin_exit(admin_exit),
        .user_hit(enc_valid), .temp_only(enc_id == 3'd5),
        .admin_hit(admin_eq & full),
        .tamper_alarm(alarm), .last_chance(last_chance),
        .unlock_done(unlock_done), .lock_done(lock_done),
        .state(fsm_state), .chk_admin(chk_admin),
        .digit_en(digit_en), .buf_clr(buf_clr),
        .fail_inc(fail_inc), .fail_clr(fail_clr), .prog_we(prog_we),
        .tamper_clr(tamper_clr), .temp_consume(temp_consume),
        .unlock_tmr_en(unlock_tmr_en), .lock_tmr_en(lock_tmr_en)
    );

    // ---------------- outputs ----------------
    assign unlock     = (fsm_state == 4'd3) & ~alarm;   // GRANT, never during tamper
    assign locked_out = (fsm_state == 4'd5);
    assign admin_mode = (fsm_state == 4'd6) | (fsm_state == 4'd7);
    assign deny       = (fsm_state == 4'd4);
    assign temp_code_out = admin_mode ? temp_code : 16'h0000;   // shown only to admin
    assign temp_active   = temp_valid;
    assign user_slots    = user_valid;
    assign tamper_live   = tamper_now;
    assign temp_prog     = temp_load;
    assign unlock_left   = unlock_tmr_en ? unlock_cnt : 32'd0;
    assign lock_left     = lock_tmr_en   ? lock_cnt   : 32'd0;
    assign temp_left     = temp_valid    ? temp_cnt   : 32'd0;

    // who was let in (latched at the CHECK decision)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            granted_id <= 3'd0;
        else if (fsm_state == 4'd2) begin
            if (chk_admin)  granted_id <= (admin_eq & full) ? 3'd7 : 3'd0;
            else            granted_id <= enc_valid ? enc_id : 3'd0;
        end
    end
endmodule
