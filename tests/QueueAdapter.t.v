module adapter_tb;
  reg clk, reset, valid, pop;
  reg [31:0] data;
  wire ready, result_valid;
  wire [31:0] result;
  integer cycle;

  QueueAdapter #(.CAPACITY(4)) dut (
    .clk(clk), .reset(reset), .cmd_valid(valid), .cmd_pop(pop),
    .cmd_data(data), .cmd_ready(ready),
    .result_valid(result_valid), .result_data(result)
  );

  task step;
    input request, is_pop;
    input [31:0] value;
    input expect_ready;
    input [31:0] expect_result;
    begin
      cycle = cycle + 1;
      valid = request;
      pop = is_pop;
      data = value;
      #5;
      if (ready !== expect_ready) begin
        $display("adapter cycle %0d: ready %b expected %b", cycle, ready, expect_ready);
        $finish;
      end
      clk = 1;
      #5;
      if (result_valid !== (request && is_pop && expect_ready) ||
          (result_valid && result !== expect_result)) begin
        $display("adapter cycle %0d: result_valid=%b result=%h expected=%h",
                 cycle, result_valid, result, expect_result);
        $finish;
      end
      clk = 0;
    end
  endtask

  initial begin
    clk = 0;
    cycle = 0;
    reset = 1;
    step(1, 0, 42, 0, 0);
    reset = 0;
    // Probe readiness without submitting an impossible command.
    step(0, 1, 0, 0, 0);
    step(1, 0, 5, 1, 0);
    step(1, 0, 9, 0, 0);
    step(1, 0, 9, 1, 0);
    step(1, 0, 2, 0, 0);
    step(1, 0, 2, 1, 0);
    repeat (3) step(0, 0, 0, 0, 0);
    step(1, 1, 0, 1, 9);
    step(1, 1, 0, 0, 0);
    step(1, 1, 0, 1, 5);
    step(1, 1, 0, 0, 0);
    step(1, 1, 0, 1, 2);
    repeat (3) step(0, 1, 0, 0, 0);
    step(1, 0, 7, 1, 0);
    step(1, 1, 0, 1, 7);
    reset = 1;
    step(0, 0, 0, 0, 0);
    $display("PASS adapter");
    $finish;
  end
endmodule
