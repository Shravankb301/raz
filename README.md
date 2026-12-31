# RAZ

**Dictate during a call without the call hearing you.** One key on your Mac: tap to mute, hold to dictate. Let go and your words are typed where you were working.

![Hold F5 during a call. The call hears nothing and the note is typed into your terminal. Illustration.](docs/demo.gif)

[![Download RAZ for macOS (DMG)](docs/download.svg)](https://github.com/Shravankb301/raz/releases/latest/download/RAZ.dmg)

Free · Apple Silicon · macOS 15+ · No account

## Why

You are on a call and want to prompt your coding agent, answer a message or write down a thought. Today you mute, dictate, copy, paste and unmute. If you forget the first step, everyone hears it.

| | Mute key apps | Dictation apps | RAZ |
| --- | :---: | :---: | :---: |
| Mute with one key | ✓ | | ✓ |
| Dictate into the app you are using | | ✓ | ✓ |
| One hold silences the call and dictates | | | ✓ |

The table describes what each kind of app is for. Individual apps vary.

## Try it in two minutes

1. Open the DMG and drag RAZ to Applications. RAZ is not notarized yet, so macOS will block the first launch. Read [Apple’s guidance](https://support.apple.com/en-us/102445) before you choose to open it.
2. Click **Set up F5…**. Tap F5 and your mic mutes. RAZ remembers this next time you open it.
3. Turn on **Type at cursor** and allow Accessibility.
4. Click into any text field and hold F5. macOS asks for Microphone and Speech Recognition the first time. Allow both, then hold again, wait for **Listening**, speak, let go.

**For calls,** click **Relay → Virtual Mic → Start** and choose **RAZ Virtual Microphone** in the call app. For Zoom and Google Meet, use [RAZ Direct](docs/GUIDE.md#raz-direct), which needs a separate experimental driver. Hold F5 and wait for **Local note** before you speak. Try it off-call first. An app using your physical mic directly can still hear you.

![RAZ with tap, hold and Type at cursor on one page](docs/mic-ready.png)

## Private by design

- **Speech stays on your Mac.** RAZ requires Apple’s on-device recognition and stops if it is unavailable. It saves no audio.
- **It never presses Return.** A note cannot send itself. RAZ refuses password fields and stops if you switched apps.
- **It catches the first moments.** RAZ holds back 40 ms of call audio by default, so it can discard what was queued when you press F5.
- **It was measured.** In a [local call test](Driver/verification.md#local-checks), the other end received digital silence for the whole 2.53-second private interval. That used a synthetic tone on one Mac. [Read the limits](docs/GUIDE.md).

## Also inside

- **[Aftercall](docs/GUIDE.md#aftercall--watch-for-lingering-microphone-activity)** warns you when a notetaker is still using the mic after your call ends.
- **[Mute Guard](docs/GUIDE.md#inputs-and-mute-guard)** mutes every supported input, including ones you plug in later.
- **[Notch status](docs/GUIDE.md#notch-studio)** shows whether you are live.

## Build it

RAZ is written in [Blood](https://blood-lang.org/) with a thin Objective-C layer for macOS.

```sh
make setup && make verify && make build && make run
```

[Full guide](docs/GUIDE.md) · [Report a problem](https://github.com/Shravankb301/raz/issues)
