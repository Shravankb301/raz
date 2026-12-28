# RAZ Aside

For the selectable macOS microphone and the separate Core Audio receiver test, see [RAZ Virtual Mic](virtual/README.md). The experiments below run without publishing an audio device.

A Blood test harness for the shared room gate and a separate timing experiment. Test it with synthetic speech. The app, hardware controls, and OS audio routing stay unchanged.

## Listen and reproduce

From the repository root on Apple Silicon macOS, use the same Blood 0.0.25 installation as RAZ (run `make setup` once if needed). Then run

```sh
./experiments/aside/run.sh
```

The script checks, lints, tests and compiles the isolated package. It uses the existing test dependency cache or fetches the pinned Blood verify package. Python 3, macOS say with Samantha, and afconvert produce speech fixtures. The runner writes the following files under `.build/aside/`.

| File | Contents |
| --- | --- |
| source.wav | All three sentences from one synthetic speaker |
| room.wav | Opening and closing sentences with silence in between |
| local.wav | Only the middle sentence, aligned to source time |
| private-clip.wav | Middle sentence extracted from the local output for quick playback |

Only the harness reads and writes files. It uses synthetic data and retains the WAVs for comparison. The stream processor holds a 10,240-byte queue, processes one 10 ms block at a time and uses caller-supplied output buffers. Real-time performance, scheduler behavior, and secure memory erasure have not been established.

## What the key does

This experiment assumes an active, already authorized source. This would change RAZ's current capture-on-hold privacy model and must be a separate opt-in mode. A tap buffers mic data briefly even when no speech is ultimately delivered to dictation.

- Start locked. A trusted reset enters muted. Tap from muted to open the room.
- Delay the room by four blocks. On key-down, stop its output immediately and discard its queue. This clips the preceding 40 ms, including any public speech in it.
- Collect prospective speech from key-down. A release before 320 ms discards it and toggles room state. A hold releases the first 320 ms to the local sink in a batch, then streams new blocks. First words are retained when the key event arrives on time. They become available only after the hold threshold.
- Releasing a hold leaves the room muted until a fresh tap. Unexpected edges, reported faults and a missing release past the 30 s limit lock the gate. Faults cannot recall data already emitted. Timeout assumes continuing callbacks. A failed route must be reported to the gate before its next audio block.

## Test contract

The command-line adapter in main.blood uses the working directory. Input `events.pcm` consists of 321-byte records. Each contains one event byte followed by 160 mono signed 16-bit little-endian samples at 16 kHz. The event precedes its block. Tick is 0, down is 1, up is 2, fault is 3, reset is 4. Unknown values become faults. Outputs `room.pcm` and `local.pcm` contain 320 bytes per record, without event bytes. The harness places local batches back at their original timestamps. The room delay is preserved. The one-block API in app/virtual_stream.blood never rewrites earlier output.

- Blood verify explores 6,007 reachable states and 30,035 edges of the joint gate and reference monitor. A negative control deliberately emits room data on key-down and must violate the invariant. These checks concern the finite control model only.
- 80 concrete traces compare both destinations byte for byte against expected blocks over hold lengths, invalid events, release, reset and route loss.
- 128 variable-length holds test isolation. Vary private data, public data and discarded data independently, including across reopening. The opposite destination must stay identical for the same event schedule.
- The late-key test preloads a nonzero marker before key-down. At 40 ms of lag, 0 ms reaches the room and 40 ms is missing locally. At 50 ms, 10 ms escapes and 50 ms is missing locally. This is a measured failure boundary in a block simulation, not a bound on OS latency.

## Hardware validation required

The experiment has no virtual device, call integration, speech recognizer or live hotkey. A future [Core Audio virtual device](https://developer.apple.com/documentation/coreaudio/creating-an-audio-server-driver-plug-in) must produce silence on loss of its writer and reject stale generations. A meeting or recorder that uses the physical input directly bypasses this gate. Do not claim system-wide privacy.

For an end-to-end test, feed a known synthetic marker into the source, record at an independent receiver, and verify that the public control markers arrive and the private marker does not. Repeat with hardware changes, app crashes, sleep, event jitter, clock drift, route bypass and late key-down. Measure latency at both endpoints. Withhold the ready indication on ambiguous routes. A publication claim requires those results.

## Delayed-control experiment

The same run script compares the original and `--timed` adapters. These are simulations of different controller designs, not measurements of third-party products. The physical keyboard, Carbon handler, virtual driver and network are outside both adapters.

**Listen to the failure.** Open `.build/aside/stall-original.wav` and `stall-timed.wav`. Both use the same synthetic source and a controller that stalls for 320 ms starting on the private key press. The original adapter continues to see ordinary ticks while waiting for the edge. The timed adapter receives no controls during the stall. Its private result is `stall-local.wav`. The generated `comparison.csv` covers 132 combinations of press timing and delivery delay.

### Timing contract

An independent producer must be able to accurately label the key state for every 10 ms source frame. It must withhold decisions when it falls behind. This is a stronger assumption than the existing global hotkey. A timer sending guessed ticks cannot establish this property. Already submitted audio cannot be withdrawn.

Each record contains a 320-byte PCM block, one byte giving the number of arrivals (0–33), and that many pairs of a little-endian unsigned 32-bit source index and one event byte as above. A session begins at index zero with a reset. Subsequent labels must be in order without gaps. The renderer accepts only controls that have arrived before its current output step. Each room slot starts silent and is consumed exactly once, four frames after capture. An observed press discards pending room audio. A delayed decision can fill the local batch but never a past room slot. Control loss beyond the 33-slot queue, a bad sequence, reset midstream or reported fault terminates the session until a new invocation. A tap and hold still share the original 320 ms gesture threshold. The timed adapter additionally retains up to 33 raw blocks while decisions are outstanding, including sound captured while the room is muted. This buffering requires a separate opt-in design before any microphone integration.

The finite-state proof covers the common gesture policy. The timed queue and PCM copying have concrete tests, not a formal proof. The model includes one key transition per block, exact alignment to the block clock and no sample-rate drift. Output files are aligned for comparison, so local playback alone cannot establish delivery latency.

### What can still go wrong

- A correct F5 label delayed by 120 ms with intervening decisions withheld produced silence for the private marker in the room. If the source sends 120 ms of incorrect normal ticks while the physical F5 edge is waiting, **80 ms of that marker still escapes**. The negative control in challenge.py checks this failure. Speaking before pressing the key also risks exposure.
- A stalled controller can discard public speech. The seeded adversarial jitter trace intentionally includes frequent 10–320 ms stalls and counts how much audio survives. At most four blocks immediately before each key press are also deliberately cut.
- scheduler.c measures two actual dispatch queues with 500 synthetic submissions and four 180 ms main-queue stalls. Only this test executable stalls. replay.py replays these completion timestamps against a nominal 10 ms clock. It excludes the deliberate pre-press cut from the eligible public count. Values vary with machine load. See `.build/aside/scheduler.csv`. This tests scheduling isolation only. A worker that depends on the application's main queue for its inputs will inherit its delays.
- The next validation needs an independently observed physical key and audio clock, real route changes, a separate receiver, and an explicit warning or disabled state when source order cannot be established. Do not ship a privacy assurance from these tests.
