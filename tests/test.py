"""Run with Python 3 and Icarus Verilog (iverilog and vvp on PATH)."""
import heapq
import random
import shutil
import subprocess
import tempfile
from pathlib import Path

SEED = 475
TESTS = Path(__file__).resolve().parent
RTL = TESTS.parent / 'src' / 'HeapQueue.v'


def vectors(levels, rounds):
    capacity = (1 << levels) - 1
    mask = 0xffffffff
    rng = random.Random(SEED)
    heap = []
    next_push = next_pop = clock = 0
    rows = []

    def tick(push=None, pop=False, reset=False):
        nonlocal next_push, next_pop, clock
        # The original ready outputs only encode pipeline hazards.
        # Occupancy and exclusive dispatch are the caller's responsibility.
        assert push is None or (not pop and len(heap) < capacity)
        assert not pop or heap
        pop_ready = clock >= next_pop
        push_ready = clock >= next_push
        take_pop = pop_ready and pop
        take_push = push_ready and push is not None
        value = (push or 0) & mask
        result = 0
        if reset:
            heap.clear()
            next_push = next_pop = 0
        elif take_pop:
            result = -heapq.heappop(heap)
            next_pop = clock + 2
            next_push = clock + levels + 1
        elif take_push:
            heapq.heappush(heap, -value)
            next_push = clock + 2
            next_pop = clock + len(heap).bit_length()

        row = (reset, push is not None, value, pop, push_ready, pop_ready,
               take_pop, result, len(heap))
        rows.append(" ".join(format(int(x), "x") for x in row))
        clock += 1
        return take_push or take_pop

    def send(push=None, pop=False):
        for _ in range(levels + 2):
            if tick(push, pop):
                return
        raise AssertionError("invalid stimulus")

    def drain():
        while heap:
            send(pop=True)
        for _ in range(levels + 2):
            tick()

    tick(reset=True)
    tick()
    if capacity >= 7:
        for x in (1, 2, 3, 6, 7, 4, 5):
            send(x)
        drain()

    # Regression for a departing sibling masking a valid swap. The
    # tenth consecutive pop must return 12 before 11.
    if capacity == 31:
        for x in (21, 20, 14, 19, 17, 13, 6, 8, 18, 16, 9, 7, 10, 2, 4, 5, 3, 12, 15, 1, 11):
            send(x)
        drain()

    # Fill the queue. Check the initiation interval and
    # the latency of the last maximum before immediately requesting a pop.
    start = clock
    for i in range(capacity):
        if levels >= 4:
            # The last four leaves reproduce the README timing example.
            send(i % 81 if i < capacity - 4 else (87, 96, 97, 98)[i - capacity + 4])
            if i == capacity - 4:
                burst = clock - 1  # acceptance edge of the first push
        else:
            send(i)
    assert clock - start == 2 * capacity - 1
    for _ in range(max(2, levels) - 1):
        tick()
    if levels >= 4:
        assert clock - burst == levels + 6
    start = clock
    for _ in range(capacity):
        send(pop=True)
    assert clock - start == 2 * capacity - 1
    drain()

    for x in (0, mask, mask, mask >> 1, 0, 1, 1)[:capacity]:
        send(x)
    drain()
    send(0)
    if capacity >= 3:
        send(mask)
        send(1)
    tick(reset=True)
    send(mask)
    send(pop=True)
    tick(reset=True)

    # Hold each legal request through backpressure. Mix in idle cycles,
    # repeated keys, resets, and bursts of each kind.
    for _ in range(rounds):
        op = rng.randrange(32)
        if op == 0:
            tick(reset=True)
        elif op < 4:
            tick()
        else:
            for _ in range(rng.randint(1, 6)):
                if len(heap) == capacity or (heap and op < 19):
                    send(pop=True)
                else:
                    send(rng.getrandbits(32 if op % 2 else 2))
    drain()
    return rows


def simulate(top, sources, label, rows=None, capacity=None):
    with tempfile.TemporaryDirectory() as tmp:
        compile_cmd = ["iverilog", "-g2001", "-Wall", "-s", top, "-o", "sim"]
        run_cmd = ["vvp", "sim"]
        if rows is not None:
            Path(tmp, "vectors.txt").write_text("\n".join(rows) + "\n", encoding="ascii")
            compile_cmd.append(f"-Ptb.CAPACITY={capacity}")
            run_cmd.append(f"+cycles={len(rows)}")

        subprocess.run([*compile_cmd, str(RTL), *map(str, sources)], cwd=tmp, check=True)
        result = subprocess.run(run_cmd, cwd=tmp, check=True,
                                stdout=subprocess.PIPE, text=True)
        # Verilog-2001 $finish also exits successfully on a failed comparison.
        if f"PASS {label}" not in result.stdout.splitlines():
            raise SystemExit(f"FAIL {label}\n{result.stdout.strip()}")
        print(f"PASS {label}", flush=True)


if __name__ == "__main__":
    for tool in ("iverilog", "vvp"):
        if not shutil.which(tool):
            raise SystemExit(f"Missing {tool}. Install Icarus Verilog and add it to PATH.")

    simulate("adapter_tb", [TESTS.parent / "examples" / "QueueAdapter.v",
                            TESTS / "QueueAdapter.t.v"], "adapter")
    for levels, rounds in [(2, 500), (3, 500), (4, 2500), (5, 2500), (9, 400)]:
        capacity = 1 << levels
        print(f"Running CAPACITY={capacity}, slots={capacity - 1}, seed={SEED}", flush=True)
        rows = vectors(levels, rounds)
        simulate("tb", [TESTS / "HeapQueue.t.v"],
                 f"capacity={capacity} cycles={len(rows)}", rows, capacity)
