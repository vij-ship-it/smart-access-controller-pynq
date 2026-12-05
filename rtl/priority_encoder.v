// ============================================================================
// priority_encoder.v
// 5-input priority encoder -- BEHAVIOURAL (casez) modelling.
// ADDC topic: encoders / priority encoders.
//
// req[0..3] = match on user slot 0..3  -> id 1..4
// req[4]    = match on temporary code  -> id 5
// Lowest index has the highest priority. valid = 0 when no input is active.
// ============================================================================
module priority_encoder (
    input  wire [4:0] req,
    output reg  [2:0] id,
    output reg        valid
);
    always @(*) begin
        valid = 1'b1;
        casez (req)
            5'b????1: id = 3'd1;   // user slot 0
            5'b???10: id = 3'd2;   // user slot 1
            5'b??100: id = 3'd3;   // user slot 2
            5'b?1000: id = 3'd4;   // user slot 3
            5'b10000: id = 3'd5;   // temporary code
            default : begin id = 3'd0; valid = 1'b0; end
        endcase
    end
endmodule
