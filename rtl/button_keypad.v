// ============================================================================
// button_keypad.v
// Replaces the 4x4 keypad on the PYNQ-Z2, which has only 4 buttons and
// 2 switches. Key events come from two places and are merged here:
//   - the board:  BTN0 = *  (clear)       BTN1 = DIAL (digit 0..9, mod-10)
//                 BTN2 = NEXT (enter the dialled digit)   BTN3 = # (enter)
//                 SW0 up = A (admin login)   SW0 down = D (exit admin)
//   - the PC dashboard (through the AXI register interface): one key code
//     per strobe, 0-9 digit, 10 *, 11 #, 12 A, 13 D, 14 DIAL, 15 NEXT
//
// Admin command picker (2-state Moore FSM, replaces sw_op / sw_slot):
//   In admin mode the first digit + # chooses the command:
//     1-4 add/overwrite user 1-4     5-8 delete user 1-4 (done at once)
//     9   temporary code             0   change admin code
//   then the code digits + # program it (core PROG state), and the picker
//   returns to PICK. In PICK, * with no command chosen leaves admin mode.
// ADDC topics: Moore FSM, mod-10 counter, code converter (digit -> op/slot).
// ============================================================================
module button_keypad (
    input  wire       clk,
    input  wire       rst_n,
    // board buttons / switch (debounced one-clock pulses)
    input  wire       p_star,
    input  wire       p_dial,
    input  wire       p_next,
    input  wire       p_hash,
    input  wire       p_admin,
    input  wire       p_exit,
    // PC dashboard key strobe
    input  wire       h_valid,
    input  wire [3:0] h_code,
    // controller state
    input  wire [3:0] fsm_state,
    // to smart_access_controller
    output reg  [3:0] digit,
    output reg        digit_valid,
    output reg        enter,
    output reg        clear,
    output reg        admin_req,
    output reg        admin_exit,
    output reg  [1:0] admin_op,
    output reg  [1:0] slot_sel,
    // user-interface status
    output reg  [3:0] dial,           // digit currently dialled with BTN1
    output reg        cmd_phase,      // 0 = PICK command, 1 = CODE entry
    // merged key event (duress detector, event logger)
    output wire       key_valid,
    output reg  [3:0] key_code,       // 0-9 digit entered, 10 *, 11 #, 12 A, 13 D, 14 dial
    output wire       key_host,       // 1 = came from the PC
    output wire       is_star,
    output wire       is_hash
);
    localparam S_ADMIN = 4'd6, S_PROG = 4'd7;
    localparam PICK = 1'b0, CODE = 1'b1;

    // ---------------- merge board and PC events (board has priority) ----------------
    wire phys_any = p_star | p_dial | p_next | p_hash | p_admin | p_exit;
    wire h_ok     = h_valid & ~phys_any;          // a PC key in the same clock is dropped

    wire ev_star  = p_star  | (h_ok & (h_code == 4'd10));
    wire ev_hash  = (p_hash  & ~p_star) | (h_ok & (h_code == 4'd11));
    wire ev_admin = p_admin | (h_ok & (h_code == 4'd12));
    wire ev_exit  = p_exit  | (h_ok & (h_code == 4'd13));
    wire ev_dial  = p_dial  | (h_ok & (h_code == 4'd14));
    wire ev_next  = p_next  | (h_ok & (h_code == 4'd15));
    wire ev_hdig  = h_ok & (h_code <= 4'd9);
    wire ev_digit = ev_next | ev_hdig;
    wire [3:0] ev_val = ev_hdig ? h_code : dial;  // value of the digit entered

    assign key_valid = phys_any | h_valid;
    assign key_host  = ~phys_any & h_valid;
    assign is_star   = ev_star;
    assign is_hash   = ev_hash;

    always @(*) begin
        if      (ev_star)  key_code = 4'd10;
        else if (ev_hash)  key_code = 4'd11;
        else if (ev_admin) key_code = 4'd12;
        else if (ev_exit)  key_code = 4'd13;
        else if (ev_dial)  key_code = 4'd14;
        else               key_code = ev_val;      // a digit
    end

    // ---------------- admin command picker ----------------
    wire       admin   = (fsm_state == S_ADMIN) || (fsm_state == S_PROG);
    reg        cmd_have;
    reg  [3:0] cmd_digit;
    wire [3:0] cmd_val = cmd_have ? cmd_digit : dial;
    wire       cmd_del = (cmd_val >= 4'd5) && (cmd_val <= 4'd8);

    // outputs to the controller (combinational, one clock per key)
    always @(*) begin
        digit       = ev_val;
        digit_valid = 1'b0;
        enter       = 1'b0;
        clear       = 1'b0;
        admin_req   = 1'b0;
        admin_exit  = 1'b0;
        if (!admin) begin                          // normal / admin-login entry
            digit_valid = ev_digit;
            enter       = ev_hash;
            clear       = ev_star;
            admin_req   = ev_admin;
            admin_exit  = ev_exit;
        end else if (cmd_phase == PICK) begin      // choosing a command
            admin_exit  = ev_exit | (ev_star & ~cmd_have);
            enter       = ev_hash & cmd_del;       // delete needs no code
        end else begin                             // typing the code to program
            digit_valid = ev_digit;
            enter       = ev_hash;
            clear       = ev_star;
            admin_exit  = ev_exit;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dial      <= 4'd0;
            cmd_phase <= PICK;
            cmd_have  <= 1'b0;
            cmd_digit <= 4'd0;
            admin_op  <= 2'b00;
            slot_sel  <= 2'b00;
        end else begin
            // dial: mod-10 counter, back to 0 after a digit, * or #
            if (ev_dial)
                dial <= (dial == 4'd9) ? 4'd0 : dial + 4'd1;
            else if (ev_digit | ev_star | ev_hash)
                dial <= 4'd0;

            if (!admin) begin
                cmd_phase <= PICK;
                cmd_have  <= 1'b0;
            end else if (cmd_phase == PICK) begin
                if (ev_digit) begin
                    cmd_digit <= ev_val;
                    cmd_have  <= 1'b1;
                end else if (ev_star)
                    cmd_have  <= 1'b0;
                else if (ev_hash) begin
                    cmd_have <= 1'b0;
                    // code converter: command digit -> (op, slot)
                    case (cmd_val)
                        4'd1, 4'd2, 4'd3, 4'd4: begin admin_op <= 2'b00; slot_sel <= cmd_val[1:0] - 2'd1; end
                        4'd5, 4'd6, 4'd7, 4'd8: begin admin_op <= 2'b01; slot_sel <= cmd_val[1:0] - 2'd1; end
                        4'd9:                    begin admin_op <= 2'b10; slot_sel <= 2'b00; end
                        default:                 begin admin_op <= 2'b11; slot_sel <= 2'b00; end
                    endcase
                    if (!cmd_del) cmd_phase <= CODE;
                end
            end else begin                         // CODE
                if (ev_star || fsm_state == S_PROG)
                    cmd_phase <= PICK;
            end
        end
    end
endmodule
