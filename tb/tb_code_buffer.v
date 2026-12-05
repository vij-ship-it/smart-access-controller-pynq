// Unit test: code_buffer (shift-in, full flag, overflow, non-BCD, enable, clear)
`timescale 1ns/1ps
module tb_code_buffer;
    reg        clk = 0, rst_n = 0, clr = 0, digit_en = 1, digit_valid = 0;
    reg  [3:0] digit = 0;
    wire [15:0] code;
    wire       full;
    integer errors = 0;

    code_buffer dut (.clk(clk), .rst_n(rst_n), .clr(clr), .digit_en(digit_en),
                     .digit_valid(digit_valid), .digit(digit), .code(code), .full(full));
    always #5 clk = ~clk;

    task key(input [3:0] d);
        begin @(negedge clk); digit = d; digit_valid = 1; @(negedge clk); digit_valid = 0; end
    endtask
    task expect(input [15:0] c, input f);
        begin
            if (code !== c || full !== f) begin
                errors = errors + 1;
                $display("  FAIL: code=%h full=%b (expected %h %b)", code, full, c, f);
            end
        end
    endtask

    initial begin
        #12 rst_n = 1;
        key(1); key(2); key(3);        expect(16'h0123, 0);
        key(4);                        expect(16'h1234, 1);
        key(9);                        expect(16'h1234, 1);   // overflow ignored
        @(negedge clk) clr = 1; @(negedge clk) clr = 0;
                                       expect(16'h0000, 0);
        key(4'hA); key(4'hF);          expect(16'h0000, 0);   // non-BCD ignored
        digit_en = 0; key(5);          expect(16'h0000, 0);   // entry disabled
        digit_en = 1; key(5); key(0);  expect(16'h0050, 0);
        $display("tb_code_buffer      : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
