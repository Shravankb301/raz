# RAZ 5.4, BlackHole and Loopback on one Mac

RAZ 5.4 had the lowest measured median with the same 40 ms F5 protection on all three routes. At the virtual mic it led BlackHole by 1.50 ms and Loopback by 16.96 ms. At the decoder its lead over BlackHole was 1.16 ms. The individual call medians overlap, so the BlackHole result is close. Compared with 5.3, protected RAZ improved by 1.28 ms at the input and 1.51 ms at the decoder.

## With the same privacy window

Each route used the RAZ gate in front of its virtual device. The gate is added by this test for BlackHole and Loopback. It gives RAZ 40 ms to discard queued room audio on a press. All values are milliseconds. Each pair shows the median / 95th percentile. The final two columns show how much the median varied between calls.

| Route | Virtual input | Decoded call | Range of input medians | Range of call medians |
| --- | ---: | ---: | ---: | ---: |
| RAZ 5.4 | 49.76 / 54.51 | 151.82 / 162.49 | 48.60–50.68 | 147.14–155.02 |
| BlackHole 2ch 0.7.1 | 51.26 / 56.64 | 152.98 / 162.92 | 50.08–52.38 | 149.50–155.24 |
| Loopback 2.5.2 | 66.72 / 72.30 | 169.09 / 180.19 | 64.38–67.70 | 164.49–170.42 |
| RAZ 5.3 baseline | 51.04 / 55.99 | 153.33 / 164.77 | 50.45–51.56 | 151.51–156.69 |

## Direct routing

These trials used synthetic pulses with the 40 ms window disabled in the common source adapter. They measure the full route through each virtual device, including the adapter and receiver scheduling. BlackHole led at the decoder. Both direct competitors delivered samples sooner than protected RAZ can release them. Leave Low latency off to preserve the window.

| Route | Virtual input | Decoded call | Range of input medians | Range of call medians |
| --- | ---: | ---: | ---: | ---: |
| RAZ 5.4 | 9.62 / 15.16 | 112.11 / 124.51 | 8.90–10.40 | 109.80–114.49 |
| BlackHole 2ch 0.7.1 | 11.65 / 17.20 | 108.77 / 120.58 | 10.97–12.94 | 106.53–111.13 |
| Loopback 2.5.2 | 24.61 / 31.84 | 126.38 / 138.92 | 23.80–26.16 | 123.61–129.82 |

## What changed in 5.4

The output client asks for 32 frames at 44.1 or 48 kHz, down from 64 in protected mode. This roughly doubled the number of output callbacks here and can increase CPU and battery use. RAZ restores the previous setting on teardown if it still matches the request. It leaves the call client's buffers alone.

The Blood gate still holds four 10 ms blocks. The output callback also checks a monotonic deadline for each block, so callbacks arriving in a burst cannot release room audio early. F5 invalidates queued audio immediately on receipt. During startup RAZ now gives Core Audio up to two seconds to confirm the complete route before opening any physical input. A failed check still stops startup. One initial baseline startup failed its route check before any audio and yielded no measurements.

## How to read the numbers

- This Mac ran macOS 27.0 on Apple M6. The RAZ self-tap used the existing 44.1 kHz EarPods output and published mono at 48 kHz. BlackHole and the trial Loopback Pass-Thru device used 48 kHz stereo with the same signal on both channels. The independent receiver read one channel at 48 kHz in 512-frame callbacks for every route. No system default was switched.
- Each run used a separate synthetic publisher, a Core Audio reader and two live WebRTC peers on this Mac. A 16 kHz mono source supplied 48 pulses and one 1.2 s private interval. Timing started as the worker accepted each pulse block. Timing stopped at the first callback containing that pulse and separately at the decoded Opus frame on the other peer. Both endpoints used the same monotonic raw clock. The call includes the test file handoff, packetization and jitter buffering. It excludes physical mic capture, speaker output, internet latency and real keyboard delivery.
- The main protected comparison used six calls per route in two groups of three with order rotated, or 288 pulses per route. The pre-change baseline and direct tests each used three calls per route, or 144 pulses each. The direct tests ran in separate batches. The pre-change build supplied the direct BlackHole and Loopback measurements using the same 32-frame path with no lookback. The 5.3 baseline used 64 frames. The remaining tests used 32 frames.
- All measured calls required all public pulses at both sinks, a silent private interval, exact held samples on the local track, all expected notch transitions, zero reported packet loss and an unchanged default input. The fixture uses the F5 event parser and skips physical capture and recognition. The latency measurements preceded a separate fix to Core Audio device notifications. The audio path was unchanged.
- Pulses from one call share timing conditions. Small differences inside the run-to-run range may change with client, machine or load. A shorter time at the virtual input does not guarantee that the remote listener will hear it sooner.

## Final build checks

During the full test series an older running RAZ instance froze while removing a device listener. In 5.4 Core Audio delivers notifications on a separate serial queue and RAZ sends inventory updates asynchronously to the main thread. A read-only observer completed 414 listener cycles and received both device changes during a call against the signed 5.4 executable. The private test tone began 29.87 ms before F5. Both the virtual receiver and decoded audio had zero measured peak 10 ms RMS over the 2.53 s private check. The held PCM matched byte for byte. Wait for **Local note** before speaking privately. A press arriving after the window cannot recall samples already released.

One separate 48-pulse call on the final signed executable measured 49.84 ms median at the virtual mic and 154.04 ms at the decoder. The running read-only RAZ instance quit normally afterwards. This confirmation run is separate from the comparison tables.

[Raw timings in milliseconds](head-to-head.csv) · [Reproduction steps](README.md#compare-virtual-devices)
