// ============================================================================
// status_display.v
// Drives the PYNQ-Z2 LEDs from the controller state.
//   LD0-LD3 : dialled digit in BCD, fail-count bar after a deny, countdown bar
//             in lockout, "door opening" sweep in GRANT, Johnson chaser in
//             TAMPER, temp-code readout (4 digits, 1 s each) in admin mode
//   LD4 RGB : door status    LD5 RGB : entry progress / admin command
// Colours are 8-bit PWM duty values for rgb_pwm (kept low: the LEDs are bright).
// ADDC topics: Johnson counter (Unit IV), ring counter, magnitude comparison.
// ============================================================================
module status_display #(
    parameter [31:0] LOCK_TIME = 32'd15000      // ticks, for the countdown bar
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick,                    // 1 kHz
    input  wire [3:0]  fsm_state,
    input  wire        alarm,
    input  wire        temp_active,
    input  wire [2:0]  digit_count,
    input  wire [3:0]  dial,
    input  wire [2:0]  fail_cnt,
    input  wire [31:0] lock_left,
    input  wire        cmd_phase,
    input  wire [1:0]  admin_op,
    input  wire        deny_flash,              // ~1 s after each DENY
    input  wire        panic_warn,              // admin login after a duress code
    input  wire        temp_prog,               // a temp code was just programmed
    input  wire [15:0] temp_code,               // non-zero only in admin mode
    output reg  [3:0]  led,
    output reg  [23:0] rgb4,                    // {r, g, b} duty
    output reg  [23:0] rgb5,
    output wire        readout_active
);
    localparam S_IDLE = 4'd0, S_AUTH = 4'd1, S_GRANT = 4'd3, S_DENY = 4'd4,
               S_LOCK = 4'd5, S_ADMIN = 4'd6, S_PROG = 4'd7, S_TAMPER = 4'd8;

    // colour table {r, g, b}
    localparam [23:0] OFF     = 24'h000000, RED    = 24'h280000, GREEN  = 24'h002800,
                      BLUE    = 24'h000030, MAGENTA= 24'h220022, YELLOW = 24'h221800,
                      ORANGE  = 24'h260900, CYAN   = 24'h000A0A, WHITE  = 24'h181818,
                      DIMWHITE= 24'h050505, DIMMAG = 24'h060006;

    // ---------------- free-running millisecond counter ----------------
    reg [15:0] ms;
    always @(posedge clk or negedge rst_n)
        if (!rst_n)    ms <= 16'd0;
        else if (tick) ms <= ms + 16'd1;

    // breathing white for IDLE: triangle wave, 4 s period
    wire [6:0] tri_w  = ms[11] ? ~ms[10:4] : ms[10:4];
    wire [7:0] breath = {3'b000, tri_w[6:2]} + 8'd2;

    // ---------------- Johnson chaser for the tamper alarm (Unit IV) ----------------
    wire       step128 = tick & (ms[6:0] == 7'd0);   // every 128 ms
    wire [3:0] chase;
    johnson_counter #(.N(4)) u_chase (
        .clk(clk), .rst_n(rst_n), .clr(~alarm), .en(step128), .q(chase)
    );

    // ---------------- ring counter sweep while the door is open ----------------
    reg [3:0] ring;
    always @(posedge clk or negedge rst_n)
        if (!rst_n)                   ring <= 4'b0001;
        else if (fsm_state != S_GRANT) ring <= 4'b0001;
        else if (step128)             ring <= {ring[2:0], ring[3]};

    // ---------------- lockout countdown bar: 4 comparators ----------------
    wire [3:0] lock_bar = { lock_left > (LOCK_TIME / 4) * 3,
                            lock_left > (LOCK_TIME / 2),
                            lock_left > (LOCK_TIME / 4),
                            lock_left != 32'd0 };
    wire [3:0] fail_bar = { fail_cnt >= 3'd4, fail_cnt >= 3'd3,
                            fail_cnt >= 3'd2, fail_cnt >= 3'd1 };

    // ---------------- temp-code readout: 4 digits x 1 s, played twice ----------------
    wire       admin = (fsm_state == S_ADMIN) || (fsm_state == S_PROG);
    reg        ro_on;
    reg [9:0]  ro_ms;
    reg [1:0]  ro_idx;
    reg        ro_round;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ro_on <= 1'b0; ro_ms <= 10'd0; ro_idx <= 2'd0; ro_round <= 1'b0;
        end else if (temp_prog) begin
            ro_on <= 1'b1; ro_ms <= 10'd0; ro_idx <= 2'd0; ro_round <= 1'b0;
        end else if (!admin) begin
            ro_on <= 1'b0;
        end else if (ro_on && tick) begin
            if (ro_ms == 10'd999) begin
                ro_ms  <= 10'd0;
                ro_idx <= ro_idx + 2'd1;
                if (ro_idx == 2'd3) begin
                    ro_round <= 1'b1;
                    if (ro_round) ro_on <= 1'b0;
                end
            end else
                ro_ms <= ro_ms + 10'd1;
        end
    end
    assign readout_active = ro_on;
    reg [3:0] ro_digit;
    always @(*)
        case (ro_idx)
            2'd0: ro_digit = temp_code[15:12];
            2'd1: ro_digit = temp_code[11:8];
            2'd2: ro_digit = temp_code[7:4];
            default: ro_digit = temp_code[3:0];
        endcase
    wire ro_show = (ro_ms < 10'd800);           // short gap between digits

    // ---------------- output selection ----------------
    always @(*) begin
        // LD4: door status
        if (alarm || fsm_state == S_TAMPER) rgb4 = ms[7] ? RED : BLUE;
        else case (fsm_state)
            S_GRANT:        rgb4 = GREEN;
            S_LOCK:         rgb4 = ms[9] ? RED : OFF;
            S_DENY:         rgb4 = RED;
            S_AUTH:         rgb4 = ms[8] ? MAGENTA : DIMMAG;
            S_ADMIN, S_PROG:rgb4 = MAGENTA;
            default:        rgb4 = deny_flash ? (ms[7] ? RED : OFF)
                                              : {breath, breath, breath};
        endcase

        // LD5: entry progress / admin command / warnings
        if (alarm || fsm_state == S_TAMPER) rgb5 = ms[7] ? BLUE : RED;
        else if (panic_warn)               rgb5 = ms[7] ? WHITE : OFF;
        else if (admin) begin
            if (ro_on)                     rgb5 = (ro_show && ro_idx == 2'd0) ? WHITE : YELLOW;
            else if (cmd_phase == 1'b0)    rgb5 = DIMWHITE;
            else case (admin_op)
                2'b00:   rgb5 = GREEN;
                2'b01:   rgb5 = RED;
                2'b10:   rgb5 = YELLOW;
                default: rgb5 = BLUE;
            endcase
        end else case (digit_count)
            3'd1:    rgb5 = RED;
            3'd2:    rgb5 = ORANGE;
            3'd3:    rgb5 = YELLOW;
            3'd4:    rgb5 = GREEN;
            default: rgb5 = temp_active ? CYAN : OFF;
        endcase

        // LD0-LD3
        if (alarm || fsm_state == S_TAMPER) led = chase;
        else if (fsm_state == S_LOCK)       led = lock_bar;
        else if (fsm_state == S_GRANT)      led = ring;
        else if (deny_flash)                led = fail_bar;
        else if (admin && ro_on)            led = ro_show ? ro_digit : 4'b0000;
        else                                led = dial;
    end
endmodule
