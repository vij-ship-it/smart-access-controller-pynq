// ============================================================================
// seq_detector.v
// MEALY sequence detector for the silent DURESS / PANIC key sequence
//      *  *  #     (CLEAR, CLEAR, ENTER)   -- overlapping allowed
// EC234AI Unit III/IV: Mealy FSM, sequence detector design.
//
// Input symbols arrive only on key strobes (key_valid). Symbols:
//   STAR (*) , HASH (#) , OTHER (any other key)
//
// State table (next state / output z):
//   state | STAR     | HASH     | OTHER
//   S0    | S1 / 0   | S0 / 0   | S0 / 0
//   S1    | S2 / 0   | S0 / 0   | S0 / 0
//   S2    | S2 / 0   | S0 / 1   | S0 / 0     (* * * keeps S2: overlap)
// z (panic_pulse) is a Mealy output: depends on state AND current input.
// ============================================================================
module seq_detector (
    input  wire clk,
    input  wire rst_n,
    input  wire key_valid,
    input  wire is_star,
    input  wire is_hash,
    output wire panic_pulse
);
    localparam [1:0] S0 = 2'd0, S1 = 2'd1, S2 = 2'd2;
    reg [1:0] state, nxt;

    always @(posedge clk or negedge rst_n)
        if (!rst_n) state <= S0;
        else        state <= nxt;

    always @(*) begin
        nxt = state;
        if (key_valid) begin
            case (state)
                S0:      nxt = is_star ? S1 : S0;
                S1:      nxt = is_star ? S2 : S0;
                S2:      nxt = is_star ? S2 : S0;
                default: nxt = S0;
            endcase
        end
    end

    assign panic_pulse = key_valid && (state == S2) && is_hash;   // Mealy
endmodule
