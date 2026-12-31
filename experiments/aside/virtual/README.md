# RAZ Virtual Microphone

Virtual Mic is part of the main RAZ app. See [call setup](../../../docs/GUIDE.md#virtual-mic). It publishes a mono Core Audio input using a [process tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) limited to RAZ's own output. RAZ requests muted playback of that process and leaves the system default input alone.

## Run the call checks

Run away from calls and recordings. These checks publish a public input carrying synthesized speech. Neither opens a physical mic, registers a global key, or requests speech recognition. Use Apple Silicon macOS 15+, Command Line Tools and the project's Blood installation. Python 3.9 was used for the WebRTC environment.

```sh
make setup  # only if the project compiler is missing
make virtual-test
python3 -m venv .build/rtc
.build/rtc/bin/pip install -r experiments/aside/virtual/requirements.txt
make virtual-call
RAZ_LOW_LATENCY=1 make virtual-call
make latency
```

The tests run the main RAZ binary in a verification bundle. Set `RAZ_TEST_BIN=dist/RAZ.app/Contents/MacOS/RAZ` to exercise an existing build instead. The fixture substitutes 16 kHz synthetic speech for physical capture and verifies committed local audio before recognition. In-process Carbon events drive the normal key parser, Blood controller, notch and room gate. A separate Core Audio client selects the public device strictly by UID and checks AVFoundation discovery.

The call uses two live WebRTC peers on loopback with Opus in both directions, no external signaling and no STUN servers. The caller streams the independent reader's 48 kHz samples as they arrive. The other participant sends a return tone. Assertions check connection state, decoded return signal, packets, both public voice envelopes, silence over the local interval, bit-exact local PCM, visible notch titles, device removal and unchanged default input. Only synthetic test signals are written under `.build/virtual/` as source, local, receiver and far-end WAVs.

## Measure latency

[Read the RAZ 5.2 and 5.3 comparison](latency.md)

Run `make latency` after creating the WebRTC environment. The command runs three calls in each mode and writes raw milliseconds to `.build/virtual/default.json` and `.build/virtual/low-latency.json`. Each call sends 48 short tone bursts separated by silence. Both sinks must receive all bursts. The private test signal has to be silent at both sinks and match the local input byte for byte.

The worker, independent Core Audio reader and WebRTC client all use the Mac's monotonic raw clock. Timing starts at submission of each synthetic 10 ms block with a pulse. The first stop is the callback containing its onset at the virtual input. The second is the arrival of the corresponding decoded Opus frame at the other peer. The call measurement includes the test reader's file handoff, packetization and jitter buffer. Neither measurement includes physical input capture, speaker playback or an internet connection. Key timing measures synthetic event dispatch to the updated notch view, excluding keyboard scanning and display refresh. The fixture delivers each key immediately before an audio block. A real key can arrive anywhere in that block.

RAZ requests a shorter render cycle for its output client. At 44.1 or 48 kHz it requests 32 frames in either mode. Higher rates scale the request. The device can decline. RAZ keeps an already shorter buffer, and restores its prior setting at teardown if the request still matches. Shorter cycles increase CPU wakeups. The status view responds to state changes directly and skips its usual entrance fade during a call.

## Compare virtual devices

[Read the tests on this Mac](head-to-head.md)

Use the WebRTC environment above. Quit calls and audio recording software. Stop Virtual Mic. Use an idle BlackHole 2ch and a new Loopback device named `RAZ Test Pass-Thru` with exactly two channels, Pass-Thru as its only source, and no monitors. Both must run at 48 kHz and neither may be a system default. Check the Loopback wiring and confirm no other apps are sending audio to either driver. A device name cannot validate its sources. The test temporarily reads these public devices and streams their output to the other local peer. Disable the temporary Loopback device afterwards.

```sh
Tools/bench-build
.build/rtc/bin/python -B experiments/aside/virtual/compare.py
make virtual-listeners
```

The first command creates a separate synthetic-only publisher. Production builds omit the competitor routing code. The comparison rotates the route order and measures three calls per route and mode. Direct mode omits the 40 ms hold for synthetic data. Protected mode applies the identical RAZ gate before each transport. Results go to `.build/virtual/comparison/`. The last command repeatedly installs and removes read-only Core Audio listeners while exercising the regular verification build with a 30 ms private tone immediately before the key press. The tone must be absent on both public sinks, and the local track must match only the held interval.

## RAZ Direct

See the [5.5 comparison](direct.md) and [receiver SDK](../../../SDK/README.md). Use the same WebRTC environment and dedicated devices described above. The Direct-only tests require neither competitor. Never run public device tests during a call.

```sh
make direct-test
Tools/bench-build
.build/rtc/bin/python -B experiments/aside/virtual/compare.py --runs 4 --mode protected --include-link --out .build/virtual/with-link
RAZ_READER_FRAMES=32 .build/rtc/bin/python -B experiments/aside/virtual/compare.py --runs 1 --mode protected --out .build/virtual/short
```

In the CSV, `raz-link` denotes protected RAZ Direct. The historical `direct` mode in the three-driver benchmark means no privacy delay. The SDK receiver only runs in protected mode. The synthetic fixture connects to a temporary directory separate from real receiver sessions and never requests physical capture.

## Boundaries

- The app processes mono PCM in 10 ms blocks. The default gate holds four blocks and checks that 40 ms have elapsed since each block entered the worker before Core Audio can receive it. A delayed input callback can extend that time. Low latency removes that window for one session, so even a short delay before RAZ receives the press can let audio through. A press suppresses queued room output. Holding for 320 ms commits provisional samples to local recognition. Releasing leaves the room muted. Keep holds under 30 seconds and leave a second between gestures.
- A route or timing fault stops capture. RAZ keeps a silent input present where possible until Stop or quit, since disappearing inputs can trigger automatic fallback. Check the selected mic in the call. A crash may leave a stale device in Audio MIDI Setup.
- Wait for **Local note** before speaking. In a deliberately delayed input trace, a 120 ms late press allowed 80 ms to pass the 40 ms gate. The app stops on detected late events, but cannot recall audio already delivered.
- Only clients using the virtual input receive its gate. Physical microphone clients, lost keys, speech before the press and call-app fallback remain risks. These tests do not cover physical key delivery, recognition accuracy, or a particular meeting service.
