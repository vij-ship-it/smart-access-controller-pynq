// ============================================================================
// keypad_encoder.v
// Keypad CODE CONVERTER: matrix position -> key function -- BEHAVIOURAL (case).
// EC234AI Unit II: code converters / encoders.
//
// Keypad layout (key_idx = 4*row + col):
//        col0 col1 col2 col3
//  row0   1    2    3    A      A = ADMIN
//  row1   4    5    6    B      B = (unused)
//  row2   7    8    9    C      C = (unused)
//  row3   *    0    #    D      * = CLEAR, # = ENTER, D = ADMIN EXIT
// ============================================================================
module keypad_encoder (
    input  wire [3:0] key_idx,
    output reg  [3:0] digit,
    output reg        is_digit,
    output reg        is_enter,     // #
    output reg        is_clear,     // *
    output reg        is_admin,     // A
    output reg        is_exit       // D
);
    always @(*) begin
        digit = 4'd0; is_digit = 1'b0; is_enter = 1'b0;
        is_clear = 1'b0; is_admin = 1'b0; is_exit = 1'b0;
        case (key_idx)
            4'd0 : begin digit = 4'd1; is_digit = 1'b1; end
            4'd1 : begin digit = 4'd2; is_digit = 1'b1; end
            4'd2 : begin digit = 4'd3; is_digit = 1'b1; end
            4'd3 : is_admin = 1'b1;
            4'd4 : begin digit = 4'd4; is_digit = 1'b1; end
            4'd5 : begin digit = 4'd5; is_digit = 1'b1; end
            4'd6 : begin digit = 4'd6; is_digit = 1'b1; end
            4'd8 : begin digit = 4'd7; is_digit = 1'b1; end
            4'd9 : begin digit = 4'd8; is_digit = 1'b1; end
            4'd10: begin digit = 4'd9; is_digit = 1'b1; end
            4'd12: is_clear = 1'b1;
            4'd13: begin digit = 4'd0; is_digit = 1'b1; end
            4'd14: is_enter = 1'b1;
            4'd15: is_exit  = 1'b1;
            default: ;                       // B, C unused
        endcase
    end
endmodule
