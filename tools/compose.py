#!/usr/bin/env python3
"""Composes and renders Voxel Joust's three chiptune loops to music/*.ogg.

Pure synthesis (pulse / triangle / noise, like an 80s arcade sound chip),
so the game ships with original music and no licensing questions.
Jingle Bells (Pierpont, 1857) is public domain.

    python3 tools/compose.py      # needs numpy + ffmpeg
"""
import os
import subprocess
import sys

import numpy as np

RATE = 44100
NOTE = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}


def midi(name):
    return 12 * (int(name[-1]) + 1) + NOTE[name[:-1]]


def freq(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def parse(line):
    """'A4:2 R:2 C5:4' -> [(midi or None, sixteenths)]"""
    out = []
    for tok in line.replace("|", " ").split():
        n, d = tok.split(":")
        out.append((None if n == "R" else midi(n), int(d)))
    return out


# ------------------------------------------------------------ instruments

def env(n, a=0.004, r=0.03, sustain=1.0, decay=0.0):
    t = np.arange(n) / RATE
    e = np.full(n, sustain)
    if decay > 0:
        e = sustain + (1 - sustain) * np.exp(-t / decay)
    na, nr = int(a * RATE), int(r * RATE)
    if na:
        e[:na] *= np.linspace(0, 1, na)
    if nr and nr < n:
        e[-nr:] *= np.linspace(1, 0, nr)
    return e


def pulse(f, n, duty=0.5, vib=0.0):
    t = np.arange(n) / RATE
    if vib:
        # delayed vibrato on long notes: the classic chip "sing"
        depth = np.clip((t - 0.15) / 0.2, 0, 1) * vib
        ph = np.cumsum(f * (1 + depth * np.sin(2 * np.pi * 5.5 * t)) / RATE)
    else:
        ph = f * t
    return np.where((ph % 1.0) < duty, 1.0, -1.0)


def tri(f, n):
    ph = (f * np.arange(n) / RATE) % 1.0
    return 4 * np.abs(ph - 0.5) - 1


rng = np.random.default_rng(1982)


def kick(n):
    t = np.arange(n) / RATE
    f = 140 * np.exp(-t * 28) + 42
    return np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.exp(-t * 10)


def snare(n):
    t = np.arange(n) / RATE
    return (rng.uniform(-1, 1, n) * 0.8 + np.sin(2 * np.pi * 190 * t) * 0.4) * np.exp(-t * 18)


def hat(n, open_=False):
    t = np.arange(n) / RATE
    noise = rng.uniform(-1, 1, n)
    noise = np.diff(noise, prepend=0)  # crude high-pass
    return noise * np.exp(-t * (14 if open_ else 55))


def bell(f, n):
    t = np.arange(n) / RATE
    return (np.sin(2 * np.pi * f * t) + 0.5 * np.sin(2 * np.pi * f * 2.76 * t)) * np.exp(-t * 6)


# --------------------------------------------------------------- sequencer

class Song:
    def __init__(self, bpm, bars):
        self.s16 = 60.0 / bpm / 4  # seconds per sixteenth
        self.n = int(round(bars * 16 * self.s16 * RATE))
        self.mix = np.zeros(self.n + RATE)  # spare second for tails, wrapped at the end

    def at(self, step):
        return int(round(step * self.s16 * RATE))

    def add(self, step, sig, gain):
        i = self.at(step)
        self.mix[i:i + len(sig)] += sig * gain

    def melody(self, line, start_bar, voice, gain, octave=0, legato=0.9):
        step = start_bar * 16
        for m, d in parse(line):
            if m is not None:
                n = int(d * self.s16 * RATE * legato)
                self.add(step, voice(freq(m + 12 * octave), n, d), gain)
            step += d

    def render(self):
        out = self.mix[:self.n].copy()
        out[:RATE] += self.mix[self.n:self.n + RATE]  # wrap tails -> seamless loop
        return out


def lead(duty):
    return lambda f, n, d: pulse(f, n, duty, vib=0.012 if d >= 4 else 0.0) * env(n, r=0.04, sustain=0.75, decay=0.08)


def bass_voice(f, n, d):
    return tri(f, n) * env(n, r=0.02)


CHORDS = {
    "Am": ["A2", "C4", "E4", "A4"], "F": ["F2", "A3", "C4", "F4"], "C": ["C3", "E4", "G4", "C5"],
    "G": ["G2", "B3", "D4", "G4"], "E": ["E2", "G#3", "B3", "E4"], "Dm": ["D3", "D4", "F4", "A4"],
    "D7": ["D3", "F#3", "C4", "D4"],
}


def backing(song, chords, start_bar, bass_pattern="pump", arp_gain=0.07, drums="full"):
    for b, ch in enumerate(chords):
        bar = (start_bar + b) * 16
        root = midi(CHORDS[ch][0])
        tones = [midi(x) for x in CHORDS[ch][1:]]
        # Bass
        if bass_pattern == "pump":
            for k in range(8):
                m = root + (12 if k % 2 else 0)
                n = int(2 * song.s16 * RATE * 0.8)
                song.add(bar + k * 2, tri(freq(m), n) * env(n, r=0.02), 0.32)
        else:  # half notes
            for k in range(2):
                n = int(8 * song.s16 * RATE * 0.95)
                song.add(bar + k * 8, tri(freq(root), n) * env(n, r=0.05), 0.32)
        # Arpeggio, 16ths, thin pulse
        if arp_gain:
            for k in range(16):
                m = tones[[0, 1, 2, 1][k % 4]] + 12
                n = int(song.s16 * RATE * 0.85)
                song.add(bar + k, pulse(freq(m), n, 0.125) * env(n, r=0.01, sustain=0.5, decay=0.03), arp_gain)
        # Drums
        if drums == "full":
            for k in (0, 6, 8, 11):
                song.add(bar + k, kick(int(0.25 * RATE)), 0.55)
            for k in (4, 12):
                song.add(bar + k, snare(int(0.2 * RATE)), 0.22)
            for k in range(0, 16, 2):
                song.add(bar + k, hat(int(0.08 * RATE), open_=(k == 14)), 0.07)
        elif drums == "light":
            song.add(bar, kick(int(0.25 * RATE)), 0.4)
            song.add(bar + 8, kick(int(0.25 * RATE)), 0.3)
            for k in range(2, 16, 4):
                song.add(bar + k, hat(int(0.06 * RATE)), 0.05)


# -------------------------------------------------------------- the tracks

def match_theme():
    """'Lance Up!' - 150 bpm, A minor, the in-match loop."""
    s = Song(150, 32)
    A = "A4:2 C5:2 E5:2 A5:4 G5:2 E5:2 C5:2 | F5:3 E5:1 C5:2 A4:2 C5:4 R:4 | E5:2 G5:2 C6:4 B5:2 G5:2 E5:2 G5:2 | D5:4 G5:4 B4:4 R:4"
    A2 = "A4:2 C5:2 E5:2 A5:4 G5:2 E5:2 C5:2 | F5:3 E5:1 C5:2 A4:2 C5:4 F5:4 | E5:2 G5:2 C6:4 D6:2 C6:2 B5:2 G5:2 | B5:4 A5:4 G#5:4 E5:4"
    B = "F5:4 A5:4 C6:6 A5:2 | G5:4 B5:4 D6:6 B5:2 | C6:2 B5:2 A5:2 E5:2 A5:4 C6:4 | B5:4 A5:2 G5:2 E5:8"
    B2 = "F5:4 A5:4 C6:6 A5:2 | G5:4 B5:4 D6:6 F6:2 | E6:2 D6:2 C6:2 A5:2 E6:4 C6:4 | B5:4 G#5:4 A5:8"
    intro = ["Am", "F", "C", "G"]
    vA = ["Am", "F", "C", "G"]
    vA2 = ["Am", "F", "C", "E"]
    vB = ["F", "G", "Am", "E"]
    # 0-3 intro (no lead), 4-11 A A2, 12-19 B B2, 20-27 A A2 (octave doubled), 28-31 outro -> loops to intro
    backing(s, intro, 0, drums="light")
    backing(s, vA + vA2, 4)
    s.melody(A, 4, lead(0.25), 0.16)
    s.melody(A2, 8, lead(0.25), 0.16)
    backing(s, vB + vB, 12)
    s.melody(B, 12, lead(0.5), 0.13)
    s.melody(B2, 16, lead(0.5), 0.13)
    backing(s, vA + vA2, 20)
    s.melody(A, 20, lead(0.25), 0.15)
    s.melody(A2, 24, lead(0.25), 0.15)
    s.melody(A, 20, lead(0.125), 0.06, octave=-1)
    s.melody(A2, 24, lead(0.125), 0.06, octave=-1)
    backing(s, ["Am", "F", "G", "E"], 28, drums="light")
    return s.render()


def menu_theme():
    """'Above the Magma' - 104 bpm, the menu and lobby loop: moody, roomy."""
    s = Song(104, 16)
    prog = ["Am", "F", "C", "E", "Am", "F", "Dm", "E"]
    lead_line = ("E5:6 D5:2 C5:4 B4:4 | A4:8 C5:4 E5:4 | G5:6 F5:2 E5:4 C5:4 | B4:12 R:4 |"
                 " E5:6 D5:2 C5:4 E5:4 | A5:8 G5:4 F5:4 | F5:6 E5:2 D5:4 F5:4 | E5:8 G#4:4 B4:4")
    backing(s, prog + prog, 0, bass_pattern="half", arp_gain=0.06, drums="light")
    s.melody(lead_line, 8, lead(0.5), 0.13, legato=0.97)
    # Echo of the lead an octave down, one eighth late - fakes a reverb tail.
    s.melody("R:2 " + lead_line, 8, lead(0.25), 0.04, octave=-1, legato=0.97)
    return s.render()


def xmas_theme():
    """'Jingle Joust' - Jingle Bells chorus (public domain) as a 168 bpm chip romp."""
    s = Song(168, 32)
    verse = ("E5:4 E5:4 E5:8 | E5:4 E5:4 E5:8 | E5:4 G5:4 C5:6 D5:2 | E5:16 |"
             " F5:4 F5:4 F5:6 F5:2 | F5:4 E5:4 E5:4 E5:2 E5:2 | E5:4 D5:4 D5:4 E5:4 | D5:8 G5:8 |"
             " E5:4 E5:4 E5:8 | E5:4 E5:4 E5:8 | E5:4 G5:4 C5:6 D5:2 | E5:16 |"
             " F5:4 F5:4 F5:6 F5:2 | F5:4 E5:4 E5:4 E5:2 E5:2 | G5:4 G5:4 F5:4 D5:4 | C5:16")
    chords = ["C", "C", "C", "C", "F", "C", "D7", "G", "C", "C", "C", "C", "F", "C", "G", "C"]
    backing(s, chords + chords, 0, arp_gain=0.05)
    s.melody(verse, 0, lead(0.5), 0.15)
    s.melody(verse, 16, lead(0.25), 0.15)
    s.melody(verse, 16, lead(0.125), 0.05, octave=1)
    # Sleigh bells on every eighth, a glockenspiel answer on the off-beats.
    for k in range(0, 32 * 16, 2):
        s.add(k, hat(int(0.12 * RATE), open_=True) * np.sin(np.linspace(0, 400, int(0.12 * RATE))), 0.05)
    for b, ch in enumerate(chords + chords):
        top = midi(CHORDS[ch][-1]) + 12
        s.add(b * 16 + 6, bell(freq(top), int(0.6 * RATE)), 0.06)
        s.add(b * 16 + 14, bell(freq(top + 7), int(0.6 * RATE)), 0.05)
    return s.render()


def write(name, sig):
    sig = sig / np.max(np.abs(sig)) * 0.89  # peak about -1 dB
    # 4 ms fades at the seam so the loop point can never click.
    k = int(0.004 * RATE)
    sig[:k] *= np.linspace(0, 1, k)
    sig[-k:] *= np.linspace(1, 0, k)
    pcm = (sig * 32767).astype("<i2").tobytes()
    out = os.path.join(os.path.dirname(__file__), "..", "music", name + ".ogg")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "5", out], input=pcm, check=True)
    print(f"{name}.ogg  {len(sig) / RATE:.1f} s")


if __name__ == "__main__":
    write("menu", menu_theme())
    write("match", match_theme())
    write("match_xmas", xmas_theme())
