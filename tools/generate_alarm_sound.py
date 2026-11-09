"""Generate Grigoraș's original three-note alarm, without external audio assets.

PCM16 mono, 44.1 kHz, three warm ascending chimes followed by a quiet gap.
The gap belongs to the file so native PlaySound's loop has a gentle cadence.
Run from any directory; this script never plays the result.
"""
from math import cos, exp, pi, sin
from pathlib import Path
import struct
import wave

RATE = 44_100
DURATION = 3.0
NOTES = ((0.10, 523.251, 0.44), (0.63, 659.255, 0.44), (1.16, 783.991, 0.68))
OUTPUT = Path(__file__).resolve().parents[1] / "windows/runner/resources/alarm.wav"


def synthesize() -> bytes:
    samples = []
    for index in range(round(RATE * DURATION)):
        time = index / RATE
        sample = 0.0
        for onset, frequency, duration in NOTES:
            local = time - onset
            if not 0 <= local < duration:
                continue
            # Raised-cosine attack/release avoids clicks at file and note edges.
            attack = min(1.0, local / 0.012)
            release = min(1.0, (duration - local) / 0.10)
            envelope = (0.5 - 0.5 * cos(pi * attack)) * (0.5 - 0.5 * cos(pi * release))
            envelope *= exp(-1.6 * local)
            phase = 2 * pi * frequency * local
            timbre = (sin(phase) + 0.16 * sin(2 * phase) + 0.05 * sin(3 * phase)) / 1.21
            sample += 0.62 * envelope * timbre
        samples.append(round(max(-1.0, min(1.0, sample)) * 32767))
    return struct.pack(f"<{len(samples)}h", *samples)


def main() -> None:
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    payload = synthesize()
    with wave.open(str(OUTPUT), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(RATE)
        output.writeframes(payload)
    print(f"Generated {OUTPUT}: {DURATION:.1f}s PCM16 mono at {RATE} Hz")


if __name__ == "__main__":
    main()
