# RAZ 5.5 on this Mac

RAZ Direct delivered protected speech to an independent receiver in **40.16 ms** at the median. The same markers reached a local WebRTC decoder in **128.78 ms**, 23.71 ms sooner than BlackHole and 43.02 ms sooner than Loopback. The standard RAZ virtual device and BlackHole were effectively tied.

Direct requires a [compatible application](../../../SDK/README.md). The ordinary Core Audio route is still the one to select in an unmodified meeting client.

## Where the time went

These are milliseconds. Each pair shows median / 95th percentile across 192 markers per route. Each receiver got the same four-block gate and a 40 ms minimum time check. The gate for BlackHole and Loopback was supplied by RAZ.

| Protected route | Receiver | Median above 40 ms | Decoded call |
| --- | ---: | ---: | ---: |
| RAZ Direct SDK | **40.16 / 40.82** | **0.16** | **128.78 / 136.03** |
| RAZ Virtual checMicrophone | 49.55 / 54.45 | 9.55 | 151.89 / 162.52 |
| BlackHole 2ch 0.7.1 | 49.53 / 55.19 | 9.53 | 152.48 / 162.00 |
| Loopback 2.5.2 trial | 66.97 / 73.30 | 26.97 | 171.80 / 182.57 |

The 10× target was met only for **median delay above the 40 ms privacy window**. BlackHole took 58.8 times and Loopback took 166.5 times as long for that portion, calculated before rounding. This residual includes scheduling, release and delivery. It does not measure driver internals alone. Direct reduced overall median decoded-call delay by 15.5% and 25.0% respectively. The same 40 ms minimum makes a 5 ms total impossible. [Earlier measurements](head-to-head.md) also show how much sooner unguarded devices can release audio.

## Method

- Apple M6, macOS 27.0. Four rounds of four local duplex Opus calls with rotated route order. Each sent 48 synthetic pulse onsets and a 1.2 s local hold. Audio entered the same 16 kHz worker. Timing began on submission of the pulse block. Core Audio clients delivered 512-frame callbacks at 48 kHz. Direct delivered 480-frame blocks over a local Unix socket, timed after a separate Python process received a full packet.
- All four fed the same file-based test handoff and call decoder, including Direct. The call metric includes codec, scheduling and receiver buffering. It excludes the physical microphone, internet transit and speaker playback. The production SDK adapter feeds WebRTC in memory.
- Every run required all markers, silence in the private interval at both sinks, bit-exact held PCM locally, correct notch transitions and zero reported packet loss. The earliest Direct arrival was 40.028 ms. Per-run Direct medians ranged from 40.12 to 40.31 ms. The results describe this Mac and these clients. A different call client can buffer differently.

## Smaller client buffers

As a sensitivity check, the independent Core Audio reader requested 32 frames on every device. One additional 48-pulse call per device measured 44.68 ms for standard RAZ, 44.49 ms for BlackHole and 61.11 ms for Loopback at the input. Corresponding decoded medians were 146.36, 147.94 and 167.11 ms. This client setting belongs to the receiver. RAZ cannot force other applications to adopt it. Direct has no Core Audio receiver buffer.

Even in this check the median excess over 40 ms for BlackHole was about 27.7 times the four-run Direct excess. This smaller sample is a sensitivity check only. All timings include the scheduling behavior of the specific receiver. The file-based WebRTC harness reads 960 samples per Opus frame. Direct writes once per 480-frame packet and the Core Audio reader flushes available samples on a timer. Packet alignment and buffering can therefore affect call timing as well as routing.

[Main timings](direct.csv) · [Short-buffer check](direct-short.csv) · [Reproduce the measurements](README.md#raz-direct)

## Signed build checks

The comparison ran in the synthetic benchmark build. The packaged app then passed a separate late-press speech call on each path. A private tone started 29.87 ms before F5 on Direct and 30.40 ms before F5 on the standard virtual mic. The maximum measured 10 ms RMS was zero over the 2.53 s private check at each receiver and decoder. Held samples remained byte-for-byte identical locally. A third call using the in-memory SDK track passed the decoded speech and silence checks with no reported packet loss.

The socket tests also covered a missing endpoint, unsafe permissions, attempted unguarded mode, unexpected inbound data, disconnection and backpressure. The tests used synthetic blocks and a private test socket. They did not open the physical mic, exercise a live third-party meeting or automate approval of a real receiving process. Always wait for **Local note** before speaking privately.
