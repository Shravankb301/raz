# RAZ Direct meeting microphone

Run `Driver/build` at the repository root on Apple Silicon. It tests the driver, ad-hoc signs the plug-in and creates `dist/RAZ-Direct-Driver.pkg`. Installing the local package requires administrator approval and restarts Core Audio. Quit calls and recordings first. This development build has no Apple notarization. RAZ 5.6 checks for driver 1.2 (build 3).

The installed microphone is always listed. It supplies silence without room packets and has no physical input. Choose **RAZ Direct** in the meeting and join computer audio before clicking **Connect…** in [Relay](../docs/GUIDE.md#raz-direct). If a browser running during installation lists the input but cannot open it, quit and reopen that browser after saving work. Recheck the meeting's own device selector. Never proceed with a physical input fallback.

## What is protected

* The RAZ app holds room audio for 40 ms. New F5 presses invalidate pending room blocks and flush the driver queue. Held note audio stays local. Speech already released to the browser or spoken too far in advance cannot be recalled.
* The driver supplies zeros to the shared Core Audio read buffer. Only the selected client can receive samples in its per-client processing callback. Mismatched clients, connection changes and expired packets invalidate delivery. Stop and reconnect after resolving a conflict.
* RAZ checks that the receiving process reports only RAZ Direct as its input before approval, at startup and periodically during delivery. If an additional input appears or the check fails, RAZ stops sending audio. This cannot mute another microphone that a calling app opens itself. Approval covers a Core Audio process. Other tabs, extensions and destinations within that process cannot be isolated. The approved app can record or forward any audio it receives. Other apps can open physical microphones independently. Keep cameras off and verify device selection when testing.
* This is a local development driver. Its write property checks client and session continuity but does not authenticate a writer. Other local software could inject or disrupt audio. Do not rely on this build for protection against malicious local software.

## Reproduce the checks

Run `make check test simulation direct-test` and then `make meeting-test` with the [WebRTC test environment](../experiments/aside/virtual/README.md) and no other RAZ Direct clients. The latter test uses the installed device, the F5 event path, generated speech, a private tone starting 30 ms before key-down and two local WebRTC peers. It checks the received audio and the local note independently.

For an approved, private test meeting, compile the status tool with `xcrun clang -fobjc-arc -Iapp/mac Tools/meeting-probe.m -framework Foundation -framework CoreAudio -o .build/meeting-probe`. Run it without arguments. Confirm one reader, matching client and callback IDs, and an expected process path. The test-only command `.build/rtc/bin/python -B experiments/aside/virtual/meeting_signal.py --pid PID` requires the exact receiver PID, a build from `Tools/bench-build` and a consenting test room. Use a separate browser or a guest without microphone permission for the listener. If the same browser process opens a second input, RAZ refuses the test. It sends synthetic speech. Driver delivery alone cannot establish remote reception. Check from a second participant.

## Removal

Off-call, quit RAZ and close audio clients. An administrator can move only `/Library/Audio/Plug-Ins/HAL/RAZDirect.driver` out of the HAL directory and restart the Mac. Verify the input is gone and recheck the selected microphone before taking a call.

[Meeting verification and measured limits](verification.md)
