"""Generate the expedition weather transients from filtered noise, no recordings."""
from pathlib import Path
import math
import random
import struct
import wave

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets' / 'audio' / 'explore'
RATE = 22050
rng = random.Random(24863)


def save(name, signal, headroom=.76):
    peak = max(map(abs, signal))
    pcm = [int(headroom * 32767 * value / peak) for value in signal]
    with wave.open(str(OUT / (name + '.wav')), 'wb') as sound:
        sound.setparams((1, 2, RATE, 0, 'NONE', 'uncompressed'))
        sound.writeframes(struct.pack('<%dh' % len(pcm), *pcm))
    print('%s %.1fs / %.2fdBFS' % (name, len(signal)/RATE, 20 * math.log10(max(map(abs, pcm))/32768)))


def thunder():
    # A shock followed by successively darker reflections from a valley.
    signal = []
    bass = rumble = rumble2 = mid = 0.0
    for i in range(5*RATE):
        t = i / RATE
        air = rng.uniform(-1, 1)
        mid += (air - mid) * .17
        rumble += (mid - rumble) * .031
        rumble2 += (rumble - rumble2) * .028
        bass += (rumble2 - bass) * .006
        low = rumble2 - bass
        crack = (mid-rumble) * math.exp(-t*14) * .41
        roll = .81 + .16 * math.sin(t*23) + .17 * math.sin(t*11) + .11 * math.sin(t*53)
        tail = 3.8 * low * roll * math.exp(-t*1.21)
        x = (tail + crack + .68*(rumble-bass)*math.exp(-t*4.8)) * min(1.,t/.002)
        signal.append(x)
    reflected = signal.copy()
    for seconds, gain in [(.092,.36), (.29,.28), (.58,.56), (.99,.47), (1.245,.32), (1.62,.29), (2.05,.14), (3.04,.11)]:
        n = int(seconds*RATE)
        for i in range(n, len(signal)):
            reflected[i] += signal[i-n]*gain
    return [math.tanh(value*1.61)*min(1., (len(signal)-i-1)/4000) for i, value in enumerate(reflected)]


if __name__ == '__main__':
    save('thunder', thunder())
