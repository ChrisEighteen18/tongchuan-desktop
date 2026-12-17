"""Generate only the two synthetic CI fixtures. No user data or recorded audio."""
from hashlib import sha256
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.request import urlopen
import wave

# These test-only voices and their output stay on the ephemeral runner. They
# are never bundled with the client. The hashes pin the ONNX weights and JSON.
voices = [
    ("en", "en/en_US/lessac/medium/en_US-lessac-medium", "Please do not cancel the meeting.",
     "5efe09e69902187827af646e1a6e9d269dee769f9877d17b16b1b46eeaaf019f",
     "efe19c417bed055f2d69908248c6ba650fa135bc868b0e6abb3da181dab690a0"),
    ("zh", "zh/zh_CN/huayan/medium/zh_CN-huayan-medium", "请不要取消会议。",
     "9929917bf8cabb26fd528ea44d3a6699c11e87317a14765312420be230be0f3d",
     "d521dc45504a8ccc99e325822b35946dd701840bfb07e3dbb31a40929ed6a82b"),
]


def generate(destination):
    with tempfile.TemporaryDirectory() as work:
        for lang, model, text, weights, config in voices:
            name = Path(work) / Path(model).name
            for extension, digest in [(".onnx", weights), (".onnx.json", config)]:
                url = f"https://huggingface.co/rhasspy/piper-voices/resolve/main/{model}{extension}"
                with urlopen(url, timeout=90) as response:
                    data = response.read()
                if sha256(data).hexdigest() != digest:
                    raise ValueError(f"Unverified fixture input {model}{extension}")
                name.with_suffix(extension).write_bytes(data)
            output = destination / f"hardware-{lang}.wav"
            subprocess.run([sys.executable, "-m", "piper", "-m", str(name.with_suffix(".onnx")),
                            "-f", str(output), "--", text], check=True, timeout=60)
            with wave.open(str(output)) as audio:
                duration = audio.getnframes() / audio.getframerate()
                if not 0.7 < duration < 6 or audio.getnchannels() != 1:
                    raise ValueError(f"Invalid test audio for {lang}")
                print(f"{lang} synthetic test phrase, {duration:.2f}s")


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
