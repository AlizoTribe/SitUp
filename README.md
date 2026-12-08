<img src="icon/AppIcon.png" width="128" alt="SitUp icon">

# SitUp

A macOS menu bar app that watches your posture through the webcam and tells you
off when you slouch, in a voice of your choosing.

<p align="center">
  <img src="docs/demo.gif" width="480" alt="Leaning in toward the screen until SitUp's pop-up says &quot;Sit up. Now.&quot;, sitting back up as it clears, then slouching again until it says &quot;SIT UP!&quot;">
</p>

- Lives in the menu bar; no Dock icon, no window.
- Video is analysed on your Mac with Apple's Vision framework. Nothing is saved or sent anywhere.
- Separate calibrations for **Desk** and **Couch**, with optional automatic switching between them.
- Nags get angrier the longer you keep slouching: gentle, annoyed, furious.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`)

## Install

```bash
./install.sh
```

This builds the app, copies it to `~/Applications/SitUp.app`, turns on start at
login and launches it. Allow camera access when macOS asks.

The app is signed ad hoc, so macOS may ask for camera access again after each rebuild.

## Use

1. Click the standing-figure icon in the menu bar.
2. Pick **Desk mode** or **Couch mode**, sit the way you consider good, and choose **Calibrate**.
3. Slouch. After 8 seconds the icon turns red and you get told off; it repeats every 30 seconds until you sit up.

It also watches for **nail biting**: when a fingertip stays at your mouth for a
second and a half, a second pop-up appears with a running clock and stays until
your hand comes away, and the menu keeps today's count and total time. Turn it off
with **Watch for nail biting**.

Under **When I slouch or bite my nails** you choose how it tells you: **Say it out loud** (a voice
clip, see below), **Show a notification** (a macOS banner that disappears once you
sit up), or both. The menu also has Pause (turns the camera off) and Sensitivity.

## How it detects slouching

It compares each frame with your calibrated posture, using four signals:

| Signal | What it measures |
| --- | --- |
| Leaning in | Your face gets bigger in the frame |
| Sinking down | Your head sits lower in the frame |
| Hunching | Your head drops toward your shoulder line |
| Leaning sideways | Your shoulder line tilts |
| Chin dropping | Your head nods down toward your chest, or tips toward a shoulder |
| Slumping forward | Closer, lower and chin down all at once, even if each is small |
| Head forward | Your face grows compared with your shoulders (needs shoulders in view) |

The shoulder signals need your shoulders in view; the rest work from your face alone.

Everything is measured against where you were when you calibrated, and from your
face alone the camera cannot tell your head moving closer from the laptop moving
closer. SitUp handles that in three ways:

- **Background watching.** It keeps a coarse brightness grid of the background
  behind you (`Sources/Scene.swift`). If the background shifts, the laptop moved:
  it waits for the picture to hold still, then takes your posture there as the new
  good one. If the background stays put and your face grows, that is a real slouch.
  A plain wall gives it nothing to compare, so small moves against one go unnoticed.
- **A `?` in the menu bar** when it suspects the calibration is stale: you sit much
  further back than calibrated, or four nags in a row go unanswered (after which it
  stops nagging until you sit up or calibrate).
- **Calibrate**, which takes five seconds, whenever you settle somewhere new.

To record the readings for tuning (numbers only, no images) in `~/Library/Logs/SitUp.log`:

```bash
defaults write local.situp.menubar log -bool true
```

## The voice

SitUp plays a random clip from
`~/Library/Application Support/SitUp/Voice/<level>/`, where level `1` is gentle,
`2` annoyed and `3` furious. Any `.mp3`, `.m4a` or `.wav` works, so the simplest
route is to record someone saying the lines and drop the files in. With no
clips, it plays a system alert sound.

To generate clips with ElevenLabs instead:

1. Copy `voice/lines.example.txt` to `voice/lines.txt` and write your lines.
2. Put your Voice ID in `voice/voice_id.txt`.
3. Save your API key in the Keychain: `security add-generic-password -a "$USER" -s situp-elevenlabs -w`
4. Run `python3 voice/generate.py`.

Only clone a voice with that person's permission.

## The icon

`icon/make_icon.swift` draws it; `icon/build_icon.sh` rebuilds `Resources/AppIcon.icns`.

## Licence

MIT. See [LICENSE](LICENSE).
