// ============================================================================
// tb_bridge.v
// RTL-in-the-loop bridge for developing the dashboard without the board.
// Runs sac_overlay_top in Icarus Verilog and executes commands from stdin,
// so board/sac_server.py --sim can talk to the real RTL exactly as it talks
// to the FPGA over AXI. The dashboard then shows "RTL SIMULATION".
//   R <addr>          read register   -> "D <hex>"
//   W <addr> <data>   write register  -> "K"
//   S <cycles>        run clock       -> "K"
//   T <cycle>         run until the absolute clock count reaches <cycle> -> "K"
//   I <hex>           board inputs {sw[1:0], btn[3:0]} -> "K"
//   Q                 quit
// The clock is scaled: CLK_HZ = 10 kHz, so 10 clocks = 1 ms of design time.
// ============================================================================
`timescale 1ns/1ps
module tb_bridge;
    reg         clk = 0, rst_n = 0;
    reg  [7:0]  awaddr = 0, araddr = 0;
    reg         awvalid = 0, wvalid = 0, arvalid = 0;
    reg  [31:0] wdata = 0;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;
    reg  [3:0]  btn = 0;
    reg  [1:0]  sw  = 0;
    wire [3:0]  led;
    wire        l4r, l4g, l4b, l5r, l5g, l5b;

    sac_overlay_top #(.CLK_HZ(32'd10_000)) dut (
        .s_axi_aclk(clk), .s_axi_aresetn(rst_n),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(4'hF), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(1'b1),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(1'b1),
        .btn(btn), .sw(sw), .led(led),
        .led4_r(l4r), .led4_g(l4g), .led4_b(l4b), .led5_r(l5r), .led5_g(l5g), .led5_b(l5b));

    always #50000 clk = ~clk;          // 10 kHz
    integer cyc = 0;
    always @(posedge clk) cyc = cyc + 1;

    reg [8*64-1:0] line;
    reg [7:0]      cmd;
    reg [31:0]     a, d;
    integer        n, rc;

    initial begin
        repeat (4) @(posedge clk); rst_n = 1;
        $display("READY"); $fflush;
        forever begin
            rc = $fgets(line, 32'h8000_0000);
            if (rc == 0) $finish;
            rc = $sscanf(line, "%c %h %h", cmd, a, d);
            case (cmd)
                "R": begin
                    @(negedge clk); araddr = a[7:0]; arvalid = 1;
                    @(posedge clk); while (!arready) @(posedge clk);
                    @(negedge clk); arvalid = 0;
                    while (!rvalid) @(posedge clk);
                    $display("D %h", rdata); $fflush;
                end
                "W": begin
                    @(negedge clk); awaddr = a[7:0]; wdata = d; awvalid = 1; wvalid = 1;
                    @(posedge clk); while (!(awready && wready)) @(posedge clk);
                    @(negedge clk); awvalid = 0; wvalid = 0;
                    $display("K"); $fflush;
                end
                "S": begin
                    rc = $sscanf(line, "%c %d", cmd, n);
                    repeat (n) @(posedge clk);
                    $display("K"); $fflush;
                end
                "T": begin
                    rc = $sscanf(line, "%c %d", cmd, n);
                    while (cyc < n) @(posedge clk);
                    $display("K"); $fflush;
                end
                "I": begin
                    btn = a[3:0]; sw = a[5:4];
                    $display("K"); $fflush;
                end
                "Q": $finish;
                default: begin $display("E"); $fflush; end
            endcase
        end
    end
endmodule
