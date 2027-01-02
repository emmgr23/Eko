<p align="center">
  <img src="docs/images/icon.png" width="96" alt="Eko icon">
</p>

<h1 align="center">Eko</h1>

<p align="center">
  A free, open source audio app for macOS.<br>
  Capture the sound of any app or device, process it, and send it to any speaker, virtual device or recording.
</p>

<p align="center">
  <img alt="macOS 27" src="docs/images/badges/macos.svg">
  <img alt="Swift and SwiftUI" src="docs/images/badges/swift.svg">
  <img alt="License GPL v3" src="docs/images/badges/license.svg">
</p>

<p align="center">
  <a href="https://github.com/emmgr23/Eko/releases/latest/download/Eko-1.0.dmg"><b>Download</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#build-it-yourself">Build it</a> ·
  <a href="README.fr.md">Français</a>
</p>

## Everything Eko does

<table>
  <tr>
    <td width="33%" valign="top"><a href="#the-canvas"><b>Canvas</b></a><br>Sources, effects and outputs, linked by cables. Each block shows its sound live.</td>
    <td width="33%" valign="top"><a href="#40-modules"><b>40 modules</b></a><br>EQ, compressor, limiter, gate, de-esser, mixer, ducking, meters and more.</td>
    <td width="33%" valign="top"><a href="#capture-any-app"><b>Capture any app</b></a><br>One app, several, or the whole Mac. No virtual device needed.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#virtual-audio-devices"><b>Virtual devices</b></a><br>Its own driver, plus up to 16 devices you name. No BlackHole.</td>
    <td width="33%" valign="top"><a href="#effects-per-app"><b>Effects per app</b></a><br>Volume, 10-band EQ and boost for each app, from the menu bar.</td>
    <td width="33%" valign="top"><a href="#several-outputs"><b>Several outputs</b></a><br>Play on two speakers at once, their delays aligned.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#surround-and-3d"><b>Surround and 3D</b></a><br>From 2.1 to 7.1.4, stereo to surround, 3D for headphones.</td>
    <td width="33%" valign="top"><a href="#a-clean-voice"><b>A clean voice</b></a><br>Speech denoise, learned noise, gate, de-esser, echo and feedback control.</td>
    <td width="33%" valign="top"><a href="#plug-ins"><b>Plug-ins</b></a><br>Audio Units and VST3. Drop an Audio Unit to install it.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#recording"><b>Recording</b></a><br>Six formats, new file every N minutes, silence removed, your file names.</td>
    <td width="33%" valign="top"><a href="#editor"><b>Editor</b></a><br>Cut, fade, normalize, apply any effect, markers and YouTube chapters.</td>
    <td width="33%" valign="top"><a href="#transcription"><b>Transcription</b></a><br>Live, on the Mac, with Whisper or Apple. Subtitles in .srt.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#time-shift"><b>Time Shift</b></a><br>Pause and rewind live audio, up to 5 minutes.</td>
    <td width="33%" valign="top"><a href="#broadcast"><b>Broadcast</b></a><br>Send your mix to an Icecast radio server.</td>
    <td width="33%" valign="top"><a href="#profiles"><b>Profiles</b></a><br>Several at once. One opens by itself when you plug in a device.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#schedule-and-actions"><b>Schedule</b></a><br>Start a profile on set days and hours, even waking the Mac.</td>
    <td width="33%" valign="top"><a href="#schedule-and-actions"><b>Actions</b></a><br>After a recording: MP3 copy, add to Music, run a Shortcut or a script.</td>
    <td width="33%" valign="top"><a href="#remote-control"><b>Remote control</b></a><br>Stream Deck, OBS-compatible apps, MIDI, shortcuts, AppleScript.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#speaker-protection"><b>Speaker protection</b></a><br>A feedback loop stops before it reaches your speakers.</td>
    <td width="33%" valign="top"><a href="#menu-bar"><b>Menu bar</b></a><br>Profiles, Mac devices and their volumes, one click away.</td>
    <td width="33%" valign="top"><a href="#feature-requests"><b>Feature requests</b></a><br>Ask for a feature and vote, right in the app.</td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/overview.png" width="900" alt="Eko window: the module library, a podcast chain on the canvas, and the compressor settings">
</p>

## How it is different

On a Mac, routing audio usually takes several apps: one to capture and process sound (like Audio Hijack), one for virtual devices (like Loopback or BlackHole), one for the volume of each app (like SoundSource). Eko does all three in one window, and records, edits and transcribes too.

- **Everything is visible.** Each block shows what goes through it: waveform, meter, gain reduction, the curve of the EQ.
- **It protects your speakers.** A loop or a sound stuck at maximum stops the profile, and the faulty block turns red.
- **It stays on your Mac.** No account, no server. Transcription runs on the Mac.
- **Free and open source**, under the GPL v3.

---

# In detail

## The canvas

Drag a module from the library onto the canvas, then draw a cable from its right dot to another module. Drop a cable in empty space and a search opens with the modules that fit there, the ones you use most first.

<p align="center">
  <img src="docs/images/canvas-search.png" width="340" alt="Search that opens when a cable is dropped in empty space: Speech Denoise, Compressor, 10-band EQ">
  &nbsp;
  <img src="docs/images/library-search.png" width="340" alt="Library search for voice: Speech Denoise and Ducking">
</p>

- Zoom without limit, select several blocks, duplicate them with ⌥.
- Enlarge a block to see its meter or its curve better.
- The Info tab shows the signal path of the profile, from the source to each output.

## 40 modules

<p align="center">
  <img src="docs/images/modules.png" width="760" alt="All the modules of Eko, each with its live visual">
</p>

| Family | Modules |
|---|---|
| **Sources** | Audio input, Application, Whole Mac, Tone, Sound Board (8 sounds in one click) |
| **Effects** | Volume, Balance, Channels, Pan, Stereo Width, Boost, Bass & Treble, 10-band EQ, Parametric EQ, Filter, Compressor, Limiter, Noise Gate, De-esser, Denoise, Speech Denoise, Declick, Dehum, Delay, FIR Filter, Time Shift |
| **Surround** | Surround (2.1 to 7.1.4), To Surround, Headphone 3D |
| **Metering** | Meter, VU Meter, Loudness (LUFS), Transcribe |
| **Routing** | Mixer (5 inputs), Input Switch, Ducking |
| **Plug-ins** | Audio Unit, VST3 |
| **Outputs** | Audio output, Recorder, Broadcast |

Every module has its settings in the inspector, its presets, and can be controlled from a Stream Deck, a MIDI controller or a script.

## Capture any app

- **Application**: the sound of one app, Music, Safari, Zoom or any other. You can mute its direct sound so it only plays through Eko.
- **Whole Mac**: everything the Mac plays, except the apps you leave out.

This uses the audio capture built into macOS: no virtual device, no change to your output. macOS shows its purple dot while it runs.

## Virtual audio devices

<p align="center">
  <img src="docs/images/virtual-devices.png" width="480" alt="Settings of the Eko virtual devices">
</p>

Eko installs its own virtual device, **Eko**. Send an app's sound to it, or pick it as a microphone in OBS, Discord or Zoom.

- **Up to 16 more devices**, stereo or 8 channels, named as you like: "Stream", "Discord", "Headphones". A renamed device stays selected in the apps that use it.
- **Channel layout** of the Eko device, from stereo to 7.1.4.
- **The volume keys of the Mac work** when its output is the Eko device.

Installing the driver asks for your administrator password, in a window of macOS. Eko never sees it.

## Effects per app

<p align="center">
  <img src="docs/images/app-effects.png" width="340" alt="Equalizer and boost for the Music app">
</p>

From the menu bar, each app that plays sound has its own volume, a 10-band equalizer with presets, and a boost that raises quiet passages without going above the ceiling. No chain to build.

## Several outputs

<p align="center">
  <img src="docs/images/speakers.png" width="290" alt="Speakers of an output: stereo, swapped, left, right, mono, each side with its own volume">
  &nbsp;
  <img src="docs/images/output-delay.png" width="300" alt="Offset of an output: none, 130 ms later, 130 ms earlier">
</p>

Play the same sound on a projector and on your Mac, or on two speakers in two rooms. Each output has its speakers (stereo, swapped, left only, right only, mono, each side with its own volume) and its offset: Eko measures the delay of each device and aligns them, and you can adjust by hand.

## Surround and 3D

<p align="center">
  <img src="docs/images/surround.png" width="560" alt="Surround block in 7.1 with the center and side channels selected">
  &nbsp;
  <img src="docs/images/surround-714.png" width="290" alt="7.1.4 layout with the height speakers">
</p>

- **Surround**: pick which channels of a film go where, from 2.1 to 7.1.4 (Dolby Atmos beds).
- **To Surround**: makes center, subwoofer, sides and rear from a stereo sound.
- **Headphone 3D**: places each channel around your head.

## A clean voice

<p align="center">
  <img src="docs/images/denoise.png" width="300" alt="Denoise: automatic, or learned from 3 seconds of noise">
</p>

- **Speech Denoise** uses the learned model of macOS: it keeps the voice and removes fan, keyboard and street.
- **Denoise** follows the noise by itself, or learns it from 3 seconds of silence and removes exactly that.
- **Noise Gate**, **De-esser**, **Declick**, **Dehum** (50 or 60 Hz and harmonics), **Compressor**, **Limiter**, and a **Loudness** meter with its target (-14 LUFS for YouTube and Spotify, -16 for Apple Podcasts).
- **Echo cancellation** (experimental) on an audio input, with the voice processing of macOS, when you use the speakers and the microphone of the Mac.
- **Feedback detection** on the Mac's own speakers: a whistle is found as it starts, and a narrow filter is placed on it.

## Plug-ins

Every Audio Unit effect installed on the Mac appears in the library, with its own window. VST3 plug-ins work too. Drop an Audio Unit (.component, installer or plug-in app) on the Plug-ins settings to install it. Each third-party plug-in is checked before it joins a session.

## Recording

<p align="center">
  <img src="docs/images/recorder-settings.png" width="290" alt="Recorder settings: format, bit depth, sample rate, file name, folder, new file every 30 minutes, silence removed">
  &nbsp;
  <img src="docs/images/file-naming.png" width="300" alt="File name built from the profile, the block and the date">
</p>

- **WAV, AIFF, Apple Lossless, FLAC, AAC, MP3**, 16 bits, 24 bits or 32-bit float, with dither.
- **New file** every N minutes or every N MB, **stop** after a duration or a size.
- **Silence**: kept, removed, starts a new file, or stops the recording.
- **File names** from a template: profile, block, source, date, time.
- **Pause** and **new file** while recording, from the block, a Stream Deck key or a script.
- **Tags** written in the file: title, artist, album, comment.
- All your recordings in one list, to play, show in Finder, open in the editor, or drag into another app.

## Editor

<p align="center">
  <img src="docs/images/editor.png" width="820" alt="Eko editor: a waveform with a selection, the tools, and Speech Denoise ready to apply on the selection">
</p>

Open any audio file, or a recording with one click.

- **Cut, keep, silence, fade in, fade out, gain, normalize**, with undo.
- **Every effect of the canvas**, applied to the selection or to the whole file, with a preview.
- **Analysis**: peak, loudness in LUFS, silences found.
- **Transcription** of the file, and **subtitles** exported in .srt.
- **Markers**, copied as YouTube chapters or exported as a cue sheet, or used to split the file.

<p align="center">
  <img src="docs/images/editor-markers.png" width="820" alt="Markers tab of the editor: a marker named Intro, Copy YouTube chapters, Export cue sheet">
</p>

## Transcription

<p align="center">
  <img src="docs/images/transcription.png" width="500" alt="Transcribe block showing the text being written">
</p>

The Transcribe block writes what is said, as it is said, on the Mac, with no network. Choose Apple's speech engine or a local Whisper model, from Tiny to Large v3 Turbo (the model is downloaded once). Give each Transcribe block the name of a speaker, and Eko also writes the whole conversation in one file, each passage with its time and its speaker.

## Time Shift

Pause the live sound and pick it up later, rewind or skip 10 seconds, come back to live. Up to 5 minutes kept. From the block, global shortcuts or a Stream Deck.

## Broadcast

Send the mix to an Icecast server, in AAC, at the bit rate you choose. The block shows the state of the connection and the real rate. The password stays in the macOS Keychain.

## Profiles

<p align="center">
  <img src="docs/images/profiles.png" width="300" alt="Profiles: Movie in the window, Podcast in the background, Meeting and Music stopped">
</p>

Each profile is a canvas: Movie, Podcast, Meeting. Several run at the same time, in the window or in the background. A profile can start when Eko opens, or open by itself when you plug in the device it plays to, and give way to the previous one when you unplug it.

## Schedule and actions

<p align="center">
  <img src="docs/images/automation.png" width="420" alt="Two timers, weekdays at 8:30 PM for 120 minutes and Saturday at 10 AM, and a rule that makes an MP3 copy after each recording">
</p>

- **Timers** start a profile on the days and at the time you choose, then stop it. Eko can wake the Mac for it.
- **Actions** run when a session starts or stops, when a recording ends or a transcript is written: make an MP3 copy, add to Music, open in the editor, run one of your Shortcuts, or a script.

## Remote control

<p align="center">
  <img src="docs/images/settings-control.png" width="480" alt="Control settings: latency, scripting, local WebSocket, OBS compatibility, Stream Deck, scheduler">
</p>

- **Stream Deck**: a plug-in is included. Start and stop profiles, live meters on the keys, block settings, recording, dials on Stream Deck +.
- **OBS-compatible**: apps and Stream Deck keys made for OBS control Eko over obs-websocket. Scenes are your profiles, inputs are your Volume blocks.
- **MIDI**: link the knobs and buttons of a controller to block settings.
- **Keyboard shortcuts**, global, even with Eko in the background.
- **AppleScript and JavaScript**: `tell application "Eko" to start`.
- **A local WebSocket interface** for your own tools (`api.describe` lists every command). It listens on this Mac only.

## Speaker protection

<p align="center">
  <img src="docs/images/speaker-protection.png" width="520" alt="An output in red with the message Loop: the profile won't start">
</p>

If an output plays into the device an input reads, the sound would come back and rise until it clips. Eko sees the loop before it starts and refuses to start the profile. An output that stays at maximum for half a second is stopped. The faulty block is outlined in red, with the reason. An unplugged device is outlined too, without stopping anything.

## Menu bar

Eko lives in the menu bar. The icon moves with the sound. One click shows your profiles with a start button each, the source, effects and output of the profile in the window, and the devices of the Mac with their volumes.

When a new version is published on GitHub, the icon blinks pink and violet. Right-click it and choose Update: Eko downloads the new version, checks that it is signed by its developer, replaces itself and reopens. Nothing installs without your click.

## Feature requests

<p align="center">
  <img src="docs/images/requests.png" width="820" alt="Feature requests window: a list of ideas with their votes and status, and one opened with its discussion">
</p>

Ask for a feature, vote for the ones you want, follow their status (planned, in progress, shipped) and discuss them. It goes through Apple's iCloud.

## Settings

<p align="center">
  <img src="docs/images/settings-general.png" width="480" alt="General settings: language, opening and quitting, devices and profiles, protection, recordings folders, updates">
</p>

English or French, open at login, follow the device you plug in, recording folders, your audio editor, keyboard shortcuts, appearance of the window and of the menu bar icon.

---

## Install

**You need** macOS 27 or later, on a Mac with Apple silicon.

**[Download Eko 1.0](https://github.com/emmgr23/Eko/releases/latest/download/Eko-1.0.dmg)** (DMG, 5 MB), open it and drag Eko to Applications. It is signed with a Developer ID and notarized by Apple. All versions are on the [Releases](../../releases) page.

When a new version is published, the menu bar icon blinks pink and violet: right-click it and choose Update. Eko only installs a version signed by its developer, and never without your click.

Eko is in English and French. **This is an early version.** If something looks wrong, open a [Feature request](#feature-requests) from the app, or [an issue](../../issues).

## Privacy

- **No account, no telemetry, no server.** Profiles, recordings and transcripts stay on your Mac.
- **Eko uses the internet for these things only:**
  - once a day, it asks GitHub for the number of the latest version (you can turn that off);
  - when you choose a Whisper model, it downloads it once;
  - the Feature requests window, through Apple's iCloud, only when you open it;
  - the Broadcast block, only to the server you set.
- **Microphone and app capture** use the permissions of macOS, which asks you first and shows its dot while it runs.
- **The local WebSocket interface** listens on this Mac only, never on the network. You can turn it off in Settings.

## Limits

- Eko needs macOS 27: it uses recent audio APIs of macOS.
- Echo cancellation is experimental.
- The Stream Deck plug-in has been tested with a simulated Stream Deck, not yet on real hardware, and still shows its first name, Enki, in the Stream Deck app.

## Similar apps

If you use or look for one of these, Eko covers a part of what they do, in one app: Audio Hijack, Loopback and SoundSource by Rogue Amoeba, [BlackHole](https://github.com/ExistentialAudio/BlackHole), [eqMac](https://github.com/bitgapp/eqMac). Each of them goes further in its own field. Eko is not affiliated with any of them.

## Build it yourself

Swift, SwiftUI, Xcode 27.

1. Open `EnkiAudio.xcodeproj` (the project kept its first name).
2. Build the `EnkiPilote` scheme once: it builds the virtual audio driver.
3. Run the `EnkiAudio` scheme, then in Settings › Audio Driver, click Install.

Swift packages (WhisperKit) are fetched by Xcode. See [CONTRIBUTING.md](CONTRIBUTING.md). The code and its comments are in French.

## Other apps by the same developer

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="https://github.com/emmgr23/vigyl"><img src="docs/images/apps/vigyl.png" width="56" height="56" align="left" alt="Vigyl"></a>
      <a href="https://github.com/emmgr23/vigyl"><b>Vigyl</b></a><br>
      <sub>Mac · free and open source · GitHub</sub><br>
      A security and activity monitor. It watches what happens on your Mac, and explains it in plain words.
    </td>
    <td width="50%" valign="top">
      <a href="https://github.com/emmgr23/Gramatix"><img src="docs/images/apps/gramatix.png" width="56" height="56" align="left" alt="Gramatix"></a>
      <a href="https://github.com/emmgr23/Gramatix"><b>Gramatix</b></a><br>
      <sub>Mac · free and open source · GitHub</sub><br>
      Corrects, explains and translates the text you select, in any app. Grammar rules, rephrasing, synonyms, conjugation, tone and pronunciation, with the AI provider and the key you choose.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6825457720"><img src="docs/images/apps/remote-desktop.png" width="56" height="56" align="left" alt="Remote Desktop"></a>
      <a href="https://apps.apple.com/app/id6825457720"><b>Remote Desktop</b></a><br>
      <sub>iPhone, iPad, Mac · App Store</sub><br>
      Control a computer from a distance, by VNC or through a KVM box.
    </td>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6807318805"><img src="docs/images/apps/nabukey.png" width="56" height="56" align="left" alt="NabuKey"></a>
      <a href="https://apps.apple.com/app/id6807318805"><b>NabuKey</b></a><br>
      <sub>iPhone, iPad · App Store</sub><br>
      A keyboard with dictation, correction and translation, and themes you compose yourself.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6804481963"><img src="docs/images/apps/silim.png" width="56" height="56" align="left" alt="Silim"></a>
      <a href="https://apps.apple.com/app/id6804481963"><b>Silim</b></a><br>
      <sub>iPhone, iPad · App Store</sub><br>
      An RSS reader and a browser that blocks ads and trackers.
    </td>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6807157622"><img src="docs/images/apps/plasma-ball.png" width="56" height="56" align="left" alt="Plasma Ball"></a>
      <a href="https://apps.apple.com/app/id6807157622"><b>Plasma Ball</b></a><br>
      <sub>Mac · App Store</sub><br>
      An animated 3D plasma ball as your wallpaper.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6832501235"><img src="docs/images/apps/calib.png" width="56" height="56" align="left" alt="Calib"></a>
      <a href="https://apps.apple.com/app/id6832501235"><b>Calib</b></a><br>
      <sub>Mac · App Store</sub><br>
      Full screen test patterns to set up a projector, a TV or a monitor.
    </td>
    <td width="50%" valign="top">
      <a href="https://chromewebstore.google.com/detail/synapsdex/dlbcdaecibhalkjebnjoaklfmakjfoml"><img src="docs/images/apps/synapsdex.png" width="56" height="56" align="left" alt="Synapsdex"></a>
      <a href="https://chromewebstore.google.com/detail/synapsdex/dlbcdaecibhalkjebnjoaklfmakjfoml"><b>Synapsdex</b></a><br>
      <sub>Chrome · Chrome Web Store</sub><br>
      A panel inside X to prepare your replies and posts.
    </td>
  </tr>
</table>

All of them on [emmgr.dev](https://emmgr.dev/apps).

## License

[GPL-3.0](LICENSE). Third-party code is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The name Eko and its icon are not covered by the license.

If Eko is useful to you, a star helps other Mac users find it.

<sub>The screenshots show the real app with sample data. © 2026 emmgr.</sub>
