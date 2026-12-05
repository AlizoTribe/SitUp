#!/usr/bin/env python3
"""Turns voice/lines.txt into telling-off clips for SitUp using ElevenLabs.

Each line of lines.txt is `level|text`, where level is 1 (gentle), 2 (annoyed)
or 3 (furious). Clips land in ~/Library/Application Support/SitUp/Voice/<level>/.
Lines that already have a clip are skipped, so re-running only makes new ones.

The API key is read from the Keychain item "situp-elevenlabs".
"""
import hashlib, json, pathlib, subprocess, sys, urllib.request, urllib.error

MODELS = ["eleven_v3", "eleven_multilingual_v2"]   # tried in this order
HERE = pathlib.Path(__file__).parent
# Your ElevenLabs Voice ID goes in voice/voice_id.txt (kept out of git).
VOICE_ID_FILE = HERE / "voice_id.txt"
if not VOICE_ID_FILE.exists():
    sys.exit("Put your ElevenLabs Voice ID in voice/voice_id.txt first.")
VOICE_ID = VOICE_ID_FILE.read_text().strip()
OUT = pathlib.Path.home() / "Library/Application Support/SitUp/Voice"


def api_key():
    result = subprocess.run(["security", "find-generic-password", "-s", "situp-elevenlabs", "-w"],
                            capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit("No API key in the Keychain yet (item: situp-elevenlabs).")
    return result.stdout.strip()


def speak(text, key):
    last_error = None
    for model in MODELS:
        request = urllib.request.Request(
            f"https://api.elevenlabs.io/v1/text-to-speech/{VOICE_ID}?output_format=mp3_44100_128",
            data=json.dumps({"text": text, "model_id": model}).encode(),
            headers={"xi-api-key": key, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                return response.read(), model
        except urllib.error.HTTPError as error:
            last_error = f"{model}: HTTP {error.code} {error.read().decode(errors='replace')[:300]}"
    raise RuntimeError(last_error)


def main():
    lines = []
    for raw in (HERE / "lines.txt").read_text(encoding="utf-8").splitlines():
        raw = raw.strip()
        if not raw or raw.startswith("#"):
            continue
        level, text = raw.split("|", 1)
        lines.append((level.strip(), text.strip()))

    key = api_key()
    made = skipped = 0
    for level, text in lines:
        folder = OUT / level
        folder.mkdir(parents=True, exist_ok=True)
        clip = folder / (hashlib.sha1(text.encode()).hexdigest()[:12] + ".mp3")
        if clip.exists():
            skipped += 1
            continue
        audio, model = speak(text, key)
        clip.write_bytes(audio)
        made += 1
        print(f"level {level} [{model}] {text}")
    print(f"\n{made} new clip(s), {skipped} already there, in {OUT}")


if __name__ == "__main__":
    main()
