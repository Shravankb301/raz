# RAZ guide

Setup, limits and verification for every feature. New here? Start with the [README](../README.md).

Tap the physical microphone key to mute or unmute. Hold the same key to transcribe locally, then edit, save or copy your transcript from the notch. RAZ is a native menu-bar app for Apple Silicon, written in [Blood](https://blood-lang.org/). It takes its name from [רָז](https://biblehub.com/hebrew/7328.htm), Aramaic for “secret” or “mystery.”

![Simulated Relay notch with Edit, Save and Copy actions](relay.gif)

For mute only, open **Microphone → Options… → Set up mute**. With RAZ Direct as the Mac default, taps control the built-in microphone until you connect a meeting in Relay.

| Use | Choose in Relay | Setup |
| --- | --- | --- |
| Zoom or Google Meet | [RAZ Direct → Zoom and Google Meet](#raz-direct) | Install the [experimental driver](../Driver/README.md) once. No SDK required. |
| A call app that can select a public input | [Virtual Mic](#virtual-mic) | Start in Relay and select RAZ Virtual Microphone in the call. |
| A custom local app | [RAZ Direct → Local SDK receiver](../SDK/README.md) | Approve the receiver process. No driver required. |

[See the call controls](virtual-setup.png) · [Read the test results and privacy limits](../Driver/verification.md)

**Outside call mode and Mute Guard, RAZ controls the macOS default input.** When RAZ Direct is the default, F5 taps control the built-in microphone. Connect in Relay to send meeting audio. Calls can use a different device. The calling app's own mute button is independent.

### Virtual Mic

[See the integrated controls and example transcript](virtual-mic.png)

1. Complete [Relay setup](#set-up-relay) and leave a supported physical mic unmuted as the system default. Keep Mute Guard and temporary unmute off. In **Relay**, click **Start** under **Virtual Mic**. RAZ starts with the room muted and reads the physical mic continuously until stopped.
2. Choose **RAZ Virtual Microphone** in the call app itself. Confirm that name there. The virtual device is public, so other apps can select it. Apps using a physical mic directly can still hear you. Call apps may need additional macOS permissions or a restart to see the input.
3. Tap **F5** to go live or mute. Hold **F5** and wait for **Local note** before speaking. Release within 30 seconds. The room stays muted and the transcript appears in Relay. Wait a second between gestures. The notch shows the room state even when ordinary mute animations are off.
4. **Mute in the call before stopping Virtual Mic or quitting RAZ.** Some clients switch automatically to another input when a device disappears. A route or timing fault stops capture. Check the selected microphone before restarting. Test with non-sensitive speech first.

**[Low latency](virtual-setup.png)** is an optional switch in Relay before you click Start. Leave it off if you take private notes often. By default RAZ keeps the last 40 ms of room audio available to discard when you press F5. Turning the switch on sends those samples immediately. Wait for **Local note** before speaking privately in either mode. The switch resets when you stop.

[Routing and live WebRTC checks](../experiments/aside/virtual/README.md) · [BlackHole and Loopback comparison](../experiments/aside/virtual/head-to-head.md)

### RAZ Direct

**Zoom and Google Meet** can select [RAZ Direct as a Mac microphone](../Driver/README.md) without an SDK. Install the separate driver once, off-call. This development driver is ad-hoc signed and cannot authenticate local writers. Other software on the Mac could inject audio. Close other tabs and apps using microphones.

With **RAZ Direct** as the Mac default, Relay uses the Mac’s single built-in microphone. Check its name in the approval sheet. If muted, choose **Unmute mic and start room muted** to open it for this session. RAZ tries to restore its mute when the session ends. To use an external microphone, select it as the Mac default and leave it unmuted.

1. Complete [Relay setup](#set-up-relay). Choose **RAZ Direct** in the meeting itself before enabling meeting audio. Check the selected input after joining or reconnecting. If the browser was already running when the driver was installed, quit and reopen it before the call. Browsers and sites can override one another.
2. In **Relay → RAZ Direct → Zoom and Google Meet**, click **Connect…**. Check the process path and PID. Choose **Start muted** only if you trust that receiver and have verified its input. A browser can share one audio process among tabs. RAZ refuses the connection if it cannot verify that the process uses only RAZ Direct as input. It cannot tell which tab will receive speech.
3. Check that the notch says **Room muted**. Tap F5 to go live. Hold F5 and wait for **Local note** to take a note. After release you stay muted. Mute in the meeting before disconnecting. Check the selected device again after changing audio settings.

**Local SDK receiver** still works with [compatible local apps](../SDK/README.md). It uses a private socket with a separate approval and requires no driver. The SDK timing measurements below apply only to that path.

RAZ Direct starts muted, keeps the 40 ms F5 privacy window even if Low latency was previously selected, and stops on receiver failure. It reads the physical microphone continuously while enabled. Wait for **Local note** before speaking privately. Other apps can still use your physical mic.

[Direct controls](direct-muted.png) · [Direct measurements and comparison](../experiments/aside/virtual/direct.md)

### Install

Open the [latest DMG](https://github.com/Shravankb301/raz/releases/latest/download/RAZ.dmg), drag RAZ to Applications and eject the disk image. Quit any older copy before opening RAZ. No separate runtime is required.

The release is ad-hoc signed and has no Apple notarization. macOS may block the first launch. Review [Apple’s guidance](https://support.apple.com/en-us/102445) before deciding whether to open it. Test the [microphone key](#set-up-the-microphone-key) outside a call.

### Set up Relay

[Microphone](general.png) shows the default input, F5 mode and Mute Guard. Open **Options…** for mute-only setup, keyboard mapping and diagnostics. The [active view](mic-ready.png) shows both gestures and the current microphone state.

1. Open **Relay → Preview** before your first recording. Replay shows the Listening meter and the transcript unfolding in the same notch. The preview never starts capture and its buttons are illustrative.
2. Off-call, with Mute Guard off, click **Microphone → Set up F5…**. The notch says **F5 is ready** and the next tap already mutes. There is no test press. RAZ remembers the key and arms it again after sleep, after Mute Guard turns off and the next time you open the app. If the key sends nothing for seven seconds, RAZ says so, names an app that can intercept keys if it finds one, and offers the other key type.
3. Hold F5. The first time, macOS asks for Microphone and Speech Recognition. Allow both and hold again. For denied access review System Settings → Privacy & Security, then choose **Check** in **Microphone → Options…**. The current speech language must support [on-device recognition](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition). RAZ [requires local processing](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition) and stops when unavailable. A physical F13 can also trigger RAZ in Dictation mode. Call modes need one earlier hold of at least 0.8 seconds, so RAZ knows your keyboard reports holds.
4. **F5 · Tap + hold** means both gestures are armed. A release before 320 ms toggles the same verified input once. Reaching the hold threshold consumes the gesture, including when access is denied or recording fails. Wait a second between presses. Disable **Tap to mute or unmute** for hold-only use, or disable **Hold to transcribe** to keep just the mute switch.
5. Start with a verified unmuted default mic. Hold F5 past 320 ms, wait for **Listening**, speak a short phrase and release within 30 seconds. The notch shows the current input level and then the first line of the final transcript. This capture indicator appears even when ordinary mute animations are disabled. A fixed warning above settings stays visible while RAZ temporarily opens a muted mic, if re-muting fails or if Mute Guard cannot confirm coverage. Keep sensitive text off shared screens.
6. In the notch, choose **Edit** to correct the transcript in Relay, **Copy** to put it on the system clipboard, or **Save…** to write a plain text file. Releasing F5 leaves your words in RAZ. Nothing leaves the notch unless you turn on [Type at cursor](#type-at-cursor).

The notch controls stay visible for about nine seconds. Open **Relay → Last transcript** to edit the text directly. The MacBook button brings the notch controls back. Edits apply to the current result in memory. The next successful transcript replaces it. Trash, sleep, switching sessions or quitting clears it. Files and clipboard copies remain separate.

![F5 options with both gestures active and temporary unmute off](f5-active.png)

**Capturing from mute is off by default.** The optional **Allow temporary unmute** opens the hardware input for other apps too. Release before ten seconds. RAZ tries to restore mute on the original device and checks the result. If the mic was already open it stays open. Watch for **Check inputs** and verify the device yourself if restoration fails. Time limits rely on a responsive app and operating system. A crash or driver failure can leave the mic open.

RAZ only starts capture for a supported, monitored default input that can be matched to the same AVFoundation device. A device change, unavailable mic, four-second startup timeout, failed recognition, missed release deadline or sleep cancels the capture. The previous successful result remains available as **Previous transcript**. The notch shows the new input and mute state when the default switches. Editing or saving a transcript restores **Keep status visible**. Transcript actions cannot cover an active temporary unmute or an unresolved re-mute warning. The audio is streamed in memory to Apple Speech. RAZ saves no audio and puts no transcript text in History.

### Type at cursor

Off by default. Turn it on in **Microphone** or **Relay**, then allow RAZ in **System Settings → Privacy & Security → Accessibility**. Click into a text field, hold F5, speak and release. RAZ types the note there. It works for ordinary notes, Virtual Mic and RAZ Direct.

- RAZ never presses Return or Tab. Line breaks become spaces, so a note cannot send itself.
- The app in front when capture starts must still be in front when the note is ready. RAZ does not track which field or window you used inside that app.
- RAZ types only into a field that macOS reports as editable text. It refuses password fields and secure keyboard entry. Some apps do not expose their fields to Accessibility.
- When RAZ refuses, the notch says why and the note stays there with **Edit**, **Save** and **Copy**. Your clipboard is untouched.
- RAZ posts the keystrokes but does not read the field back. Check the text before you send it.
- Builds are ad-hoc signed. After an update macOS may ask you to allow Accessibility again. Remove the old RAZ entry if the switch appears on but typing is refused.

### Aftercall · Watch for lingering microphone activity

![A simulated Aftercall warning unfolds from the notch](aftercall.gif)

Open [Aftercall](aftercall.png) in the menu bar or sidebar. **Replay** plays a sample in the settings window. Its buttons are for display only. **Aftercall alerts** starts off. Enabling it saves the preference locally. It works independently of the microphone key. Read-only sessions skip observation.

Use **Edit** next to either group to choose apps. Zoom and Granola are preselected. You can watch several apps at once.

| Group | Built-in choices |
| --- | --- |
| Call apps | Zoom, Teams, Slack, Discord, Chrome |
| [Voice apps](aftercall-voice-apps.png) | Granola, Wispr Flow, Hex, Superwhisper |

To add [Wispr Flow](aftercall-flow.png), choose **Voice apps → Edit → Wispr Flow → Done** and enable **Aftercall alerts**. To add another desktop app, click **Choose…** in the appropriate group and select its application bundle. RAZ stores custom app names, bundle IDs and group choices in local preferences. Each app belongs to one group. Use **Remove** to forget a custom app. RAZ supports 23 custom apps alongside nine presets.

When a selected call app and a selected voice app both have active input, Aftercall watches for the last call app to release the mic. Ten seconds later it checks which overlapping voice apps still have active input. You get one warning for those apps together. Dictation started after the call does not join the alert. If you use [Flow for dictation and meetings](https://docs.wisprflow.ai/articles/8884408990), RAZ cannot distinguish those modes.

A new call input, failed observation, changing the selection, sleep or switching sessions cancels the pending check. If a voice app stops or its input process is replaced, it drops out of the current warning. Apps may use different helper processes across versions. Check both activity rows on your Mac before relying on an app pairing.

If the deadline falls during capture, RAZ waits for the notch to clear and rechecks the original apps. It shows the warning once if the same activity continues. The alert stays at the top of the display for about nine seconds. The menu and Aftercall page keep the warning available while the condition persists. Mute Guard, a temporary unmute or an unresolved mute error takes priority over the notch warning. Turning off notch animations leaves the menu, settings and History available.

- **Dismiss** hides the warning for this overlap.
- **Review** brings the running voice app forward. When several are active, it opens the Aftercall list with a **Show** button for each app. Check or stop transcription in the app itself.
- **Mute inputs** makes one attempt to mute each supported input, then checks each result. **Check inputs** means coverage is incomplete. This leaves Guard unchanged and never unmutes a device. It does not stop transcription, block system audio or affect another computer.

RAZ checks [Core Audio process input activity](https://developer.apple.com/documentation/coreaudio/audiohardwareprocess/isrunninginput) locally. It reads audio process bundle identifiers to match your selections, then subscribes to their input changes. Aftercall never opens an audio stream or reads meeting notes. No calendar, Accessibility or microphone recording permission is needed by Aftercall.

**Limits.** Active input cannot establish whether audio was saved, whether a meeting ended or whether an app is muted. A device change or an audio settings test can cause an alert. For browser calls, choose the browser as a call app. RAZ sees the entire browser and cannot identify a specific meeting tab. Unidentified helpers, very brief transitions, missing notifications, system-audio-only capture and back-to-back meetings where a call app holds the mic can be missed. **Not detected** means RAZ did not observe that app using input. If activity is unavailable, choose **Check again**. Verify transcription in your voice app before starting a private conversation.

### Notch Studio

![The notch displays a simulated mute, unmute, default change and Guard result](wings.gif)

The microphone icon appears to the left of the camera and the verified state to the right. Device changes and problems open a second row for details. A Mac without a notch uses a small floating panel. With Reduce Motion on, the content fades in place.

Open [Notch Studio](studio.png) from the menu bar or settings. **Current** shows the device state. **Muted**, **Unmuted**, **Input change** and **Guard** simulate events inside the preview. Choose **Replay** to see the animation again. **Show live status** always uses the actual state on the desktop, even during a simulation.

- **Keep status visible** leaves a small click-through label below the notch after the animation.
- **Follow pointer** selects the display under the pointer when an alert starts.
- **Hide device names** omits device names from input change alerts. Names remain visible in the menu, Microphone, Inputs and History. Long names may truncate in the overlay. The new state has a dedicated column.

### Inputs and Mute Guard

[Inputs](inputs.png) lists the default and other input devices reported by Core Audio. Each badge reflects that device's own mute control.

**Mute Guard starts off.** Enabling it immediately tries to mute every supported input. Guard watches for new devices and changes to mute controls. Guard disarms transcription and Borrowed Voice. In mute-only mode, F5 retries muting. Direct unmute is disabled. Turning Guard off or quitting leaves each microphone in its current state. Guard stays enabled across wake within a session.

- **Inputs muted** requires a complete, nonempty inventory with a verified default and every listed device reporting mute on.
- **Check inputs** means audio may pass. Open Inputs and use **Check again** to retry. Unsupported controls, missing devices, read failures and ignored writes cannot produce an all-muted shield.
- Changes take time. Audio can pass before a notification arrives or while a write is pending. If another mixer immediately reverses a write, Guard limits repeat attempts to avoid a feedback loop. An input can stay open until you retry. Use a hardware mute for situations where a gap is unacceptable.

### Borrowed Voice · experimental

Use the physical key as a momentary unmute for the **muted default input**. This is session-only, off by default and unavailable with Mute Guard. Test off-call first.

1. In **Microphone → Options…**, choose **Set up mute** and hold F5 for about one second, then release. This also toggles mute. Wait a second between attempts. A short tap is enough for normal toggling, but Borrowed Voice requires a continuous 0.8–5 second test press. Some keyboards send repeated pairs and cannot pass the hold test reliably.
2. Check that Dictation stayed closed, then enable **Borrowed Voice**. Mute the default microphone using Microphone. With Borrowed Voice on, the key no longer toggles.
3. Hold to open the same verified input. Release to request mute. The status strip stays visible during the hold even if animations are disabled. RAZ attempts to re-mute the original device on input change, session suspension, normal quit, or a 10-second timeout. The timeout disarms key control. An unrelated replacement never receives the old hold’s release.
4. If RAZ cannot verify restoration, **Check inputs** stays visible. Check the original device manually. Open **Inputs** to dismiss the warning. Dismissal does not change audio. Repeat key setup before using the feature again.

A test press cannot guarantee future delivery of release events. The timeout depends on the app running and its main loop responding. A driver delay, crash, disconnection or missed release can leave a microphone open. Verify actual audio with a local meter. Use a hardware mute when silence is critical.

### History

[History](timeline.png) shows the latest 48 session events, including device names, timestamps, mute changes, Aftercall warnings, Guard results and accepted key actions. This history stays in memory and clears on quit or when you select **Clear**. The timeline cannot establish what a call transmitted.

## Build and run

Use macOS 15+ on Apple Silicon with Apple's Xcode Command Line Tools. From this folder run

```sh
make setup    # skip if .build/blood/bin/blood is already installed
make verify   # check, lint, release tests, build, sign, render previews, inspect
make build    # build dist/RAZ.app after source changes
make run      # open that copy, building only if missing
make simulation # simulate Relay, Aftercall and Borrowed Voice
make animation # render wings.gif, relay.gif and aftercall.gif in .build/previews
make candidate # create the app DMG, optional driver, SDK zip and checksums in dist/
```

`make setup` uses the [official installer](https://blood-lang.org/install.sh) to download Blood 0.0.25 and verify the archive checksum. The compiler and caches stay in `.build`. The first verification fetches Blood’s official test-only `verify` package pinned in `app/package.lock`. No shell profile changes are needed. Edit the sources in `app/`. To keep Blood’s cache outside its compilation checkout, `Tools/blood` refreshes a disposable Git checkout in `.build/source/` before each command.

Testing and previews use `.build/verification/RAZ.bundle` with a separate bundle identifier. Running `make verify`, `make preview`, `make simulation`, `make inspect` or `make animation` leaves the installed RAZ binary intact. Use `make run` to reopen it. Quit RAZ before using `make build` to replace the app. The `make dmg` and `make candidate` targets package a fresh copy without touching the running app.

`make build` packages a locally ad-hoc signed app without launching it. Open `dist/RAZ.app` in Finder or use `make run`. To view the controls without arming them, run `open dist/RAZ.app --args --show-f5`. Add `--background` and use `open -g` for a menu-only launch that leaves the current app in front. To open Relay directly, run `open dist/RAZ.app --args --show-relay`. To start guided setup instead, quit first, then run `open dist/RAZ.app --args --setup-relay`. That option reserves the key and arms it. Optional `--relay-diagnostics` adds key counts, timing, access codes and capture stages to the macOS unified log for that launch. It omits transcript text and audio. The app links Apple system libraries and runs without the compiler. This local build has no Developer ID or notarization.

To explore the UI during a call, quit any prior instance and run `open "dist/RAZ.app" --args --read-only`. The app displays the real default input status and disables microphone writes, key registration, remapping and settings changes for that launch. Quit and reopen normally after the call to use the controls.

## Set up the microphone key

1. Open RAZ. It reads the default input and opens Microphone. Key handling starts **off**. Click the menu-bar icon to see the device and controls. With **Notch Studio → Menu bar → Click to toggle** enabled, right-click for the menu.
2. For an Apple keyboard with a microphone symbol at F5, keep **Dictation** selected in **Microphone → Options…**. Choose **Set up F5…** for [both gestures](#set-up-relay) or **Set up mute** to use only the mute switch.
3. Press F5. It works right away. If Dictation still opens, choose **Use standard F5** or change **Physical key** in Options.
4. RAZ ignores presses within 650 ms of the last release to suppress repeat bursts. Wait a second between taps. If a temporary unmute ends early, press F5 once to turn the key back on.
5. Closing settings keeps the menu item running. Disable the key or quit normally to release it and attempt remap cleanup. Quitting leaves microphone states unchanged except for an active Borrowed Voice hold, which triggers a re-mute attempt.

## Why two keyboard modes exist

Apple documents the [microphone key](https://support.apple.com/guide/mac-help/mh40584/mac) and [standard function keys](https://support.apple.com/en-la/102439). The bare microphone key can send HID Consumer Voice Command (page 0x0C, usage 0xCF). macOS can handle this before an ordinary F5 shortcut sees it. Behavior varies with keyboard and OS version.

* **Dictation** reserves Carbon F13 exclusively and uses the built-in `hidutil` to map Voice Command to keyboard F13 (0x07/0x68). See [Apple's remapping note](https://developer.apple.com/library/archive/technotes/tn2450/) and [a description of this technique](https://docs.echophrase.com/developers/deep-dives/macos-dictation-key/). This replaces the key's Dictation behavior on **all matching keyboards across apps**, including during testing, and can affect other users. A real F13 or another source of F13 also triggers it. Carbon cannot identify the originating switch. Other Dictation shortcuts are unchanged.
* **Standard F5** reserves plain F5 (virtual key 0x60) without remapping. Try Fn/Globe + F5. For a bare press, manually choose System Settings → Keyboard → Keyboard Shortcuts → Function Keys → Use F1, F2, etc. keys as standard function keys. That setting affects the whole row. RAZ never changes it. This mode cannot capture a reserved Voice Command event.

### Permissions and recovery

Mute-only setup needs no microphone permission. Guided tap and hold setup requests Microphone and Speech Recognition access for Relay. Keyboard setup uses no driver, general typing monitor, Accessibility or Input Monitoring access. [Type at cursor](#type-at-cursor) is the only feature that uses Accessibility. RAZ uses a single global hotkey and Core Audio device properties. macOS restrictions, managed policies or other shortcut tools can block setup. Use Standard F5 or the menu if blocked. Do not run as root or disable security protections.

Inspect mappings before and after setup with this read-only command.

```sh
/usr/bin/hidutil property --matching keyboard --get UserKeyMapping
```

If RAZ crashed and left its own mapping behind, the next launch takes it over and clears it on quit. If another app installed the identical mapping, RAZ uses it and leaves it in place. Setup refuses different mappings, missing keyboards and unfamiliar output. It verifies the service IDs and entire mapping after writing. Cleanup only clears the same services with the exact expected mapping. These checks are separate system calls. Avoid changing keyboards or running a concurrent remapper during setup and cleanup.

Unplugging a keyboard can drop the mapping. A crash, force quit, service change or denied cleanup can leave F13 mapped. If restoration cannot be verified, check the table and **restart your Mac** to discard temporary mappings. This may also clear other temporary remaps. Avoid blindly emptying a shared mapping table.

## Reading the menu

| Display | Meaning |
| --- | --- |
| Microphone · Unmuted | The default input reports mute off. This says nothing about recording activity. |
| Slashed microphone · Muted | The live default device reports its main input mute is on. This is control readback, not a measurement of silence. |
| Warning · Unsupported | No writable main mute. Zero gain or muting one channel is insufficient evidence. Use the device or calling app. |
| Warning · No input / Unverified | No input, unstable device, failed read or monitoring, or an unconfirmed change. Assume audio may pass. |

RAZ listens for inventory, default input and Core Audio service changes, plus mute, liveness and name changes on monitored devices. With Guard off, it reads each new device independently without transferring the old mute or unmuting the previous device. A stale action is canceled. Writes target the checked device and require readback. An unconfirmed result triggers a short delayed recheck. Device changes and hardware writes cannot be atomic. Drivers can miss notifications or misreport a control. Use **Check again** and verify actual silence before relying on it.

## Safe verification

* `make test` runs Blood release tests with pure data and in-memory services. These cover state transitions, held keys, stale input, rejected writes, Guard decisions, timeline wraparound, animation bounds, HID encoding, remap verification and cleanup conflicts.
* The [finite model](../app/guardian_tests.blood) uses Blood’s `verify` library to explore two device IDs, changing observations, Guard on and off, read-only mode and accepted or rejected writes. It checks the production toggle and acknowledgment predicates. The proof applies only to this model. Hardware behavior, timing, the native bridge and actual silence remain outside its scope.
* `make preview` renders simulated settings pages to `.build/previews/` without a status item, audio hardware or key registration. The [F5 options preview](keyboard.png) shows both keyboard modes.
* `make simulation` exercises Relay with synthetic keys, devices, permission results and text. It checks early release, repeated edges, unavailable speech, literal Unicode text, duplicate results, editing, explicit copy, clearing, device changes, sleep, timeouts and failed mute restoration. The cross-feature run checks key diagnostics, tap timing, delayed Aftercall alerts, pin restoration, device badges, hidden names, Guard and temporary unmute priority. Aftercall tests simulate Zoom, Wispr Flow, Granola and custom apps, including cancellation, wake, dismissal and rejected writes. Physical keys and OS timer delivery require manual verification.
* `make inspect` briefly reads real input devices, mute controls, the keyboard table and Core Audio process metadata, then detaches listeners. No audio stream, writes or key registration. Recognizing the table only verifies its format.

### Manual verification off-call

1. Use a local input meter on the same default device. Establish a baseline, mute via the menu, speak, confirm silence, then unmute and verify sound returns. Stop using RAZ with that device if the signal disagrees with the icon.
2. Run the physical key test, then arm control. Tap, hold, release and tap again with another app frontmost. Confirm one change per press and no Dictation panel. Test the modes separately.
3. Switch inputs, unplug and reconnect a headset, change mute externally, then sleep and wake. Verify the displayed device and state. Unsupported inputs should show a warning and no active mute button.
4. Off-call, enable Mute Guard with multiple inputs. Check each device with a local meter. Plug in another input and verify unconfirmed or unsupported devices keep the shield in the warning state. Check History, then clear the history.
5. Turn Guard off and confirm no input automatically unmutes. Test **Show live status** in full screen and with Reduce Motion. Disable the key and quit normally. Verify the original key behavior and compare mapping tables. Restore your desired audio state.
6. With Guard off, follow the Borrowed Voice steps. Test a short hold, a hold past the deadline and changing the default mid-hold. Check the original and new inputs independently. Confirm the timeout disarms control. Quit normally and check remap cleanup.
7. Try the four simulated scenes. Compare the simulated labels to the live menu, test Keep status visible with a second monitor and confirm that hidden device names stay hidden across a handoff.

### Verify Relay off-call

1. Try **Preview** before allowing speech access. Confirm that no microphone indicator or permission prompt appears. Check the demo with Reduce Motion and on an external display.
2. Follow Relay setup with the physical key. With another app in front, tap twice one second apart. Verify one transition on each release, no Dictation panel and a return to the original state. Hold to record and verify the hold never acts as a tap. Speak a harmless phrase and release. Check the macOS mic indicator and verify that the clipboard stays unchanged. Choose Edit, correct a word, then check that Copy and Save both use the edited text. Repeat offline with an installed speech language.
3. Test silence, early release and an input change. Confirm capture ends and no partial text replaces the last result. With temporary unmute disabled, confirm that a muted mic remains muted. If testing temporary unmute, use an independent input meter and confirm re-mute on release and timeout. Verify the original mic after a handoff. Do this away from other calls and recorders.

### Verify Aftercall with the desktop apps

1. With no sensitive audio present, use a private Zoom test meeting and a disposable Granola note. Enable Aftercall and verify both activity rows show **Active**. Use a test meeting where everyone has agreed to transcription.
2. Leave Zoom with Granola still using input. If Granola stops on its own, no warning should appear. If it remains active for 10 seconds, expect one alert. Check that the microphone state is unchanged and **Review** brings Granola forward.
3. Repeat and stop transcription within 10 seconds or rejoin Zoom. Check that the warning is canceled. Test **Dismiss**, a non-notched display and Reduce Motion.
4. Off-call, test **Mute inputs** only when ready for a device change. Verify each input with a local meter, check that unsupported inputs produce **Check inputs**, and restore your preferred devices manually.
5. Enable Wispr Flow and repeat with a short dictation that ends before the countdown. Then start a fresh dictation after leaving the call. Neither should produce a Flow alert. If two selected voice apps remain active from the call, verify a single alert and both names under **Review**.
6. Choose another installed app, check that the selection survives relaunch, and remove it. Confirm its input no longer participates in alerts.

## Implementation

[Blood](https://blood-lang.org/) is **early pre-alpha**. The [official project](https://github.com/anomalyco/blood) warns of breaking changes before 1.0 and known ownership-checker gaps. Keep the compiler pinned, review the [FFI guide](https://github.com/anomalyco/blood/blob/v0.0.25/docs/guide/ffi.md) when upgrading and rerun verification.

The entry point, state, mute decisions, key lifecycle, HID commands and verification, Guard policy, Relay authorization gates, capture transitions, transcript actions, Aftercall app matching and transitions, timeline, temporary unmute policy, handoff decisions, motion curves, overlay timing, settings declarations and tests are Blood. Objective-C in `app/mac` adapts AppKit, AVFoundation, Speech, Core Audio, Carbon and dispatch queues. AppKit receives copied UI strings. The app is event-driven. Relay starts a capture session on demand and refreshes its tiny input meter only while listening. `Tools/icon.m` generates bundle artwork at build time.

Blood computes the motion curves and AppKit draws the panel using system fonts and symbols. The panel sleeps through the still portion of each animation, then releases its timer. With **Keep status visible** on, the label stays still. Studio replays stop after one pass.
