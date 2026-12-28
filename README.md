<h1 align="center">Eko</h1>

<p align="center">
  Free and open source audio app for macOS: capture the sound of any app or device, add effects, and send it to any speaker, virtual device or recording.<br>
  Native SwiftUI, with its own virtual audio driver, no BlackHole needed.
</p>

<p align="center">
  <img alt="macOS 27" src="docs/images/badges/macos.svg">
  <img alt="Swift and SwiftUI" src="docs/images/badges/swift.svg">
  <img alt="License GPL v3" src="docs/images/badges/license.svg">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/studio-dark.png">
  <img alt="Eko canvas: a microphone cleaned and compressed, mixed with music, sent to headphones and a recorder" src="docs/images/studio-light.png">
</picture>

## One app instead of several

On a Mac, routing audio usually takes several apps: one to capture and process sound (like Audio Hijack), one for virtual devices (like Loopback or BlackHole), one for per-app volume and EQ (like SoundSource). Eko does all three in one window, and records and edits too.

| | Eko |
|---|---|
| Capture one app, several apps, or the whole Mac | ✓ |
| Virtual audio devices, up to 17, named by you | ✓ |
| Volume, EQ and boost per app, from the menu bar | ✓ |
| Several outputs at once, delays aligned | ✓ |
| Effects, Audio Units and VST3 plug-ins | ✓ |
| Recording in 6 formats, and an editor | ✓ |
| Live transcription, on the Mac | ✓ |
| Stream Deck, OBS-compatible remote, MIDI, AppleScript | ✓ |
| Price | free, GPL v3 |

## What it does

You build a chain on a canvas: a source, effects, an output. Each block shows its sound live. Sound flows through the cables in real time.

- **Sources**: any audio input, one app (Music, Safari, Zoom…), the whole Mac, a test tone, or a sound board with eight sounds to fire in one click.
- **Effects**: volume, balance, 10-band and parametric equalizers, filter, compressor, limiter, de-esser, noise gate, denoise, speech denoise, declick, dehum, delay, stereo width, boost, FIR filter, headphone 3D, surround up to 7.1.4, and Time Shift (pause and rewind live audio, 5 minutes kept).
- **Plug-ins**: Audio Units and VST3.
- **Routing**: a 5-input mixer, an input switch, ducking (your voice lowers the music).
- **Metering**: peak meter, VU meter, loudness in LUFS (ITU-R BS.1770), live transcription.
- **Outputs**: any speaker or headphones, several at once with their delays aligned, a recorder (WAV, AIFF, Apple Lossless, FLAC, AAC, MP3), or an Icecast stream.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/modules-dark.png">
  <img alt="The modules of Eko, each with its live visual" src="docs/images/modules-light.png" width="720">
</picture>

## Virtual audio devices

Eko installs its own virtual device, so you can send an app's sound to it, or pick it as a microphone in OBS, Discord or Zoom. You can add up to 16 more, stereo or 8 channels, and name them as you like. A renamed device stays selected in the apps that use it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/virtual-devices-dark.png">
  <img alt="Settings of the Eko virtual devices" src="docs/images/virtual-devices-light.png" width="480">
</picture>

## Effects per app

From the menu bar, each app that plays sound gets its own volume, equalizer and boost, without building a chain.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-effects-dark.png">
  <img alt="Equalizer and boost for the Music app" src="docs/images/app-effects-light.png" width="340">
</picture>

## Editor

Recordings open in a waveform editor: cut, keep, silence, fades, gain, normalize, the same effects as the canvas applied offline, an analysis of the levels, transcription with subtitles export (.srt), and markers.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/editor-dark.png">
  <img alt="The Eko audio editor with a selection and the effects panel" src="docs/images/editor-light.png">
</picture>

## Transcription

The Transcribe block writes down what is said, on the Mac, with Apple's speech engine or a local Whisper model (from Tiny to Large v3 Turbo). Nothing is sent online.

## Control it from anywhere

- **Stream Deck**: a plug-in is included (start and stop, profiles, live meters, block settings, recording, dials on Stream Deck +).
- **OBS-compatible**: apps and Stream Deck keys made for OBS control Eko over the obs-websocket protocol: scenes are your profiles, inputs are your Volume blocks.
- **MIDI**: map the knobs and buttons of a controller to block settings.
- **Keyboard shortcuts**, global, even with Eko in the background.
- **AppleScript and JavaScript**: `tell application "Eko" to start`.
- **Schedule**: profiles start and stop by themselves at set days and hours, waking the Mac if needed.

## Profiles

Each profile is a canvas. Several can run at the same time, in the window or in the background. A profile can open by itself when a device is plugged in.

## Requirements

- A Mac with Apple silicon and macOS 27.
- Installing the virtual device asks for your administrator password (macOS asks in its own window, Eko never sees it).

## Build from source

1. Open `EnkiAudio.xcodeproj` in Xcode 27 (the project kept its first name, the app is called Eko).
2. Build the `EnkiPilote` scheme once: it builds the virtual audio driver.
3. Run the `EnkiAudio` scheme.
4. In Settings › Audio Driver, click Install.

The Swift packages (WhisperKit) are fetched by Xcode on the first build.

## Contributing

Bug reports and ideas are welcome in [Issues](../../issues). For code, see [CONTRIBUTING.md](CONTRIBUTING.md).

If Eko is useful to you, a star helps other Mac users find it.

## License

Eko is free software, released under the [GNU General Public License v3.0](LICENSE). You can use, study, share and modify it. If you distribute a modified version, it must stay under the same license, with its source code, and keep the credit to the original author.

Third-party code and its licenses are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Copyright © 2026 emmgr.
