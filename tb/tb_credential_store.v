// Unit test: credential_store (add, delete, temp set/consume/expire, admin change)
`timescale 1ns/1ps
module tb_credential_store;
    reg         clk = 0, rst_n = 0, we = 0, wfull = 1, wempty = 0, consume = 0, expired = 0;
    reg  [15:0] gen = 16'h0482;
    reg  [1:0]  op = 0, slot = 0;
    reg  [15:0] wdata = 0;
    wire [63:0] user_codes;
    wire [3:0]  user_valid;
    wire [15:0] admin_code, temp_code;
    wire        temp_valid, temp_load;
    integer errors = 0;

    credential_store #(.ADMIN_DEFAULT(16'h1234)) dut (
        .clk(clk), .rst_n(rst_n), .we(we), .op(op), .slot(slot), .wdata(wdata),
        .wfull(wfull), .wempty(wempty), .gen_code(gen), .temp_consume(consume), .temp_expired(expired),
        .user_codes(user_codes), .user_valid(user_valid), .admin_code(admin_code),
        .temp_code(temp_code), .temp_valid(temp_valid), .temp_load(temp_load));
    always #5 clk = ~clk;

    task write(input [1:0] o, input [1:0] s, input [15:0] d, input f);
        begin
            @(negedge clk); op = o; slot = s; wdata = d; wfull = f; we = 1;
            @(negedge clk); we = 0;
        end
    endtask
    task chk(input c, input [8*40-1:0] m);
        begin if (!c) begin errors = errors + 1; $display("  FAIL: %0s", m); end end
    endtask

    initial begin
        #12 rst_n = 1;
        chk(admin_code == 16'h1234 && user_valid == 0, "reset values");
        write(2'b00, 2, 16'h5555, 1);
        chk(user_valid == 4'b0100 && user_codes[47:32] == 16'h5555, "add slot 2");
        write(2'b00, 3, 16'h6666, 0);
        chk(user_valid == 4'b0100, "incomplete code not written");
        write(2'b01, 2, 16'h0000, 0);
        chk(user_valid == 4'b0000, "delete slot 2");
        write(2'b10, 0, 16'h7777, 1);
        chk(temp_valid && temp_code == 16'h7777, "temp code set");
        @(negedge clk) consume = 1; @(negedge clk) consume = 0;
        chk(!temp_valid, "temp consumed");
        write(2'b10, 0, 16'h8888, 1);
        @(negedge clk) expired = 1; @(negedge clk) expired = 0;
        chk(!temp_valid, "temp expired");
        // PRBS auto-generated temp code: ENTER with no digits typed
        wempty = 1; write(2'b10, 0, 16'h0000, 0); wempty = 0;
        chk(temp_valid && temp_code == 16'h0482, "temp code auto-generated");
        // partial entry (neither full nor empty) must not write
        @(negedge clk) consume = 1; @(negedge clk) consume = 0;
        write(2'b10, 0, 16'h0012, 0);
        chk(!temp_valid, "partial temp code rejected");
        write(2'b11, 0, 16'h4321, 1);
        chk(admin_code == 16'h4321, "admin code changed");
        $display("tb_credential_store : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
