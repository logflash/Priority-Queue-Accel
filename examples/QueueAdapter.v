// One command channel prevents simultaneous push and pop requests.
// Consume result_data whenever result_valid is high. There is no result stall.
module QueueAdapter #(parameter CAPACITY = 512) (
  input wire clk,
  input wire reset,
  input wire cmd_valid,
  input wire cmd_pop,
  input wire [31:0] cmd_data,
  output wire cmd_ready,
  output reg result_valid,
  output wire [31:0] result_data
);
  reg [31:0] count;
  wire push_ready, pop_ready;
  wire can_push = !reset && count < CAPACITY - 1;
  wire can_pop = !reset && count != 0;
  assign cmd_ready = cmd_pop ? can_pop && pop_ready : can_push && push_ready;

  wire accepted = cmd_valid && cmd_ready;
  always @(posedge clk) begin
    if (reset) begin
      count <= 32'd0;
      result_valid <= 1'b0;
    end else begin
      result_valid <= accepted && cmd_pop;
      if (accepted)
        count <= cmd_pop ? count - 32'd1 : count + 32'd1;
    end
  end

  riscv_HeapQueue #(.CAPACITY(CAPACITY)) queue (
    .clk(clk), .reset(reset),
    .hpush_msg(cmd_data),
    .hpushreq_val(cmd_valid && !cmd_pop && can_push),
    .hpushreq_rdy(push_ready),
    .hpopreq_val(cmd_valid && cmd_pop && can_pop),
    .hpopreq_rdy(pop_ready),
    .hpop_out(result_data)
  );
endmodule
