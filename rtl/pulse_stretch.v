// ============================================================================
// pulse_stretch.v
// Turns a one-clock pulse into a pulse LEN ticks long, so that an event that
// lasts 8 ns inside the FPGA (for example DENY) is visible on an LED.
// Built from the project's own down_counter (Unit III).
// ============================================================================
module pulse_stretch #(
    parameter [15:0] LEN = 16'd1000          // ticks (ms at a 1 kHz tick)
)(
    input  wire clk,
    input  wire rst_n,
    input  wire tick,
    input  wire trig,
    output wire active
);
    wire [15:0] cnt;
    wire        zero;
    down_counter #(.W(16)) u_cnt (
        .clk(clk), .rst_n(rst_n), .load(trig), .en(tick),
        .load_val(LEN), .count(cnt), .zero(zero)
    );
    assign active = ~zero;
endmodule
