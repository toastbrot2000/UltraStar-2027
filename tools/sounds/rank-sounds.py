# Calculates game/sounds/rank1.wav .. rank8.wav, the short sounds of the ranks
# after a song: a soft bell, more and higher notes for a better rank.
# Usage: python rank-sounds.py <folder>   (plain Python 3, nothing to install)
import wave, struct, math, sys
out = sys.argv[1]
SR = 44100
base = 523.25
for r in range(8):
    # the top of the chord rises with the rank
    seq = [[0], [0, 4], [0, 4, 7], [0, 4, 7, 12], [4, 7, 12, 16], [7, 12, 16, 19], [7, 12, 16, 19, 24], [12, 16, 19, 24, 28]][r]
    step = 0.075
    dur = step * (len(seq) - 1) + 0.55 + 0.05 * r
    N = int(SR * dur)
    buf = [0.0] * N
    for i, semi in enumerate(seq):
        f = base * 2 ** (semi / 12)
        t0 = int(i * step * SR)
        for j in range(N - t0):
            t = j / SR
            env = min(1, t / 0.004) * math.exp(-t * 7.0)
            v = math.sin(2 * math.pi * f * t) + 0.25 * math.sin(2 * math.pi * 2 * f * t) * math.exp(-t * 12) + 0.08 * math.sin(2 * math.pi * 3 * f * t) * math.exp(-t * 20)
            buf[t0 + j] += v * env
    m = max(abs(x) for x in buf)
    gain = 0.22 / m   # quiet: peak about -13 dBFS, below the other sounds
    w = wave.open('%s/rank%d.wav' % (out, r + 1), 'wb')
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, x * gain)) * 32767)) for x in buf))
    w.close()
    print(r + 1, seq, round(dur, 2))
