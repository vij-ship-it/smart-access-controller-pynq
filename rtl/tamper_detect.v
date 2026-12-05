// ============================================================================
// tamper_detect.v
// Tamper detection: 2-flip-flop synchronizer + shift-register glitch filter
// + latched (sticky) alarm flip-flop.
// ADDC topics: D flip-flops, metastability/synchronizers, shift registers,
//              JK flip-flop used as a set/reset (sticky) alarm latch.
//
// tamper_raw : asynchronous enclosure / wire-loop switch (1 = tampered)
// The raw input must stay high for FILT consecutive clocks to count, so
// short glitches (EMI, switch bounce) are rejected.
// Once set, 'alarm' stays high until the admin clears it AND the
// tamper input has returned to normal.
// ============================================================================
module tamper_detect #(
    parameter FILT = 3              // >= 2
)(
    input  wire clk,
    input  wire rst_n,
    input  wire tamper_raw,
    input  wire ce,                 // clock enable for the glitch filter
                                    // (1 = every clock; board: 1 kHz tick)
    input  wire clr,
    output wire alarm,
    output wire tamper_now          // filtered, live tamper level
);
    reg            sync1, sync2;
    reg [FILT-1:0] filt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync1 <= 1'b0;
            sync2 <= 1'b0;
            filt  <= {FILT{1'b0}};
        end else begin
            sync1 <= tamper_raw;                    // synchronizer stage 1
            sync2 <= sync1;                         // synchronizer stage 2
            if (ce)
                filt <= {filt[FILT-2:0], sync2};    // glitch filter
        end
    end

    assign tamper_now = &filt;

    // Alarm latch: J = set (tamper seen), K = reset (admin clear, only when
    // the tamper input is back to normal). J and K are never both 1.
    jk_ff u_alarm (
        .clk(clk), .rst_n(rst_n),
        .j(tamper_now), .k(clr & ~tamper_now), .q(alarm)
    );
endmodule
