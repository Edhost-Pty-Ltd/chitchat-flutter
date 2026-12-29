#!/usr/bin/env python3
"""Synthesises the notification and ringtone sounds (16-bit mono WAV).

Writes to android/app/src/main/res/raw and ios/Runner/Sounds. Run from
ccmobile/: python3 tool/generate_sounds.py. Pure standard library.
"""
import math, struct, wave, os, sys

RATE = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = [os.path.join(ROOT, 'android/app/src/main/res/raw'), os.path.join(ROOT, 'ios/Runner/Sounds')]


def note(freq, dur, vol=0.5, decay=5.0, attack=0.004, harmonics=((1, 1.0), (2, 0.25), (3, 0.08)), vibrato=0.0):
    n = int(RATE * dur)
    out = []
    for i in range(n):
        t = i / RATE
        env = min(1.0, t / attack) * math.exp(-decay * t)
        f = freq * (1 + vibrato * math.sin(2 * math.pi * 5 * t))
        s = sum(a * math.sin(2 * math.pi * f * h * t) for h, a in harmonics)
        out.append(vol * env * s / sum(a for _, a in harmonics))
    return out


def mix(parts, total):
    buf = [0.0] * int(RATE * total)
    for start, samples in parts:
        o = int(RATE * start)
        for i, v in enumerate(samples):
            if o + i < len(buf):
                buf[o + i] += v
    peak = max(1e-9, max(abs(v) for v in buf))
    scale = min(1.0, 0.9 / peak)
    # Short fade-out so nothing clicks.
    fade = int(RATE * 0.02)
    for i in range(fade):
        buf[-1 - i] *= i / fade
    return [v * scale for v in buf]


def save(name, samples):
    for d in OUT:
        os.makedirs(d, exist_ok=True)
        with wave.open(os.path.join(d, f'{name}.wav'), 'wb') as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, v)) * 32767)) for v in samples))


C5, E5, G5, A5, C6, E6, G6 = 523.25, 659.25, 783.99, 880.0, 1046.5, 1318.5, 1568.0

SOUNDS = {
    # Messages (short, under 2 s)
    'cc_chime': lambda: mix([(0, note(G5, 1.2, decay=4)), (0.14, note(C6, 1.2, decay=4))], 1.4),
    'cc_pop': lambda: mix([(0, [v for v in note(420, 0.18, decay=26, harmonics=((1, 1.0),))]), (0, note(900, 0.1, vol=0.2, decay=40, harmonics=((1, 1.0),)))], 0.25),
    'cc_bell': lambda: mix([(0, note(A5, 1.6, decay=3.2, harmonics=((1, 1.0), (2.76, 0.5), (5.4, 0.25))))], 1.7),
    'cc_droplet': lambda: mix([(0, note(1200, 0.5, decay=9, harmonics=((1, 1.0),), vibrato=0.0)), (0.12, note(800, 0.5, vol=0.35, decay=9, harmonics=((1, 1.0),)))], 0.8),
    'cc_glass': lambda: mix([(0, note(E6, 1.3, decay=4.5, harmonics=((1, 1.0), (2.4, 0.3), (4.1, 0.12))))], 1.4),
    'cc_spark': lambda: mix([(i * 0.07, note(f, 0.5, vol=0.4, decay=10)) for i, f in enumerate([C6, E6, G6])], 0.9),
}


def ring(notes, gap, repeat, length):
    parts = []
    for r in range(repeat):
        for i, (f, d) in enumerate(notes):
            parts.append((r * gap + sum(x[1] for x in notes[:i]), note(f, d + 0.3, vol=0.5, decay=6)))
    return mix(parts, length)


SOUNDS.update({
    # Call ringtones (about 4 s; the system repeats them while it rings)
    'cc_ring_classic': lambda: ring([(E5, 0.18), (G5, 0.18), (E5, 0.18), (G5, 0.18)], 2.0, 2, 4.0),
    'cc_ring_soft': lambda: ring([(C5, 0.35), (E5, 0.35), (G5, 0.5)], 2.2, 2, 4.4),
    'cc_ring_pulse': lambda: ring([(A5, 0.12), (A5, 0.12), (C6, 0.3)], 1.6, 3, 4.8),
})

if __name__ == '__main__':
    for name, fn in SOUNDS.items():
        save(name, fn())
        print('wrote', name)
