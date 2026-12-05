// ============================================================================
// access_fsm.v
// Main controller -- MOORE finite state machine (3-always-block style:
// state register, next-state logic, output logic).
// ADDC topics: FSM design, state diagrams/tables, Moore vs Mealy outputs.
//
// States
//   IDLE       : waiting for a user code (or ADMIN key)
//   ADMIN_AUTH : waiting for the admin code
//   CHECK      : one cycle - comparators evaluated, decision made
//   GRANT      : door unlocked for UNLOCK_TIME clocks
//   DENY       : one cycle - failure counted
//   LOCKOUT    : keypad disabled for LOCK_TIME clocks
//   ADMIN      : authenticated admin, waiting for a code to program
//   PROG       : one cycle - write strobe to credential store
//   TAMPER     : alarm latched; only the admin code is accepted
//
// Tamper has priority: from IDLE, ADMIN_AUTH, GRANT, ADMIN or PROG the FSM
// jumps to TAMPER as soon as the alarm is set. CHECK/DENY/LOCKOUT finish
// first, so failed admin attempts in TAMPER still count toward lockout.
// Most outputs are Moore (depend on state only); tamper_clr and
// temp_consume are Mealy (state + comparator result) and are marked so.
// ============================================================================
module access_fsm (
    input  wire       clk,
    input  wire       rst_n,
    // keypad / control
    input  wire       enter,
    input  wire       admin_req,
    input  wire       admin_exit,
    // status from datapath
    input  wire       user_hit,      // a user slot or temp code matched
    input  wire       temp_only,     // matched code was the temp code only
    input  wire       admin_hit,     // admin code matched
    input  wire       tamper_alarm,
    input  wire       last_chance,   // next failure triggers lockout
    input  wire       unlock_done,
    input  wire       lock_done,
    // control to datapath
    output reg  [3:0] state,
    output reg        chk_admin,     // CHECK is evaluating the admin code
    output wire       digit_en,
    output wire       buf_clr,
    output wire       fail_inc,
    output wire       fail_clr,
    output wire       prog_we,
    output wire       tamper_clr,
    output wire       temp_consume,
    output wire       unlock_tmr_en,
    output wire       lock_tmr_en
);
    localparam [3:0] S_IDLE       = 4'd0,
                     S_ADMIN_AUTH = 4'd1,
                     S_CHECK      = 4'd2,
                     S_GRANT      = 4'd3,
                     S_DENY       = 4'd4,
                     S_LOCKOUT    = 4'd5,
                     S_ADMIN      = 4'd6,
                     S_PROG       = 4'd7,
                     S_TAMPER     = 4'd8;

    reg [3:0] nxt;

    // ---------------- 1) state register ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            chk_admin <= 1'b0;
        end else begin
            state <= nxt;
            if (nxt == S_CHECK && state != S_CHECK)
                chk_admin <= (state != S_IDLE);   // from ADMIN_AUTH or TAMPER
        end
    end

    // ---------------- 2) next-state logic ----------------
    always @(*) begin
        nxt = state;
        case (state)
            S_IDLE:       if (admin_req)       nxt = S_ADMIN_AUTH;
                          else if (enter)      nxt = S_CHECK;
            S_ADMIN_AUTH: if (enter)           nxt = S_CHECK;
                          else if (admin_exit) nxt = S_IDLE;
            S_TAMPER:     if (enter)           nxt = S_CHECK;
            S_CHECK:      if (chk_admin)       nxt = admin_hit ? S_ADMIN : S_DENY;
                          else                 nxt = user_hit  ? S_GRANT : S_DENY;
            S_GRANT:      if (unlock_done)     nxt = S_IDLE;
            S_DENY:                            nxt = last_chance ? S_LOCKOUT : S_IDLE;
            S_LOCKOUT:    if (lock_done)       nxt = S_IDLE;
            S_ADMIN:      if (admin_exit)      nxt = S_IDLE;
                          else if (enter)      nxt = S_PROG;
            S_PROG:                            nxt = S_ADMIN;
            default:                           nxt = S_IDLE;
        endcase

        // tamper override (highest priority)
        if (tamper_alarm &&
            (state == S_IDLE  || state == S_ADMIN_AUTH || state == S_GRANT ||
             state == S_ADMIN || state == S_PROG))
            nxt = S_TAMPER;
    end

    // ---------------- 3) output logic ----------------
    // Moore outputs
    assign digit_en      = (state == S_IDLE)  || (state == S_ADMIN_AUTH) ||
                           (state == S_ADMIN) || (state == S_TAMPER);
    assign fail_inc      = (state == S_DENY);
    assign fail_clr      = (state == S_GRANT) || (state == S_ADMIN) || (state == S_LOCKOUT);
    assign prog_we       = (state == S_PROG);
    assign unlock_tmr_en = (state == S_GRANT);
    assign lock_tmr_en   = (state == S_LOCKOUT);
    // buffer is cleared after every evaluation / write, and on entering
    // ADMIN_AUTH or TAMPER so stale digits are never reused
    assign buf_clr       = (state == S_CHECK) || (state == S_PROG) ||
                           ((nxt != state) && (nxt == S_ADMIN_AUTH || nxt == S_TAMPER));
    // Mealy outputs
    assign tamper_clr    = (state == S_CHECK) &&  chk_admin && admin_hit;
    assign temp_consume  = (state == S_CHECK) && !chk_admin && temp_only;
endmodule
