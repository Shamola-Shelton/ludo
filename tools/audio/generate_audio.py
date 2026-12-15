"""Synthesises every sound effect and the two music loops as WAV files.

Original audio, no samples, so there is nothing to license. Needs NumPy.
Run:  python tools/audio/generate_audio.py
Writes client/assets/audio/*.wav (mono, 16 bit).
"""
import os
import wave

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "client", "assets", "audio")
SR = 32000
rng = np.random.default_rng(7)


def t(dur):
    return np.arange(int(SR * dur)) / SR


def decay(n, rate):
    return np.exp(-np.arange(n) / SR * rate)


def tone(freq, dur, rate=8.0, partials=((1, 1.0),), attack=0.004):
    x = t(dur)
    y = sum(a * np.sin(2 * np.pi * freq * m * x) * np.exp(-x * rate * (0.6 + 0.4 * m)) for m, a in partials)
    return y * np.minimum(1.0, x / attack)


BELL = ((1, 1.0), (2.76, 0.45), (5.4, 0.22), (8.9, 0.1))
MALLET = ((1, 1.0), (4, 0.28), (9.2, 0.07))


def sweep(f0, f1, dur, rate=6.0, shape="sine"):
    x = t(dur)
    ph = 2 * np.pi * np.cumsum(f0 * (f1 / f0) ** (x / dur)) / SR
    y = np.sin(ph)
    if shape == "soft_saw":
        y = np.tanh(2.0 * (np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.33 * np.sin(3 * ph)))
    return y * np.exp(-x * rate) * np.minimum(1, x / 0.004)


def band_noise(dur, lo, hi):
    n = int(SR * dur)
    f = np.fft.rfft(rng.standard_normal(n))
    fr = np.fft.rfftfreq(n, 1 / SR)
    f *= 1 / (1 + (lo / np.maximum(fr, 1)) ** 4) / (1 + (fr / hi) ** 4)
    y = np.fft.irfft(f, n)
    return y / (np.abs(y).max() + 1e-9)


def mix(dur, *parts):
    out = np.zeros(int(SR * dur))
    for at, y in parts:
        i = int(at * SR)
        n = min(len(y), len(out) - i)
        if n > 0:
            out[i:i + n] += y[:n]
    return out


def save(name, y, peak=0.85):
    y = y / (np.abs(y).max() + 1e-9) * peak
    fade = min(len(y) // 4, int(0.004 * SR))
    if not name.startswith("music"):
        y[-fade:] *= np.linspace(1, 0, fade)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((y * 32767).astype("<i2").tobytes())
    print(f"wrote {name}.wav  {len(y) / SR:.2f}s")


def clack(f, vol=1.0):
    n = band_noise(0.05, f * 0.7, f * 1.6)
    return vol * (n * decay(len(n), 95) + 0.6 * tone(f, 0.05, 80))


def effects():
    save("click", mix(0.09, (0, tone(880, 0.08, 55, MALLET)), (0.012, 0.5 * tone(1320, 0.07, 60))), 0.5)
    save("pop", mix(0.14, (0, sweep(420, 980, 0.1, 24))), 0.5)
    save("dice", mix(0.62, *[(at, clack(f, v)) for at, f, v in
                             ((0, 1700, .5), (.06, 2100, .6), (.11, 1500, .55), (.17, 1900, .7), (.26, 1400, .8), (.37, 1650, .9), (.46, 1250, 1.0))]), 0.8)
    save("six", mix(0.7, *[(i * 0.07, tone(f, 0.5, 7, BELL)) for i, f in enumerate((784, 988, 1175, 1568))]), 0.65)
    save("hop", mix(0.11, (0, sweep(330, 560, 0.09, 26)), (0, 0.35 * clack(1100))), 0.5)
    save("deploy", mix(0.4, (0, sweep(260, 780, 0.22, 9)), (0.16, tone(1047, 0.22, 14, MALLET))), 0.65)
    n = band_noise(0.3, 120, 1400)
    save("capture", mix(0.5, (0, n * decay(len(n), 18)), (0, 1.2 * sweep(260, 60, 0.34, 9)), (0.02, 0.5 * sweep(900, 180, 0.2, 14, "soft_saw"))), 0.9)
    save("pickup", mix(0.4, (0, tone(1319, 0.25, 12, BELL)), (0.07, tone(1976, 0.32, 10, BELL))), 0.6)
    coins = [(0.03 + i * 0.055, (0.5 + 0.5 * rng.random()) * tone(2100 + rng.random() * 1500, 0.22, 20, BELL)) for i in range(11)]
    save("bank", mix(1.1, *coins, *[(0.1 * i, 0.9 * tone(f, 0.8, 5, MALLET)) for i, f in enumerate((523, 659, 784, 1047))]), 0.8)
    save("blaster", mix(0.4, (0, sweep(1900, 160, 0.26, 9, "soft_saw")), (0, 0.6 * band_noise(0.12, 900, 6000) * decay(int(SR * 0.12), 30))), 0.75)
    n1, n2 = band_noise(1.1, 25, 420), band_noise(0.5, 300, 3500)
    save("boom", mix(1.2, (0, 1.4 * n1 * decay(len(n1), 4.2)), (0, 0.7 * n2 * decay(len(n2), 13)), (0, 1.4 * sweep(120, 32, 0.7, 4.5))), 0.95)
    save("fuse", mix(0.45, (0, 0.6 * band_noise(0.4, 2500, 9000) * decay(int(SR * 0.4), 6)), (0, clack(900)), (0.12, clack(900)))  , 0.55)
    save("shield", mix(0.7, (0, tone(587, 0.6, 5, ((1, 1), (1.5, .6), (2.01, .5), (3.0, .25)), 0.05)), (0.05, 0.5 * sweep(500, 1400, 0.3, 8))), 0.6)
    n = band_noise(0.7, 350, 2600)
    save("smoke", n * np.minimum(1, t(0.7) / 0.05) * decay(len(n), 5.5), 0.55)
    save("turn", mix(0.4, (0, tone(659, 0.3, 11, MALLET)), (0.1, tone(988, 0.3, 11, MALLET))), 0.55)
    save("alarm", mix(1.5, *[(i * 0.36, s * 0.8) for i in range(4) for s in (sweep(622, 932, 0.3, 1.5, "soft_saw"),)], (0, 0.8 * sweep(80, 40, 1.4, 2))), 0.75)
    fan = [(0, (523, 659, 784)), (0.16, (523, 659, 784)), (0.32, (587, 740, 880)), (0.52, (784, 988, 1175, 1568))]
    save("victory", mix(2.0, *[(at, tone(f, 1.3 if at > .5 else .2, 2.4 if at > .5 else 9, ((1, 1), (2, .5), (3, .33), (4, .18)), 0.012)) for at, ch in fan for f in ch], *[(0.6 + i * 0.06, 0.4 * tone(2300 + 250 * (i % 5), 0.3, 14, BELL)) for i in range(12)]), 0.85)
    save("defeat", mix(1.5, *[(i * 0.26, tone(f, 0.9, 3.5, ((1, 1), (2, .4), (3, .2)), 0.02)) for i, f in enumerate((392, 370, 349, 262))]), 0.7)


def note(name):
    names = {"C": 0, "Db": 1, "D": 2, "Eb": 3, "E": 4, "F": 5, "Gb": 6, "G": 7, "Ab": 8, "A": 9, "Bb": 10, "B": 11}
    return 440.0 * 2 ** ((names[name[:-1]] + 12 * (int(name[-1]) + 1) - 69) / 12)


def bass(f, dur):
    x = t(dur)
    y = np.sin(2 * np.pi * f * x) + 0.45 * np.sin(4 * np.pi * f * x) * np.exp(-x * 9) + 0.2 * np.sin(6 * np.pi * f * x) * np.exp(-x * 16)
    return y * np.exp(-x * 3.2) * np.minimum(1, x / 0.006) * np.minimum(1, (dur - x) / 0.02)


def music(name, bpm, tense):
    """Sneaky swung walking bass, vibes, finger snaps and brushes. 16 bars, loops exactly."""
    beat = 60.0 / bpm
    bars = 16
    n = int(round(SR * beat * 4 * bars))
    out = np.zeros(n)

    def add(at_beat, y, vol):
        # Wrap tails round to the start so the loop has no seam.
        i = int(round(at_beat * beat * SR)) % n
        idx = (i + np.arange(len(y))) % n
        np.add.at(out, idx, vol * y)

    walks = [["C2", "Eb2", "G2", "Gb2"], ["F2", "Ab2", "C3", "B2"], ["C2", "G2", "Bb2", "G2"], ["Ab2", "G2", "F2", "Db2"]]
    chords = [["Eb4", "G4", "Bb4"], ["Eb4", "Ab4", "C5"], ["D4", "G4", "Bb4"], ["F4", "Ab4", "B4"]]
    riffs = [[(0, "C5"), (0.67, "Eb5"), (1.67, "Gb5"), (2, "G5")], [(0.67, "F5"), (1.67, "Eb5"), (2.67, "C5")],
             [(0, "G5"), (0.67, "Gb5"), (1, "F5"), (1.67, "Eb5"), (2.67, "C5")], [(0, "B4"), (0.67, "D5"), (2, "Ab4"), (2.67, "G4")]]
    snap = band_noise(0.09, 1400, 5200) * decay(int(SR * 0.09), 55)
    brush = band_noise(0.11, 5200, 12000) * decay(int(SR * 0.11), 38)
    kick = sweep(110, 42, 0.2, 14)
    for bar in range(bars):
        b0 = bar * 4
        h = bar % 4
        for i, nm in enumerate(walks[h]):
            add(b0 + i, bass(note(nm), beat * 0.92), 0.55)
            if tense:
                add(b0 + i + 0.67, bass(note(nm) * 2, beat * 0.3), 0.22)
        for at in (0.67, 2.67) if bar % 2 == 0 else (1.67,):
            for nm in chords[h]:
                add(b0 + at, tone(note(nm), 0.7, 5.5, MALLET), 0.075)
        if bar % 8 >= (2 if tense else 4):
            for at, nm in riffs[h]:
                add(b0 + at, tone(note(nm), 0.9, 4.5, MALLET), 0.15)
        for i in range(4):
            add(b0 + i, brush, 0.06)
            add(b0 + i + 0.67, brush, 0.04)
            if i % 2 == 1:
                add(b0 + i, snap, 0.17)
            elif tense or i == 0:
                add(b0 + i, kick, 0.34)
    save(name, np.tanh(out * 1.1), 0.7)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    effects()
    music("music_menu", 104, False)
    music("music_match", 124, True)
