<img src="icon/AppIcon.png" width="128" alt="SitUp icon">

# SitUp

A macOS menu bar app that watches your posture through the webcam and tells you
off when you slouch, in a voice of your choosing.

- Lives in the menu bar; no Dock icon, no window.
- Video is analysed on your Mac with Apple's Vision framework. Nothing is saved or sent anywhere.
- Separate calibrations for **Desk** and **Couch**, with automatic switching between them.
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

The menu also has Pause (turns the camera off), Sensitivity, and a switch for the voice.

## How it detects slouching

It compares each frame with your calibrated posture, using four signals:

| Signal | What it measures |
| --- | --- |
| Leaning in | Your face gets bigger in the frame |
| Sinking down | Your head sits lower in the frame |
| Hunching | Your head drops toward your shoulder line |
| Leaning sideways | Your shoulder line tilts |
| Head angle | Your head nods forward or back, or tips toward a shoulder |
| Slumping forward | Closer, lower and chin down all at once, even if each is small |
| Sliding back (Couch mode only) | Your face gets smaller as you slide away from the camera |

The shoulder signals need your shoulders in view; the rest work from your face alone.

The rules live in `Sources/PostureLogic.swift`. To run the checks for them:

```bash
swiftc -swift-version 5 Sources/PostureLogic.swift Tests/main.swift -o build/logic-tests && ./build/logic-tests
```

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
