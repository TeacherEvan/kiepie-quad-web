#!/usr/bin/env python3
"""Procedural sound-effect generator for the Kiepie Quad combat game.

Pure stdlib (wave, math, random, struct, os, hashlib, json) — no numpy, no
ffmpeg, no samples. Every sound is synthesised sample-by-sample at 22.05 kHz /
mono / 16-bit PCM so the resulting WAVs are tiny enough for the Web export.

Run from anywhere::

    python3 godot/assets/sfx/generate_sfx.py
    KIEPIE_SFX_OUT=/tmp/staged python3 godot/assets/sfx/generate_sfx.py

The WAVs are written next to this script by default. Re-running is deterministic
(fixed seed), so regenerating the pack never produces a surprise diff.

Design notes
------------
* One-shots are layered, not single oscillators: a noise transient/crack, a
  saturated pitch-dropping body, and a filtered tail are mixed in per sound.
* ``engine_loop.wav`` is built from components that are all periodic over the
  2.0 s buffer (harmonic frequencies are integer multiples of 21 Hz and the
  noise is circularly low-passed with wrap-around windows). Boundary samples
  are zero and the last sample is explicitly set equal to the first, so the
  loop seam has no click and no fade dip.
"""

import hashlib
import json
import math
import os
import random as _random_module
import struct
import wave
from pathlib import Path

DEFAULT_SEED = 20261117
_ACTIVE_RNG = _random_module.Random(DEFAULT_SEED)
random = _ACTIVE_RNG

SR = 22050  # Hz — compact mono assets with clear transients through 11 kHz
OUT_DIR = os.path.dirname(os.path.abspath(__file__))

TAU = 2.0 * math.pi


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------
def one_pole_lp(prev, value, cutoff_hz):
    """One-pole low-pass step; cutoff may vary per sample."""
    a = math.exp(-TAU * max(20.0, cutoff_hz) / SR)
    return prev + (1.0 - a) * (value - prev)


def clamp(v):
    return -1.0 if v < -1.0 else (1.0 if v > 1.0 else v)


def soft_clip(x, drive=1.0):
    """Gentle tanh saturation — adds punch and keeps peaks bounded."""
    return math.tanh(drive * x) / math.tanh(drive) if drive > 0.0 else x


def write_wav(filename, samples, target_peak=0.96):
    """Normalise to target_peak, quantise to int16 and write a mono WAV atomically."""
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = target_peak / peak
    pcm = bytearray()
    for s in samples:
        pcm.extend(struct.pack("<h", int(clamp(s * scale) * 32767.0)))
    path = os.path.join(OUT_DIR, filename)
    tmp_path = path + ".tmp"
    with wave.open(tmp_path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(bytes(pcm))
    os.replace(tmp_path, path)
    return path


def circular_lowpass(src, width):
    """Moving average with wrap-around indices => output stays periodic."""
    n = len(src)
    doubled = src + src
    prefix = [0.0] * (2 * n + 1)
    for i, v in enumerate(doubled):
        prefix[i + 1] = prefix[i] + v
    out = [0.0] * n
    for i in range(n):
        hi = i + n                       # window ends at src[i] in the 2nd copy
        lo = hi - width + 1
        out[i] = (prefix[hi + 1] - prefix[lo]) / width
    return out


def add_noise_tick(out, start_s, dur_s, amp, tau):
    """Add a tiny exponentially decaying white-noise tick at start_s."""
    n = len(out)
    start = int(start_s * SR)
    length = min(int(dur_s * SR), n - start)
    if length <= 0:
        return
    for j in range(length):
        t = j / SR
        out[start + j] += amp * random.uniform(-1.0, 1.0) * math.exp(-t / tau)


# ---------------------------------------------------------------------------
# 1. cannon fire — sharp crack + saturated thump + breech clack
# ---------------------------------------------------------------------------
def cannon_fire():
    n = int(SR * 0.26)
    out = [0.0] * n
    phase = 0.0
    lp = 0.0
    hp_lp = 0.0
    for i in range(n):
        t = i / SR
        # falling body tone: 150 Hz -> 52 Hz, saturated for punch
        freq = 52.0 + 98.0 * math.exp(-t / 0.050)
        phase += TAU * freq / SR
        body = soft_clip(math.sin(phase) * math.exp(-t / 0.060), 2.4)
        # bright noise crack whose brightness collapses quickly
        brightness = 700.0 + 5200.0 * math.exp(-t / 0.020)
        white = random.uniform(-1.0, 1.0)
        lp = one_pole_lp(lp, white, brightness)
        crack = 3.4 * lp * math.exp(-t / 0.026)
        # high-passed blast transient in the first few ms
        hp_lp = one_pole_lp(hp_lp, white, 2400.0)
        transient = (white - hp_lp) * 2.6 * math.exp(-t / 0.0035)
        out[i] = 0.95 * body + 0.62 * crack + 0.55 * transient
    # mechanical breech clack ~33 ms in: two inharmonic metal partials
    start = int(0.033 * SR)
    for j in range(int(0.020 * SR)):
        idx = start + j
        if idx >= n:
            break
        tj = j / SR
        env = math.exp(-tj / 0.0040)
        out[idx] += 0.30 * env * (
            0.55 * math.sin(TAU * 2240.0 * tj)
            + 0.35 * math.sin(TAU * 3510.0 * tj)
            + 0.45 * random.uniform(-1.0, 1.0) * math.exp(-tj / 0.0012)
        )
    return out


# ---------------------------------------------------------------------------
# 2. impact — metallic clang + thud + spark crackle
# ---------------------------------------------------------------------------
def impact():
    n = int(SR * 0.22)
    out = [0.0] * n
    # deliberately inharmonic metal partials, faster decay up the spectrum
    partials = [
        (512.0, 0.160, 1.00),
        (811.0, 0.110, 0.78),
        (1293.0, 0.070, 0.60),
        (1897.0, 0.045, 0.44),
        (2563.0, 0.028, 0.32),
        (3319.0, 0.018, 0.22),
    ]
    for i in range(n):
        t = i / SR
        bend = 1.0 - 0.03 * min(1.0, t / 0.09)  # tiny downward chirp
        v = 0.0
        for freq, tau, amp in partials:
            v += amp * math.sin(TAU * freq * bend * t) * math.exp(-t / tau)
        ring = 1.0 + 0.16 * math.sin(TAU * 13.0 * t)
        thud = 0.55 * math.sin(TAU * (65.0 + 45.0 * math.exp(-t / 0.020)) * t) \
            * math.exp(-t / 0.040)
        out[i] = 0.86 * v * ring + thud
    # hard initial contact transient
    add_noise_tick(out, 0.0, 0.006, 0.9, 0.0016)
    # sparse sparks: random very short high-noise bursts in the first 150 ms
    for _ in range(34):
        start = random.randrange(0, int(0.15 * SR))
        amp = random.uniform(0.12, 0.40)
        tau = random.uniform(0.0015, 0.0045)
        for j in range(int(0.016 * SR)):
            idx = start + j
            if idx >= n:
                break
            out[idx] += 0.55 * amp * random.uniform(-1.0, 1.0) * math.exp(-(j / SR) / tau)
    return out


# ---------------------------------------------------------------------------
# 3. explosion — sub boom + broadband crack + rolling dark tail + debris
# ---------------------------------------------------------------------------
def explosion():
    n = int(SR * 1.05)
    out = [0.0] * n
    phase = 0.0
    lp = 0.0
    for i in range(n):
        t = i / SR
        # low boom: 78 Hz falling toward 27 Hz, saturated
        freq = 27.0 + 51.0 * math.exp(-t / 0.11)
        phase += TAU * freq / SR
        boom = soft_clip(math.sin(phase) * math.exp(-t / 0.19), 1.8)
        sub = math.sin(TAU * 38.0 * t) * math.exp(-t / 0.36) * 0.42
        # noise tail darkens from ~3 kHz to ~260 Hz as it fades
        lp = one_pole_lp(lp, random.uniform(-1.0, 1.0),
                         260.0 + 2900.0 * math.exp(-t / 0.20))
        tail = 2.4 * lp * math.exp(-t / 0.40)
        tail *= 0.74 + 0.26 * math.sin(TAU * 6.5 * t)  # slow rumble
        # initial broadband crack
        crack = random.uniform(-1.0, 1.0) * math.exp(-t / 0.014)
        out[i] = 0.84 * boom + 0.40 * sub + 0.56 * tail + 0.55 * crack
    # debris crackle: tiny random ticks during the tail
    for _ in range(85):
        start = int(random.uniform(0.10, 0.80) * SR)
        amp = random.uniform(0.06, 0.32) * (1.0 - start / n * 0.6)
        tau = random.uniform(0.0015, 0.004)
        for j in range(int(0.012 * SR)):
            idx = start + j
            if idx >= n:
                break
            out[idx] += amp * random.uniform(-1.0, 1.0) * math.exp(-(j / SR) / tau)
    # soft ceiling / glue
    for i in range(n):
        out[i] = soft_clip(out[i], 1.35)
    return out


# ---------------------------------------------------------------------------
# 4. pop — cartoon bubble pop (squeaky pitch drop + click)
# ---------------------------------------------------------------------------
def pop():
    n = int(SR * 0.22)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SR
        freq = 190.0 + 460.0 * math.exp(-t / 0.040)   # squeaky pitch drop
        vib = 1.0 + 0.07 * math.sin(TAU * 27.0 * t)   # cartoon wobble
        phase += TAU * freq * vib / SR
        env = math.exp(-t / 0.048) * min(1.0, t / 0.002) * min(1.0, (0.22 - t) / 0.012)
        tone = math.sin(phase)
        tone += 0.35 * math.sin(phase * 2.02) * math.exp(-t / 0.030)
        out[i] = 0.78 * tone * env
    add_noise_tick(out, 0.0, 0.010, 0.55, 0.0015)
    for i in range(n):
        out[i] = soft_clip(out[i], 1.3)
    return out


def pickup():
    n = int(SR * 0.4)
    out = [0.0] * n
    notes = [
        (523.25, 0.000, 0.20),   # C5
        (659.25, 0.055, 0.20),   # E5
        (783.99, 0.110, 0.23),   # G5
        (1046.50, 0.165, 0.30),  # C6
    ]
    # bell-like partial ratios: fundamental, octave, minor third-ish, etc.
    partials = [(1.0, 1.0), (2.0, 0.34), (2.76, 0.22), (4.07, 0.14), (5.40, 0.09)]
    for freq, start, tau in notes:
        s = int(start * SR)
        for i in range(s, n):
            t = (i - s) / SR
            if t > 0.34:
                break
            env = math.exp(-t / tau) * min(1.0, t / 0.005)
            v = 0.0
            for ratio, amp in partials:
                v += amp * math.sin(TAU * freq * ratio * t) * math.exp(-t * (ratio - 1.0) * 4.0)
            out[i] += env * v * 0.55
    # sparkle: light filtered noise shimmer on the arpeggio
    lp = 0.0
    for i in range(n):
        t = i / SR
        lp = one_pole_lp(lp, random.uniform(-1.0, 1.0), 5200.0)
        out[i] += 0.06 * lp * math.exp(-t / 0.18) * min(1.0, t / 0.02)
        remain = 0.4 - t
        out[i] *= min(1.0, remain / 0.05)
    return out


# ---------------------------------------------------------------------------
# 5. turbo — band-passed whoosh with pitch sweep and boost pulse
# ---------------------------------------------------------------------------
def turbo():
    n = int(SR * 0.62)
    out = [0.0] * n
    x1 = x2 = y1 = y2 = 0.0
    phase = 0.0
    for i in range(n):
        t = i / SR
        u = t / 0.62
        sweep = math.sin(math.pi * u) ** 1.25          # 0 -> 1 -> 0
        center = 280.0 + 2400.0 * sweep
        q = 1.6
        w0 = TAU * center / SR
        alpha = math.sin(w0) / (2.0 * q)
        a0 = 1.0 + alpha
        b0 = alpha / a0
        b2 = -alpha / a0
        a1 = (-2.0 * math.cos(w0)) / a0
        a2 = (1.0 - alpha) / a0
        x = random.uniform(-1.0, 1.0)
        y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, x
        y2, y1 = y1, y
        phase += TAU * (170.0 + 760.0 * sweep) / SR
        env = math.sin(math.pi * u) ** 0.62
        boost = 0.30 * math.sin(TAU * (55.0 + 25.0 * sweep) * t) * math.sin(math.pi * u) ** 2.0
        out[i] = env * (1.65 * y + 0.26 * math.sin(phase)) + boost
    return out


# ---------------------------------------------------------------------------
# 6. kill — two-note power sting with thump, chorus, flash tail
# ---------------------------------------------------------------------------
def kill():
    n = int(SR * 0.55)
    out = [0.0] * n
    # punchy low thump under the first note
    for i in range(int(0.12 * SR)):
        t = i / SR
        out[i] += 0.62 * math.sin(TAU * (62.0 + 58.0 * math.exp(-t / 0.030)) * t) \
            * math.exp(-t / 0.040)

    notes = [
        (587.33, 0.000, 0.18, 0.90),  # D5, short
        (880.00, 0.140, 0.40, 1.00),  # A5, longer resolution
    ]
    for freq, start, tau, amp in notes:
        s = int(start * SR)
        for i in range(s, n):
            t = (i - s) / SR
            if t > 0.45:
                break
            env = min(1.0, t / 0.004) * math.exp(-t / tau)
            w = TAU * freq * t
            # detuned saw stack: richer, chorus-like
            v = 0.0
            for detune in (-0.004, 0.0, 0.004):
                wd = w * (1.0 + detune)
                v += math.sin(wd) + 0.42 * math.sin(2 * wd) + 0.26 * math.sin(3 * wd) \
                    + 0.15 * math.sin(4 * wd) + 0.08 * math.sin(5 * wd)
            out[i] += amp * env * v * 0.30
    # bright flash tail after the last note
    lp = 0.0
    for i in range(n):
        t = i / SR
        white = random.uniform(-1.0, 1.0)
        lp = one_pole_lp(lp, white, 6000.0)
        flash = lp * 0.35 * math.exp(-max(0.0, t - 0.15) / 0.10) * (1.0 if t >= 0.15 else 0.0)
        out[i] += flash
        remain = 0.55 - t
        out[i] *= min(1.0, remain / 0.04)
    return out


# ---------------------------------------------------------------------------
# 7. UI click — soft tactile click for menu buttons
# ---------------------------------------------------------------------------
def ui_click():
    n = int(SR * 0.07)
    out = [0.0] * n
    for i in range(n):
        t = i / SR
        nz = random.uniform(-1.0, 1.0) * math.exp(-t / 0.0028)
        ping1 = math.sin(TAU * 1550.0 * t) * math.exp(-t / 0.016)
        ping2 = 0.45 * math.sin(TAU * 2340.0 * t) * math.exp(-t / 0.010)
        out[i] = 0.42 * nz + 0.46 * ping1 + 0.22 * ping2
        remain = 0.07 - t
        out[i] *= min(1.0, remain / 0.010)
    return out


# ---------------------------------------------------------------------------
# 8. respawn — rising beam + shimmer + air sweep
# ---------------------------------------------------------------------------
def respawn():
    n = int(SR * 0.5)
    out = [0.0] * n
    phase = 0.0
    lp = 0.0
    for i in range(n):
        t = i / SR
        u = t / 0.5
        freq = 300.0 + 1250.0 * (u ** 0.75)
        phase += TAU * freq / SR
        beam = math.sin(phase * (1.0 + 0.006 * math.sin(TAU * 11.0 * t)))
        shimmer = 0.50 * math.sin(phase * 2.01) + 0.30 * math.sin(phase * 3.03 + 0.7)
        trem = 0.75 + 0.25 * math.sin(TAU * 17.0 * t)
        lp = one_pole_lp(lp, random.uniform(-1.0, 1.0), 600.0 + 3600.0 * u)
        env = min(1.0, t / 0.06) * min(1.0, (0.5 - t) / 0.14)
        out[i] = env * (0.55 * beam + 0.25 * trem * shimmer + 0.30 * lp)
    # soft final chime at 0.32 s
    start = int(0.32 * SR)
    for j in range(n - start):
        t = j / SR
        out[start + j] += 0.22 * math.sin(TAU * 1568.0 * t) * math.exp(-t / 0.07) * min(1.0, t / 0.004)
    return out


# ---------------------------------------------------------------------------
# 9. dink — crisp metallic ping for light/soft impacts
# ---------------------------------------------------------------------------
def dink():
    n = int(SR * 0.07)
    out = [0.0] * n
    for i in range(n):
        t = i / SR
        ramp = min(1.0, t / 0.002) * min(1.0, (0.07 - t) / 0.014)
        ping = math.sin(TAU * (2100.0 + 1200.0 * math.exp(-t / 0.035)) * t) * math.exp(-t / 0.090)
        hi = 0.40 * math.sin(TAU * 3720.0 * t) * math.exp(-t / 0.035)
        hi2 = 0.22 * math.sin(TAU * 5140.0 * t) * math.exp(-t / 0.022)
        out[i] = ramp * (0.55 * ping + hi + hi2)
    add_noise_tick(out, 0.0, 0.005, 0.30, 0.0010)
    return out


# ---------------------------------------------------------------------------
# 9b. scrape — low-velocity slide rumble (wheels scraping ground) with grit
# ---------------------------------------------------------------------------
def scrape():
    n = int(SR * 0.35)
    out = [0.0] * n
    phase = 0.0
    lp = 0.0
    for i in range(n):
        t = i / SR
        u = min(1.0, t / 0.35)
        ramp = min(1.0, t / 0.003) * min(1.0, (0.35 - t) / 0.015)
        sweep = 720.0 - 620.0 * u
        white = random.uniform(-1.0, 1.0)
        lp = one_pole_lp(lp, white, sweep)
        # gritty amplitude modulation (irregular road bite)
        grit = 0.72 + 0.28 * abs(math.sin(TAU * (43.0 - 17.0 * u) * t))
        out[i] = 0.42 * lp * grit
        phase += TAU * (0.55 * sweep + 45.0) / SR
        out[i] = ramp * (out[i] + 0.20 * math.sin(phase) * math.exp(-t / 0.9))
    return out


# ---------------------------------------------------------------------------
# 10. engine loop — 2.0 s seamless quad rumble
# ---------------------------------------------------------------------------
def engine_loop():
    n = int(SR * 2.0)
    f0 = 21.0  # 42 whole cycles in 2 s -> every harmonic is periodic
    harmonics = [
        (1, 0.34), (2, 0.72), (3, 0.46), (4, 0.56), (5, 0.26),
        (6, 0.34), (7, 0.17), (8, 0.22), (10, 0.13), (12, 0.10),
        (16, 0.06), (20, 0.035),
    ]
    # white noise -> three wrap-around moving averages = circular rumble
    noise = [random.uniform(-1.0, 1.0) for _ in range(n)]
    noise = circular_lowpass(noise, 5)
    noise = circular_lowpass(noise, 7)
    noise = circular_lowpass(noise, 9)
    noise = [v * 6.0 for v in noise]
    edge = min(64, n // 4)  # zero-taper the noise at the loop boundary only

    out = [0.0] * n
    for i in range(n):
        t = i / SR
        # quadratic firing pulse train: two pulses per crank cycle
        fire = 0.5 + 0.5 * math.cos(TAU * f0 * t)
        am = 0.64 + 0.36 * fire
        v = 0.0
        for h, amp in harmonics:
            v += amp * math.sin(TAU * f0 * h * t)
        # subharmonic lump (half crank frequency) adds quad weight
        sub = 0.20 * math.sin(TAU * 0.5 * f0 * t)
        # intake whine riding high
        whine = 0.05 * math.sin(TAU * f0 * 24.0 * t)
        nz = noise[i]
        if i < edge:
            nz *= i / edge
        elif i >= n - edge:
            nz *= (n - 1 - i) / edge
        out[i] = am * (v + 0.24 * nz) + sub + whine

    mean = sum(out) / n
    out = [s - mean for s in out]
    # force the seam: boundary is silent (taper) and last sample equals first
    out[0] = 0.0
    out[-1] = out[0]
    return out


SOUNDS = [
    ("cannon_fire.wav", cannon_fire, 0.96),
    ("impact.wav", impact, 0.96),
    ("explosion.wav", explosion, 0.96),
    ("pop.wav", pop, 0.92),
    ("pickup.wav", pickup, 0.94),
    ("turbo.wav", turbo, 0.92),
    ("kill.wav", kill, 0.95),
    ("ui_click.wav", ui_click, 0.85),
    ("respawn.wav", respawn, 0.92),
    ("engine_loop.wav", engine_loop, 0.70),  # quieter: it loops forever
    ("dink.wav", dink, 0.85),
    ("scrape.wav", scrape, 0.85),
]


def generate_pack(output_dir, seed=DEFAULT_SEED):
    """Generate the deterministic twelve-sound candidate and return measurements."""
    global random, OUT_DIR
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    previous_out_dir = OUT_DIR
    previous_rng = random
    OUT_DIR = str(output_dir)
    random = _random_module.Random(seed)
    manifest = {}
    try:
        for filename, fn, target_peak in SOUNDS:
            samples = fn()
            if filename != "engine_loop.wav":
                # Short cosine edge fades are inaudible while guaranteeing silence at file boundaries.
                fade = min(int(0.004 * SR), len(samples) // 2)
                for i in range(fade):
                    gain = 0.5 - 0.5 * math.cos(math.pi * i / fade)
                    samples[i] *= gain
                    samples[-1 - i] *= gain
            write_wav(filename, samples, target_peak)
            destination = output_dir / filename
            with wave.open(str(destination), "rb") as wav:
                pcm = wav.readframes(wav.getnframes())
                frames = wav.getnframes()
            values = struct.unpack("<%dh" % frames, pcm)
            actual_peak = max(abs(v) for v in values) / 32768.0
            rms = math.sqrt(sum(v * v for v in values) / len(values)) / 32768.0
            manifest[filename] = {
                "sample_rate": SR, "channels": 1,
                "duration_s": frames / SR, "frames": frames,
                "bytes": destination.stat().st_size,
                "peak": actual_peak, "rms": rms,
                "sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
            }
        manifest_path = output_dir / "manifest.json"
        manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    finally:
        OUT_DIR = previous_out_dir
        random = previous_rng
    return manifest


def main():
    out_dir = Path(os.environ.get("KIEPIE_SFX_OUT", OUT_DIR))
    print("Generating Kiepie Quad SFX into", out_dir)
    manifest = generate_pack(out_dir, seed=DEFAULT_SEED)
    for filename, info in manifest.items():
        print("  %-18s %7d bytes" % (filename, info["bytes"]))
    print("Done: %d WAVs @ %d Hz mono 16-bit" % (len(SOUNDS), SR))


if __name__ == "__main__":
    main()
