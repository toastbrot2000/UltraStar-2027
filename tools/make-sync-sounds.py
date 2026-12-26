# Writes the two sounds of the sync screen (src/screens/UScreenSync.pas) to game/resources/sync.
import math, os, struct, wave

RATE = 44100
TONES = (1.20, 1.93, 2.69, 3.41, 4.18, 4.90, 5.67, 6.41)  # the same list is in UScreenSync.pas
LENGTH = 0.03
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'resources', 'sync')


def tone(t):
    if not 0 <= t < LENGTH:
        return 0
    return (0.5 - 0.5 * math.cos(2 * math.pi * t / LENGTH)) * math.sin(2 * math.pi * (1000 * t + 5000 / LENGTH * t * t / 2))


def click(t):
    return math.exp(-t / 0.004) * math.sin(2 * math.pi * 2000 * t) if t < 0.02 else 0


def write(name, seconds, f):
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', round(32767 * f(i / RATE))) for i in range(int(seconds * RATE))))


write('tones.wav', 9, lambda t: 0.25 * sum(tone(t - s) for s in TONES))
write('click.wav', 20, lambda t: 0.35 * click(t % 1))
