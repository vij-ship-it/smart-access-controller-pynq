// ============================================================================
// keypad_scanner.v
// 4x4 matrix keypad scanner.
// EC234AI Unit IV: RING COUNTER (one-hot column drive);
//         Unit III: programmable mod-n counter (scan rate);
//         Unit II : priority encoder (row index).
//
// - A 4-bit ring counter drives one column high at a time (col = 0001,
//   0010, 0100, 1000, ...), advancing every SCAN_DIV clocks.
// - Rows are read back (active high, external pull-downs): a pressed key
//   connects its column to its row.
// - Debounce: the same key must be seen in DEBOUNCE consecutive full scans
//   before one 'key_valid' strobe is produced; the key must then be released
//   for DEBOUNCE scans before another press is accepted (no auto-repeat).
// - key_idx = {row_index, col_index} = 0..15
// ============================================================================
module keypad_scanner #(
    parameter [7:0] SCAN_DIV = 8'd4,   // clocks per column
    parameter       DEBOUNCE = 2       // scans (1..7)
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] row,
    output reg  [3:0] col,
    output reg        key_valid,
    output reg  [3:0] key_idx
);
    // ---------- scan-rate divider (programmable mod-n counter) ----------
    wire [7:0] div_cnt;
    wire       tick;
    mod_n_counter #(.W(8)) u_div (
        .clk(clk), .rst_n(rst_n), .en(1'b1), .n(SCAN_DIV),
        .count(div_cnt), .tc(tick)
    );

    // ---------- ring counter + column index ----------
    reg [1:0] cidx;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            col  <= 4'b0001;
            cidx <= 2'd0;
        end else if (tick) begin
            col  <= {col[2:0], col[3]};     // rotate left (ring counter)
            cidx <= cidx + 2'd1;
        end
    end

    // ---------- row priority encoder ----------
    reg [1:0] ridx;
    always @(*) begin
        casez (row)
            4'b???1: ridx = 2'd0;
            4'b??10: ridx = 2'd1;
            4'b?100: ridx = 2'd2;
            default: ridx = 2'd3;
        endcase
    end

    wire       hit_now   = |row;
    wire [3:0] code_now  = {ridx, cidx};
    wire       scan_end  = tick && (cidx == 2'd3);

    // ---------- accumulate one full scan ----------
    reg        found;
    reg [3:0]  found_code;
    wire       scan_hit  = found | hit_now;
    wire [3:0] scan_code = found ? found_code : code_now;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            found      <= 1'b0;
            found_code <= 4'd0;
        end else if (scan_end) begin
            found      <= 1'b0;             // start a new scan
        end else if (tick && hit_now && !found) begin
            found      <= 1'b1;             // first key seen in this scan
            found_code <= code_now;
        end
    end

    // ---------- debounce + single strobe per press ----------
    reg [3:0] last_code;
    reg [2:0] stable, released;
    reg       held;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            last_code <= 4'd0;
            stable    <= 3'd0;
            released  <= 3'd0;
            held      <= 1'b0;
            key_valid <= 1'b0;
            key_idx   <= 4'd0;
        end else begin
            key_valid <= 1'b0;
            if (scan_end) begin
                if (scan_hit) begin
                    released <= 3'd0;
                    if (scan_code == last_code) begin
                        if (stable < DEBOUNCE) stable <= stable + 3'd1;
                        if (!held && stable == DEBOUNCE - 1) begin
                            key_valid <= 1'b1;
                            key_idx   <= scan_code;
                            held      <= 1'b1;
                        end
                    end else begin
                        last_code <= scan_code;
                        stable    <= 3'd1;
                        if (!held && DEBOUNCE == 1) begin
                            key_valid <= 1'b1;
                            key_idx   <= scan_code;
                            held      <= 1'b1;
                        end
                    end
                end else begin
                    stable <= 3'd0;
                    if (released < DEBOUNCE) released <= released + 3'd1;
                    if (released == DEBOUNCE - 1) held <= 1'b0;
                end
            end
        end
    end
endmodule
