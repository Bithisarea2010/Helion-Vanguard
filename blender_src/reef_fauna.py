"""Original Elysian kelp-cove fauna. All measurements use Godot metres.

Build both animals from the project directory in a separate Blender 5.2 process.
  blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/reef_fauna.py

For studio stills add -- --preview /absolute/dir --quick
For topology checks without Blender run python3 blender_src/reef_fauna.py --topology

One opaque surface per animal. Local forward -Z, up +Y. The origin is at the
centre of the resting bounds. All textures are made from scratch in memory.
UV is an atlas of skin, membrane and eye pigment. Multiply the sRGB albedo
sample in linear space by COLOR.rgb for local shading. Normal is tangent space,
the metallic-roughness map stores roughness in G and metallic in B. UV2 gives
two continuous weights for deformation, exported in Godot coordinates.

Moonveil ray   UV2.x  wings from shoulder to tip      UV2.y  tail from root to tip
Sunfin fish    UV2.x  caudal body wave                UV2.y  free fin edge flutter
"""
import argparse
from collections import Counter
from functools import lru_cache
import json
from math import cos, exp, isfinite, pi, sin, sqrt, tau
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
from typing import NamedTuple

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/explore/reef"
SIDES = (-1, 1)


def clamp(t):
    return min(1., max(t, 0.))


def smooth(t):
    u = clamp(t)
    return u*u*(3-2*u)


def ease(a, b, x):
    return smooth((x-a)/(b-a))


def mix(a, b, t):
    return a*(1.-t)+b*t


def steps(n):
    return [i/n for i in range(n+1)]


def cosine(n):
    return [(.5-.5*cos(pi*t)) for t in steps(n)]


class V(tuple):
    """Tiny immutable triples keep the topology test independent of Blender."""
    def __new__(cls, x=0., y=0., z=0.):
        return super().__new__(cls, (x, y, z))

    x, y, z = [property(lambda self, k=k: self[k]) for k in range(3)]

    def __add__(self, p):
        return V(self.x+p[0], self.y+p[1], self.z+p[2])

    def __sub__(self, p):
        return V(self.x-p[0], self.y-p[1], self.z-p[2])

    def __mul__(self, k):
        return V(self.x*k, self.y*k, self.z*k)

    __rmul__ = __mul__

    def dot(self, p):
        return self.x*p[0]+self.y*p[1]+self.z*p[2]

    def cross(self, p):
        a,b,c = self
        d,e,f = p
        return V(b*f-c*e, c*d-a*f, a*e-b*d)

    def norm(self):
        return self*(1./sqrt(self.dot(self)))


X, Y, Z = V(1,0,0), V(0,1,0), V(0,0,1)
WHITE = V(1,1,1)


@lru_cache(maxsize=256)
def tint(rgb):
    return V(*(c/12.92 if c<=.04045 else ((c+.055)/1.055)**2.4
               for c in (int(rgb[i:i+2],16)/255 for i in (0,2,4))))


def interp(table, t):
    """Monotonic cubic sections preserve sharp chines and taper smoothly."""
    i = 0
    while i < len(table)-2 and table[i+1][0]<t:
        i += 1
    a, b = table[i:i+2]
    h = b[0]-a[0]
    u = clamp((t-a[0])/h)
    p = table[max(i-1,0)]
    q = table[min(i+2,len(table)-1)]
    def grad(x,y,z):
        if x[0]==y[0]:
            return (z[k]-y[k])/(z[0]-y[0])
        if y[0]==z[0]:
            return (y[k]-x[k])/(y[0]-x[0])
        l = (y[k]-x[k])/(y[0]-x[0])
        r = (z[k]-y[k])/(z[0]-y[0])
        return (2*l*r)/(l+r) if l*r>0 else 0.
    result = []
    for k in range(1,len(a)):
        result.append(mix(a[k],b[k],smooth(u))+h*u*(1-u)*((1-u)*grad(p,a,b)-u*grad(a,b,q)))
    return result


# Coordinates of UV tiles. A white tile carries vertex-only features with a
# continuous tangent basis, e.g. lips and gill folds. Each border has a gutter.
IVORY = (.918,.856,.982,.964)
IRIS = (.723,.833,.881,.991)
RAY_TOP = (.011,.014,.989,.403)
RAY_KEEL = (.011,.426,.989,.812)
RAY_MANTLE = (.012,.837,.407,.987)
RAY_FIN = (.436,.837,.695,.987)
FISH_BODY = (.011,.019,.989,.521)
FISH_WEB = (.012,.564,.664,.975)
FISH_TAIL = (.695,.564,.985,.79)


def uv(tile, u, v):
    x,y,a,b = tile
    return (mix(x,a,clamp(u)), mix(y,b,clamp(v)))


class Dot(NamedTuple):
    p: V
    texel: tuple
    color: V = WHITE
    flutter: float = 0.


class Skin:
    """A watertight loft for each anatomical structure, all in one mesh."""
    def __init__(self,name):
        self.name = name
        self.pts = []
        self.faces = []
        self.parts = []
        self.errors = []

    def loft(self,label,rows,*,membrane=False):
        # Rows contain one duplicate sample at the seam. UVs, unlike positions,
        # may split at either side of the silhouette and inside the gape.
        start = len(self.pts)
        index = {}
        def key(d):
            pos = tuple(round(v,10) for v in d.p)
            if pos not in index:
                index[pos] = len(self.pts)
                self.pts.append(d.p)
            return index[pos],d
        fs = []
        def face(corners):
            f = list(dict(corners).items())
            if len(f)>=3:
                fs.append(f)
        rings = [list(map(key,row)) for row in rows]
        for a,b in zip(rings,rings[1:]):
            assert len(a)==len(b) and a[0][0]==a[-1][0], label
            for j in range(len(a)-1):
                face((a[j],b[j],b[j+1],a[j+1]))
        for source in (rings[0],rings[-1][::-1]):
            base = list(dict(source).values())
            if len(base)<=2 or all(a[0]==b[0] for a,b in zip(source,source[::-1])):
                continue
            if membrane:
                # The root follows the skin and is not planar. Bridge opposing
                # points along the attachment to avoid a long radial fan.
                n = len(source)//2
                sides = []
                for sign,bank in zip(SIDES,(source[:n],source[n:][::-1])):
                    cap = []
                    for t,(idx,d) in zip(steps(n-1),bank):
                        tc = uv(IVORY,t,.5+sign*.466*sqrt(max(0.,4*t*(1-t))))
                        cap.append((idx,d._replace(texel=tc,color=d.color*.67)))
                    sides.append(cap)
                a,b = sides
                for j in range(n-1):
                    face((a[j],a[j+1],b[j+1],b[j]))
                continue
            c = 1./len(base)
            centre = key(Dot(sum((d.p for d in base),V())*c,uv(IVORY,.5,.5),
                             sum((d.color for d in base),V())*c, sum(d.flutter for d in base)*c))
            cap = []
            for t,(i,d) in zip(steps(len(source)-1),source):
                coords = uv(IVORY,.5+.483*cos(tau*t),.5+.483*sin(tau*t))
                cap.append((i,d._replace(texel=coords,color=d.color*.67)))
            for a,b in zip(cap,cap[1:]):
                face((a,b,centre))
        assert fs, label
        # Integral of outward normals dotted with local position fixes both
        # handedness and cap winding on mirrored bodies, including tiny irises.
        origin = self.pts[start]
        volume = 0
        edges = Counter()
        for f in fs:
            a = f[0][1].p-origin
            for i in range(2,len(f)):
                b,c = f[i-1][1].p-origin, f[i][1].p-origin
                volume += a.dot(b.cross(c))
            for i in range(len(f)):
                edges[f[i-1][0],f[i][0]] += 1
        holes = [(a,b) for (a,b),n in edges.items() if n!=1 or edges[b,a]!=1]
        if holes or abs(volume)<1.e-15:
            self.errors.append((label,"bad shell",len(holes),volume))
        self.faces.extend((f if volume>0 else f[::-1]) for f in fs)
        self.parts.append((label,len(self.pts)-start,len(fs)))

    def finish(self):
        self.bounds = [tuple(fn(p[k] for p in self.pts) for fn in (min,max)) for k in range(3)]
        self.origin = V(*(sum(pair)*.5 for pair in self.bounds))
        self.size = V(*(hi-lo for lo,hi in self.bounds))
        self.tri = sum(len(f)-2 for f in self.faces)
        for f in self.faces:
            for i,d in f:
                if not all(isfinite(x) for x in (*d.p,*d.texel,*d.color)):
                    raise ValueError(f"{self.name} has an invalid coordinate")
        assert self.tri>500
        print("TOPOLOGY",self.name,len(self.parts),"closed shells,",len(self.pts),"vertices,",
              self.tri,"triangles,",[round(x,6) for x in self.size],"m","datum",self.origin,
              self.errors or "OK",flush=True)
        if self.errors:
            raise ValueError("Nonmanifold surface")

    def weights(self,d):
        x,y,z = d.p
        if self.name=="moonveil":
            return clamp((abs(x)-.236)/1.034)**1.56, clamp((z-.441)/.668)**1.51
        return clamp((z+.101)/.262)**1.77, clamp(d.flutter)


def tube(skin,label,sections,axis,n=8):
    """Cross-sections (centre, transverse radius, depth, linear pigment)."""
    rows = []
    for i,(p,w,h,c) in enumerate(sections):
        vec = (sections[min(i+1,len(sections)-1)][0]-
               sections[max(i-1,0)][0]).norm()
        u = vec.cross(axis).norm()
        v = vec.cross(u)
        row = []
        for t in steps(n):
            pos = p+u*(cos(t*tau)*w)+v*(sin(t*tau)*h)
            row.append(Dot(pos,uv(IVORY,t,i/(len(sections)-1)),c))
        rows.append(row)
    skin.loft(label,rows)


def eye(skin,origin,look,radius,n,fish=False):
    """Oval pressure socket, iris set under the curved clear optical surface."""
    w = look.norm()
    u = Y.cross(w).norm()
    v = w.cross(u)
    rings = [(0.,-.59,"132638"),(.93,-.33,"192c37"),(1.16,-.05,"263741"),
             (1.14,.20,"46717c"),(.994,.25,"172c37"),(.961,.29,"ffffff"),
             (.802,.463,"ffffff"),(.603,.586,"ffffff"),(.369,.681,"ffffff"),(0.,.713,"ffffff")]
    rows = []
    for i,(r,h,c) in enumerate(rings):
        row = []
        for t in steps(n):
            x,y = cos(tau*t)*r,sin(tau*t)*r
            pos = origin+radius*(u*x+v*y*(.958 if fish else .834)+w*(h+.16*max(y,0)**3))
            tc = uv(IRIS,.5+.49*x,.5+.49*y) if i>=5 else uv(IVORY,t,i/5)
            row.append(Dot(pos,tc,tint(c)))
        # Embed the annular rim in its own chart without any interpolated
        # samples crossing from the warm iris into the plain white utility tile.
        if i==5:
            rows.append([Dot(d.p,uv(IVORY,t,1.),tint("142333"))
                         for d,t in zip(row,steps(n))])
        rows.append(row)
    skin.loft("eye",rows)


# Ray cross-section. Each station defines the leading and trailing edges, camber
# datum and two tissue depths. A single loft runs from left to right with a
# folded-in oral cavity at the front. The wings share the body's vertices.
DISC = [
    (0., -.706,.495, .008,.143,.115),
    (.066,-.704,.459,.007,.142,.118),
    (.127,-.702,.399,.004,.137,.116),
    (.164,-.697,.367,.002,.131,.112),
    (.202,-.687,.329,-.001,.122,.103),
    (.230,-.672,.299,-.003,.114,.092),
    (.268,-.637,.271,-.006,.102,.080),
    (.322,-.569,.234,-.007,.086,.063),
    (.393,-.510,.202,-.003,.069,.048),
    (.529,-.435,.153,.006,.051,.035),
    (.740,-.322,.135,.009,.038,.025),
    (.912,-.217,.164,-.006,.029,.019),
    (1.07,-.091,.204,-.004,.020,.013),
    (1.17,.003,.198,.027,.014,.010),
    (1.24,.079,.164,.081,.009,.007),
    (1.262,.103,.144,.101,.006,.004),
    (1.270,.125,.125,.109,0.,0.)]


@lru_cache(maxsize=512)
def span(x):
    return interp(DISC,abs(x))


def ray_surface(x,q,d):
    front,back,cy,top,bot = span(x)
    a = abs(x)
    z = mix(front,back,q)
    h = .028*sqrt(max(0,1-(a/.168)**3))
    # Parabolic thickness with its maximum forward of mid-chord. The raised
    # cheek is both an eye socket and the transition to the feeding lobe.
    w = 2*sqrt(max(0.,q*(1-q)))*(1.36-.776*q)
    rib = exp(-((a-.084+.036*q)/.038)**2)*.012*exp(-((q-.519)/.40)**2)
    brow = exp(-((a-.224)/.053)**2-((z+.605)/.092)**2)*.053
    deep = top+rib+brow if d>0 else bot
    camber = (.044*ease(.24,.91,a)*(.39-q)+.004*sin(8.*x+q*4.))*w*ease(1.27,1.08,a)
    cy += .017*ease(.4,1.27,a)*sin(x*1.42)
    y = cy+camber+d*(deep*w+h*exp(-q/.039))
    return V(x,y,z)


def ray_against(x,z,d):
    nose,tail = span(x)[:2]
    return ray_surface(x,clamp((z-nose)/(tail-nose)),d)


def disc(skin):
    stations = [0,.025,.049,.075,.1,.118,.137,.15,.159,.165,.168,.179,
                .195,.211,.224,.239,.253,.269,.287,.308,.337,.369,.41,.458,
                .51,.57,.633,.701,.765,.832,.901,.960,1.014,1.066,1.115,1.156,
                1.193,1.219,1.238,1.252,1.262,1.268,1.27]
    rows = []
    sections = cosine(32)
    for x in [-a for a in stations[:0:-1]]+stations:
        row = []
        u = .5+x/2.54
        for d,tile,ts in ((1,RAY_TOP,sections),(-1,RAY_KEEL,sections[::-1])):
            for q in ts:
                p = ray_surface(x,q,d)
                f = 1.-.086*exp(-((abs(x)-.19)/.065)**2-((q-.055)/.088)**2)
                row.append(Dot(p,uv(tile,u,q),WHITE*f))
        lo,hi = row[-1].p,row[0].p
        # A returned lip and shaded palate. The slit closes at either corner.
        for r,v,c in ((0.,0.,"ecd3ad"),(.088,-.078,"eee2c9"),(.184,-.055,"ccad95"),
                      (.247,.204,"61414a"),(.266,.781,"241e2e"),(.371,1.44,"111923"),
                      (.721,1.47,"090e19"),(.782,.713,"201824"),(.817,.199,"4a383c"),
                      (.907,-.063,"c1cfbd"),(1.,0.,"5096a2")):
            p = mix(lo,hi,r)+Z*(v*(hi.y-lo.y))
            row.append(Dot(p,uv(IVORY,u,r),tint(c)))
        rows.append(row)
    skin.loft("pectoral disc and gape",rows)


def feeding_lobe(skin,k):
    rows = []
    for t in cosine(19):
        # The two curled margins surround an open water channel. The recessed
        # side is pale and fluted. Tips can uncurl as the animal turns.
        x = .168+.033*sin(t*pi)-.046*t**3
        y = -.002-.049*sin(t*pi)+.026*t*t+.008*k*t
        z = -.606-.434*t-.012*k*t
        radius = .061*(.99+.22*sin(t*pi))*sqrt(max(0,1-t**4))
        row = []
        for side in (1,-1):
            for s in steps(16)[::side]:
                angle = (s-.49)*pi*(1.16+.319*t)-.41*t
                edge = sqrt(max(0,4*s*(1-s)))
                r = radius*(1.+side*.195*edge*(1.-.51*t))
                p = V(k*(x+r*cos(angle)),y+.847*r*sin(angle),z)
                row.append(Dot(p,uv(RAY_MANTLE,t,.5*(s+(1 if side<0 else 0))),
                               WHITE*(1. if side>0 else .798+.2*t)))
        rows.append(row)
    skin.loft("rolled cephalic lobe",rows,membrane=True)


def gill_slot(skin,k,i):
    # Each slit is a rounded fold over a shadowed return, broadening medially.
    rows = []
    section = [(-.022,-.005,"9fa798"),(-.021,.001,"d0ddd1"),(-.013,.009,"e8e4ce"),
               (-.009,.013,"f5ecd7"),(-.002,.0135,"dccbb7"),(-.003,.009,"775554"),
               (-.009,.003,"452a32"),(.006,.003,"311f31"),(.011,.005,"923e42"),
               (.013,.007,"ba7e74"),(.017,.005,"ecd6bb"),(.021,.001,"e7dfc8"),
               (.022,-.005,"839794")]
    for t in cosine(12):
        row = []
        x = .033+.008*i+(.189-.011*i)*t
        z = -.438+.073*i-.055*t+.021*sin(t*pi)
        s = 2*sqrt(max(0,t*(1-t)))
        for j,(dz,h,c) in enumerate(section+[section[0]]):
            p = ray_against(k*x,z+dz*s,-1)-Y*(h*s)
            row.append(Dot(p,uv(IVORY,t,j/len(section)),tint(c)))
        rows.append(row)
    skin.loft("branchial fold",rows)


def spiracle(skin,k):
    # Sculpted inlet just aft of the eye, with a returned rim and shaded floor.
    sections = ((0.,-.022,"0d141d"),(1.11,-.012,"304158"),(1.,.002,"234658"),
                (.854,.009,"417779"),(.774,.008,"749596"),(.669,.006,"274c5b"),
                (.591,.002,"0a252f"),(0.,.002,"030e1f"))
    rows = []
    for i,(r,h,c) in enumerate(sections):
        row = []
        for t in steps(16):
            p = ray_against(k*(.247+r*(.024*cos(tau*t)+.013*sin(tau*t))),
                            -.487+r*.048*sin(tau*t),1)
            row.append(Dot(p+Y*h,uv(IVORY,t,i/(len(sections)-1)),tint(c)))
        rows.append(row)
    skin.loft("spiracle",rows)


def ray_head(skin):
    for k in SIDES:
        feeding_lobe(skin,k)
        eye(skin,ray_against(k*.233,-.632,1)-Y*.004,
            V(k*.76,.569,-.546),.033,24)
        spiracle(skin,k)
        for i in range(5):
            gill_slot(skin,k,i)
        # Olfactory valves, shallow paired slits below the leading edge.
        valves = []
        for q in cosine(8):
            pos = ray_against(k*(.054+.069*q),-.646+.022*sin(pi*q),-1)
            valves.append((pos,.006*sin(pi*q),.0029*sin(pi*q),
                           mix(tint("a38c76"),tint("463b3a"),sin(pi*q))))
        tube(skin,"olfactory valve",valves,Y)


def fluke(skin,label,at,across,normal,cuts,rails,thickness,tile,flutter=0.):
    """Thin closed hydrofoils with a compliant, round leading edge."""
    rows = []
    for t in cuts:
        row = []
        a,b = across(t)
        for side in SIDES:
            for s in rails[::side]:
                p = at(t,s,a,b)
                h = 2*sqrt(max(0.,s*(1-s)))*(1.265-.57*s)*thickness*(1.-t)**.8
                row.append(Dot(p+normal*(side*h),uv(tile,s,t),WHITE,flutter*t))
        rows.append(row)
    skin.loft(label,rows,membrane=True)


def aft_ray(skin):
    # Whip tail. Several rings of pigment fade in and out along the lateral line.
    rows = []
    for t in steps(34):
        z = .345+.764*t
        x = (.081*sin(5*t)-.03*t)*t
        y = .019+.035*t-.039*t*sin(4*t)
        r = (.041*exp(-8*t)+.0098*(1-.64*t))*sqrt(max(0,1-t**15))
        row = []
        for q in steps(12):
            ang = q*tau
            p = V(x+r*cos(ang),y+r*sin(ang)*.81,z)
            outer = mix(tint("94aead"),tint("173145"),ease(-.66,.25,sin(ang)))
            color = mix(outer,tint("94d9c1"),.77*max(cos(47*t+.18*cos(ang)),0.)**6*t)
            row.append(Dot(p,uv(IVORY,q,t),color))
        rows.append(row)
    skin.loft("caudal filament",rows)
    dorsal = ((0,.248,.497),(.29,.289,.471),(.62,.336,.450),
              (.836,.367,.439),(.969,.397,.429),(1.,.416,.416))
    fluke(skin,"dorsal blade",
          lambda t,s,a,b: V(0.,mix(.063-.049*s,.217,t),mix(a,b,s)),
          lambda t: interp(dorsal,t),X,cosine(11),cosine(9),.019,RAY_FIN)
    for k in SIDES:
        end = ((0,.043,.144),(.34,.051,.188),(.768,.100,.194),
               (.971,.157,.181),(1.,.168,.168))
        fluke(skin,"pelvic paddle",
              lambda t,s,a,b: V(k*mix(a,b,s),-.024-.035*t+.014*t*(1-t)*s,.247+.287*t),
              lambda t: interp(end,t),Y,cosine(9),cosine(9),.021,RAY_FIN)


def moonveil():
    skin = Skin("moonveil")
    disc(skin)
    ray_head(skin)
    aft_ray(skin)
    skin.finish()
    return skin


# Sunfin. The longitudinal station table contains half beam, back and keel.
# The premaxilla projects beyond a small, slightly upturned lower jaw.
SHOAL = [
    (-.155, 0.,.0021,.0021),(-.153,.0039,.0065,-.0016),(-.147,.0071,.010,-.0060),
    (-.137,.0106,.0157,-.0118),(-.125,.0137,.0212,-.0168),(-.112,.0169,.0265,-.0211),
    (-.097,.0200,.0329,-.0268),(-.077,.0228,.0386,-.0328),(-.051,.0246,.0425,-.0370),
    (-.029,.0244,.0420,-.0377),(-.002,.0226,.0386,-.0332),(.023,.0188,.0312,-.0265),
    (.044,.0140,.0234,-.0196),(.067,.0095,.0147,-.0129),(.083,.0067,.0109,-.0098),
    (.094,.0054,.0106,-.0090),(.103,.0029,.0085,-.0079),(.107,.0,.0004,.0004)]


def flank(z,h,k):
    b,high,low = interp(SHOAL,z)
    return V(k*b*sqrt(max(0.,1.-h*h))*(1.+.164*h*h),mix(low,high,h*.5+.5),z)


def fish_texel(p):
    return uv(FISH_BODY,(p.z+.155)/.262,(p.y+.044)/.092)


def fish_skin(skin):
    rows = []
    cuts = [-.155,-.153,-.149,-.144,-.138,-.131,-.122,-.114,-.106,-.096,
            -.087,-.076,-.063,-.048,-.034,-.018,.001,.019,.035,.049,.062,.073,
            .082,.091,.099,.104,.107]
    for z in cuts:
        row = []
        for t in steps(20):
            k = 1 if t<.5 else -1
            p = flank(z,cos(t*tau),k)
            # Shadow of the pectoral attachment and opercular cleft.
            ao = exp(-((z+.055)/.015)**2-((p.y+.010)/.010)**2)
            row.append(Dot(p,fish_texel(p),WHITE*(1-.35*ao)))
        rows.append(row)
    skin.loft("fusiform mantle",rows)


def operculum(skin,k):
    # The gill cover is an overlapping plate, not a stripe. Its posterior margin
    # returns over a dark, wine-coloured cleft with a fine pearly edge.
    rows = []
    section = [(0.,-.0012,"a7c3ca"),(.04,-.00015,"ffffff"),
               (.39,.00092,"ffffff"),(.86,.00118,"f8fbff"),(.91,.00142,"fff3c9"),
               (.95,.00112,"fff6d2"),(.936,.00024,"4f3c4b"),(.973,.0002,"512d39"),
               (1.,.00031,"7c6359"),(.967,-.00095,"a37265")]
    for t in cosine(13):
        h = -.887+1.613*t
        width = 2*sqrt(max(0.,t*(1.-t)))
        mid = -.087-.012*(t-.5)**2+.006*sin(t*pi)
        row = []
        for u,dx,c in section+[section[0]]:
            p = flank(mid+.047*width*(u-.56),h,k)+X*(k*dx*width)
            row.append(Dot(p,fish_texel(p),tint(c)))
        rows.append(row)
    skin.loft("operculum",rows)


def fish_head(skin):
    for k in SIDES:
        eye(skin,flank(-.121,.412,k)-X*(k*.0004),
            V(.94*k,.259,-.309),.00784,24,fish=True)
        operculum(skin,k)
    for h,c,r in [(.00143,"bda585",.00147),(.00001,"302436",.00069),
                  (-.00092,"bca68d",.00118)]:
        lips = []
        for t in steps(12):
            q = 2*t-1.
            p = V(.01062*q,.002+h-.00414*q*q,-.1571+.0213*q*q)
            rad = r*(1.-q**4)
            lips.append((p,rad,rad*.729,tint(c)))
        tube(skin,"labial ridge",lips,Y,6)


def membrane(skin,label,shape,across,normal,half,n,stepspan=3,*,tail=False):
    """Thin bilateral membranes, a closed rim and low relief raised fin rays."""
    rows = []
    for t in steps(stepspan):
        row = []
        for side in SIDES:
            for j in range(n+1)[::side]:
                s = j/n
                a,b,bow = shape(s)
                pos = mix(a,b,t)+bow*(4*t*(1.-t))
                w = 2*sqrt(max(0.,s*(1-s)))
                h = half*(1.-t)**.82*w*(.72 if j%2 else 1.)
                color = WHITE if j%2==0 else V(.851,.901,.917)
                row.append(Dot(pos+normal*(h*side),uv(FISH_TAIL if tail else FISH_WEB,s,t),
                               color,0. if tail else t**1.42*across))
        rows.append(row)
    skin.loft(label,rows,membrane=True)


def caudal(skin):
    def rudder(s):
        h = 2*s-1.
        u = abs(h)
        a = V(0.,.01021*h+.0006,.079-.003*u)
        z = .1246+.036*(.24*u+.76*smooth(u))+.0017*h-.00072*sin(10*pi*s)**2
        y = (.0469 if h>0 else .0394)*h
        b = V(.0012*h,y,z)
        return a,b,V(0.,-.005*h,.0033)
    membrane(skin,"forked caudal",rudder,0.,X,.00253,24,4,tail=True)


def fins(skin):
    first = ((0.,.0057),(.082,.015),(.206,.0251),(.393,.0166),
             (.508,.0062),(.613,.0098),(.788,.0169),(.934,.0138),(1.,.0048))
    def dorsal(s):
        h = interp(first,s)[0]-(.0041 if s<.5 else .00152)*sin(14*pi*s)**2
        a = flank(mix(-.087,.066,s),1,0)-Y*.0019
        b = a+V(-.093,1.,.703)*h
        return a,b,V(.032,.0,-.071)*h
    membrane(skin,"thorn and fan dorsal",dorsal,.247,X,.00151,28)
    anal = ((0.,.0046),(.234,.0139),(.572,.0141),(.832,.0093),(1.,.0041))
    def ventral(s):
        h = interp(anal,s)[0]-.0009*sin(6*pi*s)**2
        a = flank(mix(.004,.064,s),-1,0)+Y*.0015
        b = a+V(.086,-1.,.948)*h
        return a,b,V(-.042,0.,-.051)*h
    membrane(skin,"anal fan",ventral,.42,X,.00147,12)
    for k in SIDES:
        def pectoral(s):
            z = -.067+.012*s
            a = flank(z,-.009-.447*s,k)-X*k*.0008
            b = V(k*(.0513-.0072*s*s),-.003+.007*k-.028*s,
                  -.006-.018*s**1.4-.003*s+.0025*k*sin(s*pi))
            return a,b,V(k*.0018,.0014-.002*k,-.0031)
        membrane(skin,"pectoral scull",pectoral,1.,V(-.4*k,.0,.91).norm(),.00158,12,4)
        def pelvic(s):
            a = V(k*.0064,-.034,-.051+.0153*s)
            h = .018-.0106*s*s
            b = a+V(.392*k,-1.,1.746)*h
            return a,b,V(.071*k,-.031,-.052)*h
        membrane(skin,"pelvic sail",pelvic,.51,V(k,.41,.13).norm(),.00097,8,2)


def sunfin():
    skin = Skin("sunfin")
    fish_skin(skin)
    fish_head(skin)
    caudal(skin)
    fins(skin)
    skin.finish()
    return skin


# Pigment fields. This section uses the NumPy supplied with Blender. All pixels
# are generated in memory from the same shapes and dimensions as the skin.
def ramp(a,b,t):
    v = np.clip((t-a)/(b-a),0.,1.)
    return v*v*(3.-2.*v)


def bell(t):
    return np.exp(-t*t)


def srgb(code):
    return np.array([int(code[i:i+2],16)/255 for i in (0,2,4)],dtype=np.float32)


@lru_cache(maxsize=24)
def grains(seed):
    return np.random.default_rng(seed).random((193,193),dtype=np.float32)


def hash2(i,j,seed):
    return grains(seed)[j%193,i%193]


def noise(u,v,seed=1):
    """Continuous signed field, seamless across chart borders."""
    i,j = np.floor(u).astype(np.int32),np.floor(v).astype(np.int32)
    a,b = ramp(0.,1.,u-i.astype(np.float32)),ramp(0.,1.,v-j.astype(np.float32))
    return mix(mix(hash2(i,j,seed),hash2(i+1,j,seed),a),
               mix(hash2(i,j+1,seed),hash2(i+1,j+1,seed),a),b)*2.-1.


def ripple(x,y,seed=5):
    return noise(x,y,seed)*.61+noise(x*2.83,y*2.83,seed+7)*.26+noise(x*6.41,y*6.41,seed+12)*.13


def grainfield(x,y,seed):
    """Variable size chromatophore groups, with imperfect circular outlines."""
    i,j = np.floor(x).astype(np.int32),np.floor(y).astype(np.int32)
    a,b = x-i.astype(np.float32),y-j.astype(np.float32)
    distance = np.full_like(x,32.)
    pigment = np.zeros_like(x)
    for k in (-1,0,1):
        for l in (-1,0,1):
            u,v = i+k,j+l
            dx = a-k-.09-.82*hash2(u,v,seed)
            dy = b-l-.09-.82*hash2(u,v,seed+1)
            r = .127+.22*hash2(u,v,seed+2)
            d = (dx*dx+dy*dy)/(r*r)
            pigment = np.where(d<distance,hash2(u,v,seed+3),pigment)
            distance = np.minimum(distance,d)
    return np.sqrt(distance),pigment


def cross_section(table,x):
    samples = np.linspace(table[0][0],table[-1][0],501)
    data = np.asarray([interp(table,float(q)) for q in samples])
    return [np.interp(x,samples,a).astype(np.float32) for a in data.T]


class Wash:
    def __init__(self,x,base,rough=.39,metal=.057):
        self.rgb = np.broadcast_to(srgb(base),(*x.shape,3)).copy()
        self.r = np.full_like(x,rough)
        self.m = np.full_like(x,metal)
        self.h = np.zeros_like(x)

    def dye(self,c,a):
        val = srgb(c) if isinstance(c,str) else c
        self.rgb += (val-self.rgb)*np.clip(a,0.,1.)[:,:,None]

    def value(self,s):
        self.rgb *= s[:,:,None]

    def bake(self):
        dy,dx = np.gradient(self.h)
        n = np.stack((-dx,-dy,np.ones_like(dx)),axis=-1)
        n *= (.5/np.linalg.norm(n,axis=2))[:,:,None]
        # Quantizing the non-colour maps reduces download size without stepping
        # broad colour ramps or the fine edge of the iris.
        orm = np.stack((np.ones_like(self.r),self.r,self.m),axis=-1)
        return [np.clip(buf,0.,255.).round().astype(np.uint8)
                for buf in (self.rgb*255.,(n+.5)*255.,np.round(orm*127.)*2.)]


def ray_skin(u,q,dorsal):
    x = (u-.5)*2.54
    a = np.abs(x)
    front,back = cross_section(DISC,a)[:2]
    z = mix(front,back,q)
    broad = ripple(x*5.,z*6.,102)
    fine = ripple(x*34.,z*31.,125)
    grit = noise(x*397.,q*366.,97)
    ripple_q = q+.018*broad+.006*fine
    wavex = x+.019*broad+.009*fine
    wing = ramp(.214,.59,a)
    tip = ramp(.97,1.235,a)
    crest = .166+.084*a+.096*bell((a-.333)/.149)
    bar = (ripple_q-crest)*(.89+.41*wing)
    arc = np.cos(165*a-10.4*q-7.9*q*q+.47*fine+.7*broad)
    rays = arc*wing*ramp(.36,.92,q)
    dots,tone = grainfield(wavex*12.6,(z+.008*fine)*12.8,201)
    salt,p = grainfield((x+.005*broad)*35.6,z*36.7,210)
    if dorsal:
        s = Wash(x,"15324b",.404,.075)
        # Countershaded back with a broken, paired streak sweeping away from
        # the darker crown. Neither pattern nor mottling is mirrored.
        s.dye("184865",ramp(.82,.19,q)*.86)
        s.dye("195666",.63*bell((a-.527)/.286)*bell((q-.401)/.51))
        s.dye("111d36",.75*ramp(.352,.115,a)*ramp(.0,.211,q))
        s.dye("111e39",ramp(.21,.045,abs(bar-.159))*(.32+.25*wing))
        s.dye("0c1b33",ramp(.775,.985,ripple_q))
        s.dye("38768a",.39*ramp(.319,.66,broad))
        s.dye("162841",.35*ramp(-.15,-.57,broad))
        field = .095+.105*bell((a-.35)/.161)+.066*broad+.024*fine
        tear = ramp(.192,.309,a)*ramp(1.11,.69,a)
        s.dye("217280",ramp(.172,.017,abs(bar))*tear*.76)
        s.dye("72c7bf",ramp(.039,.075,field-abs(bar+.022))*tear*.83)
        s.dye("d6ecdf",ramp(.078,.158,field-abs(bar+.05))*tear*.84)
        # Sparse marginal markings break into smaller and smaller cells towards
        # the back. A handful of pale ocelli sit in a charcoal ring.
        road = .562+.136*np.sin(9.2*a)-.227*bell(a/.234)+.058*broad
        festoon = ramp(.314,.055,abs(q-road))*ramp(.13,.239,a)
        envelope = (.161+.67*festoon+.193*ramp(.8,.3,abs(bar))+.247*broad)
        keep = ramp(.08,.247,q)*ramp(.959,.685,q)*ramp(1.176,.927,a)
        show = keep*ramp(.08,.247,envelope+tone-.816)
        roundel = dots+.132*fine
        s.dye("0a1b32",show*ramp(1.39,.911,roundel)*.93)
        s.dye("60b6bd",show*ramp(.96,.612,roundel))
        s.dye("c2f0e2",show*ramp(.68,.291,roundel)*(.58+.42*festoon))
        dust = ramp(.78,.97,p+.514*broad)*ramp(1.06,.464,salt)
        s.dye("89c7c1",dust*(.63+.32*festoon))
        s.dye("eecc8f",ramp(.873,.995,p)*ramp(.861,.312,salt)*.83)
        # Low, fibrous eyebrow highlights and a central spinal ridge.
        orbit = ((a-.233)/.051)**2+((z+.632)/.057)**2
        s.dye("091a30",ramp(2.94,.27,orbit))
        s.dye("448a8b",.62*bell((orbit-1.42)/.37))
        s.dye("235468",.837*bell((a-.021)/.013)*ramp(-.49,-.148,z))
        s.dye("2d6d77",.49*bell((a-.082+.036*q)/.024))
        s.dye("11667c",ramp(.058,.002,abs(q-.045))*(.47+.314*broad))
        s.m += .096*tear*bell(bar/.15)+.061*festoon
        s.r -= .068*festoon
    else:
        s = Wash(x,"dce5d2",.451,.032)
        s.dye("f5eddb",bell((a-.16)/.413)*.98)
        s.dye("b2d1c5",.568*wing)
        s.dye("66878c",.7*ramp(.57,.991,ripple_q)*wing)
        s.dye("678f93",.79*ramp(.28,.019,ripple_q)*wing)
        s.dye("455f6d",.86*ramp(.807,.974,ripple_q)*ramp(.019,.317,a))
        s.dye("14283b",ramp(.601,.974,q)*ramp(.954,1.215,a))
        s.dye("6ba8a0",.53*bell((bar+.111)/.079))
        cloud = ramp(.483,.119,a)*ramp(-.261,-.035,z)*ramp(.455,.174,z)
        freckles = ramp(.724,1.006,tone+.336*broad)*cloud
        s.dye("536871",ramp(1.21,.751,dots)*freckles)
        s.dye("23374a",ramp(.712,.307,dots)*freckles)
        s.dye("365464",.812*ramp(.635,.954,p+.32*fine)*ramp(.938,.257,salt)*cloud)
        # Shadow of the pouches. Centre lines follow the actual folds.
        for i in range(5):
            t = (a-.033-.008*i)/(.189-.011*i)
            line = z-(-.438+.073*i-.055*t+.021*np.sin(np.pi*t))
            mask = ramp(0.,.176,t)*ramp(1.,.839,t)
            s.dye("947a71",.647*mask*bell(line/.029))
            s.dye("795854",.857*mask*bell(line/.014))
        s.dye("c1b29d",ramp(.034,.009,q)*ramp(.214,.133,a))
    # Opaline leading margin and traces of copper only towards the extremities.
    edge = q+.002*fine+.003*broad
    s.dye("439998",.86*tip*ramp(.136,.028,edge))
    s.dye("d39764",tip*ramp(.07,.018,abs(edge-.039)))
    s.dye("b9e8d9",ramp(.021,.002,q)*(.72+.28*wing))
    s.dye("384e5e",ramp(.981,.999,q))
    # Irregular sensory pore lines and small freckles concentrated above and
    # beneath the feeding lobes rather than covering the whole face.
    mask = ramp(.344,.185,a)*ramp(-.473,-.618,z)*ramp(.012,.049,q)
    row = q-.025-.023*np.cos(18.*a)-.005*noise(38.*x,48.*z,208)
    beading = bell(row/.006)*ramp(.21,.76,np.cos(315*x+.421*fine))
    s.dye("32434c",mask*beading*.647)
    s.dye("d6d3ac",mask*ramp(.453,.761,noise(114*x+.773*fine,135*z+.71*broad,206))*.431)
    s.dye("16303e",mask*ramp(.351,.696,noise(119*x+.671*broad,121*z+.792*fine,207))*.472)
    s.value(1.+.094*broad+.058*fine+.025*grit+.035*rays)
    s.h = .106*grit+.078*fine+.07*broad+.26*rays+.095*bell((salt-.82)/.32)
    s.r += .051*fine+.025*grit-.042*tip
    return s


def mantle(t,v):
    """Light-filtering inner folds, with a warmer line along the rolled lip."""
    inner = v>.5
    u = np.where(inner,2.*v-1.,2.*v)
    fine = ripple(21*t,13*u,233)
    s = Wash(t,"15334f",.398,.046)
    rim = np.minimum(u,1.-u)
    s.dye("2e6577",.88*bell((u-.411)/.22))
    s.dye("7bc8c2",.66*bell((u-.703+.078*fine)/.105))
    s.dye("accdbb",inner*.98)
    s.dye("e8e4ca",inner*bell((u-.71)/.248))
    s.dye("dfad76",ramp(.112,.015,rim+.019*fine))
    s.dye("f2ddad",ramp(.044,.002,rim))
    s.dye("93bcb1",ramp(.748,1.,t))
    s.dye("e3cb98",ramp(.426,.752,noise(68*t,32*u,251))*ramp(.76,.111,t)*.625)
    s.dye("18465a",ramp(.492,.742,noise(53*t,18*u,250))*ramp(.501,.011,t)*.577)
    folds = np.cos(64*u+.671*fine)
    s.value(1.+.043*fine+.067*inner*folds)
    s.h = .191*fine+.198*inner*folds
    return s


def ray_fin(s,t):
    a = Wash(s,"1c3e55",.418,.085)
    haze = ripple(s*7,t*5.2,93)
    rays = np.cos(49*s+.44*haze)
    a.dye("335a63",.54*(.37+haze)+.711*t)
    a.dye("538e91",ramp(.782,.905,t-.047*haze))
    a.dye("9acad1",ramp(.109,.033,s)*.76)
    a.dye("d8aa70",ramp(.036,.008,s)*.93)
    a.dye("a9c5b7",ramp(.89,.991,s))
    a.value(1.+.064*haze+.052*rays)
    a.h = .12*haze+.139*rays
    return a


def imbricated(x,y):
    # Overlapping, staggered scales. At each texel retain the foremost reachable
    # scale so the fine crescent on the rim turns under the next plate.
    i = np.floor(x).astype(np.int32)
    j = np.floor(y).astype(np.int32)
    a = x-i.astype(np.float32)
    b = y-j.astype(np.float32)
    phase = np.full_like(a,-5.)
    height = np.zeros_like(a)
    shade = np.zeros_like(a)
    tilt = np.zeros_like(a)
    for k in (-1,0,1):
        for l in (0,1):
            u,v = i+k,j+l
            dx = a-k-.5*(v%2).astype(np.float32)-.067*hash2(u,v,407)
            dy = b-l-.023*hash2(u,v,415)
            radius = np.sqrt((dx/.861)**2+(dy/.923)**2)
            inside = ((radius<1.) & (phase<dx))
            phase = np.where(inside,dx,phase)
            height = np.where(inside,radius,height)
            tilt = np.where(inside,dy,tilt)
            shade = np.where(inside,hash2(u,v,396),shade)
    return height,shade,tilt


def fish_surface(u,v):
    z = u*.262-.155
    y = v*.092-.044
    width,top,bot = cross_section(SHOAL,z)
    h = np.clip((2*y-top-bot)/np.maximum(.009,top-bot),-1.,1.)
    wave = ripple(8*u,4.2*v,316)
    fine = ripple(51*u,21*v,362)
    scales = ramp(.265,.393,u)*ramp(1.05,.848,u)*ramp(.996,.694,abs(h))
    a = Wash(u,"b8c5b0",.331,.192)
    # Dark kelp green above, cool silver cheeks, warm flaxen belly.
    a.dye("e6e2c4",ramp(-.04,-.69,h))
    a.dye("efba72",.71*ramp(-.38,-.988,h)*ramp(.083,.4,u))
    a.dye("489a9e",.823*ramp(-.761,.218,h))
    a.dye("176d75",ramp(0.,.751,h))
    a.dye("173b53",.924*ramp(.421,.981,h))
    a.dye("1c5170",.469*bell((h-.824)/.151)*ramp(-.219,.59,wave))
    # Interrupted dark kelp bars on the shoulder. The cream stripe follows a
    # curved lateral line from behind the eye to the fork of the tail.
    streak = h+.128*wave-.055*fine
    bands = np.sin(45*u-2.7*h+1.6*wave+.2*fine)
    a.dye("16535e",ramp(-.208,.82,bands)*ramp(.028,.652,streak)*.836)
    a.dye("6da58a",ramp(-.452,-.989,bands)*ramp(.184,.797,streak)*.72)
    lateral = .0064+.0061*np.sin(4.01*u+.27)-.0027*u+.00041*wave
    line = y-lateral
    taper = ramp(.102,.244,u)*ramp(.987,.839,u)
    a.dye("0e4153",.834*ramp(.009,.0023,abs(line+.002))*taper)
    a.dye("112f48",.889*ramp(.0043,.00163,abs(line+.00073))*taper)
    a.dye("70d3cf",.818*ramp(.00255,.000684,abs(line+.00391))*taper)
    a.dye("c78936",.92*ramp(.00525,.00262,abs(line-.00364))*taper)
    a.dye("f5c55b",.979*ramp(.00336,.00129,abs(line-.00325))*taper)
    a.dye("fff1a7",.907*ramp(.00159,.000314,abs(line-.00198))*taper)
    a.dye("de8f43",.498*bell((line+.022+.0016*wave)/.0052)*taper)
    a.dye("5c8e8d",.234*bell((line+.014)/.00433))
    # Pearlescent markings under and behind the orbit. A smaller bounded dark
    # spot on the peduncle gives distant predators a false aim point.
    eye = np.sqrt(((z+.121)/.0104)**2+((y-.01072)/.01026)**2)
    a.dye("d39442",.911*bell((eye-1.026)/.224))
    a.dye("263940",ramp(1.036,.821,eye))
    cheek = ramp(.366,.217,u)*ramp(.021,.11,u)
    lower = y+.001+.005*np.sin(21*u-1.6)-.00076*wave
    a.dye("c98b45",cheek*bell(lower/.0015))
    a.dye("6baba3",cheek*bell((lower+.0062)/.0019))
    a.dye("3c6672",cheek*bell((lower+.0103)/.00116))
    ocellus = np.sqrt(((z-.0716)/.0081)**2+((y-.004)/.0071)**2)+.051*fine
    a.dye("e1ac59",ramp(1.38,.998,ocellus))
    a.dye("cae5ad",ramp(1.03,.91,ocellus))
    a.dye("17405c",ramp(.964,.794,ocellus))
    a.dye("111d32",ramp(.77,.394,ocellus))
    # Surface relief is in the normal map. Only the narrow scale rims brighten.
    sx = (z+.12)/.00414-.67*h+.194*wave
    sy = (y-lateral)/.00277+1.67*h+.112*wave+.063*fine
    r,salt,angle = imbricated(sx,sy)
    glint = ramp(.689,.962,r)*ramp(-.63,.37,angle)*(.326+salt*.674)
    a.dye("ddf0d7",glint*scales*.618)
    a.dye("195562",scales*.46*bell((r-.962)/.097)*ramp(.05,-.38,angle))
    head = ramp(.388,.243,u)*ramp(.05,.134,u)*ramp(1.02,.712,abs(h))
    pinpoint = noise(z*612+.774*wave,y*588+.637*fine,319)
    a.dye("4f7575",head*ramp(.385,.872,pinpoint)*.72)
    a.dye("e6e9b3",head*ramp(.453,.758,noise(z*443+.668*fine,y*479+.936*wave,320))*.55)
    # A raised naris under the orbit and a curved chain of sensory pores.
    pit = np.sqrt(((z+.1351)/.00179)**2+((y-.0074)/.0011)**2)
    a.dye("c5be91",ramp(1.48,.91,pit))
    a.dye("1c393f",ramp(.989,.641,pit))
    row = y-.0011+.0033*np.sin(23*u-1.42)-.00037*wave
    pores = bell(row/.000717)*ramp(.481,.981,np.cos(1371*z+.482*wave))
    a.dye("2b4a57",head*pores*.874)
    a.value(1.+.081*wave+.031*fine+scales*(.267*(salt-.461)-.086*angle))
    a.h = .181*fine+(.753*r*r+.27*angle+.204*salt)*scales
    a.r += .031*wave+.025*fine-.065*glint*scales
    a.m += scales*(.117*salt+.21*glint)
    return a


def fish_fin(s,t,tail=False):
    a = Wash(s,"7db5af",.367,.123)
    fine = ripple(12*s,9*t,433)
    count = 12 if tail else 14
    vein = np.cos(tau*count*s+.361*fine)
    ridge = ramp(.369,.948,vein)
    edge = np.minimum(s,1.-s)
    # A thin translucent-looking amber membrane over dark leading spines.
    # This is deliberately opaque for instanced shoals and correct depth.
    a.dye("db9937",ramp(.06,.68,t+.063*fine))
    a.dye("eeb454",ramp(.34,.83,t))
    a.dye("d66732",.87*ramp(.684,.976,t+.035*fine))
    a.dye("417678",ramp(.148,.042,edge)*.858)
    a.dye("16374c",ramp(.147,.044,edge+.015*fine)*t)
    a.dye("e2d38b",.78*ramp(.044,.018,edge))
    if tail:
        a.dye("358687",.624*bell((s-.5)/.247)*bell((t-.611)/.291))
        a.dye("13374a",.896*ramp(.125,.041,abs(edge-.185))*ramp(.424,.861,t))
        a.dye("96d9c6",.911*ramp(.059,.011,abs(edge-.124))*ramp(.552,.912,t))
    a.dye("f0e2a2",ridge*.52)
    a.dye("d6edca",ramp(.935,.997,t))
    a.value(1.+.119*vein+.078*fine)
    a.h = .367*ridge+.162*vein+.128*fine
    return a


def optic(u,v,fish):
    x = (u-.5)*2.
    y = (v-.5)*2.
    phi = np.arctan2(y,x)
    r = np.sqrt(x*x+y*y)
    fib = ripple(np.sin(phi)*36,np.cos(phi)*36+r*3.,511)
    a = Wash(x,"a45d22",.126,.052)
    a.dye("d09236",.882*bell((r-.619)/.213))
    a.dye("ebca72",.891*ramp(.391,.691,y))
    a.dye("581f19",.764*bell((r-.786)/.037))
    a.dye("f7cd60",.878*bell((r-.822)/.025))
    a.dye("26353c",ramp(.813,.867,r))
    a.dye("463528",ramp(.213,.754,y)*.706)
    a.value(1.+.416*fib)
    pupil = np.sqrt((x/(.545 if fish else .628))**2+(y/(.552 if fish else .347))**2)
    pupil += .022*fib
    a.dye("fae694",ramp(1.122,1.005,pupil)*.91)
    a.dye("1a2331",ramp(1.043,.958,pupil))
    a.dye("060e19",ramp(.934,.592,pupil))
    a.r -= .037*ramp(1.074,.243,pupil)
    a.m += .129*bell((r-.659)/.16)
    return a


def atlas(species):
    ray = species=="moonveil"
    n = 1024 if ray else 768
    layers = [np.full((n,n,3),rgb,dtype=np.uint8)
              for rgb in ((255,255,255),(128,128,255),(255,106,14))]
    def tile(bounds,paint,*params):
        # Extend each island into its gutter so filtering sees the same colour
        # on either side. Both ray charts meet at the pectoral leading edge.
        u,v,w,h = bounds
        pad = 7 if ray else 6
        x0,y0 = max(0,int(u*n)-pad),max(0,int(v*n)-pad)
        x1,y1 = min(n,int(w*n)+pad),min(n,int(h*n)+pad)
        xs = np.clip(((np.arange(x0,x1,dtype=np.float32)+.5)/n-u)/(w-u),0.,1.)
        ys = np.clip(((np.arange(y0,y1,dtype=np.float32)+.5)/n-v)/(h-v),0.,1.)
        colors = paint(*np.meshgrid(xs,ys),*params)
        for out,buf in zip(layers,colors.bake()):
            out[y0:y1,x0:x1,:] = buf
    if ray:
        tile(RAY_TOP,ray_skin,True)
        tile(RAY_KEEL,ray_skin,False)
        tile(RAY_MANTLE,mantle)
        tile(RAY_FIN,ray_fin)
    else:
        tile(FISH_BODY,fish_surface)
        tile(FISH_WEB,fish_fin)
        tile(FISH_TAIL,fish_fin,True)
    tile(IRIS,optic,not ray)
    return layers


def write_png(path,array):
    """Eight-bit RGB with lossless row differencing. No external image tools."""
    import zlib
    def chunk(name,data):
        return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data))
    h,w,_ = array.shape
    header = struct.pack(">2I5B",w,h,8,2,0,0,0)
    # Atlas samples use bottom-left origin. PNG rows start at the upper edge.
    rgb = array[::-1]
    sub = np.empty_like(rgb)
    sub[:,0] = rgb[:,0]
    sub[:,1:] = rgb[:,1:]-rgb[:,:-1]
    byterows = np.ones((h,1+3*w),dtype=np.uint8)
    byterows[:,1:] = sub.reshape(h,-1)
    path.write_bytes(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",header)
                     +chunk(b"IDAT",zlib.compress(byterows.tobytes(),6))+chunk(b"IEND",b""))


def material(s):
    m = bpy.data.materials.new(s.name.title()+("Skin" if s.name=="moonveil" else "Scales"))
    m.use_backface_culling = True
    nodes = m.node_tree.nodes
    link = m.node_tree.links.new
    shader = nodes["Principled BSDF"]
    images = []
    # glTF multiplies baseColorTexture by COLOR_0 automatically. Keep the
    # standard image sockets direct so all three resources survive the export.
    with TemporaryDirectory(prefix="reef-") as tmp:
        for i,(tag,buf) in enumerate(zip(("Albedo","Normal","Reflectance"),atlas(s.name))):
            path = Path(tmp)/(s.name+tag+".png")
            write_png(path,buf)
            img = bpy.data.images.load(str(path))
            img.colorspace_settings.name = "sRGB" if not i else "Non-Color"
            img.pack()
            sampler = nodes.new("ShaderNodeTexImage")
            sampler.location = (-820,320-i*420)
            sampler.image = img
            images.append(sampler.outputs["Color"])
    link(images[0],shader.inputs["Base Color"])
    normals = nodes.new("ShaderNodeNormalMap")
    normals.location = (-439,-120)
    link(images[1],normals.inputs["Color"])
    link(normals.outputs["Normal"],shader.inputs["Normal"])
    split = nodes.new("ShaderNodeSeparateColor")
    split.location = (-433,-410)
    link(images[2],split.inputs["Color"])
    link(split.outputs["Green"],shader.inputs["Roughness"])
    link(split.outputs["Blue"],shader.inputs["Metallic"])
    return m


def bl(p):
    return p[0],-p[2],p[1]


def game(p):
    return V(p[0],p[2],-p[1])


def anatomy_checks(s,mesh):
    """Test actual Blender triangles before glTF splits vertices along UV seams."""
    from mathutils.bvhtree import BVHTree
    mesh.calc_loop_triangles()
    faces = [list() for _ in mesh.polygons]
    for tri in mesh.loop_triangles:
        faces[tri.polygon_index].append(tuple(tri.vertices))
    vertices = [v.co.copy() for v in mesh.vertices]
    first = 0
    body = None
    for part,_,count in s.parts:
        triangles = [tri for f in faces[first:first+count] for tri in f]
        first += count
        tree = BVHTree.FromPolygons(vertices,triangles,all_triangles=True)
        for i,j in tree.overlap(tree):
            if i>=j or set(triangles[i]).intersection(triangles[j]):
                continue
            raise ValueError(f"{s.name} self-intersection in {part} at {i} and {j}")
        if body is None:
            body = tree
        elif not tree.overlap(body):
            raise ValueError(f"{s.name} detached {part}")
    print("ANATOMY",s.name,len(s.parts)-1,"root attachments verified, no self-intersections",flush=True)


def mesh_object(s):
    mesh = bpy.data.meshes.new(s.name.title())
    mesh.from_pydata([bl(v-s.origin) for v in s.pts],[],[[i for i,d in f] for f in s.faces])
    if mesh.validate(verbose=True):
        raise ValueError(f"{s.name} required geometry corrections")
    mesh.update()
    anatomy_checks(s,mesh)
    mesh.uv_layers.new(name="Skin")
    mesh.uv_layers.new(name="Swim")
    mesh.uv_layers.active_index = 0
    mesh.uv_layers[0].active_render = True
    mesh.color_attributes.new(name="Chromatophores",type="BYTE_COLOR",domain="CORNER")
    uv0 = mesh.uv_layers[0]
    uv1 = mesh.uv_layers[1]
    color = mesh.color_attributes["Chromatophores"]
    for f,section in zip(mesh.polygons,s.faces):
        f.use_smooth = True
        for loop,(idx,d) in zip(f.loop_indices,section):
            assert mesh.loops[loop].vertex_index==idx
            uv0.data[loop].uv = d.texel
            primary,secondary = s.weights(d)
            uv1.data[loop].uv = primary,1.-secondary
            color.data[loop].color = (*d.color,1.)
    if s.name=="sunfin":
        # Separate the two vanishing membranes at the trailing edge. The upper
        # prong is an exact cusp with cancelling tangents if smoothed across it.
        x0,y0,x1,y1 = FISH_TAIL
        lip = {idx for f in s.faces for idx,d in f
               if x0<=d.texel[0]<=x1 and y0<=d.texel[1]<=y1 and
               min(abs(d.texel[0]-x0),abs(d.texel[0]-x1),abs(d.texel[1]-y1))<.00001}
        for e in mesh.edges:
            if all(idx in lip for idx in e.vertices):
                e.use_edge_sharp = True
    mesh.materials.append(material(s))
    obj = bpy.data.objects.new(s.name.title(),mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.context.view_layer.update()
    return obj


def swim(species,pos,weights,phase):
    """Preview displacement equations. Phase is in radians, not seconds."""
    p = pos.copy()
    x,z = pos[:,0],pos[:,2]
    a,b = weights[:,0],weights[:,1]
    if species=="moonveil":
        beat = np.sin(phase-1.11*a-1.53*z)
        p[:,1] += .358*a*beat
        p[:,0] -= np.sign(x)*.061*a*beat**2
        p[:,0] += .056*b*np.sin(phase*.86-4.12*b)
    else:
        beat = np.sin(phase-12.5*z)
        p[:,0] += .024*a*beat
        p[:,2] -= .0031*a*beat**2
        p[:,1] += .0035*b*np.sin(.847*phase+31*z+11*x)
    return p


def sweep(species,pos,weights,faces):
    def normals(p):
        a,b,c = p[faces[:,0]],p[faces[:,1]],p[faces[:,2]]
        return np.cross(b-a,c-a)
    n = normals(pos)
    areas = np.linalg.norm(n,axis=1)
    assert np.min(areas)>1e-12
    lo,hi = pos.min(axis=0),pos.max(axis=0)
    min_area = 1.
    min_dot = 1.
    for phase in np.linspace(0.,2*tau,33):
        p = swim(species,pos,weights,phase)
        norm = normals(p)
        lengths = np.linalg.norm(norm,axis=1)
        min_area = min(min_area,np.min(lengths/areas))
        min_dot = min(min_dot,np.min((n*norm).sum(axis=1)/(areas*lengths)))
        lo = np.minimum(lo,p.min(axis=0))
        hi = np.maximum(hi,p.max(axis=0))
    print("MOTION",species,"33 poses","min. area ratio",round(float(min_area),4),
          "min. normal dot",round(float(min_dot),4),"swept bounds",
          lo.round(5).tolist(),hi.round(5).tolist(),flush=True)
    if min_area<.25 or min_dot<0.:
        raise ValueError("Foldover during swimming stroke")


def inspect_glb(s,path):
    raw = path.read_bytes()
    length = struct.unpack_from("<I",raw,12)[0]
    doc = json.loads(raw[20:20+length])
    assert len(doc["meshes"])==len(doc["nodes"])==len(doc["materials"])==1
    assert len(doc["images"])==3 and all("bufferView" in img for img in doc["images"])
    assert not any(k in doc for k in ("skins","cameras","animations"))
    assert not any(k in doc["nodes"][0] for k in ("translation","rotation","scale","matrix"))
    m = doc["materials"][0]
    assert m.get("alphaMode","OPAQUE")=="OPAQUE" and "normalTexture" in m
    assert {"baseColorTexture","metallicRoughnessTexture"}<=m["pbrMetallicRoughness"].keys()
    draws = doc["meshes"][0]["primitives"]
    assert len(draws)==1
    attrs = draws[0]["attributes"]
    assert {"POSITION","NORMAL","TANGENT","COLOR_0","TEXCOORD_0","TEXCOORD_1"}<=attrs.keys()
    def fetch(k):
        a = doc["accessors"][k]
        view = doc["bufferViews"][a["bufferView"]]
        start = 28+length+view.get("byteOffset",0)+a.get("byteOffset",0)
        dtype = np.dtype({5121:"u1",5123:"<u2",5125:"<u4",5126:"<f4"}[a["componentType"]])
        n = {"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4}[a["type"]]
        buf = np.ndarray((a["count"],n),dtype=dtype,buffer=raw,offset=start,
                         strides=(view.get("byteStride",n*dtype.itemsize),dtype.itemsize))
        if a.get("normalized"):
            buf = buf.astype(np.float32)/np.iinfo(dtype).max
        assert np.isfinite(buf).all()
        return buf
    pos = fetch(attrs["POSITION"])
    weights = fetch(attrs["TEXCOORD_1"])
    uv = fetch(attrs["TEXCOORD_0"])
    col = fetch(attrs["COLOR_0"])
    faces = fetch(draws[0]["indices"]).reshape(-1,3)
    assert len(faces)==s.tri and np.min(uv)>=0 and np.max(uv)<=1
    for attr in ("NORMAL","TANGENT"):
        length3 = np.linalg.norm(fetch(attrs[attr])[:,:3],axis=1)
        assert np.min(length3)>.996 and np.max(length3)<1.004
    assert np.min(col)<.17 and np.max(col)>.99
    assert np.allclose(weights.min(axis=0),0.,atol=.00001)
    assert np.allclose(weights.max(axis=0),1.,atol=.002)
    assert np.allclose(np.ptp(pos,axis=0),s.size,atol=.000001)
    assert np.allclose(pos.max(axis=0)+pos.min(axis=0),0.,atol=.000001)
    for p,w in zip(pos,weights):
        d = Dot(V(*map(float,p))+s.origin,(),WHITE,w[1])
        assert np.allclose(s.weights(d),w,atol=2.e-5)
    sweep(s.name,pos.astype(np.float64),weights.astype(np.float64),faces)
    print("GLB",s.name,len(raw),"bytes",len(pos),"vertices",len(faces),"triangles",
          "one opaque surface",m["name"],"images",
          [(im["name"],doc["bufferViews"][im["bufferView"]]["byteLength"]) for im in doc["images"]],
          flush=True)


def roundtrip(s,path):
    # Inspect the actual runtime export, not the pre-export object.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path),merge_vertices=False)
    objects = list(bpy.context.scene.objects)
    assert len(objects)==1 and objects[0].type=="MESH"
    obj = objects[0]
    mesh = obj.data
    assert not mesh.validate(verbose=True)
    mesh.calc_loop_triangles()
    assert len(mesh.loop_triangles)==s.tri and len(mesh.materials)==1
    assert len(mesh.uv_layers)==2 and len(mesh.color_attributes)==1
    shade = mesh.materials[0].node_tree
    images = [node for node in shade.nodes if node.type=="TEX_IMAGE" and node.image]
    assert len(images)==3 and all(min(node.image.size)>=768 for node in images)
    assert any(node.type in ("VERTEX_COLOR","ATTRIBUTE") for node in shade.nodes)
    size = V(obj.dimensions.x,obj.dimensions.z,obj.dimensions.y)
    assert max(abs(size[i]-s.size[i]) for i in range(3))<.000002
    print("REIMPORT",s.name,obj.name,"dimensions",tuple(round(x,6) for x in size),
          "UV",len(mesh.uv_layers),"colour",len(mesh.color_attributes),"maps",len(images),"OK",flush=True)
    return obj


def build(s,path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    obj = mesh_object(s)
    path.parent.mkdir(exist_ok=True,parents=True)
    bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",
                              export_vertex_color="ACTIVE",export_texcoords=True,
                              export_normals=True,export_tangents=True,
                              export_cameras=False,export_lights=False,
                              export_animations=False,export_yup=True,use_selection=True)
    inspect_glb(s,path)
    return roundtrip(s,path)


def studio(s,quick):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 2
    sc.cycles.device = "CPU"
    sc.cycles.samples = 3 if quick else 8
    sc.cycles.max_bounces = 3
    sc.cycles.use_denoising = True
    sc.cycles.denoising_use_gpu = False
    sc.render.resolution_x = 936 if quick else 1332
    sc.render.resolution_y = 600 if quick else 854
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    sc.world = bpy.data.worlds.new("Water column")
    nodes = sc.world.node_tree.nodes
    link = sc.world.node_tree.links.new
    uvw = nodes.new("ShaderNodeTexCoord")
    axis = nodes.new("ShaderNodeSeparateXYZ")
    offset = nodes.new("ShaderNodeMath")
    offset.operation = "MULTIPLY_ADD"
    offset.inputs[1].default_value = -.68
    offset.inputs[2].default_value = .492
    rampnode = nodes.new("ShaderNodeValToRGB")
    colors = rampnode.color_ramp.elements
    colors[0].color = (.0026,.013,.028,1)
    colors[1].color = (.038,.265,.283,1)
    colors.new(.46).color = (.006,.041,.067,1)
    link(uvw.outputs["Generated"],axis.inputs["Vector"])
    link(axis.outputs["Z"],offset.inputs[0])
    link(offset.outputs[0],rampnode.inputs["Fac"])
    link(rampnode.outputs["Color"],nodes["Background"].inputs["Color"])
    scale = 1. if s.name=="moonveil" else .123
    for name,p,power,color,size in [
            ("Sun", (1.57,2.411,-1.467),147,(1.,.945,.799),1.461),
            ("Sky", (-1.653,1.884,1.109),175,(.492,.856,1.),1.073),
            ("Reef", (1.155,-1.875,-.562),68,(.676,.884,1.),2.093),
            ("Sea", (-1.765,-.216,-1.781),59,(.612,.822,1.),1.621),
            ("Rim", (1.187,.867,2.411),92,(.384,.914,.896),.89)]:
        lamp = bpy.data.lights.new(name,"AREA")
        lamp.energy = power*scale*scale
        lamp.color = color
        lamp.shape = "DISK"
        lamp.size = size*scale
        obj = bpy.data.objects.new(name,lamp)
        sc.collection.objects.link(obj)
        obj.location = bl(V(*p)*scale)
        obj.rotation_euler = (-obj.location).to_track_quat("-Z","Y").to_euler()
    data = bpy.data.cameras.new("Observation")
    data.clip_start = .008
    cam = bpy.data.objects.new(data.name,data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    return sc


def pose_copy(s,obj,phase):
    # Pose a disposable copy using only data found on the re-imported GLB.
    clone = obj.copy()
    clone.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(clone)
    mesh = clone.data
    weights = np.zeros((len(mesh.vertices),2))
    for loop,d in zip(mesh.loops,mesh.uv_layers[1].data):
        weights[loop.vertex_index] = d.uv[0],1.-d.uv[1]
    pos = np.asarray([game(v.co) for v in mesh.vertices])
    bent = swim(s.name,pos,weights,phase)
    for v,p in zip(mesh.vertices,bent):
        v.co = bl(p)
    mesh.update()
    # Exported custom normals are for the resting pose. Re-average across seams
    # only in this preview mesh. The GLB contains the undistorted rest normals.
    normals = {}
    coords = [tuple(round(float(x),7) for x in v) for v in pos]
    for f in mesh.polygons:
        n = V(*f.normal)*f.area
        for i in f.vertices:
            key = coords[i]
            normals[key] = normals.get(key,V())+n
    mesh.normals_split_custom_set_from_vertices([normals[key].norm() for key in coords])
    return clone


def preview(s,obj,args):
    sc = studio(s,args.quick)
    ray = s.name=="moonveil"
    poses = ({
        "hero": ((1.67,1.86,-2.547),(.0,-.042,.062),42),
        "face": ((.679,.416,-1.636),(.117,-.044,-.675),40),
        "under": ((1.158,-2.436,-2.23),(.0,-.061,-.054),40),
        "swim": ((.42,.768,-3.127),(.0,.037,-.046),40),
        "plan": ((.0,4.4,.001),(.0,.0,.0),40)}
        if ray else {
        "hero": ((.451,.117,-.263),(.0,-.003,-.003),49),
        "face": ((.171,.042,-.205),(.007,.0,-.082),40),
        "side": ((.529,.01,-.013),(.0,.0,.0),51),
        "swim": ((-.391,.127,-.293),(.0,-.003,-.011),47),
        "shoal": ((.754,.211,-.576),(.0,.012,.002),34)})
    cam = sc.camera
    args.preview.mkdir(exist_ok=True,parents=True)
    views = args.views or ("hero","face","under" if ray else "side","swim" if ray else "shoal")
    for view in views:
        if view not in poses:
            continue
        eye_pos,centre,focal = poses[view]
        copies = []
        obj.hide_render = view in ("swim","shoal")
        if view=="swim":
            copies.append(pose_copy(s,obj,2.927 if ray else .641))
        if view=="shoal":
            for i,(coord,yaw,roll,scale) in enumerate((
                    ((.0,.0,.0),-.117,.0,1.),
                    ((-.198,.129,-.229),.16,.101,.776),
                    ((-.293,-.126,-.278),-.129,.155,.829),
                    ((-.148,.187,.178),-.17,-.129,.838),
                    ((-.234,-.113,.072),.089,-.189,.814),
                    ((.138,-.089,.261),.102,-.161,.972))):
                copy = pose_copy(s,obj,1.731*i)
                copy.location = bl(coord)
                copy.rotation_euler = (-.084*roll,-roll,yaw)
                copy.scale = (scale,scale,scale)
                copies.append(copy)
        for copy in copies:
            copy.hide_render = False
        cam.location = bl(eye_pos)
        cam.rotation_euler = (Vector(bl(centre))-cam.location).to_track_quat("-Z","Y").to_euler()
        cam.data.lens = focal
        sc.render.filepath = str(args.preview.resolve()/("reef-"+s.name+"-"+view+".png"))
        bpy.ops.render.render(write_still=True)
        for clone in copies:
            data = clone.data
            bpy.data.objects.remove(clone,do_unlink=True)
            bpy.data.meshes.remove(data)
        obj.hide_render = False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    species = {"moonveil":moonveil,"sunfin":sunfin}
    parser.add_argument("--species",choices=list(species),nargs="+",default=list(species))
    parser.add_argument("--topology",action="store_true")
    parser.add_argument("--preview",type=Path)
    parser.add_argument("--quick",action="store_true")
    parser.add_argument("--views",nargs="+")
    parser.add_argument("--check-only",action="store_true")
    parser.add_argument("--reimport",action="store_true")
    params = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else sys.argv[1:]
    args = parser.parse_args([] if "--factory-startup" in params else params)
    if args.topology:
        for name in args.species:
            species[name]()
        return
    global bpy,np,Vector
    import bpy
    import numpy as np
    from mathutils import Vector
    if not bpy.app.background or "--factory-startup" not in sys.argv:
        raise RuntimeError("Run as a separate background job with --factory-startup.")
    with TemporaryDirectory(prefix="reef-") as tmp:
        for name in dict.fromkeys(args.species):
            s = species[name]()
            path = (Path(tmp) if args.check_only and not args.reimport else OUT)/(s.name+".glb")
            if args.reimport:
                inspect_glb(s,path)
                obj = roundtrip(s,path)
            else:
                obj = build(s,path)
            if args.preview:
                preview(s,obj,args)


if __name__=="__main__":
    main()
