// ============================================================================
// sac_pynq_top.v
// STANDALONE board top for the PYNQ-Z2 (no processor, no SD card needed).
// Program it over JTAG from Vivado Hardware Manager and use the buttons,
// switches and LEDs. Constraints: constraints/pynq_z2_standalone.xdc
// ============================================================================
module sac_pynq_top #(
    parameter [31:0] CLK_HZ = 32'd125_000_000
)(
    input  wire       sysclk,          // 125 MHz, pin H16
    input  wire [3:0] btn,
    input  wire [1:0] sw,
    output wire [3:0] led,
    output wire       led4_r, led4_g, led4_b,
    output wire       led5_r, led5_g, led5_b
);
    // power-on reset: hold reset for 16 clocks after configuration
    reg [4:0] por = 5'd0;
    always @(posedge sysclk)
        if (!por[4]) por <= por + 5'd1;
    wire rst_n = por[4];

    sac_board_core #(.CLK_HZ(CLK_HZ)) u_board (
        .clk(sysclk), .rst_n(rst_n),
        .btn(btn), .sw(sw), .led(led),
        .led4_r(led4_r), .led4_g(led4_g), .led4_b(led4_b),
        .led5_r(led5_r), .led5_g(led5_g), .led5_b(led5_b),
        .host_key_valid(1'b0), .host_key_code(4'd0),
        .host_tamper(1'b0), .host_soft_reset(1'b0),
        .tick(), .fsm_state(), .granted_id(), .fail_cnt(), .relay(), .alarm(),
        .panic(), .temp_active(), .locked_out(), .admin_mode(), .digit_count(),
        .dial(), .cmd_phase(), .admin_op(), .slot_sel(), .tamper_live(),
        .user_slots(), .btn_level(), .sw_level(), .unlock_left(), .lock_left(),
        .temp_left(), .temp_code_out(), .key_valid(), .key_code(), .key_host(),
        .deny_flash(), .panic_warn(), .readout_active(), .rgb4(), .rgb5(),
        .core_rst_n()
    );
endmodule
