# RAZ 5.3 latency measurements

This comparison covers the RAZ audio path on one Mac. It does not establish a worldwide ranking.

| Measurement | Build | Median | 95th percentile |
| --- | --- | ---: | ---: |
| Virtual mic | 5.2 baseline | 70.59 ms | 75.28 ms |
| Virtual mic | 5.3 default | 51.19 ms | 56.07 ms |
| Virtual mic | 5.3 Low latency | 10.54 ms | 14.95 ms |
| Decoded call audio | 5.2 baseline | 173.55 ms | 183.76 ms |
| Decoded call audio | 5.3 default | 154.39 ms | 167.47 ms |
| Decoded call audio | 5.3 Low latency | 112.29 ms | 121.88 ms |
| F5 to notch update | 5.2 baseline | 10.13 ms | 17.64 ms |
| F5 to notch update | 5.3 default | 2.24 ms | 5.15 ms |
| F5 to notch update | 5.3 Low latency | 2.01 ms | 2.64 ms |

## What was measured

- Three two-way WebRTC calls per row on the same Apple M6 Mac running macOS 27.0. Each mode had 144 timed synthetic pulses and 18 scripted key events. Medians and 95th percentiles pool the observations across all three calls.
- Both audio timers start when a synthetic block reaches RAZ. The first measures delivery to an independent macOS input callback. The second measures arrival at the remote decoder on the same Mac, including the test handoff, Opus transport and receiver buffering. Physical input capture, an external network and speaker output are excluded.
- F5 measures dispatch of a synthetic Carbon event to the notch view update. Physical keyboard delivery and screen refresh are excluded. Real presses can land between blocks.
- The baseline was the 5.2 audio path with timing instrumentation. The 5.3 measurements used the signed executable packaged in the 5.3 disk image. Output ran at 44.1 kHz and the virtual mic at 48 kHz. RAZ used 512, 64 and 32 output frames respectively. The independent reader continued to receive 512-frame blocks.
- Both 5.3 modes also passed the separate synthetic speech call. The listener received both public phrases and measured silence throughout the 2.46-second private interval. The test sends the F5 event on time. A late key can leak the beginning of speech, especially in Low latency. Wait for **Local note** before speaking privately.

[Raw measurements](measurements.csv) · [Method and instructions](README.md#measure-latency)
