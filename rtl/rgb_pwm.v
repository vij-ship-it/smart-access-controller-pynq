// ============================================================================
// rgb_pwm.v
// 8-bit PWM for one RGB LED. The PYNQ-Z2 RGB LEDs are very bright at full
// drive, so the status logic asks for duty values of about 10 to 15 %.
// Each channel is a magnitude comparator (duty > counter), reusing the
// project's mag_comparator (Unit II).
// ============================================================================
module rgb_pwm (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] duty_r,
    input  wire [7:0] duty_g,
    input  wire [7:0] duty_b,
    output wire       pin_r,
    output wire       pin_g,
    output wire       pin_b
);
    reg [7:0] cnt;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) cnt <= 8'd0;
        else        cnt <= cnt + 8'd1;

    wire eq_r, lt_r, eq_g, lt_g, eq_b, lt_b;
    mag_comparator #(.W(8)) u_r (.a(duty_r), .b(cnt), .gt(pin_r), .eq(eq_r), .lt(lt_r));
    mag_comparator #(.W(8)) u_g (.a(duty_g), .b(cnt), .gt(pin_g), .eq(eq_g), .lt(lt_g));
    mag_comparator #(.W(8)) u_b (.a(duty_b), .b(cnt), .gt(pin_b), .eq(eq_b), .lt(lt_b));
endmodule
