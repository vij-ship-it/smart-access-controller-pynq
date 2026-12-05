// ============================================================================
// jk_ff.v
// Positive-edge JK flip-flop with asynchronous active-low reset
// -- BEHAVIOURAL modelling.
// EC234AI Unit III: Flip-flops, characteristic equation Q+ = J.Q' + K'.Q
//
//   J K | Q+
//   0 0 | Q     (hold)
//   0 1 | 0     (reset)
//   1 0 | 1     (set)
//   1 1 | Q'    (toggle)
// Used as the sticky tamper-alarm latch in tamper_detect.
// ============================================================================
module jk_ff (
    input  wire clk,
    input  wire rst_n,
    input  wire j,
    input  wire k,
    output reg  q
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 1'b0;
        else
            case ({j, k})
                2'b00: q <= q;
                2'b01: q <= 1'b0;
                2'b10: q <= 1'b1;
                2'b11: q <= ~q;
            endcase
    end
endmodule
