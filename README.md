# Priority Queue Accelerator

A pipelined hardware priority queue in Verilog. We designed the accelerator
for a RISC-V processor and extracted the heap so it can run independently.

The queue accepts consecutive pushes or consecutive pops **every two clock
cycles**. An individual value can still take several cycles to reach its
destination. The throughput gain comes from letting different levels of the
heap rebalance in parallel.

## Architecture

[HeapQueue.v](src/HeapQueue.v) implements a binary max-heap of unsigned
32-bit registers. Each parent has its own comparison logic. The larger
child swaps with its parent if it outranks it. Ties between children go
to the right.

A push writes the next free leaf. A pop returns the root and moves the
last leaf to the root. That departing leaf is excluded from the sibling
comparison so it cannot block a swap elsewhere in the same cycle.

The controller tracks how far the latest push could have risen and how
far the latest pop could have propagated down. Changing direction can
stall the next request while earlier operations finish.

## Timing

Consider a nine-level heap with four free slots. Each incoming value
sets a new maximum, so it needs one write and eight swaps.

| Push | Start cycle | Reaches root |
| --- | ---: | ---: |
| 87 | 1 | 9 |
| 96 | 3 | 11 |
| 97 | 5 | 13 |
| 98 | 7 | 15 |

The fourth value reaches the root in cycle 15. Waiting for each push
to finish would take 36 cycles. These are cycle counts for this workload.
Wall-clock performance also depends on the clock frequency.

### Changing direction

For an operation accepted at rising edge `t`, these are the earliest
edges for the next transfer, assuming no intervening operations or reset.

| Sequence | Earliest next transfer | Example |
| --- | --- | --- |
| Push → push or pop → pop | `t + 2` | Two cycles apart |
| Push → pop | `t + floor(log2(n)) + 1` | Nine cycles later for 511 entries |
| Pop → push | `t + log2(CAPACITY) + 1` | Ten cycles later at the default capacity |

Here `n` is the number of entries immediately after the push. The controller
reserves time for the entire path even if a value stops moving earlier.
The table assumes there is room to push or a value to pop.

## Interface

Instantiate `riscv_HeapQueue` with a power-of-two `CAPACITY` of at least 4.
Index 0 is reserved, so the default of 512 provides 511 slots.

| Signal | Direction | Purpose |
| --- | --- | --- |
| `clk` | Input | Rising-edge clock |
| `reset` | Input | Active-high synchronous reset |
| `hpush_msg[31:0]` | Input | Value to insert |
| `hpushreq_val`, `hpopreq_val` | Input | Request a push or a pop |
| `hpushreq_rdy`, `hpopreq_rdy` | Output | Pipeline can accept that operation |
| `hpop_out[31:0]` | Output | Maximum immediately after an accepted pop edge |

Assert reset for at least one rising edge before use. Issue one request
at a time and hold it stable until valid and ready are both high at a
rising edge. Sample the pop result in the cycle following that edge.

**The caller tracks occupancy.** Ready signals indicate timing only.
Never push to a full queue, pop from an empty queue, or assert both
requests together.

### Integration example

[QueueAdapter.v](examples/QueueAdapter.v) connects the heap to one command
channel. It tracks occupancy on accepted transfers, blocks empty pops and
full pushes, and registers a valid bit alongside each pop result.

```verilog
QueueAdapter #(.CAPACITY(32)) queue (
  .clk(clk), .reset(reset),
  .cmd_valid(valid), .cmd_pop(pop), .cmd_data(value),
  .cmd_ready(ready),
  .result_valid(result_valid), .result_data(maximum)
);
```

Set `pop` low to push or high to pop. Hold the command stable through a
rising edge with `valid && ready`. Consume `maximum` whenever `result_valid`
is high. There is no output backpressure.

A push held against a full queue would prevent the pop needed to free
space. Likewise, a pop held against an empty queue would block a push.
Select the operation and check `ready` before issuing a command that could
be blocked by occupancy. The adapter computes `ready` even with `valid` low.

## Tests

Run from the project root with Python 3.9+ and Icarus Verilog
(`iverilog` and `vvp` on PATH).

```sh
python tests/test.py
```

Expect `PASS adapter` followed by five `PASS` lines for `CAPACITY` values
4, 8, 16, 32, and 512. The last simulation is the slowest. The runner
reports the capacity, seed, and failing cycle for heap comparison errors.
[GitHub Actions](.github/workflows/test.yml) runs the suite on pushes and
pull requests.

[The driver](tests/test.py) generates deterministic requests and uses
Python's `heapq` as an independent reference. [The Verilog testbench](tests/HeapQueue.t.v)
checks readiness before each clock edge, occupancy afterward, and every
returned maximum. It exercises five heap sizes, including the 511-slot
design, with bursts, direction changes, equal keys, unsigned extremes,
resets, and randomized traffic. No processor or course libraries are required.

## Authors

[@logflash](https://github.com/logflash) and [@Jack2bs](https://github.com/jack2bs)
designed and implemented the original accelerator for a computer architecture
course at Princeton University.

Released under the [MIT License](LICENSE).
