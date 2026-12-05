// Unit test: priority_encoder (exhaustive, all 32 input combinations)
`timescale 1ns/1ps
module tb_priority_encoder;
    reg  [4:0] req;
    wire [2:0] id;
    wire       valid;
    reg  [2:0] exp_id;
    integer i, k, errors = 0;

    priority_encoder dut (.req(req), .id(id), .valid(valid));

    initial begin
        $display(" req    | id valid");
        for (i = 0; i < 32; i = i + 1) begin
            req = i; #1;
            exp_id = 0;
            for (k = 4; k >= 0; k = k - 1)      // lowest set bit wins
                if (req[k]) exp_id = k + 1;
            if (id !== exp_id || valid !== (req != 0)) errors = errors + 1;
            if (i < 6 || i == 16) $display(" %b  |  %0d   %b", req, id, valid);
        end
        $display("tb_priority_encoder : %0s (%0d errors)", errors ? "FAIL" : "PASS", errors);
        $finish;
    end
endmodule
