"""Deterministic Foley for suit contacts, the intake and the underwater world.

Run with Python 3. No sample libraries or network access. Each sound is made
from filtered noise, mechanical resonances, air vortices and bubble oscillation.
"""
import math
from math import exp, sin, cos, tau, sqrt
from random import Random
from pathlib import Path
import struct
import wave

RATE = 24000
OUT = Path(__file__).resolve().parents[1] / "assets/audio/explore"
rng = Random(8803519)


def wavelet(seconds):
    return [0.] * int(seconds * RATE)


def noise(x, start, duration, low, high, gain, attack=.006, decay=9., ripple=0.):
    """Band-limited surface and air turbulence with an impact envelope."""
    lp = hp = 0.
    a = 1.-exp(-tau*high/RATE)
    b = 1.-exp(-tau*low/RATE)
    offset = int(start*RATE)
    scale = sqrt(RATE / max(30.,high-low))
    for k in range(min(len(x)-offset, int(RATE*duration))):
        t = k/RATE
        lp += (rng.uniform(-1.,1.)-lp)*a
        hp += (lp-hp)*b
        q = (lp-hp)*scale
        q *= (1-exp(-t/attack))*exp(-t*decay)
        q *= 1.+ripple*(.45*cos(89*t)+.21*cos(127*t)+.08*sin(277*t))
        x[offset+k] += gain*q


def impulse(x, start, length, hz, damp, amp, slope=0., impact=.0015):
    """One damped acoustic mode of an impacted part or a displaced bubble."""
    theta = 0.
    offset = int(RATE*start)
    for k in range(min(len(x)-offset,int(RATE*length))):
        t = k/RATE
        theta += hz*(1.+slope*min(1.,t/length))*tau/RATE
        x[offset+k] += amp*sin(theta)*(1.-exp(-t/impact))*exp(-t*damp)


def bubbles(x, offset, duration, number, gain):
    for _ in range(number):
        start = offset+duration*rng.random()**1.4
        radius = .00055+.0052*rng.random()**2
        # Minnaert natural frequency, R in metres.
        hz = 3.26/radius
        damping = 31.+hz*.027
        impulse(x,start,5.8/damping,hz,damping,gain*sqrt(650./hz)*rng.uniform(.26,.86),.17,.0002)


def bounce(x, taps):
    raw = x.copy()
    for delay, gain in taps:
        index = int(RATE*delay)
        for k in range(len(x)-index):
            x[k+index] += gain*raw[k]


def write(name, signal, loop=False):
    if loop:
        width = int(RATE*.35)
        # Cross-fade the tail into the head with approximately constant
        # variance. The sample after the last is then the adjacent source.
        n = len(signal)-width
        for i in range(width):
            angle = i/width*math.pi*.5
            signal[i] = signal[i]*sin(angle)+signal[n+i]*cos(angle)
        signal = signal[:n]
    else:
        for i in range(240):
            signal[-1-i] *= i/240
    average = sum(signal)/len(signal)
    peak = max(abs(x-average) for x in signal)
    assert peak>.001 and math.isfinite(peak)
    sound = [int(23963*(x-average)/peak) for x in signal]
    if loop:
        assert abs(sound[0]-sound[-1])<4300, name
    with wave.open(str(OUT/(name+".wav")),"wb") as target:
        target.setparams((1,2,RATE,len(sound),"NONE","uncompressed"))
        target.writeframes(struct.pack("<%dh"%len(sound),*sound))
    rms = sqrt(sum(x*x for x in sound)/len(sound))
    print("%-17s %5.2f s  %5.1f dBFS rms   %5.1f dBFS peak"%(
        name,len(sound)/RATE,20*math.log10(rms/32768),20*math.log10(max(map(abs,sound))/32768)))


def imprint(label):
    x = wavelet(.71)
    noise(x,0.,.32,34.,210.,1.21,.0027,25.)
    impulse(x,.001,.34,126.,21.,.95,-.47)
    impulse(x,.017,.24,69.,22.,.88,-.43)
    noise(x,.061,.23,87.,674.,.63,.011,19.)
    if label=="deck":
        for spread, h in enumerate([351.,108.,787.,1736.]):
            impulse(x,.006,.42,h,14.+spread*.87,.49/(1+.17*spread),.008)
            impulse(x,.103,.38,h*1.013,22.+spread*1.1,.29)
        noise(x,.002,.21,1590.,6300.,.27,.0007,42.)
        bounce(x,[(.017,.19),(.036,.16),(.049,.11),(.074,.05)])
    else:
        grit = label=="grit"
        for i in range(68 if grit else 97):
            t = rng.triangular(.004,.278,.077)
            noise(x,t,.071,640. if grit else 1220.,3800. if grit else 8030.,
                  rng.uniform(.015,.255 if grit else .131),.0014,rng.uniform(84.,183.))
        if not grit:
            noise(x,0.,.36,661.,3792.,.273,.024,13.,.84)
            for i in range(3):
                impulse(x,.083+.079*i,.033,837.+i*1051.,137.,.12,-.72)
        else:
            noise(x,.1,.39,394.,1531.,.278,.012,11.,.7)
            noise(x,.09,.38,2300.,5285.,.13,.052,12.)
    write("step_"+label,x)


def liquid():
    x = wavelet(6.7)
    noise(x,0.,6.7,33.,203.,.95,.016,.0,.08)
    noise(x,0.,6.7,98.,509.,.32,.08,.0,.12)
    noise(x,0.,6.7,213.,980.,.09,.009,.0,.12)
    for i in range(len(x)):
        x[i] *= .77+.12*sin(2.118*i/RATE)+.09*cos(5.3*i/RATE)
    for t in [.0,.53,1.76,3.54,4.27,5.48]:
        bubbles(x,t,.54,17,.83)
    write("subsurface",x,True)
    x = wavelet(1.43)
    noise(x,0.,1.14,45.,254.,1.57,.013,6.,.41)
    noise(x,.036,.87,110.,889.,.92,.025,9.)
    noise(x,.019,1.12,1170.,4291.,.47,.014,7.,.84)
    noise(x,.087,.94,2463.,8989.,.31,.024,9.,.72)
    bubbles(x,.04,1.13,291,.92)
    bounce(x,[(.013,.32),(.061,.21),(.136,.17),(.211,.11)])
    write("splash",x)
    x = wavelet(.945)
    noise(x,0.,.93,57.,310.,1.28,.028,5.7,.67)
    noise(x,.057,.83,107.,803.,.52,.092,6.)
    bubbles(x,.148,.612,65,1.44)
    write("fin_stroke",x)
    x = wavelet(1.657)
    noise(x,.058,1.34,213.,1233.,.79,.24,2.4,.08)
    noise(x,.161,1.3,923.,3610.,.37,.27,2.79)
    bubbles(x,.006,.52,51,.59)
    for t in [.016,1.041]:
        noise(x,t,.16,220.,1067.,.39,.003,32.)
        impulse(x,t,.14,189.,39.,.31,-.27)
    write("regulator",x)


def flight():
    x = wavelet(4.52)
    noise(x,0.,4.52,25.,108.,.99,.008,0.,.25)
    noise(x,0.,4.52,65.,492.,.56,.024,0.,.5)
    noise(x,0.,4.52,279.,1877.,.211,.031,0.,.44)
    noise(x,0.,4.52,1030.,5788.,.063,.17,0.,.27)
    for k in range(len(x)):
        t = k/RATE
        x[k] *= .74+.083*cos(t*9.3)+.09*sin(t*21.35)+.14*sin(t*4.38)
    for i in range(32):
        noise(x,rng.uniform(.012,4.27),.21,78.,932.,rng.uniform(.09,.68),.002,28.,.48)
    write("buffet",x,True)
    x = wavelet(1.38)
    for t in [0.,.048,.193]:
        impulse(x,t,.79,53.,6.7,.94,-.23)
        impulse(x,t,.73,149.,9.,.54,-.061)
        noise(x,t,.69,35.,180.,1.22,.0024,14.)
        noise(x,t,.33,871.,3479.,.45,.0004,27.)
    noise(x,.25,.69,334.,1824.,.4,.08,4.7)
    bounce(x,[(.034,.23),(.082,.27),(.166,.2),(.251,.064)])
    write("oleo",x)
    x = wavelet(1.19)
    for t in [.003,.705,.94]:
        impulse(x,t,.22,177.,16.,.48,-.29)
        noise(x,t,.2,157.,932.,.9,.0007,19.)
    noise(x,.046,.892,2135.,6357.,.32,.044,3.71,.19)
    noise(x,.08,.89,350.,1042.,.69,.062,3.97,.09)
    write("pressure_door",x)


if __name__=="__main__":
    for kind in ("deck","loam","grit"):
        imprint(kind)
    liquid()
    flight()
