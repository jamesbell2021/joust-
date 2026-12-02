#!/usr/bin/env python3
"""Synthesises the knights' voices into sfx/*.ogg with a formant synthesiser.

A buzzing "vocal cord" source (glottal pulses with jitter and breath noise)
is shaped by three resonators that move between vowel shapes, the classic
Klatt approach. Each knock-off gets an "OOF!" (punched out of the saddle),
each lava death an "AAARGH" that cuts out in a sizzle.

    python3 tools/voices.py      # needs numpy + ffmpeg
"""
import os
import subprocess

import numpy as np

RATE = 44100
rng = np.random.default_rng(1982)

# Vowel formants (F1, F2, F3) in Hz.
V_UH = (640, 1190, 2390)   # "uh" of the punch
V_OO = (330, 870, 2240)    # "oo"
V_AH = (760, 1220, 2600)   # "aah"
V_AW = (570, 840, 2410)    # "aw"


def glottal(f0, jitter=0.02):
    """Pulse train following a per-sample pitch contour, LF-ish pulse shape."""
    n = len(f0)
    f = f0 * (1 + rng.normal(0, jitter, n).cumsum() * 0.002).clip(0.9, 1.1)
    phase = np.cumsum(f / RATE) % 1.0
    open_q = 0.6
    pulse = np.where(phase < open_q, np.sin(np.pi * phase / open_q) ** 2, 0.0)
    # Differentiate: the sharp closure is what gives a voice its buzz.
    return np.diff(pulse, prepend=0.0) * 30


def resonate(x, freqs, bws):
    """Two-pole resonator with per-sample centre frequency (Klatt 1980)."""
    T = 1.0 / RATE
    C = -np.exp(-2 * np.pi * bws * T)
    B = 2 * np.exp(-np.pi * bws * T) * np.cos(2 * np.pi * freqs * T)
    A = 1 - B - C
    y = np.zeros_like(x)
    y1 = y2 = 0.0
    for i in range(len(x)):
        y0 = A[i] * x[i] + B[i] * y1 + C[i] * y2
        y[i] = y0
        y2, y1 = y1, y0
    return y


def glide(a, b, n, curve=1.0):
    t = np.linspace(0, 1, n) ** curve
    return np.array([np.full(n, a[k]) + (b[k] - a[k]) * t for k in range(3)])


def vowel(f0, formants, breath=0.08, bw=(70, 100, 160)):
    n = len(f0)
    src = glottal(f0) + rng.normal(0, breath, n)
    out = np.zeros(n)
    for k, g in zip(range(3), (1.0, 0.7, 0.35)):
        out += resonate(src, formants[k], np.full(n, bw[k], dtype=float)) * g
    return out


def fricative_f(n):
    """The 'f' at the end of oof: soft high hiss."""
    noise = rng.normal(0, 1, n)
    hiss = resonate(noise, np.full(n, 4200.0), np.full(n, 2500.0))
    hiss += 0.5 * resonate(noise, np.full(n, 7000.0), np.full(n, 3000.0))
    return hiss * np.linspace(1, 0, n) ** 1.5


def envelope(n, attack=0.004, release=0.06, shape=1.0):
    e = np.ones(n)
    na, nr = int(attack * RATE), int(release * RATE)
    e[:na] = np.linspace(0, 1, na)
    e[-nr:] *= np.linspace(1, 0, nr) ** shape
    return e


def oof(pitch=130.0, length=0.30, variant=0):
    n = int(length * RATE)
    # Punched: pitch starts high and drops as the air is forced out.
    t = np.linspace(0, 1, n)
    f0 = pitch * (1.35 - 0.5 * t ** 0.7)
    start = [V_UH, V_AW, V_UH, V_AH, V_AW][variant % 5]
    formants = glide(start, V_OO, n, curve=0.5)
    v = vowel(f0, formants, breath=0.12) * envelope(n, 0.002, 0.08)
    # A gut-punch thump under the onset.
    thump = np.sin(2 * np.pi * 70 * t * length) * np.exp(-t * 25) * 0.6
    nf = int(0.11 * RATE)
    f = fricative_f(nf) * 0.25
    out = np.concatenate([v + thump[:n] * np.max(np.abs(v)), f])
    return out


def aargh(pitch=210.0, length=1.0):
    n = int(length * RATE)
    t = np.linspace(0, 1, n)
    vib = 1 + 0.035 * np.sin(2 * np.pi * 6.5 * t * length) * t
    f0 = pitch * (1.0 + 0.25 * np.exp(-t * 6)) * (1 - 0.35 * t) * vib
    formants = glide(V_AH, V_AW, n, curve=1.5)
    v = vowel(f0, formants, breath=0.2, bw=(90, 120, 200))
    v *= envelope(n, 0.01, 0.25) * (1 + 0.3 * t)
    # Sizzle swallows the end of the scream.
    sz = rng.normal(0, 1, n) * (rng.random(n) < 0.3)
    sz = resonate(sz, np.full(n, 3500.0), np.full(n, 4000.0)) * np.clip((t - 0.55) * 3, 0, 1) * np.exp(-np.clip(t - 0.8, 0, 1) * 4)
    return v + sz * np.max(np.abs(v)) * 0.6


def write(name, sig):
    sig = sig / np.max(np.abs(sig)) * 0.89
    k = int(0.003 * RATE)
    sig[-k:] *= np.linspace(1, 0, k)
    pcm = (sig * 32767).astype("<i2").tobytes()
    out = os.path.join(os.path.dirname(__file__), "..", "sfx", name + ".ogg")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "6", out], input=pcm, check=True)
    print(f"{name}.ogg  {len(sig) / RATE:.2f} s")


if __name__ == "__main__":
    for i, (p, l) in enumerate([(120, 0.30), (150, 0.26), (105, 0.34), (175, 0.24), (135, 0.32)]):
        write(f"oof_{i + 1}", oof(p, l, i))
    write("aargh_1", aargh(210, 1.0))
    write("aargh_2", aargh(165, 1.1))
