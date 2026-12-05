// ============================================================================
// btn_conditioner.v
// Cleans up one push button or slide switch on the PYNQ-Z2.
//   1) 2-flip-flop synchroniser (the button is asynchronous to the clock)
//   2) debounce: the synchronised level must stay different from the
//      current clean level for DEBOUNCE_TICKS consecutive 1 kHz ticks
//      (20 ms by default) before the clean level follows it
//   3) edge detector: one-clock 'rise' and 'fall' pulses per press/release
// ADDC topics: D flip-flops, synchronisers, counters, edge detection.
// ============================================================================
module btn_conditioner #(
    parameter DEBOUNCE_TICKS = 20          // 1..255 ticks
)(
    input  wire clk,
    input  wire rst_n,
    input  wire tick,                      // 1 kHz clock enable
    input  wire raw,                       // pin (active high on the PYNQ-Z2)
    output reg  level,                     // clean, debounced level
    output wire rise,                      // one clock on press
    output wire fall                       // one clock on release
);
    reg       sync1, sync2, level_d;
    reg [7:0] cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync1   <= 1'b0;
            sync2   <= 1'b0;
            level   <= 1'b0;
            level_d <= 1'b0;
            cnt     <= 8'd0;
        end else begin
            sync1   <= raw;
            sync2   <= sync1;
            level_d <= level;
            if (sync2 == level)
                cnt <= 8'd0;                       // input agrees: restart
            else if (tick) begin
                if (cnt == DEBOUNCE_TICKS - 1) begin
                    level <= sync2;                // stable long enough
                    cnt   <= 8'd0;
                end else
                    cnt <= cnt + 8'd1;
            end
        end
    end

    assign rise =  level & ~level_d;
    assign fall = ~level &  level_d;
endmodule
