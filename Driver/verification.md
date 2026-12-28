# RAZ Direct 5.6 verification on Apple Silicon

Tested the locally installed 1.2 driver (build 3) and RAZ 5.6 (build 15). The browser tests used Chrome on this Mac. Neither service required a RAZ SDK, extension or site modification. The signal generator supplied synthetic speech and timed key events to the RAZ test build. The real app's F5 state machine, note routing, privacy delay and native driver ran during this test. No physical F5 presses or physical speech were used to verify delivery.

## Release candidate (build 16)

Build 16 also checks the receiving process for other open input devices. It rejects a missing, incorrect or mixed input list. Its installed-driver WebRTC test passed with the private signal starting 30.30 ms before key-down, zero maximum RMS in the private interval at both receivers, and zero reported driver overruns. The browser calls below used build 15. For a repeat with build 16, keep the receiving guest in a separate browser process or deny the guest microphone access. Muting the guest in the meeting can still leave a second input open.

## Internet calls

| Test | Observation | Limit |
| --- | --- | --- |
| Google Meet, host plus a second participant on this Mac | Guest live captions displayed the blue sky and ocean phrase, then the green grass and garden phrase in all three rounds. The driver delivered 1,682,220 frames with zero reported overruns. | Caption wording varied. Captions cannot establish sample-level silence or internet delay. |
| Zoom browser test meeting, one participant | Zoom showed RAZ Direct checked with the host microphone on. The browser read 1,121,160 frames over two rounds with zero reported overruns. | The test room had no second participant. Remote playback and the native Zoom app remain unverified. |

The generated private tone began three 10 ms blocks before key-down. Each run recovered the 1.5 s held tone byte-for-byte in the local test buffer. No online call was recorded for analysis. Delivery counts include silence. They do not measure network packet loss.

Both physical Mac inputs were muted during checks. Chrome opened the muted EarPods input during setup. During guest admission Meet showed the incognito camera on. It was switched off when observed, before the synthetic tests. The operator cannot establish what video was transmitted during that interval. The host camera was blocked. The browser initially reported a microphone error. Restarting its audio helper and explicitly reselecting RAZ Direct inside each call produced a valid single-reader session. Chrome settings alone did not reliably select the meeting input.

Both calls were closed. The original EarPods default and physical mute states were verified, Chrome site permissions were returned to Ask and Chrome reported no running audio input. Meeting sites may remember the last device used.

## Local checks

* In the repeated two-peer WebRTC test, the private tone started 29.64 ms before F5. The maximum 10 ms RMS was zero across the measured 2.53 s private interval at the driver receiver and at the decoded peer. Public speech was present on both sides of the interval. The local note matched the held input exactly.
* In a simultaneous two-process read test the new reader received 65,520 silent samples. The original reader stopped receiving the signal when the second reader appeared. A browser can pool multiple tabs in a single reader.
* Three timing runs with 144 markers measured 44.12 ms median and 46.64 ms p95 from synthetic block submission to receipt at the driver client. These measurements include the 40 ms privacy window. The local WebRTC peer measured 144.79 ms median and 154.13 ms p95. Neither result includes physical capture or a trip over the internet.
* All 62 Blood tests passed. The app simulations, driver tests and local SDK regression checks passed, including the separate muted meeting connection and forced 40 ms protection.

See the [test procedure and privacy limits](README.md). The local package is for development. It has no notarization, and the driver does not authenticate the origin of local writes.
