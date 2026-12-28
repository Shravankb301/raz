"""Replay synthetic PCM through the compiled Blood router. No audio input or playback."""
from hashlib import sha256
from pathlib import Path
import subprocess
import tempfile
import wave

TICK, DOWN, UP, FAULT, RESET = range(5)
FRAME = 320  # 10 ms at 16 kHz, signed 16-bit mono
ZERO = bytes(FRAME)
ROUTER = Path("router").resolve()


def route(events, blocks):
    assert len(events) == len(blocks) and all(len(b) == FRAME for b in blocks)
    return replay_pcm(b"".join(bytes([e]) + b for e, b in zip(events, blocks)), len(blocks))


def replay_pcm(records, size, *flags):
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        (work / "events.pcm").write_bytes(records)
        subprocess.run([ROUTER, *flags], cwd=work, check=True, stderr=subprocess.PIPE)

        def output(name):
            pcm = (work / name).read_bytes()
            assert len(pcm) == size * FRAME
            return [pcm[i:i+FRAME] for i in range(0, len(pcm), FRAME)]

        return output("room.pcm"), output("local.pcm")


def check_boundaries():
    # Every block has a distinct nonzero fingerprint. An oracle compares
    # exact bytes, so silence alone cannot pass a test for preserved speech.
    cases = []
    for held in (1, 12, 31, 32, 33, 100, 3000, 3001):
        for end in (UP, FAULT, DOWN, RESET, 255):
            for live in (False, True):
                cases.append((held, end, live))
    stream, want_room, want_local, source = [], [], [], []
    for held, end, live in cases:
        setup = [RESET, DOWN, UP] if live else [RESET]
        prefix = setup + [TICK] * 12
        events = prefix + [DOWN] + [TICK]*(held-1) + [end] + [TICK]*12
        start = len(prefix)
        blocks = [(i+1).to_bytes(2, 'little') * (FRAME//2) for i in range(len(events))]
        room = [ZERO]*len(events)
        local = [ZERO]*len(events)
        if live:
            room[len(setup)+4:start] = blocks[len(setup):start-4]
        if held < 32 and end == UP and not live:
            room[start+held+5:] = blocks[start+held+1:-4]
        if held > 32 or (held == 32 and end == UP):
            stop = start + min(held, 3000)
            local[start:stop] = blocks[start:stop]
        stream.extend(events)
        source.extend(blocks)
        want_room.extend(room)
        want_local.extend(local)
    room, local = route(stream, source)
    assert room == want_room and local == want_local
    print(f"PCM checks: {len(cases)} event traces, {len(stream):,} blocks, both outputs byte-exact")


def check_late_events():
    print("F5 lag (ms)    escaped to room (ms)    missing from local (ms)")
    for lag in (0, 1, 2, 3, 4, 5, 8, 12):
        events = [RESET, DOWN, UP] + [TICK]*20
        start = len(events)
        # The marker begins before the router receives key-down.
        events += [TICK]*lag + [DOWN] + [TICK]*(99-lag) + [UP] + [TICK]*10
        marker = bytes([93])*FRAME
        room, local = route(events, [ZERO]*start + [marker]*100 + [ZERO]*11)
        leaked = room.count(marker)
        lost = 100-local.count(marker)
        assert leaked == max(0, lag-4) and lost == lag
        print(f"{lag*10:>10} {leaked*10:>23} {lost*10:>26}")


def check_independence():
    # Reopen after every aside. A leaked tail in the next call is also a failure.
    # Compare entire streams, including delays and the reset boundary.
    events, tags = [], []
    for i in range(128):
        held = 32 + i
        events += [RESET, DOWN, UP] + [TICK]*16
        tags += ['other']*3 + ['public']*16
        events += [DOWN] + [TICK]*(held-1) + [UP, TICK, DOWN, UP] + [TICK]*16
        tags += ['private']*held + ['other']*4 + ['public']*16

    def replay(changed):
        samples = []
        for i, tag in enumerate(tags):
            key = f"{i}-{tag == changed}".encode()
            samples.append(sha256(key).digest()*10)
        return route(events, samples)

    room, local = replay('none')
    same_room, different_local = replay('private')
    different_room, same_local = replay('public')
    silent_room, silent_local = replay('other')
    assert room == same_room == silent_room and local == same_local == silent_local
    assert different_room != room and different_local != local
    assert sum(a != b for a, b in zip(local, different_local)) == tags.count('private')
    print("128 holds: changing private PCM left room bytes identical and vice versa")


def speech(text):
    with tempfile.TemporaryDirectory() as directory:
        wav = Path(directory) / "line.wav"
        # macOS may stall an offline renderer when other audio clients close.
        for attempt in range(2):
            raw = Path(directory) / f"line-{attempt}.aiff"
            try:
                subprocess.run(["say", "-v", "Samantha", "-r", "185", "-o", raw, text],
                               check=True, timeout=12)
                break
            except subprocess.TimeoutExpired:
                if attempt:
                    raise
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", raw, wav], check=True)
        with wave.open(str(wav), "rb") as f:
            assert f.getparams()[:3] == (1, 2, 16000)
            data = f.readframes(f.getnframes())
    data += bytes(-len(data) % FRAME)
    parts = [data[i:i+FRAME] for i in range(0, len(data), FRAME)]
    # Remove TTS lead-in so the first word begins at key-down.
    voiced = [i for i, block in enumerate(parts) if max(map(abs, memoryview(block).cast('h'))) > 150]
    return parts[voiced[0]:voiced[-1]+1]


def save(name, parts):
    with wave.open(name + ".wav", "wb") as f:
        f.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        f.writeframes(b"".join(parts))


def demo():
    first = speech("Let's ship it on Friday.")
    aside = speech("Remind me to check with Maya first.")
    last = speech("Any questions?")
    events, blocks = [], []

    def add(event, audio):
        events.extend([event]+[TICK]*(len(audio)-1))
        blocks.extend(audio)

    def tap():
        add(DOWN, [ZERO]*10)
        add(UP, [ZERO]*15)

    add(RESET, [ZERO]*5)
    tap()
    add(TICK, first + [ZERO]*24)
    start = len(blocks)
    add(DOWN, aside)
    add(UP, [ZERO]*20)
    tap()
    add(TICK, last + [ZERO]*30)
    room, local = route(events, blocks)
    expected = [ZERO]*len(blocks)
    expected[start:start+len(aside)] = aside
    assert local == expected
    public = blocks.copy()
    public[start:start+len(aside)] = [ZERO]*len(aside)
    assert room == [ZERO]*4 + public[:-4]
    # Keep the timing and replace the entire aside. Also check the room
    # against an independent expected track so an all-silent router fails.
    redacted, blank = route(events, public)
    assert redacted == room and not any(b != ZERO for b in blank)
    save("source", blocks)
    save("room", room)
    save("local", local)
    save("private-clip", local[start:start+len(aside)])
    print("Synthetic speech passed. Source, room and local are time-aligned. Room has 40 ms delay.")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Checks require Python assertions")
    check_boundaries()
    check_independence()
    check_late_events()
    demo()
