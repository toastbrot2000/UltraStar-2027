# Writes the sounds of the menus to game/sounds. They start at the first sample, so nothing feels late.
import math, os, struct, wave

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'sounds')


# a soft wooden bar: the note, its fourth harmonic and a little knock
def bar(t, freq, decay):
    if t < 0:
        return 0
    attack = min(1, t / 0.002)
    return attack * (math.exp(-t / decay) * math.sin(2 * math.pi * freq * t)
                     + 0.28 * math.exp(-t / (decay * 0.28)) * math.sin(2 * math.pi * 3.98 * freq * t)
                     + 0.10 * math.exp(-t / 0.006) * math.sin(2 * math.pi * 9.2 * freq * t))


def write(name, seconds, peak, f):
    n = int(seconds * RATE)
    data = [f(i / RATE) for i in range(n)]
    top = max(abs(v) for v in data)
    fade = int(0.01 * RATE)
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', round(32767 * 10 ** (peak / 20) * v / top * min(1, (n - 1 - i) / fade)))
                               for i, v in enumerate(data)))


write('start.wav', 0.42, -9, lambda t: 0.75 * bar(t, 659.26, 0.07) + bar(t - 0.055, 987.77, 0.09))    # up: E, B
write('back.wav', 0.36, -12, lambda t: 0.8 * bar(t, 783.99, 0.05) + bar(t - 0.055, 523.25, 0.08))      # down: G, C
write('option.wav', 0.12, -15, lambda t: bar(t, 1046.5, 0.022))
