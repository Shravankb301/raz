# RAZ

[![Download RAZ for macOS (DMG)](docs/download.svg)](https://github.com/Shravankb301/raz/releases/latest/download/RAZ.dmg)

Apple Silicon · macOS 15+ · [Latest published release and installation notes](https://github.com/Shravankb301/raz/releases/latest)

## RAZ 2.0 Guardian

Press the microphone key on your Mac to mute or unmute the default input. RAZ is a native menu-bar app for Apple Silicon, written in [Blood](https://blood-lang.org/). It takes its name from [רָז](https://biblehub.com/hebrew/7328.htm), Aramaic for “secret” or “mystery.”

![RAZ settings showing a simulated unmuted input](docs/general.png)

**With Mute Guard off, RAZ controls only the macOS default input.** Calls can use a different device. The calling app's own mute button is independent. The download button follows the latest published release. Build from this checkout to try Guardian before publication.

### Notch Studio

![Simulated Pulse, Orbit and Aurora animations showing unmuted, muted and Guard states](docs/guardian.gif)

Open [Notch Studio](docs/studio.png) and choose **Pulse** for a row of bars, **Orbit** for three moving satellites or **Aurora** for a flowing ribbon. Choose **Preview** to see your current state without requesting a mute change. RAZ saves your style locally.

For screen sharing, enable **Hide device name**. The overlay and its studio preview use “Default input” in place of personal device names. Names are still visible in the menu, Overview, Inputs and Black Box.

The click-through panel expands around the camera cutout, or floats at the top of a display without one. It respects Reduce Motion. The ribbon and pulses are generated graphics. RAZ never opens an audio stream.

### Inputs and Mute Guard

[Inputs](docs/inputs.png) lists the default and other input devices reported by Core Audio. Each badge reflects that device's own mute control.

**Mute Guard starts off.** Enabling it immediately tries to mute every supported input. Guard watches for new devices and changes to mute controls. While active, F5 retries muting instead of toggling, and direct unmute is disabled. Turning Guard off or quitting leaves each microphone in its current state. Guard stays enabled across wake within a session.

- **Inputs muted** requires a complete, nonempty inventory with a verified default and every listed device reporting mute on.
- **Check inputs** means audio may pass. Open Inputs and use **Check again** to retry. Unsupported controls, missing devices, read failures and ignored writes cannot produce an all-muted shield.
- Changes take time. Audio can pass before a notification arrives or while a write is pending. If another mixer immediately reverses a write, Guard limits repeat attempts to avoid a feedback loop. An input can stay open until you retry. Use a hardware mute for situations where a gap is unacceptable.

### Black Box

[Black Box](docs/timeline.png) shows the latest 48 session events, including device names, timestamps, mute changes, Guard results and accepted key actions. This history stays in memory and clears on quit or when you select **Clear**. The timeline cannot establish what a call transmitted.

## Build and run

Use macOS 15+ on Apple Silicon with Apple's Xcode Command Line Tools. From this folder run

```sh
make setup    # skip if .build/blood/bin/blood is already installed
make verify   # check, lint, release tests, build, sign, render previews, inspect
make run      # launch dist/RAZ.app
make animation # render the mock HUD to .build/previews/guardian.gif
make dmg      # build and checksum dist/RAZ-2.0-arm64.dmg
```

`make setup` uses the [official installer](https://blood-lang.org/install.sh) to download Blood 0.0.25 and verify the archive checksum. The compiler and caches stay in `.build`. The first verification fetches Blood’s official test-only `verify` package pinned in `app/package.lock`. No shell profile changes are needed. Edit the sources in `app/`. To keep Blood’s cache outside its compilation checkout, `Tools/blood` refreshes a disposable Git checkout in `.build/source/` before each command.

`make build` packages a locally ad-hoc signed app without launching it. Open `dist/RAZ.app` in Finder or use `make run`. Quit any previous instance before rebuilding. The app links Apple system libraries and runs without the compiler. This local build has no Developer ID or notarization.

To explore the UI during a call, quit any prior instance and run `open "dist/RAZ.app" --args --read-only`. The app displays the real default input status and disables microphone writes, key registration, remapping and settings changes for that launch. Quit and reopen normally after the call to use the controls.

## Set up the microphone key

1. Open RAZ. It reads the default input and opens Overview. Key handling starts **off**. Click the menu-bar icon to see the device and controls. With **Click to toggle** enabled, right-click for the menu.
2. Open **Key setup**. For an Apple keyboard with a microphone symbol at F5, start with **Dictation**. Read the scope below, then turn on **Enable key for this session**.
3. Wait for the prompt. Press and release the actual microphone key once. Look for **Key detected** and check that Dictation did not start. RAZ cannot change audio by keypress during this test. If it fails, disable the mode and try **Standard F5**.
4. Enable **Allow mute control**. The first press acts immediately. To suppress repeated down/up pairs, RAZ ignores presses within 650 ms of the last release. Wait a second between taps. Key setup shows incoming key signals and toggle requests separately. After waking or resuming your login session, repeat the test and rearm control. Key registration is session-only.
5. Closing settings keeps the menu item running. Disable the key or quit normally to release it and attempt remap cleanup. Quitting leaves the microphone in its current state.

## Why two modes exist

Apple documents the [microphone key](https://support.apple.com/guide/mac-help/mh40584/mac) and [standard function keys](https://support.apple.com/en-la/102439). The bare microphone key can send HID Consumer Voice Command (page 0x0C, usage 0xCF). macOS can handle this before an ordinary F5 shortcut sees it. Behavior varies with keyboard and OS version.

* **Dictation** reserves Carbon F13 exclusively and uses the built-in `hidutil` to map Voice Command to keyboard F13 (0x07/0x68). See [Apple's remapping note](https://developer.apple.com/library/archive/technotes/tn2450/) and [a description of this technique](https://docs.echophrase.com/developers/deep-dives/macos-dictation-key/). This replaces the key's Dictation behavior on **all matching keyboards across apps**, including during testing, and can affect other users. A real F13 or another source of F13 also triggers it. Carbon cannot identify the originating switch. Other Dictation shortcuts are unchanged.
* **Standard F5** reserves plain F5 (virtual key 0x60) without remapping. Try Fn/Globe + F5. For a bare press, manually choose System Settings → Keyboard → Keyboard Shortcuts → Function Keys → Use F1, F2, etc. keys as standard function keys. That setting affects the whole row. RAZ never changes it. This mode cannot capture a reserved Voice Command event.

### Permissions and recovery

The app does not record audio, install a driver, listen to general typing, or request Microphone, Accessibility or Input Monitoring access. It uses a single global hotkey and Core Audio device properties. macOS restrictions, managed policies or other shortcut tools can block setup. Use Standard F5 or the menu if blocked. Do not run as root or disable security protections.

Inspect mappings before and after setup with this read-only command.

```sh
/usr/bin/hidutil property --matching keyboard --get UserKeyMapping
```

Setup refuses existing mappings, missing keyboards and unfamiliar output. It verifies the service IDs and entire mapping after writing. Cleanup only clears the same services with the exact expected mapping. These checks are separate system calls. Avoid changing keyboards or running a concurrent remapper during setup and cleanup.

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
* The [finite model](app/guardian_tests.blood) uses Blood’s `verify` library to explore two device IDs, changing observations, Guard on and off, read-only mode and accepted or rejected writes. It checks the production toggle and acknowledgment predicates. The proof applies only to this model. Hardware behavior, timing, the native bridge and actual silence remain outside its scope.
* `make preview` renders simulated settings pages to `.build/previews/` without a status item, audio hardware or key registration. The [Key setup preview](docs/keyboard.png) shows both keyboard modes.
* `make inspect` briefly reads real input devices, mute controls and keyboard table. No audio stream, writes or key registration. Recognizing the table only verifies its format.

### Manual verification off-call

1. Use a local input meter on the same default device. Establish a baseline, mute via the menu, speak, confirm silence, then unmute and verify sound returns. Stop using RAZ with that device if the signal disagrees with the icon.
2. Run the physical key test, then arm control. Tap, hold, release and tap again with another app frontmost. Confirm one change per press and no Dictation panel. Test the modes separately.
3. Switch inputs, unplug and reconnect a headset, change mute externally, then sleep and wake. Verify the displayed device and state. Unsupported inputs should show a warning and no active mute button.
4. Off-call, enable Mute Guard with multiple inputs. Check each device with a local meter. Plug in another input and verify unconfirmed or unsupported devices keep the shield in the warning state. Check Black Box, then clear the history.
5. Turn Guard off and confirm no input automatically unmutes. Test Preview in full screen and with Reduce Motion. Disable the key and quit normally. Verify the original key behavior and compare mapping tables. Restore your desired audio state.

## Implementation

[Blood](https://blood-lang.org/) is **early pre-alpha**. The [official project](https://github.com/anomalyco/blood) warns of breaking changes before 1.0 and known ownership-checker gaps. Keep the compiler pinned, review the [FFI guide](https://github.com/anomalyco/blood/blob/v0.0.25/docs/guide/ffi.md) when upgrading and rerun verification.

The entry point, state, mute decisions, key lifecycle, HID commands and verification, Guard policy, timeline, motion curves, ribbon geometry, settings declarations and tests are Blood. Objective-C in `app/mac` adapts AppKit, Core Audio, Carbon and dispatch queues. AppKit receives copied UI strings. The app is event-driven without continuous polling or audio processing. `Tools/icon.m` generates bundle artwork at build time.
