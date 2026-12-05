// ============================================================================
// sac_overlay_top.v
// DASHBOARD build: the board logic plus an AXI4-Lite register interface so
// the Zynq ARM cores (Python on PYNQ Linux) can watch and drive the design.
// Used as a module reference in the Vivado block design (vivado/build_overlay.tcl).
//
// Extra hardware for the dashboard:
//   - hardware event logger: every key press and every change of the
//     controller state is written into a 64-entry FIFO with a millisecond
//     timestamp taken from the FPGA's own 1 kHz tick, so no event is missed
//     even when the PC polls slowly (this feeds the live waveform view)
//   - key injection register: the PC keypad enters keys at the same point as
//     the board buttons
//   - tamper glitch generator: a tamper pulse of N ms, to show the
//     shift-register glitch filter rejecting short pulses in real time
//   - uptime counter, press counters, design ID
//
// Register map (byte offsets, 32-bit):
//   0x00 ID          RO 0x5AC20261
//   0x04 VERSION     RO {max_fail[7:0], version[7:0]}
//   0x08 UNLOCK_MS   RO      0x0C LOCK_MS  RO      0x10 TEMP_MS  RO
//   0x14 CLK_HZ      RO
//   0x18 STATUS      RO live snapshot (same layout as an event, key bits 0)
//   0x1C IO          RO [3:0] btn [5:4] sw [9:6] led [13:10] user slots
//                       [17:14] dial [18] admin [19] locked [20] deny flash
//                       [21] panic warn [22] temp readout [23] host tamper
//                       [24] core in reset
//   0x20 RGB4        RO {8'h0, r, g, b} PWM duty     0x24 RGB5  RO
//   0x28 UPTIME_MS   RO
//   0x2C UNLOCK_LEFT RO ms     0x30 LOCK_LEFT RO ms     0x34 TEMP_LEFT RO ms
//   0x38 TEMP_CODE   RO (non-zero only in admin mode, like the board readout)
//   0x3C EVT_STAT    RO [6:0] entries waiting, [31:16] entries lost (FIFO full)
//   0x40 EVT_TS      RO timestamp (ms) of the oldest event
//   0x44 EVT_DATA    RO snapshot of the oldest event; READING IT POPS THE FIFO
//   0x48 KEY         WO [3:0] key code: 0-9 digit, 10 *, 11 #, 12 A, 13 D,
//                       14 dial (BTN1), 15 next (BTN2)
//   0x4C CTRL        RW [0] host tamper level; write 1 to [1] = soft reset,
//                       write 1 to [2] = clear event FIFO
//   0x50 GLITCH      WO tamper pulse of [15:0] ms
//   0x54 SCRATCH     RW
//   0x58 PRESSES     RO [15:0] key presses on the board, [31:16] from the PC
//
// Event / STATUS snapshot layout:
//   [3:0] fsm_state  [6:4] granted_id  [9:7] fail_cnt  [10] relay  [11] alarm
//   [12] panic  [13] temp_active  [14] tamper_live  [17:15] digit_count
//   [18] key_valid  [19] key_from_pc  [23:20] key_code  [24] admin cmd phase
//   [26:25] admin_op  [28:27] slot_sel  [29] SW0  [30] SW1  [31] 0
// ============================================================================
module sac_overlay_top #(
    parameter [31:0] CLK_HZ    = 32'd100_000_000,     // FCLK_CLK0 from the PS
    parameter [31:0] UNLOCK_MS = 32'd5000,
    parameter [31:0] LOCK_MS   = 32'd15000,
    parameter [31:0] TEMP_MS   = 32'd60000,
    parameter        MAX_FAIL  = 3
)(
    // AXI4-Lite slave
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s_axi_aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn" *)
    input  wire        s_axi_aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s_axi_aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        s_axi_aresetn,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
    (* X_INTERFACE_PARAMETER = "PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 8" *)
    input  wire [7:0]  s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
    input  wire [2:0]  s_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
    input  wire        s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
    output wire        s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
    input  wire [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
    input  wire [3:0]  s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
    input  wire        s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
    output wire        s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
    output wire [1:0]  s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
    output reg         s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
    input  wire        s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
    input  wire [7:0]  s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
    input  wire [2:0]  s_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
    input  wire        s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
    output wire        s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
    output reg  [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
    output wire [1:0]  s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
    output reg         s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
    input  wire        s_axi_rready,
    // PYNQ-Z2 board
    input  wire [3:0]  btn,
    input  wire [1:0]  sw,
    output wire [3:0]  led,
    output wire        led4_r, led4_g, led4_b,
    output wire        led5_r, led5_g, led5_b
);
    wire clk   = s_axi_aclk;
    wire rst_n = s_axi_aresetn;

    // ---------------- registers written by the PC ----------------
    reg        key_stb;
    reg  [3:0] key_val;
    reg        host_tamper;
    reg        soft_rst;
    reg        fifo_clr;
    reg [15:0] glitch_req;
    reg        glitch_stb;
    reg [31:0] scratch;

    // ---------------- board logic ----------------
    wire        tick;
    wire [3:0]  fsm_state, dial, user_slots, btn_level, key_code;
    wire [2:0]  granted_id, fail_cnt, digit_count;
    wire        relay, alarm, panic, temp_active, locked_out, admin_mode;
    wire        cmd_phase, tamper_live, key_valid, key_host;
    wire        deny_flash, panic_warn, readout_active, core_rst_n;
    wire [1:0]  admin_op, slot_sel, sw_level;
    wire [31:0] unlock_left, lock_left, temp_left;
    wire [15:0] temp_code_out;
    wire [23:0] rgb4, rgb5;

    // tamper glitch generator (pulse width counted in 1 kHz ticks)
    reg [15:0] glitch_left;
    always @(posedge clk or negedge rst_n)
        if (!rst_n)                          glitch_left <= 16'd0;
        else if (glitch_stb)                 glitch_left <= glitch_req;
        else if (tick && glitch_left != 0)   glitch_left <= glitch_left - 16'd1;

    sac_board_core #(
        .CLK_HZ(CLK_HZ), .MAX_FAIL(MAX_FAIL),
        .UNLOCK_MS(UNLOCK_MS), .LOCK_MS(LOCK_MS), .TEMP_MS(TEMP_MS)
    ) u_board (
        .clk(clk), .rst_n(rst_n),
        .btn(btn), .sw(sw), .led(led),
        .led4_r(led4_r), .led4_g(led4_g), .led4_b(led4_b),
        .led5_r(led5_r), .led5_g(led5_g), .led5_b(led5_b),
        .host_key_valid(key_stb), .host_key_code(key_val),
        .host_tamper(host_tamper | (glitch_left != 16'd0)),
        .host_soft_reset(soft_rst),
        .tick(tick), .fsm_state(fsm_state), .granted_id(granted_id),
        .fail_cnt(fail_cnt), .relay(relay), .alarm(alarm), .panic(panic),
        .temp_active(temp_active), .locked_out(locked_out), .admin_mode(admin_mode),
        .digit_count(digit_count), .dial(dial), .cmd_phase(cmd_phase),
        .admin_op(admin_op), .slot_sel(slot_sel), .tamper_live(tamper_live),
        .user_slots(user_slots), .btn_level(btn_level), .sw_level(sw_level),
        .unlock_left(unlock_left), .lock_left(lock_left), .temp_left(temp_left),
        .temp_code_out(temp_code_out), .key_valid(key_valid), .key_code(key_code),
        .key_host(key_host), .deny_flash(deny_flash), .panic_warn(panic_warn),
        .readout_active(readout_active), .rgb4(rgb4), .rgb5(rgb5),
        .core_rst_n(core_rst_n)
    );

    // ---------------- uptime and press counters ----------------
    reg [31:0] uptime_ms;
    reg [15:0] presses_board, presses_pc;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            uptime_ms     <= 32'd0;
            presses_board <= 16'd0;
            presses_pc    <= 16'd0;
        end else begin
            if (tick) uptime_ms <= uptime_ms + 32'd1;
            if (key_valid &  key_host) presses_pc    <= presses_pc + 16'd1;
            if (key_valid & ~key_host) presses_board <= presses_board + 16'd1;
        end
    end

    // ---------------- event logger ----------------
    wire [31:0] snap_base = {1'b0, sw_level[1], sw_level[0], slot_sel, admin_op, cmd_phase,
                             4'd0, 1'b0, 1'b0,
                             digit_count, tamper_live, temp_active, panic, alarm,
                             relay, fail_cnt, granted_id, fsm_state};
    wire [31:0] snap_evt  = snap_base | {8'd0, key_code, key_host, key_valid, 18'd0};
    reg  [31:0] snap_prev;
    wire        evt_push  = key_valid | (snap_base != snap_prev);

    localparam DEPTH = 64;
    reg  [31:0] fifo_ts   [0:DEPTH-1];
    reg  [31:0] fifo_data [0:DEPTH-1];
    reg  [6:0]  wr_ptr, rd_ptr;              // one extra bit for full/empty
    wire [6:0]  fifo_cnt  = wr_ptr - rd_ptr;
    wire        fifo_full = (fifo_cnt == DEPTH);
    wire        fifo_empty= (fifo_cnt == 0);
    reg  [15:0] lost;
    wire        pop;                          // from the AXI read logic

    // FIFO storage in its own block (no reset) so it maps to distributed RAM
    wire fifo_we = evt_push && !fifo_clr && (!fifo_full || pop);
    always @(posedge clk)
        if (fifo_we) begin
            fifo_ts  [wr_ptr[5:0]] <= uptime_ms;
            fifo_data[wr_ptr[5:0]] <= snap_evt;
        end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            snap_prev <= 32'd0;
            wr_ptr    <= 7'd0;
            rd_ptr    <= 7'd0;
            lost      <= 16'd0;
        end else begin
            snap_prev <= snap_base;
            if (fifo_clr) begin
                wr_ptr <= 7'd0;
                rd_ptr <= 7'd0;
                lost   <= 16'd0;
            end else begin
                if (evt_push) begin
                    if (fifo_we)
                        wr_ptr <= wr_ptr + 7'd1;
                    else if (lost != 16'hFFFF)
                        lost <= lost + 16'd1;
                end
                if (pop && !fifo_empty)
                    rd_ptr <= rd_ptr + 7'd1;
            end
        end
    end

    // ---------------- AXI4-Lite: write channel ----------------
    wire wr_hs = s_axi_awvalid & s_axi_wvalid & ~s_axi_bvalid;
    assign s_axi_awready = wr_hs;
    assign s_axi_wready  = wr_hs;
    assign s_axi_bresp   = 2'b00;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_axi_bvalid <= 1'b0;
            key_stb      <= 1'b0;
            key_val      <= 4'd0;
            host_tamper  <= 1'b0;
            soft_rst     <= 1'b0;
            fifo_clr     <= 1'b0;
            glitch_req   <= 16'd0;
            glitch_stb   <= 1'b0;
            scratch      <= 32'd0;
        end else begin
            key_stb    <= 1'b0;
            soft_rst   <= 1'b0;
            fifo_clr   <= 1'b0;
            glitch_stb <= 1'b0;
            if (wr_hs) begin
                s_axi_bvalid <= 1'b1;
                case (s_axi_awaddr[7:2])
                    6'h12: begin key_stb <= 1'b1; key_val <= s_axi_wdata[3:0]; end  // 0x48
                    6'h13: begin                                                    // 0x4C
                               host_tamper <= s_axi_wdata[0];
                               soft_rst    <= s_axi_wdata[1];
                               fifo_clr    <= s_axi_wdata[2];
                           end
                    6'h14: begin glitch_req <= s_axi_wdata[15:0]; glitch_stb <= 1'b1; end // 0x50
                    6'h15: scratch <= s_axi_wdata;                                  // 0x54
                    default: ;
                endcase
            end else if (s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // ---------------- AXI4-Lite: read channel ----------------
    wire rd_hs = s_axi_arvalid & ~s_axi_rvalid;
    assign s_axi_arready = rd_hs;
    assign s_axi_rresp   = 2'b00;
    assign pop = rd_hs && (s_axi_araddr[7:2] == 6'h11);     // reading EVT_DATA pops

    wire [31:0] io_word = {7'd0, ~core_rst_n, host_tamper, readout_active, panic_warn,
                           deny_flash, locked_out, admin_mode, dial, user_slots, led,
                           sw_level, btn_level};
    reg  [31:0] rd_mux;
    always @(*) begin
        case (s_axi_araddr[7:2])
            6'h00: rd_mux = 32'h5AC2_0261;
            6'h01: rd_mux = {16'd0, MAX_FAIL[7:0], 8'd1};
            6'h02: rd_mux = UNLOCK_MS;
            6'h03: rd_mux = LOCK_MS;
            6'h04: rd_mux = TEMP_MS;
            6'h05: rd_mux = CLK_HZ;
            6'h06: rd_mux = snap_base;
            6'h07: rd_mux = io_word;
            6'h08: rd_mux = {8'd0, rgb4};
            6'h09: rd_mux = {8'd0, rgb5};
            6'h0A: rd_mux = uptime_ms;
            6'h0B: rd_mux = unlock_left;
            6'h0C: rd_mux = lock_left;
            6'h0D: rd_mux = temp_left;
            6'h0E: rd_mux = {16'd0, temp_code_out};
            6'h0F: rd_mux = {lost, 9'd0, fifo_cnt};
            6'h10: rd_mux = fifo_empty ? 32'd0 : fifo_ts  [rd_ptr[5:0]];
            6'h11: rd_mux = fifo_empty ? 32'd0 : fifo_data[rd_ptr[5:0]];
            6'h13: rd_mux = {31'd0, host_tamper};
            6'h15: rd_mux = scratch;
            6'h16: rd_mux = {presses_pc, presses_board};
            default: rd_mux = 32'd0;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= 32'd0;
        end else if (rd_hs) begin
            s_axi_rvalid <= 1'b1;
            s_axi_rdata  <= rd_mux;
        end else if (s_axi_rready)
            s_axi_rvalid <= 1'b0;
    end
endmodule
