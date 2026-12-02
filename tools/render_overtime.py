"""Render Mandatory Overtime, the original Rumble score (Python, NumPy, FFmpeg)."""
from pathlib import Path
import subprocess

import numpy as np


RATE = 44100
STEP = 60 / 128 / 4
rng = np.random.default_rng(818)
mix = np.zeros((RATE * 60, 2))


def put(step, sound, pan=0):
    start = round(step * STEP * RATE) % len(mix)
    stereo = sound[:, None] * np.sqrt([1 - pan, 1 + pan])
    n = min(len(sound), len(mix) - start)
    mix[start:start + n] += stereo[:n]
    mix[:len(sound) - n] += stereo[n:]


def string(t, freq, phase):
    return sum(np.sin(2 * np.pi * (freq * t + phase) * h)
               * np.exp(-t * h * 1.8) / h for h in range(1, 12))


def riff(step, note, length, guitars=True):
    t = np.arange(round(length * STEP * RATE)) / RATE
    env = np.minimum(t * 380, 1) * np.minimum((t[-1] - t) * 60, 1)
    f = 55 * 2 ** (note / 12)
    put(step, .28 * env * np.tanh(1.8 * string(t, f / 2, 0)))
    if guitars:
        for pan, tuning in [(-.72, .998), (.72, 1.002)]:
            root = string(t, f * tuning, rng.uniform(0, .05))
            fifth = string(t, f * tuning * 1.5, .03)
            drive = np.tanh(3.8 * (root + .8 * fifth))
            cab = np.convolve(drive, [.08, .18, .30, .25, .14, .05], mode="same")
            put(step + (.028 if pan > 0 else 0), .19 * cab * env, pan)


def drum(step, kind, level=1):
    t = np.arange(round(RATE * .38)) / RATE
    noise = rng.normal(size=len(t))
    bright = np.diff(noise, prepend=0)
    if kind == "kick":
        sound = .68 * np.sin(2*np.pi*(47*t + 1.9*(1-np.exp(-40*t)))) * np.exp(-17*t)
        sound += .07 * bright * np.exp(-220*t)
    elif kind == "cabinet":
        sound = sum(.12*np.sin(2*np.pi*f*t)*np.exp(-18*t) for f in [145, 211, 319])
        sound += .23 * noise * np.exp(-33*t)
    elif kind == "stapler":
        sound = .13 * bright * (np.exp(-260*t) + .65*np.exp(-240*abs(t-.028)))
    else:
        sound = .084 * bright * np.exp(-(24 if kind == "open" else 95)*t)
    put(step, level * sound, .32 if kind == "stapler" else -.24 if kind == "hat" else 0)


def render():
    for bar in range(32):
        s = bar * 16
        sparse = 16 <= bar < 20
        root = ([0, 0, 3, 1] if bar < 8 or bar >= 24 else [0, 6, 5, 1])[bar % 4]
        phrase = [(0, 0, 2.6), (3, 0, .7), (6, 0, 1.3), (8, 7, 2.6),
                  (11, 6, .8), (13, 3, 1.5)]
        if bar % 2:
            phrase = [(0, 0, 1.4), (2, 0, .8), (4, 0, 3.2), (9, 1, 1.5),
                      (12, 0, .8), (14, -2, 1.6)]
        for beat, note, length in phrase:
            riff(s + beat, root + note, length, not sparse)
        for beat in ([0, 8, 11] if sparse else [0, 3, 6, 8, 10, 14, 15]):
            drum(s + beat, "kick", .74 if beat in [3, 10, 15] else 1)
        for beat in ([8] if sparse else [4, 12]):
            drum(s + beat, "cabinet")
        for beat in range(0, 16, 2):
            drum(s + beat, "open" if beat == 14 and bar % 2 else "hat", .72 if beat % 4 else 1)
        for beat in [3, 11, 14]:
            drum(s + beat, "stapler", 1.2 if sparse else .6)
        if bar % 8 == 7:
            for beat in [12.75, 13.5, 14.5, 15.25]:
                drum(s + beat, "cabinet", .55)
    dest = Path(__file__).resolve().parents[1] / "assets/audio/music/mandatory_overtime.ogg"
    dest.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.tanh(mix * 1.35)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE),
                    "-ac", "2", "-i", "-", "-c:a", "libvorbis", "-q:a", "5", str(dest)],
                   input=(pcm * (.89 / abs(pcm).max())).astype("<f4").tobytes(), check=True)


if __name__ == "__main__":
    render()
