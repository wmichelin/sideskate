#!/usr/bin/env python3
"""Bake SideSkate's original percussion and contact loops as small, mono PCM assets."""
import math
from pathlib import Path
import random
import struct
import wave


RATE = 22050
OUTPUT = Path(__file__).resolve().parents[2] / "assets" / "audio"
TAU = math.tau


def contact_loop(metal):
    """Layer filtered surface grain with wheel chatter or ringing truck metal."""
    rng = random.Random(19 if metal else 12)
    length = int(RATE * 0.84)
    blend = int(RATE * 0.055)
    slow = fast = 0.0
    samples = []
    for n in range(length + blend):
        t = n / RATE
        grain = rng.uniform(-1, 1)
        slow += 0.025 * (grain - slow)
        fast += (0.57 if metal else 0.22) * (grain - fast)
        if metal:
            teeth = (0.58 + 0.18 * math.sin(TAU * 79 * t) + 0.15 * math.sin(TAU * 109 * t))
            ringing = sum(math.sin(TAU * hz * t) for hz in (556, 1289, 1853)) * 0.028
            sample = (fast - slow) * teeth + ringing
        else:
            chatter = 0.50 + 0.32 * math.sin(TAU * 23 * t) ** 2
            sample = (2.5 * slow + 0.60 * fast) * chatter
        samples.append(sample)
    # The loop point joins adjacent samples from the same noise sequence.
    for i in range(blend):
        fraction = i / blend
        samples[i] = samples[length + i] * (1 - fraction) + samples[i] * fraction
    return samples[:length]


def impact(length, knocks, scrape=0.0):
    """Each truck, tail or deck hit excites a short wooden/metal resonance."""
    rng = random.Random(41)
    samples = []
    previous = low = 0.0
    for n in range(int(length * RATE)):
        t = n / RATE
        grain = rng.uniform(-1, 1)
        low += 0.17 * (grain - low)
        sample = 0.0
        for onset, strength, pitch, decay in knocks:
            age = t - onset
            if age < 0:
                continue
            attack = min(age / 0.0015, 1.0)
            body = math.sin(TAU * pitch * age) + 0.48 * math.sin(TAU * pitch * 2.71 * age)
            crack = (grain - previous) * math.exp(-age / 0.006)
            sample += strength * attack * (0.56 * body * math.exp(-age / decay) + 0.74 * crack)
        if t > 0.035:
            sample += scrape * low * min((t - 0.035) * 25, 1.0) * math.exp(-(t - 0.035) / 0.10)
        samples.append(sample * min((length - t) / 0.01, 1.0))
        previous = grain
    return samples


def save(name, samples):
    scale = 25000 / max(abs(s) for s in samples)
    with wave.open(str(OUTPUT / (name + ".wav")), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        out.writeframes(struct.pack("<%dh" % len(samples), *(round(s * scale) for s in samples)))


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    save("wheels", contact_loop(False))
    save("rail", contact_loop(True))
    save("pop", impact(0.13, [(0, 0.9, 370, 0.020), (0.014, 0.35, 880, 0.011)]))
    save("flick", impact(0.12, [(0, 0.35, 980, 0.01)], 1.55))
    save("catch", impact(0.09, [(0, 1, 310, 0.016), (0.012, 0.55, 455, 0.012)]))
    save("landing", impact(0.19, [(0, 1, 170, 0.027), (0.023, 0.83, 230, 0.024)]))
    save("fall", impact(0.47, [(0, 1, 91, 0.065), (0.064, 0.56, 265, 0.028),
                               (0.17, 0.31, 334, 0.020), (0.257, 0.17, 370, 0.014)], 1.25))
