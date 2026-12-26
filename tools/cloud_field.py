"""Generate Planetfall's toroidal density, anvil erosion and turbulence field.

Run with Python 3 and NumPy. Stored z-major in a compact RGBA8 volume so every
graphics backend uses the same weather, with no noise baking during flight.
"""
from pathlib import Path
import numpy as np

N = 96
rng = np.random.default_rng(863112)
z, y, x = np.ogrid[:N, :N, :N]
freq = np.fft.fftfreq(N) * N
k2 = freq[z] ** 2 + freq[y] ** 2 + freq[x] ** 2
def field(freq0, rolloff):
    a = np.fft.fftn(rng.standard_normal((N, N, N)))
    band = (k2 + freq0 * freq0) ** (-rolloff / 4.0)
    band[0, 0, 0] = 0.0
    f = np.fft.ifftn(a * band).real
    return (f - f.mean()) / f.std()

def cells(n):
    a = rng.uniform(.07, .93, size=(n,n,n,3)).astype(np.float32)
    grids = [t.astype(np.float32) * n / N for t in (z, y, x)]
    closest = np.full((N,N,N), 10, dtype=np.float32)
    for sz in (-1,0,1):
        for sy in (-1,0,1):
            for sx in (-1,0,1):
                q = [np.floor(t).astype(int) + s for t,s in zip(grids,(sz,sy,sx))]
                centres = a[q[0] % n, q[1] % n, q[2] % n]
                d2 = sum((q[j] - grids[j] + centres[...,j])**2 for j in range(3))
                np.minimum(closest,d2,out=closest)
    return 1-np.clip(np.sqrt(closest),0,1)

density = field(3.0,4.7)
billows = cells(7)
erosion = cells(14)
fine = field(6.5,4.1)
channels = [.50 + density*.167, billows, erosion, .50 + fine*.175]
dest = Path(__file__).resolve().parents[1]/'assets/textures/explore/cumulus.hvvol'
np.rint(np.clip(np.stack(channels,-1),0,1)*255).astype(np.uint8).tofile(dest)
print(dest.name, dest.stat().st_size)
