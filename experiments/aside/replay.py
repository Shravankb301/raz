"""Replay measured macOS dispatch times into both inputs of the timed model."""
from bisect import bisect_left
import csv
from pathlib import Path
import subprocess

from challenge import timed
from demo import TICK, RESET, DOWN, UP, ZERO, FRAME


def main():
    clocks = subprocess.check_output(["./scheduler"], timeout=20, text=True)
    rows = list(csv.reader(clocks.splitlines()))
    assert len(rows) == 500
    Path("scheduler.csv").write_text("sent_ns,main_ns,worker_ns\n" + clocks)
    sent, main_ns, worker_ns = zip(*(map(int, row) for row in rows))
    # Deadline simulation uses nominal 10 ms capture intervals and the
    # measured completion times, rounded up to the next clock boundary.
    boundaries = [i*10_000_000 for i in range(len(rows)+50)]
    events = [TICK]*len(rows)
    events[:3] = [RESET, DOWN, UP]
    for start in (140, 385):
        events[start] = DOWN
        events[start+60:start+63] = [UP, DOWN, UP]
    frames = [(i+1).to_bytes(2, "little")*(FRAME//2) for i in range(len(events))]
    silence = [ZERO]*50
    expected_private = [ZERO]*len(boundaries)
    for start in (140, 385):
        expected_private[start:start+60] = frames[start:start+60]
    # Exclude the four blocks intentionally cut just before each press.
    public = [*range(3, 136), *range(203, 381), *range(448, 500)]
    print("Queue experiment: four 180 ms main-queue stalls, 500 synthetic ticks")
    for label, clock in [("main", main_ns), ("worker", worker_ns)]:
        packets = [[] for _ in boundaries]
        for i, ready in enumerate(clock):
            slot = max(i, bisect_left(boundaries, ready))
            if slot < len(packets) and len(packets[slot]) < 33:
                packets[slot].append((i, events[i]))
        room, local = timed(frames+silence, packets)
        # Every emitted nonzero block must match an authorized source exactly.
        for i, pcm in enumerate(room):
            if pcm != ZERO:
                assert i >= 4 and i-4 < len(frames) and frames[i-4] == pcm
                assert expected_private[i-4] == ZERO and events[i-4] == TICK
        assert all(b == ZERO or b == expected_private[i] for i, b in enumerate(local))
        public_ok = sum(room[i+4] == frames[i] for i in public)
        local_ok = sum(b != ZERO for b in local)
        peak = max(r-s for r, s in zip(clock, sent))/1e6
        print(f"{label}: peak dispatch {peak:.2f} ms, public {public_ok}/{len(public)}, "
              f"private {local_ok}/120, private blocks to room 0")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Checks require Python assertions")
    main()
