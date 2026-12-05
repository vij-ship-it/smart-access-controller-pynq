// ============================================================================
// credential_store.v
// Programmable credential register file -- BEHAVIOURAL modelling.
// ADDC topics: registers, register files, synchronous write/enable logic.
//
// Holds: 4 user codes (+ valid bits), 1 admin code, 1 temporary code.
// Writes happen only when the FSM asserts 'we' (PROG state, admin mode).
//
//   op = 2'b00 : ADD/OVERWRITE user code in 'slot'   (needs full code)
//   op = 2'b01 : DELETE user code in 'slot'
//   op = 2'b10 : SET temporary code (single-use, time-limited)
//                - typed code if 4 digits were entered
//                - PRBS-generated code if ENTER is pressed with no digits
//   op = 2'b11 : CHANGE admin code                    (needs full code)
// ============================================================================
module credential_store #(
    parameter        W             = 16,
    parameter [15:0] ADMIN_DEFAULT = 16'h1234
)(
    input  wire           clk,
    input  wire           rst_n,
    input  wire           we,
    input  wire [1:0]     op,
    input  wire [1:0]     slot,
    input  wire [W-1:0]   wdata,
    input  wire           wfull,          // wdata holds a complete code
    input  wire           wempty,         // no digits typed
    input  wire [W-1:0]   gen_code,       // PRBS code for auto temp code
    input  wire           temp_consume,   // temp code was used -> invalidate
    input  wire           temp_expired,   // lifetime over       -> invalidate
    output wire [4*W-1:0] user_codes,     // {slot3, slot2, slot1, slot0}
    output reg  [3:0]     user_valid,
    output reg  [W-1:0]   admin_code,
    output reg  [W-1:0]   temp_code,
    output reg            temp_valid,
    output wire           temp_load       // pulse: restart temp-code lifetime
);
    localparam OP_ADD   = 2'b00,
               OP_DEL   = 2'b01,
               OP_TEMP  = 2'b10,
               OP_ADMIN = 2'b11;

    reg [W-1:0] ucode [0:3];
    integer i;

    // one write-enable / delete-enable per slot from a 2-to-4 decoder
    wire [3:0] add_en, del_en;
    decoder2to4 u_dec_add (.en(we && op == OP_ADD && wfull), .sel(slot), .y(add_en));
    decoder2to4 u_dec_del (.en(we && op == OP_DEL),          .sel(slot), .y(del_en));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 4; i = i + 1) ucode[i] <= {W{1'b0}};
            user_valid <= 4'b0000;
            admin_code <= ADMIN_DEFAULT;
            temp_code  <= {W{1'b0}};
            temp_valid <= 1'b0;
        end else begin
            if (temp_consume || temp_expired)
                temp_valid <= 1'b0;

            for (i = 0; i < 4; i = i + 1) begin
                if (add_en[i]) begin
                    ucode[i]      <= wdata;
                    user_valid[i] <= 1'b1;
                end
                if (del_en[i])
                    user_valid[i] <= 1'b0;
            end

            if (we && op == OP_TEMP && (wfull || wempty)) begin
                temp_code  <= wfull ? wdata : gen_code;
                temp_valid <= 1'b1;                 // overrides consume/expire
            end

            if (we && op == OP_ADMIN && wfull)
                admin_code <= wdata;
        end
    end

    assign user_codes = {ucode[3], ucode[2], ucode[1], ucode[0]};
    assign temp_load  = we && (op == OP_TEMP) && (wfull || wempty);
endmodule
