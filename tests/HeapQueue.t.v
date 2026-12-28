module tb;
  parameter CAPACITY = 512;
  reg clk, reset, push_valid, pop_valid;
  reg [31:0] push_data;
  wire push_ready, pop_ready;
  wire [31:0] pop_data;

  riscv_HeapQueue #(.CAPACITY(CAPACITY)) dut (
    .clk(clk), .reset(reset),
    .hpush_msg(push_data), .hpushreq_val(push_valid), .hpushreq_rdy(push_ready),
    .hpopreq_val(pop_valid), .hpopreq_rdy(pop_ready), .hpop_out(pop_data)
  );

  integer file, cycles, i, fields;
  reg want_push_ready, want_pop_ready, want_valid;
  reg [31:0] want_data, want_count;

  initial begin
    clk = 0;
    file = $fopen("vectors.txt", "r");
    if (!file || !$value$plusargs("cycles=%d", cycles)) begin
      $display("Run via tests/test.py");
      $finish;
    end
    for (i = 1; i <= cycles; i = i + 1) begin
      fields = $fscanf(file, "%h %h %h %h %h %h %h %h %h",
                       reset, push_valid, push_data, pop_valid,
                       want_push_ready, want_pop_ready, want_valid,
                       want_data, want_count);
      if (fields != 9) begin
        $display("CAPACITY=%0d bad vector %0d", CAPACITY, i);
        $finish;
      end
      #5;
      if (!reset && {push_ready, pop_ready} !== {want_push_ready, want_pop_ready}) begin
        $display("CAPACITY=%0d cycle %0d: ready %b%b expected %b%b",
                 CAPACITY, i, push_ready, pop_ready, want_push_ready, want_pop_ready);
        $finish;
      end
      clk = 1;
      #5;
      if (dut.last_idx !== want_count) begin
        $display("CAPACITY=%0d cycle %0d: count %d expected %d", CAPACITY, i, dut.last_idx, want_count);
        $finish;
      end
      if (want_valid && pop_data !== want_data) begin
        $display("CAPACITY=%0d cycle %0d: popped %h expected %h", CAPACITY, i, pop_data, want_data);
        $finish;
      end
      clk = 0;
    end
    $fclose(file);
    $display("PASS capacity=%0d cycles=%0d", CAPACITY, cycles);
    $finish;
  end
endmodule
