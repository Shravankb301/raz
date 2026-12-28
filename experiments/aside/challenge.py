"""Controlled comparison of event delivery delays with real and marker PCM."""
import csv
import random
import struct
import subprocess

from demo import DOWN, FAULT, FRAME, RESET, TICK, UP, ZERO, replay_pcm, route, save, speech


def timed(blocks, arrivals):
    assert len(blocks) == len(arrivals)
    data = bytearray()
    for pcm, packets in zip(blocks, arrivals):
        assert len(pcm) == FRAME
        data += pcm
        data.append(len(packets))
        for seq, event in packets:
            data += struct.pack("<IB", seq, event)
    return replay_pcm(data, len(blocks), "--timed")


def schedule(events, start, hold):
    # Simulate a stopped controller, then catch up in source order. The
    # audio clock never pauses. A 330 ms outage overflows before recovery.
    result = [[] for _ in events]
    for i, e in enumerate(events):
        if hold >= 33 and i >= start:
            continue
        due = max(i, start + hold) if i >= start else i
        result[due].append((i, e))
    return result


def trial(first, private, last, lag, early=0):
    n = len(private)
    assert n >= lag+early+32
    source = [ZERO]*3 + first + private + [ZERO]*3 + last + [ZERO]*4
    start = len(first)+3
    end = start+n
    down = start+early
    events = [TICK]*len(source)
    events[:3] = [RESET, DOWN, UP]
    events[down] = DOWN
    events[end:end+3] = [UP, DOWN, UP]
    old = events.copy()
    old[down] = TICK
    old[down+lag] = DOWN
    baseline = route(old, source)
    current = timed(source, schedule(events, down, lag))
    begin = start+4
    stats = []
    for (room, local), lost, leaked in (
        (baseline, early+lag, max(0, early+lag-4)),
        (current, early, min(early, max(0, early+lag-4))),
    ):
        # Public markers on both sides rule out a trivial always-silent gate.
        assert room[7:begin-4] == first[:-4]
        assert room[end+7:] == last
        assert room[begin:begin+n] == private[:leaked]+[ZERO]*(n-leaked)
        assert local == [ZERO]*(start+lost) + private[lost:] + [ZERO]*(len(source)-end)
        stats.extend([leaked*10, lost*10])
    return stats, baseline, current


def sweep():
    block = lambda i: i.to_bytes(2, "little")*(FRAME//2)
    signals = ([block(i) for i in range(1, 21)],
               [block(i) for i in range(21, 121)],
               [block(i) for i in range(121, 141)])
    with open("comparison.csv", "w", newline="") as output:
        writer = csv.writer(output)
        writer.writerow(["speech_before_press_ms", "control_stall_ms", "original_leak_ms",
                         "original_local_loss_ms", "timed_leak_ms", "timed_local_loss_ms"])
        for early in (0, 2, 5, 12):
            for lag in range(33):
                values, _, _ = trial(*signals, lag, early)
                writer.writerow([early*10, lag*10, *values])
                if (early, lag) in [(0, 0), (0, 5), (0, 12), (0, 32), (5, 0), (5, 12)]:
                    print(f"Speech {early*10} ms early, stall {lag*10} ms | room leak "
                          f"{values[0]} -> {values[2]} ms | local loss {values[1]} -> {values[3]} ms")
    print("132 timing combinations passed including early speech counterexamples")


def jitter():
    # Independent expected outputs for repeated, randomly positioned stalls.
    rng = random.Random(419)
    events = [RESET]
    public, private = [], []
    for _ in range(300):
        events.extend([DOWN, UP])
        begin = len(events)
        events.extend([TICK]*rng.randrange(20, 70))
        public.extend(range(begin, len(events)))
        begin = len(events)
        events.extend([DOWN]+[TICK]*rng.randrange(31, 120))
        private.extend(range(begin, len(events)))
        events.extend([UP, TICK, TICK])
    events.extend([TICK]*40)
    frames = [rng.getrandbits(32).to_bytes(4, "little")*(FRAME//4) for _ in events]
    arrivals = [[] for _ in events]
    due = []
    ready = 0
    for i, event in enumerate(events):
        if i >= ready and i+33 < len(events) and rng.random() < 0.065:
            ready = i+rng.randrange(1, 33)
        due.append(max(i, ready))
        arrivals[due[-1]].append((i, event))
    room, local = timed(frames, arrivals)
    wanted = [ZERO]*len(events)
    for i in private:
        wanted[i] = frames[i]
    assert local == wanted
    expected = [ZERO]*len(events)
    for i in public:
        if due[i] <= i+4 and not any(events[j] == DOWN and due[j] <= i+4 for j in range(i+1, i+5)):
            expected[i+4] = frames[i]
    assert room == expected
    print(f"300 jittered holds, {len(private)} private blocks preserved. "
          f"Public blocks delivered {sum(x != ZERO for x in room)}/{len(public)} under stress.")


def faults():
    events = [RESET, DOWN, UP]+[TICK]*125
    frames = [bytes([i+1])*FRAME for i in range(len(events))]
    for invalid in [(18, TICK), (20, TICK), (19, FAULT), (19, RESET), (19, UP), (19, 255)]:
        arrivals = schedule(events, 0, 0)
        arrivals[19] = [invalid]
        arrivals[22:25] = [[(22, RESET)], [(23, DOWN)], [(24, UP)]]
        room, local = timed(frames, arrivals)
        assert room[7:19] == frames[3:15] and room[19:] == [ZERO]*109
        assert local == [ZERO]*len(frames)
    lost = schedule(events, 19, 33)
    lost[53] = [(19, TICK)]
    room, local = timed(frames, lost)
    assert room[7:23] == frames[3:19] and room[23:] == [ZERO]*105 and not any(b != ZERO for b in local)
    for invalid in (ZERO, ZERO+b'\x01', ZERO+b'\x22'+bytes(34*5)):
        try:
            replay_pcm(invalid, 1, "--timed")
        except subprocess.CalledProcessError as e:
            assert e.returncode == 1 and b"Invalid timed frame format" in e.stderr
        else:
            raise AssertionError("malformed trace accepted")
    print("Fault, protocol, overrun and malformed input cases passed")


def incorrect_source():
    # Negative control. If the producer issues ordinary ticks while the
    # physical edge is stuck upstream, all sequence numbers still match.
    frames = [ZERO]*20 + [bytes([54])*FRAME]*100 + [ZERO]*10
    observed = [RESET, DOWN, UP] + [TICK]*29 + [DOWN] + [TICK]*87 + [UP] + [TICK]*9
    room, _ = timed(frames, schedule(observed, 0, 0))
    leaked = sum(b != ZERO for b in room)*10
    assert leaked == 80
    print(f"Negative control: incorrect ticks for 120 ms before F5 receipt leak {leaked} ms")


def listen():
    first = speech("Friday works for me.") + [ZERO]*20
    aside = speech("Stop. Remind me to check with Maya first.")
    last = [ZERO]*15 + speech("Any questions?")
    _, old, new = trial(first, aside, last, 32)
    save("stall-original", old[0])
    save("stall-timed", new[0])
    save("stall-local", new[1][len(first)+3:len(first)+3+len(aside)])


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Checks require Python assertions")
    sweep()
    jitter()
    faults()
    incorrect_source()
    listen()
