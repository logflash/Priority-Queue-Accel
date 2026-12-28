//========================================================================
// Pipelined max-heap priority queue
//========================================================================

`ifndef RISCV_HEAPQ_V
`define RISCV_HEAPQ_V

module riscv_HeapQueue #( parameter CAPACITY = 512 )
(
  input             clk,
  input             reset,

  input  [31:0]     hpush_msg,
  input             hpushreq_val,
  output wire       hpushreq_rdy,

  output reg [31:0] hpop_out,
  input             hpopreq_val,
  output wire       hpopreq_rdy
);

  reg [31:0] heap_arr [CAPACITY-1:0];
  wire [31:0] next_heap_arr [CAPACITY-1:0];
  localparam HALF = CAPACITY >> 1;

  reg [31:0] last_idx;
  reg [31:0] last_push;
  reg [31:0] last_pop;

  wire [31:0] top = heap_arr[1];
  wire [31:0] last = heap_arr[last_idx];

  assign hpushreq_rdy = (last_pop >= CAPACITY) && (last_push <= (last_idx >> 1));
  wire hpush_en = (hpushreq_rdy && hpushreq_val);

  assign hpopreq_rdy  = (last_push <= 32'd1) && (last_pop >= 32'd2);
  wire hpop_en = (hpopreq_rdy && hpopreq_val);

  wire [CAPACITY-1:0] push_en;
  wire [CAPACITY-1:0] clear_en;
  wire [CAPACITY-1:0] should_rise;
  wire [CAPACITY-1:0] should_fall;
  wire [CAPACITY-1:0] fall_right;

  always @(posedge clk) begin

    if (reset) begin
      last_idx  <= 32'b0;
      last_push <= 32'b0;
      last_pop  <= CAPACITY;
    end else if (hpush_en) begin
      last_idx  <= last_idx + 32'b1;
      last_push <= last_idx + 32'b1;
    end else if (hpop_en) begin
      last_idx  <= last_idx - 32'b1;
      last_pop  <= 32'b1;
      hpop_out  <= top;
    end else begin // Neither operation
      hpop_out  <= 32'bx;
      last_push <= (last_push >> 1);
      last_pop  <= ((last_pop << 1) < CAPACITY) ? (last_pop << 1) : (CAPACITY);
    end

  end

  // Loop over all registers of the heap
  genvar i;
  generate
    for (i = 0; i < CAPACITY; i = i + 1) begin : cell_update

      // Determine whether this cell should be pushed to
      assign push_en[i] = (i == last_idx + 32'd1) && (hpush_en);

      // Determine whether this cell should be cleared (due to a pop)
      assign clear_en[i] = reset || ((i == last_idx) && (hpop_en));

      // A sibling that is moving to the root cannot win this comparison.
      wire sibling_removed = clear_en[i^1];
      assign should_rise[i] = (i > 1)
                            && (heap_arr[i] > heap_arr[i>>1])
                            && (sibling_removed || (heap_arr[i] > heap_arr[i^1])
                                || ((heap_arr[i] == heap_arr[i^1]) && ((i & 1) != 0)))
                            && !clear_en[i];

      // Only internal nodes have child indices within the array.
      wire [31:0] lower_value;
      if (i < HALF) begin : parent
        assign should_fall[i] = should_rise[i<<1] || should_rise[i<<1|1];
        assign fall_right[i] = !should_fall[i] ? 1'bx : !should_rise[i<<1];
        assign lower_value = fall_right[i] ? heap_arr[i<<1|1] : heap_arr[i<<1];
      end else begin : leaf
        assign should_fall[i] = 1'b0;
        assign fall_right[i] = 1'bx;
        assign lower_value = 32'bx;
      end

      assign next_heap_arr[i] = clear_en[i] ? 32'b0
                              : (hpop_en && i == 1) ? last
                              : push_en[i] ? hpush_msg
                              : should_rise[i] ? heap_arr[i>>1]
                              : should_fall[i] ? lower_value
                              : heap_arr[i];

      // Update the value for this cell on each clock edge
      always @(posedge clk) begin
        heap_arr[i] <= next_heap_arr[i];
      end
    end
  endgenerate

endmodule

`endif
