"""SF-7 Vanguard Survey, exterior • Helion Vanguard

Run in a separate Blender 5.2 background process from the game root.
    blender -b --factory-startup -t 2 --python-exit-code 1 --python blender_src/vanguard_survey.py
    Optional after --: --blend blender_src/vanguard_survey.blend --preview /absolute/dir
    For iteration: --check-only --quick --preview /absolute/dir --angles bow stern

All construction coordinates are metres in Godot axes, +X starboard, +Y up, +Z aft.
The two core exhausts are at (+/-3.95, .13, 9.32). The pressure shell stops at
the open aft doorway. The game supplies the flight deck, airlock and undercarriage.
Only the exterior meshes ship. All marks and optical parts are original geometry.
"""
import argparse
import json
import random
import struct
import sys
from contextlib import contextmanager
from math import cos, sin, pi, tau, radians, sqrt
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a separate background job with --factory-startup.")

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/explore/vanguard_survey.glb"
cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("--blend", type=Path)
cli.add_argument("--preview", type=Path)
cli.add_argument("--quick", action="store_true")
cli.add_argument("--check-only", action="store_true")
cli.add_argument("--angles", nargs="+", default=["bow", "chase", "stern", "port"])
args = cli.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.name = "Vanguard Survey 07"
sc.unit_settings.system = "METRIC"
sc.render.threads_mode = "FIXED"
sc.render.threads = 2
rng = random.Random(79029)
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


def xyz(v):
    return v[0], -v[2], v[1]


def material(name, color, metal, rough, emission=None, alpha=1):
    m = bpy.data.materials.new("expedition_" + name)
    m.use_backface_culling = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1.0)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    p.inputs["Alpha"].default_value = alpha
    m.diffuse_color = (*color, alpha)
    m.metallic = metal
    m.roughness = rough
    if emission:
        p.inputs["Emission Color"].default_value = (*emission[0], 1)
        p.inputs["Emission Strength"].default_value = emission[1]
    if alpha < 1:
        m.surface_render_method = "BLENDED"
    return m


# Restrict the player's paint override to the broad shoulder and wing flashes.
WHITE = material("porcelain", (.704, .757, .786), .24, .33)
CLOUD = material("cool_grey", (.49, .574, .62), .36, .37)
PEARL = material("ice", (.82, .848, .804), .18, .39)
SLATE = material("slate", (.112, .155, .195), .41, .40)
BLUE = material("midnight", (.013, .038, .074), .36, .32)
CARBON = material("carbon", (.018, .026, .035), .24, .51)
BLACK = material("gasket", (.004, .008, .015), .085, .63)
STEEL = material("titanium", (.333, .388, .425), .77, .31)
ALLOY = material("burnished", (.092, .124, .169), .73, .38)
WARM = material("tempered_bronze", (.384, .18, .067), .70, .29)
BRASS = material("ferrule", (.63, .391, .122), .72, .291)
GOLD = material("hull", (.944, .291, .019), .26, .36)
AMBER = material("safety_amber", (1.0, .354, .012), .19, .40)
RED = material("caution", (.65, .025, .014), .22, .39)
LENS = material("optics", (.007, .057, .12), .56, .11)
GLASS = material("canopy", (.014, .094, .164), .51, .115, alpha=.72)
CORE = material("engine_core", (.06, .44, .75), .13, .26, ((.16, .68, 1), 3.2))
RING = material("engine_ring", (.025, .17, .42), .19, .32, ((.025, .34, 1), 1.9))
ICE = material("guide", (.09, .397, .52), .23, .29, ((.14, .82, 1), 1.38))
LAMP = material("nav_light_amber", (.72, .149, .009), .09, .29, ((1, .187, .016), 2.1))
PORT = material("nav_light_port", (.47, .013, .008), .15, .26, ((1, .031, .011), 2))
STBD = material("nav_light_starboard", (.006, .46, .225), .15, .26, ((.012, .98, .37), 2))
LIT = {GLASS, CORE, RING, LAMP, PORT, STBD, ICE}


class Assembly:
    """Collect indexed faces in a rigid local frame. Materials are merged at export."""
    def __init__(self, name):
        self.name = name
        self.v, self.f, self.paint, self.smooth, self.tone = [], [], [], [], []
        self.cache = {}
        self.obj = None

    def add(self, vs, mat, outward, smooth=False, tint=1):
        ids = []
        for v in vs:
            key = tuple(v)
            if key not in self.cache:
                self.cache[key] = len(self.v)
                self.v.append(Vector(v))
            ids.append(self.cache[key])
        ids = list(dict.fromkeys(ids))
        if len(ids) < 3:
            return
        a, b, c = (self.v[j] for j in ids[:3])
        n = (b-a).cross(c-a)
        if len(ids) > 4:
            # Concave markings and outline plates may start on a reflex corner.
            # Use signed area of the full polygon to orient the visible face.
            for j in range(3,len(ids)):
                n += (self.v[ids[j-1]]-a).cross(self.v[ids[j]]-a)
        if n.length_squared < 1e-18:
            return
        if n.dot(outward) < 0:
            ids.reverse()
        self.f.append(tuple(ids))
        self.paint.append(mat)
        self.smooth.append(smooth)
        self.tone.append(tint)

    def mesh(self):
        me = bpy.data.meshes.new(self.name)
        me.from_pydata([xyz(v) for v in self.v], [], self.f)
        if me.validate(verbose=True):
            raise RuntimeError("Nonconforming geometry in " + self.name)
        me.update()
        mats = list(dict.fromkeys(self.paint))
        for mat in mats:
            me.materials.append(mat)
        slots = {m: i for i, m in enumerate(mats)}
        tint = me.color_attributes.new(name="Wear", type="BYTE_COLOR", domain="CORNER")
        me.color_attributes.active_color_index = 0
        uv = me.uv_layers.new(name="Workshop")
        for f, m, curved, gain in zip(me.polygons, self.paint, self.smooth, self.tone):
            f.use_smooth = curved
            f.material_index = slots[m]
            n = f.normal
            axis = max(range(3), key=lambda i: abs(n[i]))
            for corner in f.loop_indices:
                p = me.vertices[me.loops[corner].vertex_index].co
                uv.data[corner].uv = p[(axis+1) % 3], p[(axis+2) % 3]
                tint.data[corner].color = (gain, gain, gain, 1)
        self.obj = bpy.data.objects.new(self.name, me)
        sc.collection.objects.link(self.obj)
        return self.obj


batches = []
active = None


@contextmanager
def section(label):
    global active
    previous = active
    active = Assembly(label)
    batches.append(active)
    yield
    active = previous


def face(vs, m, n, curved=False, gain=1):
    active.add(vs, m, n, curved, gain)


def plane(p, u=X, v=Y, n=Z):
    p, u, v, n = map(Vector, (p, u, v, n))
    return lambda x, y, d=0: p + u*x + v*y + n*d


def radial_frame(c, axis):
    n = Vector(axis).normalized()
    u = n.cross(Y if abs(n.y) < .88 else X).normalized()
    return plane(c, u, n.cross(u), n)


def direction(surf, x, y):
    return (surf(x, y, 1)-surf(x, y, 0)).normalized()


def fill(surf, pts, depth, m, gain=1):
    u, v = pts[0]
    face([surf(x, y, depth) for x, y in pts], m, direction(surf, u, v), gain=gain)


def inset(pts, b):
    if not b:
        return pts
    p = [Vector(v) for v in pts]
    sign = 1 if sum(a.x*c.y-c.x*a.y for a,c in zip(p,p[1:]+p[:1])) > 0 else -1
    result = []
    for i, pt in enumerate(p):
        a = (pt-p[i-1]).normalized()
        c = (p[(i+1) % len(p)]-pt).normalized()
        corner = Vector((-a.y-c.y, a.x+c.x))
        result.append(tuple(pt + corner * (sign*b/max(.16, 1+a.dot(c)))))
    return result


def plate(surf, pts, d, thick, mat, b=0, edge=None, base=False, gain=1):
    """Raised panel with a mitred light-catching edge. d is its exterior height."""
    edge = edge or mat
    low = [surf(x, y, d-thick) for x, y in pts]
    rim = [surf(x, y, d-b) for x, y in pts]
    top = [surf(x, y, d) for x, y in inset(pts, b)]
    norm = direction(surf, *pts[0])
    signed_area = sum((top[i-1]-top[0]).cross(top[i]-top[0]).dot(norm)
                      for i in range(len(top)))
    winding = 1 if signed_area > 0 else -1
    face(top, mat, norm, gain=gain)
    if base:
        face(low, mat, -norm)
    for i in range(len(pts)):
        outside = (top[i]-top[i-1]).cross(norm).normalized()*winding
        if thick > b:
            face([low[i-1],low[i],rim[i],rim[i-1]],edge,outside,gain=gain*.88)
        if b:
            face([rim[i-1],rim[i],top[i],top[i-1]],mat,norm+outside,gain=gain)


def rect(x,y,w,h,cut=0):
    a,b=w*.5,h*.5
    k=min(cut, a*.88, b*.88)
    if k==0:
        return [(x-a,y-b),(x+a,y-b),(x+a,y+b),(x-a,y+b)]
    return [(x-a+k,y-b),(x+a-k,y-b),(x+a,y-b+k),(x+a,y+b-k),
            (x+a-k,y+b),(x-a+k,y+b),(x-a,y+b-k),(x-a,y-b+k)]


def box(s,x,y,d,w,h,thickness,m,cut=0,b=0,edge=None,base=False):
    plate(s, rect(x,y,w,h,cut), d, thickness, m, b, edge, base)


def stripe(s,a,b,d,w,m,gain=1):
    a,b=Vector(a),Vector(b)
    e=(b-a).normalized()
    v=Vector((-e.y,e.x))*w*.5
    fill(s,[a-v,b-v,b+v,a+v],d,m,gain)


def strip_frame(s, pts, d, w, m):
    inner = inset(pts,w)
    for i in range(len(pts)):
        fill(s,[pts[i-1],pts[i],inner[i],inner[i-1]],d,m)


def corner(s, centre, r, a, d):
    return s(centre[0] + cos(a)*r, centre[1] + sin(a)*r, d)


def ring(s, x, y, d, radius, width, m, n=32, start=0, end=tau):
    for i in range(n):
        a,b = start+(end-start)*i/n, start+(end-start)*(i+1)/n
        quad=[corner(s,(x,y),r,t,d) for r,t in ((radius,a),(radius,b),(radius-width,b),(radius-width,a))]
        face(quad,m,direction(s,x,y))


def disc(s, x, y, d, r, m, n=14):
    face([corner(s, (x,y), r, i*tau/n, d) for i in range(n)],m,direction(s,x,y))


def lathe(s, profile, m, n=36, a0=0, a1=tau, curved=True, close=False):
    """Profile goes from the outside wall to the lip, then back down the bore."""
    rows=[]
    for r, depth in profile:
        rows.append([corner(s,(0,0),r,a0+(a1-a0)*(i % n if a1-a0==tau else i)/n,depth) for i in range(n+1)])
    normal=direction(s,0,0)
    for j in range(len(rows)-1):
        r0, z0 = profile[j]
        r1, z1 = profile[j+1]
        for i in range(n):
            angle = a0+(a1-a0)*(i+.5)/n
            radial = (corner(s,(0,0),1,angle,0)-s(0,0,0)).normalized()
            outward = radial*(z1-z0)+normal*(r0-r1)
            q=[rows[j][i],rows[j][i+1],rows[j+1][i+1],rows[j+1][i]]
            face(q, m[j] if isinstance(m,list) else m, outward, curved and abs(z1-z0) > .0001)
    if close:
        for i,sign in [(0,-1),(-1,1)]:
            if a1-a0 == tau:
                face(rows[i][:-1],m if not isinstance(m,list) else m[i],normal*sign)
            else:
                edge=[r[i] for r in rows]
                face(edge,m if not isinstance(m,list) else m[0],(rows[0][i]-rows[0][i-sign]).normalized())


def rod(a,b,r,m,n=10,r2=None,cap=True):
    a,b = Vector(a),Vector(b)
    f = radial_frame(a,b-a)
    lathe(f,[(r,0),(r2 or r,(b-a).length)],m,n,close=cap)


def handle(p,q,normal,rise,r,m):
    a,b=Vector(p),Vector(q)
    h=Vector(normal)*rise
    path=[a,a+h*.76,a.lerp(b,.09)+h,a.lerp(b,.91)+h,b+h*.76,b]
    for v,w in zip(path,path[1:]):
        rod(v,w,r,m,8)


def fastener(s, x, y, d, r=.023):
    disc(s,x,y,d,r,BLACK,8)
    disc(s,x,y,d+.0016,r*.67,STEEL,6)
    stripe(s,(x-r*.43,y),(x+r*.43,y),d+.0022,r*.18,ALLOY)


def shoulder_bolt(s,x,y,d,r):
    # Captive, hexagonal screw on a rubber washer for exposed oblique views.
    f=lambda i,j,q=0: s(i+x,j+y,q)
    lathe(f,[(r*.91,d-.014),(r,d-.004),(r*.87,d-.001),
             (r*.69,d-.001),(r*.69,d+.001),(r*.57,d+.0021)],
          [BLACK,ALLOY,BLACK,STEEL,STEEL],6,curved=False,close=True)


def vents(s, x, y, d, w, h, count, m=ALLOY, frame=SLATE, closed=False):
    box(s,x,y,d,w,h,.032,frame,.074,.009)
    fill(s,rect(x,y,w-.06,h-.06,.04),d+.002,BLACK)
    spacing = (h-.074)/count
    for i in range(count):
        u=(i-(count-1)*.5)*spacing+y
        lip=spacing*.19
        face([s(x+v,u+k*lip,d+.005+(k+1)*.013) for v,k in
              [(-w*.455,-1),(w*.455,-1),(w*.455,1),(-w*.455,1)]],m,direction(s,x,y))
        face([s(x+v,u+lip,d+h0) for v,h0 in [(-w*.455,.002),(.455*w,.002),(.455*w,.031),(-w*.455,.031)]],
             ALLOY,s(x,y+1)-s(x,y))
        if closed:
            # Exposed radiators need side returns as well as a leading lip.
            for side in (-1,1):
                e=x+side*w*.455
                face([s(e,u+t*lip,d+q) for t,q in [(-1,0),(-1,.005),(1,.031),(1,0)]],
                    ALLOY,s(x+side,y)-s(x,y))
            face([s(x+v,u-lip,d+h0) for v,h0 in [(-w*.455,0),(.455*w,0),(.455*w,.005),(-w*.455,.005)]],
                ALLOY,s(x,y-1)-s(x,y))
            box(s,x,u+lip-.0085,d+.033,w*.867,.013,.017,STEEL,0,.002)
        else:
            stripe(s,(x-w*.44,u+lip),(x+w*.44,u+lip),d+.033,.012,STEEL)
    for side in (-1,1):
        if closed:
            box(s,x+side*w*.469,y,d+.032,.023,h*.789,.037,frame,.008,.003)
        else:
            stripe(s,(x+side*w*.469,y-h*.39),(x+side*w*.469,y+h*.39),d+.032,.018,frame)


# Original single-stroke engineering alphabet. Labels are crisp at any distance,
# require no texture page and share the paint draws of the surrounding panel.
GLYPH = {
    "0": "14 34 43 41 30 10 01 03 14|03 41", "7":"04 44 12 10",
    "1":"13 24 20|10 30", "2":"03 14 34 43 42 02 00 40",
    "H":"04 00|02 42|44 40", "E":"44 04 00 40|02 32", "L":"04 00 40",
    "I":"04 44|24 20|00 40", "O":"14 34 43 41 30 10 01 03 14",
    "N":"00 04 40 44", "S":"44 14 03 12 32 41 30 00",
    "F":"00 04 44|02 32", "-":"02 42", "U":"04 01 10 30 41 44",
    "R":"00 04 34 43 32 02|22 40", "V":"04 02 20 42 44", "Y":"04 22 44|22 20",
    "A":"00 03 14 34 43 40|02 42", "T":"04 44|24 20", "P":"00 04 34 43 32 02",
    "D":"00 04 34 43 41 30 00", "C":"44 14 03 01 10 40",
    "G":"44 14 03 01 10 40 42 22", " ":"",
}


def letters(s, word, x, y, d, height, mat, width=.67, weight=.115):
    tracking=height*(width+.29)
    for j,ch in enumerate(word):
        mid = x + (j-(len(word)-1)*.5)*tracking
        for line in GLYPH[ch].split("|"):
            points=[(mid+(int(k[0])-2)*height*width/4, y+(int(k[1])-2)*height/4) for k in line.split()]
            for a,b in zip(points,points[1:]):
                v=(Vector(b)-Vector(a)).normalized()*height*weight*.36
                stripe(s,Vector(a)-v,Vector(b)+v,d,height*weight,mat)


def badge(s,x,y,d,size,mat):
    for side in (-1,1):
        fill(s,[(x+size*side*u,y+size*v) for u,v in
            [(.02,.53),(.47,-.39),(.145,-.143),(.047,.132)]],d,mat)
    fill(s,[(x+size*u,y+size*v) for u,v in [(0,.13),(.057,-.12),(0,-.46),(-.057,-.12)]],d,mat)


def scuffs(s, a,b, d, count, radius=.019, mat=STEEL):
    a,b=Vector(a),Vector(b)
    edge=b-a
    cross=Vector((-edge.y,edge.x)).normalized()
    for _ in range(count):
        mid=a+edge*rng.random()+cross*rng.uniform(-radius,radius)
        span=edge.normalized()*rng.uniform(.5,2.1)*radius
        width=cross*rng.uniform(.09,.38)*radius
        fill(s,[mid-span,mid+span,mid+width],d,mat,rng.uniform(.56,1))

def pieces(a,b,cuts):
    points=[a]+[v for v in cuts if a<v<b]+[b]
    return zip(points,points[1:])


def tabulate(x, stations):
    for a,b in zip(stations,stations[1:]):
        if x<=b[0]+1e-7:
            t=max(0,min(1,(x-a[0])/(b[0]-a[0])))
            return tuple(i+(j-i)*t for i,j in zip(a[1:],b[1:]))
    return stations[-1][1:]


def sheet(s, u0,u1,v0,v1, d,mat, uc=(),vc=(), depth=0, edge=CARBON, smooth=True, gain=1):
    for l,r in pieces(u0,u1,uc):
        for a,b in pieces(v0,v1,vc):
            vs=[s(x,y,d) for x,y in [(l,a),(r,a),(r,b),(l,b)]]
            face(vs,mat,direction(s,(l+r)/2,(a+b)/2),smooth,gain)
            if depth:
                centre=sum(vs,Vector())*.25
                for i,yes in enumerate([a==v0,r==u1,b==v1,l==u0]):
                    if yes:
                        j=(i+1)%4
                        p,q=vs[i],vs[j]
                        low=[s(x,y,d-depth) for x,y in [(l,a),(r,a),(r,b),(l,b)]]
                        face([p,q,low[j],low[i]],edge,(p+q)*.5-centre)


# Longitudinal loft. The windshield is the pressure skin here, never a lens
# over opaque polygons. The broad upper shoulders clear the cabin's roof.
BODY=[
    (-10.88,.17,-.55,-.497,-.43),(-10.56,.54,-.715,-.512,-.386),
    (-9.10,1.12,-.914,-.517,-.316),(-7.60,1.51,-1.13,-.494,-.251),
    (-7.15,1.732,-1.207,-.467,.061),(-6.49,2.038,-1.297,-.422,.832),
    (-5.85,2.31,-1.388,-.36,1.525),(-5.3,2.49,-1.431,-.312,1.859),
    (-4.65,2.596,-1.49,-.277,1.978),(-3.55,2.64,-1.55,-.205,2.022),
    (-2.465,2.68,-1.571,-.1,2.069),(-1.88,2.709,-1.585,-.075,2.078),
    (0.25,2.811,-1.60,-.04,2.091),(2.83,2.81,-1.607,-.071,2.06),
    (4.72,2.60,-1.492,-.133,1.94),(5.5,2.51,-1.451,-.159,1.871),
    (5.822,2.48,-1.44,-.163,1.857)]
# The survey ship has a deeper ventral avionics bay and broad shoulders
# for its matched terrain cameras. Fleet derivatives use the shorter list
# above, keeping their own previously fitted cowls and global bounds.
if __name__=="__main__":
    BODY=[
        (-10.88,.17,-.55,-.497,-.43),(-10.811,.326,-.662,-.509,-.407),
        (-10.56,.596,-.813,-.552,-.36),(-10.116,.856,-.953,-.611,-.331),
        (-9.516,1.108,-1.082,-.654,-.289),(-9.10,1.251,-1.161,-.677,-.264),
        (-8.434,1.443,-1.248,-.674,-.223),(-7.914,1.556,-1.281,-.624,-.191),
        (-7.60,1.611,-1.288,-.568,-.158),(-7.15,1.735,-1.279,-.479,.061)
    ]+[q for q in BODY if q[0]>=-6.49]
ZCUT=[q[0] for q in BODY]
HALF=[(0,-1),(.41,-.98),(.74,-.94),(.895,-.755),(.978,-.344),
      (1,.024),(.989,.319),(.945,.61),(.877,.782),(.729,.93),(.491,.98),(.23,.998),(0,1)]
PATH=[(i,x,y) for i,(x,y) in enumerate(HALF)]
TCUT=range(13)


def body(side):
    def s(z,t,d=0):
        w,lo,e,hi=tabulate(z,BODY)
        x,y=tabulate(t,PATH)
        u=Vector((side*x*w,e+y*(hi-e if y>0 else e-lo),z))
        if not d:
            return u
        i=min(11,int(t))
        j=i+1
        if t==i and i>0:
            i-=1
        dx=HALF[j][0]-HALF[i][0]
        dy=HALF[j][1]-HALF[i][1]
        normal=Vector((side*dy*(hi-e if y>0 else e-lo), -dx*w, 0)).normalized()
        if t in (0,12):
            normal.x=0
        return u+normal*d
    return s


def press_shell(side):
    s=body(side)
    def cover(a,b,u,v,d,m,depth=.028):
        sheet(s,a,b,u,v,d,m,ZCUT,TCUT,depth)
    for a,b in pieces(ZCUT[0],ZCUT[-1],ZCUT):
        for i in range(12):
            canopy=a>=-7.60 and b<=-2.465 and i>=6
            cover(a,b,i,i+1,0, GLASS if canopy else CARBON, 0)
    # Ablative keel tiles and chine, with a warm line along the upper edge.
    for a,b in pieces(-10.875,5.818,[-9.55,-7.59,-5.27,-3.18,-.5,1.80,3.54,4.9]):
        for u,v,m in [(.008,1.45,ALLOY),(1.485,2.24,BLUE),(2.28,3.42,SLATE),
                      (3.45,4.22,CLOUD if a<3 else BLUE),(4.26,5.19,WHITE),(5.23,6,BLUE)]:
            cover(a+.012,b-.012,u,v,.021,m)
        cover(a+.026,b-.026,4.89,5.155,.031,AMBER,.012)
        if b<-1:
            cover(a+.026,b-.026,3.76,3.92,.025,PEARL,.005)
    for a,b in [(-10.878,-9.21),(-9.18,-7.61)]:
        for u,v,m in [(6,8.52,WHITE),(8.58,10.68,PEARL),(10.7,11.02,GOLD),(11.03,12,BLUE)]:
            cover(a,b,u,v,.022,m)
    # Conformal windscreen rails avoid a central mullion across the pilot view.
    cover(-7.66,-7.47,6,12,.039,ALLOY,.046)
    cover(-4.128,-2.36,5.91,6.35,.039,ALLOY,.046)
    cover(-6.951,-4.509,8.28,8.50,.033,BLUE,.041)
    cover(-6.94,-4.516,8.326,8.377,.042,STEEL,.013)
    # Broad ceramic dorsal panels with reveal joints.
    for a,b in pieces(-2.44,5.82,[-1.79,-.08,1.94,3.09,4.84,5.52]):
        for u,v,m in [(6,7.23,BLUE),(7.27,8.51,CLOUD),(8.54,9.3,WHITE),
                      (9.33,9.88,GOLD),(9.91,10.09,BLUE),(10.12,11.14,WHITE),
                      (11.18,12,CLOUD if a<4 else WHITE)]:
            cover(a+.014,b-.014,u,v,.029,m,.032)
        if a<4.84:
            cover(a+.035,b-.035,9.375,9.43,.034,PEARL,.006)
    # Backlit optical apertures and flush sensor ribbons.
    for a,b in [(-9.06,-8.19),(-8.14,-7.67)]:
        cover(a,b,5.40,5.87,.033,BLACK,.017)
        cover(a+.042,b-.042,5.56,5.711,.038,ICE,.006)
    for z in (-6.2,-4.8,-4.51,-3.76,-1.3,4.142,4.42,4.7):
        cover(z,z+.147,4.27,4.86,.037,SLATE,.018)
        cover(z+.019,z+.127,4.36,4.83,.041,BLACK,.006)
    # Main load paths end directly above the game's four gear anchors.
    belly=plane((side*1.45,-1.585,-2.70),side*X,Z,-Y)
    rear=plane((side*2.,-1.566,3.10),side*X,Z,-Y)
    for f in (belly,rear):
        box(f,0,0,.024,.982,1.667,.38,BLUE,.225,.043,SLATE,True)
        box(f,0,0,.047,.841,1.371,.053,ALLOY,.172,.028)
        box(f,0,0,.072,.624,1.19,.041,BLACK,.118,.016)
        ring(f,0,0,.078,.297,.056,STEEL,20)
        for t in (-1,1):
            stripe(f,(-.236,t*.65),(.236,t*.65),.058,.034,AMBER)
            for x in (-.335,.335):
                fastener(f,x,.525*t,.053,.029)


def tail_bulkhead():
    # Rectangular clear opening, aligned to the player's walkable aisle.
    lip=[(0,-1.079),(.72,-1.079),(1.173,-1.079),(1.173,-.777),(1.173,-.41),
         (1.173,.0),(1.173,.46),(1.173,.912),(1.173,1.267),(1.173,1.39),
         (.911,1.39),(.493,1.39),(0,1.39)]
    end=plane((0,0,5.822))
    for k in (-1,1):
        inside=[end(k*x,y) for x,y in lip]
        outside=[body(k)(5.822,i) for i in range(13)]
        for t in range(12):
            face([inside[t],inside[t+1],outside[t+1],outside[t]],SLATE,Z)
        s=plane((0,0,5.822),k*X,Y,Z)
        box(s,1.253,.16,.062,.157,2.755,.062,CARBON,.022,.013)
        box(s,1.218,.16,.076,.073,2.703,.036,STEEL,.022,.01)
        for height in (.86,-.57):
            box(s,1.313,height,.093,.083,.46,.046,AMBER,.017,.007)
            box(s,1.28,height,.102,.017,.34,.017,ICE)
        tower=[(1.356,-1.183),(1.771,-1.183),(2.163,-.823),(2.163,.686),
               (1.82,1.415),(1.498,1.508),(1.356,1.42)]
        plate(s,tower,.08,.08,WHITE,.041,ALLOY)
        strip_frame(s,inset(tower,.061),.084,.019,CLOUD)
        box(s,1.713,.115,.124,.58,1.944,.115,BLUE,.111,.022)
        box(s,1.713,1.15,.095,.42,.108,.068,SLATE,.026,.008)
        box(s,1.713,1.151,.103,.33,.041,.018,LAMP,.012)
        vents(s,1.71,.561,.148,.465,.733,8)
        box(s,1.71,-.106,.151,.444,.442,.05,ALLOY,.081,.013)
        for r,d,m in [(.178,.152,BLACK),(.157,.162,STEEL),(.133,.169,BLUE),(.109,.173,LENS),(.057,.175,ICE)]:
            disc(s,1.71,-.102,d,r,m,24)
        for y in (-.727,-.626,-.525):
            box(s,1.71,y,.151,.403,.054,.042,WARM,.017,.006)
        for y in (-1.01,1.305):
            for x in (1.463,1.743):
                fastener(s,x,y,.087)
        handle(s(1.435,-.443,.098),s(1.435,.377,.098),Z,.145,.024,AMBER)
        for i in range(4):
            box(s,2.231,-.521+i*.255,.056,.113,.191,.056,CARBON,.03,.01)
        for i in range(4):
            x=.778+i*.099
            stripe(s,(x,-1.26),(x+.051,-1.146),.061,.043,AMBER)
    box(end,0,1.54,.058,2.806,.288,.058,BLUE,.053,.015)
    letters(end,"SURVEY 07",0,1.547,.061,.126,PEARL)
    for k in (-1,1):
        box(end,k*.976,1.535,.064,.529,.075,.016,CARBON,.023)
        box(end,k*.976,1.536,.071,.456,.034,.012,ICE)
    box(end,0,-1.186,.057,2.423,.211,.057,CARBON,.021,.009)
    box(end,0,-1.107,.063,2.347,.039,.013,STEEL)


def survey_prow(k):
    """Split radome, stereo terrain cameras, and the thermal cheek louvers."""
    s=body(k)
    # A long shallow ogive over the upper pressure surface, with two hard
    # chamfers. In profile it runs tangent to the sloping windshield and
    # beneath the pilot's six-degree downward line of sight.
    crown=[(-10.812,.003),(-10.56,.028),(-10.116,.054),(-9.516,.082),
           (-9.10,.101),(-8.434,.133),(-7.914,.143),(-7.60,.14),
           (-7.474,.102),(-7.38,.059),(-7.3,.011)]
    spans=[(0,1.),(.181,.994),(.327,.974),(.414,.928),(.618,.772),
           (.728,.641),(.867,.422),(.963,.193),(1.,.017)]
    frames=[z for z,h in crown]
    ribs=[q for q,h in spans]
    def hood(z,q,d=0):
        lift=tabulate(z,crown)[0]*tabulate(q,spans)[0]
        normal=Vector((.47*k*q*q,1,0)).normalized()
        return s(z,12.-2.72*q)+Y*(.037+lift)+normal*d
    def tile(a,b,u,v,d,m,h=.026,edge=SLATE):
        sheet(hood,a,b,u,v,d,m,frames,ribs,h,edge)
    tile(-10.812,-7.3,0,1,.003,CARBON,.082,ALLOY)
    for a,b in pieces(-10.806,-7.317,[-10.142,-9.207,-7.684]):
        tile(a+.007,b-.007,.0,.338,.018,BLUE,.024,ALLOY)
        tile(a+.009,b-.009,.348,.417,.027,AMBER,.029,BRASS)
        tile(a+.009,b-.009,.423,.765,.023,PEARL,.026)
        tile(a+.008,b-.008,.777,.966,.018,WHITE,.027)
    # A light catcher at the leading bevel and a cartridge retaining strap.
    tile(-10.782,-10.709,.07,.921,.034,STEEL,.036)
    tile(-7.734,-7.644,.049,.971,.037,BLUE,.043)
    tile(-7.717,-7.687,.064,.874,.042,STEEL,.015)
    # Access slot for the fibre spool, bordered by a luminous gauge and
    # dihedral locks that can be read from either side on the ground.
    tile(-9.036,-7.863,.519,.713,.029,BLUE,.018)
    tile(-8.973,-7.917,.55,.666,.033,BLACK,.012)
    tile(-8.832,-8.332,.583,.636,.036,ICE,.009)
    for z in (-8.946,-8.248,-8.128,-8.008):
        tile(z,z+.047,.533,.689,.048,ALLOY,.021)
    for a in (-9.686,-9.393,-8.748,-8.65,-8.552,-8.454):
        tile(a,a+.042,.078,.261,.021,ALLOY,.006)
    # Low, flared ceramic housings follow the nose rather than floating
    # above the skin. Their metal collars surround recessed glass, shields,
    # an inner baffle and an off-axis focus witness on the lens barrel.
    origin=Vector((k*1.03,-.335,-9.213))
    axis=Vector((-.288*k,-.106,-.952)).normalized()
    across=axis.cross(Y).normalized()*k
    up=across.cross(axis).normalized()*k
    lens=plane(origin,across,up,axis)
    profile=[(.042,-1.584),(.086,-1.431),(.149,-1.014),(.181,-.731),
             (.187,-.281),(.185,-.17),(.165,-.106),(.163,-.043),
             (.156,-.009),(.14,.011),(.126,.012),(.119,.001),
             (.117,-.037),(.091,-.068),(.068,-.071)]
    lathe(lens,profile,[ALLOY,BLUE,WHITE,CLOUD,BLUE,AMBER,ALLOY,
                        STEEL,STEEL,WARM,ALLOY,BLACK,SLATE,BLACK],24,close=True)
    for j in range(6):
        a,b=j*pi/3+.068,(j+1)*pi/3-.068
        lathe(lens,[(.149,.003),(.149,.0132),(.142,.0132),(.142,.006)],
              [ALLOY,BRASS,ALLOY],5,a,b,close=True)
        shoulder_bolt(lens,.132*cos(a+.241),.132*sin(a+.241),.015,.0092)
    disc(lens,0,0,-.061,.083,LENS,24)
    lathe(lens,[(.073,-.058),(.056,-.043),(.041,-.039),(.023,-.037)],
          [LENS,ALLOY,LENS],20)
    ring(lens,0,0,-.042,.055,.008,ICE,24)
    disc(lens,0,0,-.034,.024,LENS,16)
    disc(lens,.016,.028,-.033,.008,ICE,10)
    # Semi-cylindrical outer skin, segmented radiating strips and paired
    # registration lines. The remaining half is embedded in the chin.
    for a,b in [(-.713,-.597),(-.57,-.314)]:
        lathe(lens,[(.18,a),(.198,a+.019),(.196,b-.023),(.179,b)],
              [ALLOY,BLUE,STEEL],10,.066,pi-.091,close=True)
    for i in range(5):
        d=-.552+.044*i
        lathe(lens,[(.193,d),(.201,d+.012),(.191,d+.024)],
              [SLATE,STEEL],8,.511,pi-.483,close=True)
    taper=[(z,r) for r,z in profile[:6]]
    for a,b in [(-.927,-.821),(-1.392,-1.146)]:
        r0=tabulate(a,taper)[0]
        r1=tabulate(b,taper)[0]
        lathe(lens,[(r0-.012,a),(r0+.009,a+.009),(r1+.009,b-.009),(r1-.012,b)],
              [ALLOY,BLUE,STEEL],8,.793,2.428,close=True)

    # Paired heat sinks are nested into the lower quarter of the foredeck.
    # This leaves a clean repair seam above the ventral mapping optics.
    def lower(a,b,u,v,d,m,h=.018):
        sheet(s,a,b,u,v,d,m,ZCUT,TCUT,h,ALLOY)
    for a,b in [(-10.287,-9.59),(-9.502,-8.558),(-8.48,-7.711)]:
        lower(a,b,2.27,3.346,.052,SLATE,.047)
        lower(a+.031,b-.035,2.356,3.283,.06,BLUE,.022)
        lower(a+.058,b-.068,2.482,3.14,.067,BLACK,.016)
        for i in range(6):
            z=a+.083+i*(b-a-.201)*.1999
            lower(z,z+.032,2.493,3.127,.086,STEEL,.028)
        lower(a+.044,b-.061,2.353,2.416,.075,AMBER,.023)
    for a,b in [(-10.32,-9.586),(-9.518,-8.44)]:
        lower(a,b,3.523,4.172,.036,WHITE,.021)
        lower(a+.021,b-.044,3.571,3.702,.042,SLATE,.008)


def crown():
    s=plane((0,2.074,0),X,Z,Y)
    plate(s,[(-.29,-2.8),(.29,-2.8),(.596,-1.77),(.644,2.4),(.351,4.627),
             (-.351,4.627),(-.644,2.4),(-.596,-1.77)],.102,.304,BLUE,.066,ALLOY,True)
    box(s,0,-1.43,.168,.871,1.227,.146,WHITE,.24,.051)
    badge(plane((0,2.074,-1.43),X,-Z,Y),0,0,.171,.705,BLUE)
    box(s,0,.842,.151,1.112,2.809,.096,ALLOY,.213,.035)
    for k in (-1,1):
        vents(s,k*.255,.105,.17,.492,1.007,9)
        vents(s,k*.255,1.708,.17,.492,.84,7)
        stripe(s,(k*.441,2.494),(k*.338,3.541),.106,.047,AMBER)
        box(s,k*.258,.849,.184,.441,.241,.077,BLUE,.045,.009)
        for j in range(3):
            box(s,k*(.13+j*.12),.849,.188,.064,.097,.012,ICE if j==0 else STEEL)
    hub=plane((0,2.074,3.133),X,Z,Y)
    lathe(hub,[(.47,.012),(.479,.136),(.419,.174),(.388,.18),(.33,.205),(.287,.208)],
          [CARBON,ALLOY,AMBER,STEEL,WHITE],36,close=True)
    ring(hub,0,0,.21,.23,.015,SLATE)
    for j in range(8):
        fastener(hub,.367*cos(j*tau/8),.367*sin(j*tau/8),.208)
    for k in (-1,1):
        h=plane((k*.995,2.007,.364),k*X,Z,Y)
        box(h,0,0,.080,.573,3.96,.14,WHITE,.105,.028)
        box(h,0,-.897,.092,.424,1.587,.024,BLUE,.09,.005)
        vents(h,0,.875,.099,.462,1.53,13,SLATE,CLOUD)
        for i in range(4):
            box(h,0,-1.381+i*.289,.108,.291,.141,.02,CARBON,.031)
            stripe(h,(-.108,-1.405+i*.289),(.108,-1.405+i*.289),.111,.025,STEEL)
        scuffs(h,(.23,-1.694),(.23,1.831),.085,35)
        for y in (-1.81,-.105,.023,1.81):
            for x in (-.185,.185):
                fastener(h,x,y,.084,.019)
    nose=plane((0,-.487,-10.88),X,Y,-Z)
    box(nose,0,0,.033,.357,.132,.093,ALLOY,.047,.012,base=True)
    for x in (-.085,.085):
        disc(nose,x,0,.034,.049,LENS)
        disc(nose,x,0,.039,.024,ICE)


def wing(side):
    # Spanwise stations list leading and trailing edge coordinates. Chordwise
    # breaks allow a tapered airfoil with a broad flat deck for maintenance.
    plan=[(1.95,-5.932,5.336),(2.65,-4.842,5.6),(3.10,-4.063,5.85),(5.07,-2.729,6.472),
          (5.446,-2.622,6.479),(7.81,-.127,6.189),(9.46,1.574,6.201),
          (10.316,2.489,4.918),(10.3165,2.49,4.917)]
    xc=[row[0] for row in plan]
    foil=[(0,.162),(.04,.691),(.172,1),(.72,1),(.893,.818),(1,.215)]
    vc=[row[0] for row in foil]

    def edge(x,v):
        a,b=tabulate(x,plan)
        return a+(b-a)*v

    def deck(x):
        return .574-.051*x

    def top(x,v,d=0):
        c=tabulate(v,foil)[0]
        return Vector((side*x,deck(x)+(c-1)*(.395-.027*x)+d,edge(x,v)))

    def lower(x,v,d=0):
        c=tabulate(v,foil)[0]
        return Vector((side*x,deck(x)-(c+1)*(.395-.027*x)-d,edge(x,v)))

    def skin(s,a,b,u,v,d,m,depth=.015):
        sheet(s,a,b,u,v,d,m,xc,vc,depth,ALLOY,False)

    for i,table in enumerate([top,lower]):
        skin(table,xc[0],xc[-2],0,1,0,BLUE,0)
        for a,b in pieces(2.128,10.288,[3.17,5.15,5.977,7.27,8.79,9.472]):
            for u,v,m in [(.009,.058,ALLOY),(.061,.098,GOLD),(.102,.142,CLOUD),
                          (.146,.17,BLUE),(.174,.436,WHITE),(.44,.715,WHITE),
                          (.718,.792,CLOUD),(.801,.89,SLATE),(.901,.989,CLOUD)]:
                if i:
                    m={WHITE:CLOUD,CLOUD:SLATE,SLATE:BLUE}.get(m,m)
                if a<5.15 and v>.799:
                    m=AMBER
                if a>=8.79 and .146<v<.79:
                    m=BLUE if a<9.47 else WHITE
                skin(table,a+.012,b-.012,u,v,.013,m)
            for u,v in [(.024,.031),(.732,.749)]:
                skin(table,a+.031,b-.031,u,v,.017,STEEL if v<.4 else BLUE,.005)
            if a>=5.15:
                skin(table,a+.042,b-.042,.828,.864,.022,BLUE,.012)
                for x in (a+.141,b-.146):
                    skin(table,x-.046,x+.046,.768,.939,.031,STEEL,.023)
    for a,b in pieces(xc[0],xc[-2],xc):
        for v in (0,1):
            face([top(a,v),top(b,v),lower(b,v),lower(a,v)],SLATE if v else STEEL,Z*(2*v-1))
    for a,b in pieces(0,1,vc):
        for x,k in [(xc[0],-1),(xc[-2],1)]:
            face([top(x,a),top(x,b),lower(x,b),lower(x,a)],BLUE,k*side*X)
    s=plane((0,deck(0),0),side*X-Y*.051,Z,Y)
    # Twinned boundary-layer heat exchangers and maintenance lane.
    for x,z,h in [(5.61,1.85,3.575),(6.356,2.397,2.34)]:
        box(s,x,z,.044,.691,h,.065,BLUE,.139,.014)
        vents(s,x,z,.068,.525,h-.462,round(5*h),closed=True)
        for k in (-1,1):
            for m in (-1,1):
                fastener(s,x+.179*m,z+k*(h/2-.117),.047)
    stripe(s,(5.975,.108),(6.916,1.105),.019,.051,BLUE)
    stripe(s,(6.916,1.105),(6.916,3.761),.019,.051,BLUE)
    for j in range(7):
        stripe(s,(6.987,1.238+j*.381),(6.987,1.386+j*.381),.019,.026,SLATE)
    # Boundary-layer inlet upstream of each radiator. The lip follows the
    # local foil at both ends, lifting away into a curved, flared passage.
    inlet=[(5.314,0),(5.446,.419),(5.534,.738),(5.64,.976),
           (5.947,1.),(6.228,.865),(6.489,.643),(6.724,.131),(6.784,.0)]
    profile=[(.109,.0),(.123,.038),(.146,.121),(.159,.196),(.172,.201),
             (.192,.173),(.229,.093),(.249,.037),(.268,0.)]
    def shoulder(x,u,d=0):
        rise=tabulate(x,inlet)[0]*tabulate(u,profile)[0]
        return top(x,u,.022+rise+d)
    def platelet(a,b,u,v,d,m,h=.016,edge=SLATE):
        sheet(shoulder,a,b,u,v,d,m,[x for x,q in inlet],[t for t,q in profile],h,edge)
    platelet(5.314,6.784,.109,.268,.0,BLUE,.046,ALLOY)
    platelet(5.369,6.757,.112,.127,.016,STEEL,.028)
    platelet(5.519,6.594,.132,.157,.01,BLACK,.019)
    platelet(5.566,6.55,.137,.141,.017,ALLOY,.011)
    for i in range(10):
        x=5.543+i*.11
        platelet(x,x+.03,.129,.156,.025,STEEL,.032)
    platelet(5.393,6.709,.157,.173,.027,GOLD,.037,BLUE)
    platelet(5.437,6.638,.171,.172,.031,PEARL,.007)
    for a,b in pieces(5.379,6.737,[5.621,6.171,6.471]):
        platelet(a+.009,b-.009,.177,.259,.017,WHITE,.026)
        platelet(a+.016,b-.016,.235,.238,.021,ALLOY,.009)
        for x in (a+.044,b-.061):
            platelet(x,x+.017,.19,.193,.022,STEEL,.008)
    for i in range(3):
        x=5.728+i*.081
        platelet(x,x+.044,.202,.221,.024,BLUE,.013)
    # Streamwise fence protecting the spectrometer fairing from cross-flow.
    # An inclined spine and a polished wear rim stand just above the deck.
    x=7.153
    fin=plane((side*x,deck(x),0),Z,Y,X*side)
    plate(fin,[(.085,-.067),(.094,.037),(.327,.166),(.548,.234),
               (.859,.241),(1.528,.163),(2.116,.067),(2.219,-.063)],
          .051,.102,BLUE,.027,ALLOY,True)
    for sign in (-1,1):
        flank=plane((side*x,deck(x),0),Z,Y,side*sign*X)
        plate(flank,[(.291,.058),(.419,.161),(.582,.205),(.837,.208),
                     (1.491,.136),(1.846,.086),(1.484,.072),(.611,.048)],
              .057,.017,WHITE,.005)
        stripe(flank,(.584,.176),(.828,.179),.059,.028,AMBER)
        for z in (.551,1.336):
            shoulder_bolt(flank,z,.111,.062,.017)
    for z in (.589,1.729):
        box(s,x,z,.041,.199,.328,.085,ALLOY,.036,.014)
        for sign in (-1,1):
            shoulder_bolt(s,x+sign*.076,z,.046,.015)
    # Reading direction from aft always points towards the bow.
    mark=plane((side*8.02,deck(8.02),2.028),X-Y*.051*side,-Z,Y)
    if side==1:
        letters(mark,"07",0,0,.022,.771,BLUE,.566,.151)
    else:
        badge(mark,0,0,.021,1.161,BLUE)
    letters(mark,"HELION",0,-1.23,.023,.163,BLUE,.704,.131)
    stripe(mark,(-.576,-1.428),(.576,-1.428),.023,.047,AMBER)
    # Broad custom forward chevrons. Split outer tip and signal lamps.
    for a,b,m in [(8.82,8.957,PEARL),(9.106,9.431,GOLD)]:
        skin(top,a,b,.155,.793,.024,m,.013)
        skin(lower,a,b,.155,.793,.024,m,.013)
    for j in range(6):
        x=7.633+j*.131
        stripe(s,(x,3.736),(x+.062,3.835),.022,.052,RED if j==0 else SLATE)
    for a,b in pieces(5.3,10,[5.45,7.81,9.46]):
        pa,pb=top(a,.079,.023),top(b,.079,.023)
        for j in range(16):
            p=pa.lerp(pb,rng.random())+Z*rng.uniform(-.041,.041)
            face([p,p+X*side*rng.uniform(.016,.117)+Z*.06,p+Z*.009],STEEL,Y)
    light=STBD if side==1 else PORT
    tip=plane((side*10.14,.056,3.768),side*X,Z,Y)
    plate(tip,[(-.093,-1.265),(.081,-1.106),(.195,.058),(.03,1.352),
               (-.167,1.605),(-.193,-.816)],.128,.33,BLUE,.047,ALLOY,True)
    box(tip,.008,-.301,.144,.123,.952,.038,light,.041,.013)
    box(tip,-.048,.965,.16,.118,.355,.062,light,.042,.016)
    rod((side*10.113,.047,2.828),(side*10.113,.047,1.73),.061,STEEL,10,.026)
    for x in (5.678,7.721,8.315,9.284):
        y=edge(x,.859)
        box(s,x,y,.083,.194,.984,.296,BLUE,.077,.022,ALLOY,True)
        box(s,x,y-.107,.101,.142,.609,.051,STEEL,.042,.012)
        for v in (-.119,.064,.244):
            stripe(s,(x-.071,y+v),(x+.071,y+v),.106,.037,ALLOY)


def spectrometer(side):
    x=side*6.828
    p=plane((x,-.21,0),side*X,Z,-Y)
    box(p,0,.955,.408,.417,3.48,.481,SLATE,.144,.052,ALLOY,True)
    tube=plane((x,-.613,0))
    lathe(tube,[(.142,-2.87),(.226,-2.68),(.248,-2.543),(.248,-2.44),(.218,-2.39),
                (.233,-2.294),(.233,-1.66),(.261,-1.556),(.284,-1.43),(.284,1.925),
                (.232,2.208),(.188,2.288),(.127,2.336)],
          [STEEL,ALLOY,AMBER,ALLOY,STEEL,BLUE,ALLOY,STEEL,BLUE,CLOUD,STEEL,LENS],24,close=True)
    for z in (-1.408,-1.32,-1.25,-1.18,.117,1.733):
        lathe(tube,[(.269,z),(.315,z+.02),(.315,z+.036),(.273,z+.057)],STEEL,18)
    optic=plane((x,-.613,-2.87),side*X,Y,-Z)
    for d,r,m in [(.002,.144,CARBON),(.005,.122,STEEL),(.01,.108,LENS),(.014,.053,ICE)]:
        disc(optic,0,0,d,r,m,20)
    rod(tube(side*.184,.012,-2.533),tube(side*.184,.012,-3.222),.037,BRASS,8,.014)


def stabilizer(side):
    # Canted all-moving tails. The metal spine has a thick section, the
    # ceramic caps and bolted rudder skins are individually replaceable.
    height=Vector((.405*side,.914,0))
    out=Vector((.914*side,-.405,0))
    centre=Vector((side*4.294,1.174,0))
    s=plane(centre,Z,height,out)
    outline=[(2.458,-.309),(2.459,.114),(3.66,1.017),(5.757,2.648),
             (6.692,3.022),(8.335,3.025),(8.44,2.884),(7.613,-.188)]
    plate(s,outline,.131,.262,SLATE,.061,ALLOY,True)
    white=[(3.127,.211),(3.633,.799),(5.941,2.594),(6.738,2.908),
           (7.299,2.911),(6.644,.213)]
    rudder=[(6.72,.143),(7.394,2.917),(8.271,2.917),(7.548,.143)]
    for k in (-1,1):
        a=plane(centre,Z,height,out*k)
        plate(a,white,.164,.058,WHITE,.027)
        plate(a,rudder,.153,.036,BLUE,.017)
        plate(a,[(3.266,.329),(5.946,2.426),(6.71,2.764),(7.259,2.764),
                (7.296,2.931),(6.715,2.931),(5.888,2.601),(3.194,.514)],.167,.072,GOLD,edge=SLATE,base=True)
        fill(a,[(3.429,.297),(4.998,1.469),(6.907,1.479),(6.634,.297)],.167,BLUE)
        fill(a,[(4.015,.348),(4.271,.348),(5.627,1.469),(5.343,1.469)],.171,AMBER)
        fill(a,[(4.412,.348),(4.471,.348),(5.826,1.469),(5.748,1.469)],.171,PEARL)
        stripe(a,(6.803,.314),(7.415,2.793),.157,.054,STEEL)
        for h in (.475,1.526,2.533):
            x=6.711+.248*h
            box(a,x,h,.179,.291,.122,.057,ALLOY,.026,.008)
            fastener(a,x+.079,h,.182,.02)
        ink=plane(centre+Z*6.316+height*.917,-k*side*Z,height,k*out)
        letters(ink,"07",0,0,.177,.598,PEARL,.512,.15)
        badge(ink,.031,1.154,.172,.729,BLUE)
        letters(ink, "SF-7",.003,-.498,.178,.128,CLOUD,.66,.129)
        scuffs(a,(6.912,2.885),(7.242,2.875),.171,14)
    cap=plane(centre+height*3.017,Z,out,height)
    box(cap,7.52,0,.069,1.402,.183,.118,BLUE,.077,.026,base=True)
    box(cap,7.983,0,.087,.313,.126,.04,STBD if side>0 else PORT,.038,.011)
    root=plane((side*4.215,1.336,0),side*X,Z,Y)
    box(root,0,4.998,.1,.547,4.227,.38,BLUE,.21,.048,ALLOY,True)
    box(root,.239,4.718,.117,.091,3.19,.215,AMBER,.031,.014,base=True)


def reactor_frame(side,z=0):
    return plane((side*3.95,.13,z),side*X,Y,Z)


def cylinder_skin(side, stations):
    def surf(z,deg,d=0):
        r=tabulate(z,stations)[0]+d
        return Vector((side*(3.95+cos(radians(deg))*r),.13+sin(radians(deg))*r,z))
    return surf


def intake(side):
    # A nested intake lip and fixed variable-pitch guide vanes.
    front=plane((side*3.95,.13,-4.856),side*X,Y,-Z)
    lathe(front,[(1.143,-.636),(1.095,-.242),(1.036,-.1),(.954,.039),(.902,.058),
                 (.869,.056),(.841,.029),(.819,-.046),(.767,-.151),(.733,-.381),(.674,-.548)],
          [BLUE,SLATE,STEEL,STEEL,ALLOY,STEEL,ALLOY,BLUE,BLACK,ALLOY],56)
    lathe(front,[(1.153,-.793),(1.205,-.738),(1.201,-.591),(1.172,-.557),(1.123,-.537)],
          [CARBON,ALLOY,STEEL,BLUE],60)
    disc(front,0,0,-.526,.723,BLACK,48)
    ring(front,0,0,-.501,.651,.036,STEEL,40)
    ring(front,0,0,-.493,.522,.021,ICE,40)
    for i in range(26):
        a,b=i*tau/26,(i+1)*tau/26
        rotor=[]
        for r,turn in ((.215,.71),(.313,.504),(.499,.186),(.594,.082),(.703,0)):
            rotor.append((corner(front,(0,0),r,a+turn,-.343),corner(front,(0,0),r,b+turn+.04,-.445)))
        for j,(aa,bb) in enumerate(zip(rotor,rotor[1:])):
            face([aa[0],bb[0],bb[1],aa[1]],ALLOY if j!=2 else SLATE,-Z,True)
            face([aa[0],bb[0],bb[0]+Z*.015,aa[0]+Z*.015],STEEL,-X*side*sin(a)+Y*cos(a))
        if i%2==0:
            ring(front,0,0,.063,.95,.032,BLUE,3,a,a+.217)
        if i%6==0:
            ring(front,0,0,.068,.961,.054,AMBER,3,a,a+.114)
    lathe(front,[(.259,-.52),(.266,-.294),(.233,-.231),(.206,-.189),(.201,-.16),(.179,-.083),
                 (.144,.022),(.067,.098),(.031,.11)],
          [SLATE,ALLOY,STEEL,AMBER,BLUE,BLUE,SLATE,LENS],28,close=True)
    disc(front,0,0,.115,.033,ICE,16)
    for j in range(4):
        a=j*pi*.5+pi/4
        p=corner(front,(0,0),.237,a,-.301)
        q=corner(front,(0,0),.79,a+.194,-.302)
        rod(p,q,.038,ALLOY,8,.029)
        rod(p-Z*.028,q-Z*.023,.009,STEEL,6)


def nacelle(side):
    axis=reactor_frame(side)
    shell=[(-4.336,1.119),(-3.594,1.256),(-2.741,1.334),(-1.697,1.35),
           (1.821,1.391),(3.277,1.369),(5.663,1.271),(6.853,1.176)]
    zcuts=[row[0] for row in shell]
    tube=cylinder_skin(side,shell)
    lathe(axis,[(r,z) for z,r in shell],BLUE,60)
    # Cylindrical contact plates, pierced shoulder strips and service covers.
    def tile(a,b,u,v,d,m,depth=.027):
        sheet(tube,a,b,u,v,d,m,zcuts,range(0,361,6),depth,ALLOY)

    for a,b in pieces(-4.292,6.802,[-3.72,-2.899,-.821,1.926,3.669,4.729,6.193]):
        for u,v,m in [(9,32,SLATE),(33,46,BLUE),(46.55,53,AMBER),(53.6,72,WHITE),
                      (72.6,99,GOLD),(99.5,120,WHITE),(120.68,134,CLOUD),
                      (134.6,164,SLATE),(193,219,BLUE),(220,258,SLATE),(259,289,CARBON),
                      (290,308,CLOUD),(309,334,BLUE),(335,351,ALLOY)]:
            if a>3.64 and 120>u>50:
                m=BLUE if u<73 else WHITE
            if b<=-3.72 and u<147:
                m=PEARL if u>=46.55 else AMBER
            tile(a+.017,b-.017,u,v,.021,m)
        tile(a+.04,b-.04,55.25,56.5,.033,BLUE,.015)
        tile(a+.04,b-.04,303.5,306,.029,AMBER,.012)
        for u in (42,132,322):
            tile(a+.114,a+.194,u,u+3,.037,STEEL,.028)
            tile(b-.194,b-.114,u,u+3,.037,STEEL,.028)
    for z in (-3.719,1.923,4.757,6.152):
        r=tabulate(z,shell)[0]
        lathe(axis,[(r-.017,z-.061),(r+.052,z-.034),(r+.051,z+.03),(r-.018,z+.066)],
              [CARBON,ALLOY,STEEL],48)
    for z in (-4.051,-3.90,-3.749):
        tile(z,z+.066,55.1,130.9,.038,BLUE,.021)
    for z in (2.513,2.658,2.804,2.949):
        tile(z,z+.077,41.9,69.2,.04,ALLOY,.03)

    # Upright top service fairing with twelve removable louvres.
    top=plane((side*3.95,1.487,0),side*X,Z,Y)
    plate(top,[(-.296,-3.597),(.296,-3.597),(.443,-2.931),(.443,1.307),
               (.245,2.412),(-.245,2.412),(-.443,1.307),(-.443,-2.931)],
          .115,.382,GOLD,.057,BLUE,True)
    box(top,0,-2.698,.134,.559,.678,.061,BLUE,.096,.011)
    for i in range(5):
        box(top,0,-2.943+i*.121,.159,.372,.057,.032,STEEL,.026,.008)
    vents(top,0,-.541,.143,.672,2.85,13,SLATE,BLUE)
    for z in (-3.121,-2.201,1.037):
        for x in (-.297,.297):
            fastener(top,x,z,.121)
    for j in range(4):
        stripe(top,(-.234,1.274+j*.185),(.234,1.274+j*.185),.12,.08,BLUE)
    scuffs(top,(.363,-2.704),(.363,1.061),.121,33,.028)
    # External thermal control lines run along both sides of the radiator.
    for angle in (18,26,125,225,314,343):
        for a,b in ((-3.583,-2.663),(1.998,3.58),(4.819,6.741)):
            line=[tube(a,angle,.012),tube(a+.132,angle,.091),
                  tube(b-.136,angle,.091),tube(b,angle,.018)]
            for p,q in zip(line,line[1:]):
                rod(p,q,.035,WARM if angle%2 else STEEL,8)
            for t in (.11,.83):
                aa,bb=line[1],line[2]
                rod(aa.lerp(bb,t),aa.lerp(bb,t+.069),.053,BRASS,8)
    # Four shoulder access windows each contain parallel vanes.
    for a,b in [(-2.616,-1.082),(-.575,1.578),(3.915,4.602),(5.036,5.84)]:
        tile(a,b,13,30,.039,BLACK,.022)
        n=round((b-a)*7)
        for j in range(n):
            z=a+.048+(b-a-.101)*(j+.5)/n
            tile(z,z+.038,14,29,.083,STEEL,.049)
    # Heat-damaged underside shield and stencilled service dashes.
    for base in (-2.412,.296,2.994,5.418):
        for i in range(4):
            z=base+.128*i
            tile(z,z+.063,262,286,.04,ALLOY,.026)
        for i in range(3):
            z=base+.129*i
            tile(z,z+.056,61.1,66.1,.038,SLATE,.021)


def exhaust(side):
    s=reactor_frame(side)
    # Outer diffuser blends with the Peltier jacket, then breaks at the
    # gimbal ring into replaceable scalloped petals.
    jacket=[(1.165,6.617),(1.217,6.737),(1.24,6.778),(1.247,6.84),(1.211,6.901),
            (1.127,6.942),(1.107,6.996),(1.084,7.344),(1.143,7.429),(1.227,7.49),
            (1.229,7.57),(1.203,7.638),(1.189,7.743),(1.112,8.25),
            (1.104,8.297),(1.101,8.369),(1.02,8.447),(1.012,8.83),
            (1.067,9.174),(1.054,9.243),(.992,9.284),(.942,9.226),(.848,8.979),
            (.818,8.77),(.852,8.441),(.822,8.11)]
    finishes=[ALLOY,STEEL,AMBER,SLATE,ALLOY,BRASS,CARBON,SLATE,WARM,STEEL,ALLOY,BLUE,
              ALLOY,STEEL,AMBER,ALLOY,CARBON,WARM,SLATE,STEEL,ALLOY,BLACK,WARM,ALLOY,BLACK]
    lathe(s,jacket,finishes,60)
    for z in (7.024,7.091,7.173,7.265,7.324):
        lathe(s,[(1.073,z),(1.152,z+.016),(1.148,z+.036),(1.078,z+.045)],
              [ALLOY,WARM,STEEL],40)
    for i in range(18):
        a,b=tau*i/18+.018,tau*(i+1)/18-.018
        c=(a+b)*.5
        lathe(s,[(1.193,7.656),(1.249,7.688),(1.262,7.759),(1.196,8.119),(1.144,8.231),
                 (1.104,8.238)], [STEEL,SLATE,BLUE if i%3 else CLOUD,SLATE,ALLOY],3,a,b,close=True)
        for r,z,m in [(1.116,6.992,BRASS),(1.187,7.392,STEEL)]:
            rod(corner(s,(0,0),r,c,z-.038),corner(s,(0,0),1.186,c,z+.096),.046,m,8,.051)
        rod(corner(s,(0,0),1.187,c,7.029),corner(s,(0,0),1.194,c,7.403),.031,STEEL,8)
        petal=[(1.014,8.42),(1.086,8.469),(1.111,8.532),(1.073,8.777),(1.135,9.185),
               (1.117,9.292),(1.068,9.326),(.977,9.319),(.966,9.284),(1.017,9.194)]
        lathe(s,petal,[STEEL,ALLOY,SLATE,CARBON,ALLOY,STEEL,STEEL,WARM,ALLOY],3,a,b,close=True)
        lathe(s,[(1.084,8.827),(1.125,8.951),(1.143,9.156),(1.094,9.201)],
              [ALLOY,WARM if i%3==0 else STEEL,ALLOY],2,c-.047,c+.047,close=True)
        ring(s,0,0,9.335,1.049,.044,BLACK,3,a+.034,b-.034)
        ring(s,0,0,9.338,1.039,.02,AMBER if i%3==0 else STEEL,2,c-.074,c+.074)
        # Radial tungsten iris vanes angle around the bright inner throat.
        for r0,r1,z0,z1 in [(.927,.822,9.126,8.742),(.822,.774,8.742,8.49)]:
            face([corner(s,(0,0),r,ang,z) for r,ang,z in [
                (r0,a,z0),(r0,b,z0),(r1,b+.16,z1),(r1,a+.16,z1)]], ALLOY, Z)
    # Small apparent separation between cascades keeps the glow from
    # flattening the machined parts in the third-person follow camera.
    disc(s,0,0,8.192,.891,BLACK,48)
    for profile,materials in [
        ([(.852,8.419),(.834,8.793),(.801,8.84),(.773,8.841),(.757,8.791),(.76,8.394)],
         [ALLOY,STEEL,RING,SLATE,BLACK]),
        ([(.704,8.221),(.747,8.569),(.729,8.642),(.69,8.663),(.664,8.657),
          (.619,8.613),(.593,8.584),(.586,8.339)],
         [CARBON,WARM,STEEL,CORE,RING,STEEL,SLATE]),
        ([(.552,8.206),(.543,8.41),(.47,8.552),(.422,8.532),(.379,8.423),(.32,8.391)],
         [SLATE,SLATE,CORE,CORE,ALLOY])]:
        lathe(s,profile,materials,48)
    disc(s,0,0,8.401,.325,RING,32)
    lathe(s,[(.621,8.386),(.592,8.623),(.565,8.643),(.529,8.603),(.524,8.419)],
          [BLUE,STEEL,ALLOY,BLACK],48)
    for i in range(12):
        t=tau*i/12
        a,b=t-.046,t+.046
        lathe(s,[(.874,8.574),(.802,8.872),(.749,8.888),(.676,8.642),(.654,8.551)],
              [ALLOY,STEEL,SLATE,ALLOY],2,a,b,close=True)
        ring(s,0,0,8.218,.609,.056,ICE,2,t+.073,t+.355)
        ring(s,0,0,8.668,.596,.066,BRASS,2,t+.191,t+.252)
        lathe(s,[(.552,8.484),(.529,8.595),(.468,8.609),(.423,8.494)],
              [ALLOY,STEEL,SLATE],2,t+.176,t+.263,close=True)
    lathe(s,[(.219,8.29),(.233,8.579),(.212,8.683),(.174,8.736),(.096,8.801)],
          [WARM,ALLOY,STEEL,SLATE],28,close=True)
    disc(s,0,0,8.811,.059,CORE)



def pad_thruster(k,z):
    # Four vectored lift nozzles, recessed compressor and replaceable collars.
    origin=Vector((k*3.95,-1.276,z))
    s=plane(origin,k*X,Z,-Y)
    rim=[(-.921,-.602),(-.617,-.986),(.563,-.986),(.921,-.547),
         (.921,.562),(.613,1.043),(-.603,1.043),(-.921,.607)]
    plate(s,rim,.071,.54,ALLOY,.085,BLUE,True)
    strip_frame(s,inset(rim,.123),.075,.03,STEEL)
    for m in (-1,1):
        for j in range(3):
            stripe(s,(.267*m+.082*j,.833*m),(.344*m+.082*j,.914*m),.079,.039,AMBER)
        for t in (-1,1):
            fastener(s,t*.687,m*.603,.081,.039)
    casing=[(.819,.021),(.832,.129),(.792,.164),(.698,.184),(.653,.151),
            (.625,.214),(.589,.235),(.553,.244),(.523,.305),(.498,.323),
            (.472,.326),(.434,.279),(.428,.206),(.411,.125)]
    lathe(s,casing,[ALLOY,STEEL,BLUE,ALLOY,WARM,ALLOY,STEEL,ALLOY,BRASS,STEEL,SLATE,CARBON,SLATE],36)
    disc(s,0,0,.113,.419,BLACK,28)
    ring(s,0,0,.127,.352,.059,SLATE,24)
    ring(s,0,0,.133,.216,.042,WARM,24)
    for i in range(12):
        a,b=i*tau/12,(i+1)*tau/12
        ring(s,0,0,.188,.772,.049,AMBER if i%3==0 else STEEL,2,a+.041,b-.05)
        p0=corner(s,(0,0),.116,a,.168)
        p1=corner(s,(0,0),.416,a+.477,.152)
        p2=corner(s,(0,0),.417,b+.444,.199)
        p3=corner(s,(0,0),.138,b,.204)
        face([p0,p1,p2,p3],SLATE,-Y)
        face([p2,p3,p3+Y*.019,p2+Y*.019],STEEL,k*X*sin(b)-Z*cos(b))
        fastener(s,.680*cos(a),.680*sin(a),.183,.025)
    lathe(s,[(.159,.123),(.158,.21),(.136,.225),(.098,.231)],
          [STEEL,BLUE,ALLOY],20,close=True)


def ventral_array():
    # Optical bench, attitude radar and heat transport on the belly.
    for k in (-1,1):
        for z in (-2.813,3.717):
            pad_thruster(k,z)
    belly=plane((0,-1.566,0),X,Z,-Y)
    box(belly,0,.105,.068,1.649,7.873,.425,BLUE,.319,.047,ALLOY,True)
    for z in (-2.54,.034,2.594):
        box(belly,0,z,.104,1.417,2.25,.092,SLATE,.153,.025)
        for k in (-1,1):
            for i in range(4):
                x=k*(.128+i*.127)
                box(belly,x,z,.119,.099,1.927,.091,BLACK,.035,.01)
                rod(belly(x,z-.873,.134),belly(x,z+.873,.134),.038,
                    ALLOY if i%2 else WARM,8)
            for x in (-.591,.591):
                fastener(belly,x,z+k*.981,.11,.027)
            box(belly,0,z+k*.705,.184,1.241,.113,.081,STEEL,.038,.017)
            stripe(belly,(-.491,z+k*.705),(.49,z+k*.705),.188,.044,BLUE)
    for k in (-1,1):
        f=plane((k*1.423,-1.545,.025),k*X,Z,-Y)
        box(f,0,0,.082,.937,2.827,.273,BLUE,.142,.028,SLATE,True)
        box(f,0,0,.101,.731,2.703,.046,CLOUD,.107,.017)
        vents(f,0,-.469,.124,.567,1.437,10)
        box(f,0,.834,.124,.522,.688,.073,STEEL,.121,.011)
        ring(f,0,.842,.128,.202,.037,BLUE,18)
        disc(f,0,.842,.132,.136,ALLOY,18)
        for t in (-1,1):
            box(f,t*.407,0,.102,.056,1.744,.024,AMBER,.02,.007)
    chin=plane((0,-1.371,-5.684),X,Z,-Y)
    plate(chin,[(-.523,-.887),(.523,-.887),(.813,-.355),(.813,1.237),
                (-.813,1.237),(-.813,-.355)],.116,.351,BLUE,.068,ALLOY,True)
    r=plane((0,-1.376,-5.739),X,Z,-Y)
    lathe(r,[(.639,.087),(.621,.139),(.555,.186),(.463,.198),(.434,.254),
             (.388,.291),(.304,.322),(.247,.335),(.211,.338)],
          [ALLOY,STEEL,AMBER,ALLOY,BLUE,BLUE,STEEL,SLATE],32,close=True)
    for x,z,radius in [(-.078,.015,.099),(.086,-.043,.061),(.107,.071,.064)]:
        disc(r,x,z,.341,radius,LENS,14)
        ring(r,x,z,.343,radius*.861,.011,STEEL,12)
        disc(r,x,z,.345,radius*.328,ICE,12)
    for k in (-1,1):
        f=plane((.513*k,-1.412,-6.291),k*X,-Y,-Z)
        box(f,0,0,.024,.293,.185,.282,SLATE,.035,.019,base=True)
        for x in (-.066,.066):
            disc(f,x,.003,.026,.057,LENS)
            disc(f,x,.004,.03,.039,ICE)
    letters(chin,"SF-7",0,.886,.122,.184,WHITE)


def canopy_fairings(k):
    """The two flared cheek spars carry the canopy loads back into the hull.

    Span coordinates follow the same pressure cross sections as the glass.
    Interpolating their normals gives continuous inset rims on the changing
    section, in particular where a long cheek crosses three chine breaks.
    """
    s=body(k)
    def mould(z,t,d):
        a=min(11,int(t))
        n=(s(z,a,1)-s(z,a)).lerp(s(z,a+1,1)-s(z,a+1),t-a)
        return s(z,t)+n.normalized()*d

    # Nose to shoulder. First coordinate runs along the ship, second from
    # the keel rail to the opening. The pilot looks through the low saddle
    # between the front and rear buttresses.
    sill=[(-7.594,8.925,.012),(-7.15,8.61,.043),(-6.928,8.314,.071),
          (-6.49,7.665,.104),(-6.25,7.263,.132),(-5.964,6.889,.148),
          (-5.85,6.782,.155),(-5.61,6.585,.166),(-5.3,6.39,.162),
          (-4.91,6.30,.145),(-4.65,6.303,.117),(-4.21,6.424,.076),
          (-3.945,6.638,.056),(-3.64,7.136,.032),(-3.38,7.516,.014)]
    length=[v[0] for v in sill]
    rib=[0,.091,.157,.298,.459,.601,.727,.843,.922,1.]
    def cheek(z,v,d=0):
        edge,mass=tabulate(z,sill)
        t=5.26+v*(edge-5.26)
        y=tabulate(v,[(0,.0),(.157,.608),(.459,1.),(.727,.882),(.922,.389),(1,.11)])[0]
        return mould(z,t,.063+y*mass+d)
    def lip(a,b,u,v,d,m,h=.021,edge=ALLOY):
        sheet(cheek,a,b,u,v,d,m,length,rib,h,edge)
    lip(-7.594,-3.38,0,1,.0,CARBON,.101,BLACK)
    lip(-7.588,-3.38,.912,.982,.021,STEEL,.03,BLACK)
    lip(-7.581,-3.385,.884,.922,.031,BLUE,.032)
    lip(-7.554,-3.456,.0,.072,.018,ALLOY)
    # Replaceable thermal tiles flank a buried strip of side-looking optics.
    # Stagger the lateral seams to keep the sill continuous between frames.
    for a,b in pieces(-7.584,-3.402,[-6.896,-6.193,-5.284,-4.283,-3.904]):
        lip(a+.009,b-.009,.562,.862,.031,WHITE if a<-4.3 else CLOUD,.045,SLATE)
        lip(a+.016,b-.016,.795,.847,.035,GOLD,.007)
        lip(a+.037,a+.061,.621,.746,.036,STEEL,.008)
        lip(b-.061,b-.037,.621,.746,.036,STEEL,.008)
    for a,b in pieces(-7.585,-3.422,[-7.16,-6.482,-5.611,-4.91,-4.074]):
        lip(a+.012,b-.012,.079,.546,.022,BLUE,.026,SLATE)
        lip(a+.033,b-.026,.103,.188,.027,CLOUD,.008)
        if b<=-4.91:
            lip(a+.055,b-.054,.24,.509,.031,BLACK,.012)
            lip(a+.061,b-.06,.268,.469,.036,LENS,.011)
            lip(a+.076,b-.094,.325,.408,.041,ICE,.01)
            lip(b-.115,b-.083,.257,.494,.048,ALLOY,.016)
        else:
            for j in range(5):
                z=a+(b-a)*(.147+.161*j)
                lip(z,z+.046,.24,.492,.039,STEEL,.019)
    for a in (-7.145,-6.45,-5.887,-5.302,-4.689,-4.298,-3.762):
        lip(a,a+.077,.857,.991,.046,ALLOY,.043)
        lip(a+.019,a+.058,.883,.952,.051,STEEL,.011)
    # Load-bearing cowl behind the helmet. Its leading edge describes a
    # swept arc in plan and elevation, locking into the two side buttresses.
    frames=[(5.89,-3.572,.022),(6.,-3.667,.036),(6.61,-3.958,.06),
            (7.,-4.125,.087),(7.63,-4.38,.111),(8.,-4.568,.126),
            (8.53,-4.775,.162),(9.,-4.986,.183),(9.46,-5.103,.196),
            (10.,-5.214,.202),(10.72,-5.282,.201),(11.,-5.304,.193),
            (11.52,-5.324,.168),(12.,-5.335,.133)]
    curves=[v[0] for v in frames]
    seams=[.038,.091,.137,.2,.29,.408,.536,.65,.77,.888,.966]
    def visor(t,v,d=0):
        z,mass=tabulate(t,frames)
        bulge=tabulate(v,[(0,.0),(.091,.454),(.2,.794),(.408,1.),
                         (.65,.904),(.888,.387),(1,.0)])[0]
        return mould(z+(-2.362-z)*v,t,.076+bulge*mass+d)
    def arc(a,b,u,v,d,m,h=.023,edge=ALLOY):
        sheet(visor,a,b,u,v,d,m,curves,seams,h,edge)
    arc(5.89,12,0,1,0,BLUE,.112,BLACK)
    arc(6.11,12,.006,.054,.019,BLACK,.027)
    arc(6.16,12,.013,.03,.024,STEEL,.008)
    arc(6.167,11.971,.065,.09,.028,GOLD,.034)
    # Articulated side hinges, inset lever and warning enamel.
    for a,b in [(6.33,7.13),(7.176,8.02)]:
        arc(a,b,.141,.931,.029,ALLOY,.043,BLACK)
        arc(a+.034,b-.044,.167,.903,.039,CARBON,.019)
    arc(6.645,6.889,.291,.733,.068,BLACK,.05)
    arc(6.706,6.819,.327,.694,.084,AMBER,.023)
    for v in (.274,.723):
        arc(6.606,6.92,v,v+.057,.089,STEEL,.031)
    for i in range(6):
        u=7.253+i*.121
        arc(u,u+.056,.227,.867,.055,SLATE,.021)
        arc(u,u+.029,.234,.852,.061,STEEL,.009)
    for a,b in pieces(8.06,11.969,[8.97,9.89,10.155,11.017]):
        m=WHITE if a<8.9 or 10.1<a<11 else CLOUD
        if 9.84<a<10: m=BLUE
        for u,v in pieces(.12,.972,[.638]):
            arc(a+.016,b-.015,u+.009,v-.009,.036,m,.049,SLATE)
            if 8.88<a<9.5:
                arc(9.338,9.781,u+.021,v-.026,.041,GOLD,.008)
                arc(9.391,9.461,u+.023,v-.028,.046,PEARL,.009)
        for t in (a+.088,b-.088):
            arc(t-.019,t+.019,.168,.184,.042,ALLOY,.01)
            arc(t-.019,t+.019,.901,.917,.042,ALLOY,.01)
    # Flush amber unlock tabs mark the hinge line. The narrow, continuous
    # central reveal is also the parting line of the two roof mouldings.
    for t in (8.221,8.562,9.015,10.322,10.731,11.272):
        arc(t,t+.111,.059,.128,.048,ALLOY,.029)
        arc(t+.025,t+.086,.067,.102,.056,AMBER,.012)


def cockpit_surround(k):
    canopy_fairings(k)
    s=body(k)
    def mould(a,b,u,v,d,m,depth=.021):
        sheet(s,a,b,u,v,d,m,ZCUT,TCUT,depth,ALLOY)
    # Slim lateral mullions have a compressed seal and a steel blade.
    mould(-7.09,-4.596,8.64,8.707,.01,ALLOY,.012)
    mould(-5.123,-5.012,6.277,8.42,.041,BLUE,.045)
    mould(-5.093,-5.062,6.389,8.36,.053,STEEL,.018)
    for z in (-6.793,-6.406,-5.993,-5.612,-4.947):
        mould(z,z+.066,8.379,8.468,.054,STEEL,.019)
    # Thin integrated ceramic camera fairings flanking the pilot's footwell.
    for t in (3.595,4.464):
        p,q=s(-8.455,t,.02),s(-6.017,t,.02)
        axis=(q-p).normalized()
        rod(p,q,.055,SLATE,10,.093)
        rod(p-axis*.239,p+axis*.191,.029,STEEL,10,.054)
        rod(p-axis*.529,p-axis*.171,.014,WARM,8,.029)
    # Raised ceramic strips carry the five-part signal stencil. Surface
    # weathering on the curved chine is supplied by the game material.
    for a,b in [(-9.012,-7.819),(-10.393,-9.285)]:
        mould(a,b,7.271,7.408,.03,CLOUD,.011)
        mould(a,b,8.107,8.228,.03,SLATE,.011)
    for i in range(5):
        a=-8.768+i*.135
        mould(a,a+.061,8.751,9.215,.033,BLUE if i else RED,.013)


def shoulder(k):
    # The upper service corridor sits on its own inclined flange. Flat,
    # removable plates leave the curved shoulder visible at each end.
    p=Vector((2.118*k,1.713,0))
    n=Vector((.616*k,.788,0))
    cross=Vector((.788*k,-.616,0))
    s=plane(p,Z,cross,n)
    frame=[(-2.41,.006),(-1.888,-.324),(-1.107,-.449),(3.799,-.456),
           (5.148,-.312),(5.607,.058),(5.312,.297),(3.956,.551),(-1.377,.456)]
    plate(s,frame,.167,.376,BLUE,.078,ALLOY,True)
    inner=[(-1.855,-.142),(-1.093,-.353),(1.834,-.361),
           (1.785,.416),(-1.16,.378),(-1.853,.152)]
    plate(s,inner,.186,.048,WHITE,.012,SLATE)
    stripe(s,(-1.138,.274),(1.722,.306),.19,.079,GOLD)
    stripe(s,(-1.138,-.264),(1.722,-.281),.19,.035,BLUE)
    text=plane(s(.254,.006),-Z*k,-cross,n)
    letters(text,"VANGUARD",0,.027,.194,.269,BLUE,.676,.141)
    for x in (-1.401,1.609):
        for y in (-.162,.159):
            fastener(s,x,y,.197,.025)
    vents(plane(s(2.346,0),cross,Z,n),.021,0,.196,.658,.71,6)
    inset_frame=[(2.854,-.346),(3.777,-.349),(4.756,-.221),(5.216,.094),(4.728,.278),
                 (3.836,.401),(2.861,.372)]
    plate(s,inset_frame,.204,.062,CLOUD,.022,SLATE)
    box(s,3.54,.02,.224,1.193,.582,.042,ALLOY,.127,.013)
    box(s,3.54,.02,.232,1.052,.448,.025,BLACK,.084,.008)
    for j in range(4):
        x=3.186+j*.232
        box(s,x,.028,.254,.166,.386,.034,SLATE,.031,.009)
        for t in (-1,1):
            box(s,x,.028+t*.109,.266,.124,.063,.029,STEEL,.013,.006)
        box(s,x,.025,.269,.092,.049,.024,ICE if j==0 else BLUE,.01,.004)
    for y in (-.142,.184):
        handle(s(4.229,y,.189),s(4.718,y+.042,.189),n,.094,.022,AMBER)
    scuffs(s,(-1.122,.278),(1.712,.309),.195,21,.023)
    for i in range(3):
        x=4.217+i*.086
        stripe(s,(x,-.032),(x+.043,.097),.212,.035,BLUE)
    # Illuminated lower shoulder leading back to the door.
    surf=body(k)
    for a,b in [(-1.526,-.312),(.196,1.769),(2.136,3.84),(4.129,5.201)]:
        sheet(surf,a,b,6.53,7.435,.053,ALLOY,ZCUT,TCUT,.037)
        sheet(surf,a+.026,b-.026,6.621,7.362,.058,CARBON,ZCUT,TCUT,.009)
        sheet(surf,a+.088,b-.088,6.922,7.03,.062,ICE,ZCUT,TCUT,.012)
        for i in range(4):
            z=a+.028+(b-a)*i*.259
            sheet(surf,z,z+.034,6.595,7.404,.091,STEEL,ZCUT,TCUT,.04)


def aerial():
    s=plane((0,2.081,0),Z,Y,X)
    foot=plane((0,2.122,4.562),X,Z,Y)
    box(foot,0,0,.068,.459,1.332,.218,BLUE,.138,.048,ALLOY,True)
    box(foot,0,.127,.09,.294,1.013,.064,STEEL,.088,.017)
    mast=[(4.171,.119),(4.23,.177),(5.01,.851),(5.252,.842),(5.021,.001)]
    plate(s,mast,.072,.144,SLATE,.039,STEEL,True)
    for k in (-1,1):
        outside=plane((0,2.081,0),Z,Y,X*k)
        plate(outside,[(4.354,.193),(5.061,.786),(5.199,.787),(5.024,.19)],
              .084,.017,WHITE,.006)
        stripe(outside,(4.871,.578),(5.136,.579),.086,.092,GOLD)
        fastener(outside,4.766,.244,.09,.032)
    box(s,5.131,.844,.062,.157,.081,.124,LAMP,.021,.014,base=True)


def pressure_lock(k):
    # Functional details scale for a human standing at the ramp.
    s=plane((0,0,5.822),k*X,Y,Z)
    top=[(.744,1.707),(1.325,1.689),(1.44,1.605),(1.633,1.587),
         (1.636,1.674),(1.437,1.757),(.767,1.807)]
    plate(s,top,.048,.048,ALLOY,.012,STEEL)
    for i in range(5):
        x=.856+i*.083
        stripe(s,(x,1.738),(x+.034,1.781),.051,.023,AMBER if i==0 else STEEL)
    for x,y in [(1.112,1.534),(1.184,-1.16)]:
        fastener(s,x,y,.068,.014)
    for y in (-.966,1.183):
        box(s,1.417,y,.112,.123,.216,.038,SLATE,.031,.009)
        fastener(s,1.417,y+.058,.116,.021)
        fastener(s,1.417,y-.058,.116,.021)
    for y in (-.353,.042,.417):
        box(s,1.318,y,.084,.08,.23,.053,BLACK,.02,.006)
        rod(s(1.318,y-.078,.096),s(1.318,y+.083,.096),.032,STEEL,12)
        for n in (-1,1):
            box(s,1.318,y+.084*n,.114,.072,.026,.041,BRASS,.009,.005)
    for sign in (-1,1):
        x=1.708+sign*.206
        for y in (-.711,.051,.938):
            fastener(s,x,y,.16,.017)
    for j in range(3):
        x=1.648+j*.062
        box(s,x,.083,.162,.042,.025,.018,ICE if j!=2 else RED,.008)
    plate(s,[(2.064,-.843),(2.207,-.617),(2.27,.553),(2.094,.927)],
          .078,.078,ALLOY,.02,BLUE)
    for i in range(4):
        y=-.452+i*.287
        box(s,2.169,y,.091,.077,.178,.043,BLACK,.026,.011)
        box(s,2.169,y,.1,.041,.092,.024,STEEL,.013,.009)
    # Amber loops protect the outer power connectors.
    p=s(2.24,-.424,.032)
    q=s(2.24,.381,.032)
    handle(p,q,Z,.111,.032,BRASS)
    for y in (-.718,.615):
        for x in (2.116,2.19):
            fastener(s,x,y,.083,.022)
    scuffs(s,(1.423,1.511),(1.773,1.372),.088,16,.014)
    scuffs(s,(1.516,-1.094),(1.728,-1.102),.09,12,.013)
    scuffs(s,(1.23,-.928),(1.22,1.042),.08,49,.015)


def augmentor(k):
    s=reactor_frame(k)
    # Individual radial teeth and blue ignition ribbons inside the dark throat.
    for i in range(27):
        t=tau*i/27
        a,b=t-.07,t+.07
        lathe(s,[(.975,9.24),(.943,9.22),(.867,9.013),(.833,8.846),(.824,8.791)],
              [STEEL,ALLOY,SLATE,ALLOY],2,a,b,close=True)
        ring(s,0,0,9.244,.972,.031,WARM,2,a+.023,b-.023)
        if i%3==0:
            lathe(s,[(.921,9.155),(.871,9.009),(.855,8.969)],
                  [ALLOY,RING],2,t-.025,t+.026)
    for i in range(18):
        t=tau*(i+.5)/18
        fastener(s,1.006*cos(t+.106),1.006*sin(t+.106),9.342,.021)
    for i in range(9):
        t=tau*i/9
        ring(s,0,0,8.744,.198,.033,BLUE,3,t+.103,t+.584)
        ring(s,0,0,8.747,.187,.011,STEEL,3,t+.244,t+.548)
    # Short, swept ion-control fins around the outer bypass. These match the
    # shape language of the large stabilizers without bridging over the ramp.
    n=Vector((-.155*k,.988,0))
    span=Vector((.988*k,.155,0))
    surf=plane((k*3.95,.13,0),span,Z,n)
    plan=[(.989,6.493),(1.271,6.516),(2.577,7.933),(2.617,8.391),
          (2.262,8.483),(1.098,8.242),(.989,7.924)]
    plate(surf,plan,.112,.228,BLUE,.053,ALLOY,True)
    for sign in (-1,1):
        wing=plane((k*3.95,.13,0),span,Z,n*sign)
        plate(wing,[(1.29,6.77),(2.508,8.038),(2.532,8.335),
                    (2.321,8.381),(1.29,8.147)],.126,.031,WHITE,.014)
        fill(wing,[(1.314,6.812),(2.497,8.05),(2.506,8.292),(1.311,7.084)],.13,GOLD)
        fill(wing,[(1.327,7.816),(2.279,8.004),(2.469,8.305),(1.329,8.117)],.13,BLUE)
        for u in (1.441,1.592,1.744):
            stripe(wing,(u,7.902),(u+.031,8.093),.136,.038,STEEL)
        for u in (1.379,1.775):
            fastener(wing,u,7.617,.134,.026)
        scuffs(wing,(1.413,7.011),(2.441,8.102),.136,19,.028)
    box(surf,2.541,8.218,.139,.081,.235,.251,LAMP,.026,.01,base=True)



def service_marks(k):
    # Fastener groups sit in recessed inspection covers. The open line of
    # the wing's amber sweep is left unbroken for reading at a distance.
    deck=plane((0,.574,0),k*X-Y*.051,Z,Y)
    for x,z,w,h in [(7.109,2.77,.164,.77),(8.542,3.664,.338,.763),
                    (7.54,4.031,.941,.245),(5.559,-.566,.412,.704)]:
        path=rect(x,z,w,h,min(w,h)*.159)
        strip_frame(deck,path,.018,.016,ALLOY)
        strip_frame(deck,inset(path,.021),.019,.008,CLOUD)
        for side in (-1,1):
            fastener(deck,x+side*(w*.5-.057),z+side*(h*.5-.057),.021,.014)
    for i in range(4):
        x=8.258+i*.118
        stripe(deck,(x,3.069),(x+.06,3.175),.022,.031,SLATE)
    for x,z in [(7.145,1.683),(7.395,1.235),(8.685,2.05),(8.666,3.435),
                (5.804,-.424),(7.146,3.683),(7.376,3.874),(6.721,1.365)]:
        fastener(deck,x,z,.024,.021)
    for x in (8.106,8.225,8.344):
        stripe(deck,(x,3.93),(x+.019,4.075),.024,.047,AMBER)
    sign=plane((k*6.328,.574-.051*6.328,4.121),X-Y*k*.051,-Z,Y)
    letters(sign,"NO STEP",0,0,.022,.13,BLUE,.683,.128)
    for t in (-1,1):
        stripe(sign,(-.454,t*.106),(.454,t*.106),.023,.022,AMBER)
    for x,y,z in [(7.34,1.44,.021),(7.36,3.677,.022),(6.671,1.918,.023)]:
        scuffs(deck,(x,y),(x,y+.336),z,16,.014,CLOUD)
    # Thin relief surrounding the calibrated optical probes.
    tube=plane((k*6.828,-.613,0),k*X,Y,Z)
    for i in range(4):
        a,b=i*pi*.5+.108,i*pi*.5+1.462
        lathe(tube,[(.227,-2.296),(.247,-2.259),(.247,-1.774),(.228,-1.743)],
              [ALLOY,BLUE,STEEL],5,a,b,close=True)
        for j in range(3):
            z=-2.185+.082*j
            lathe(tube,[(.246,z),(.251,z+.029)],AMBER,4,a+.056,b-.056)
    # Erosion of the leading engine ring, paint flaking off the ceramic
    # louvers and scattered polished heads on the exterior lamp enclosure.
    s=reactor_frame(k)
    for j in range(28):
        t=tau*j/28
        x,y=.927*cos(t),.927*sin(t)
        disc(plane(s(x,y,-4.923),k*X,Y,-Z),0,0,.002,.013,ALLOY,7)
    for j in range(76):
        t=tau*rng.random()
        r=rng.uniform(.897,.945)
        face([corner(s,(0,0),rad,ang,-4.922) for rad,ang in [
            (r,t),(r-.012,t+.018),(r-.004,t+.036)]],
            STEEL if j%3 else ALLOY,-Z,gain=rng.uniform(.49,.831))
    # Aft markings and embossed thermal camera housing visible on approach.
    for i in range(15):
        t=tau*i/15
        a,b=t+.085,t+.337
        ring(s,0,0,9.295,.991,.018,ALLOY,3,a,b)
    for i in range(4):
        x=1.529+i*.076
        tr=plane((0,0,5.822),k*X,Y,Z)
        stripe(tr,(x,-.969),(x+.027,-.921),.085,.024,RED if i==0 else SLATE)
    # Keep a generous clearance above the loading ramp and near the gear.
    for z in (-3.81,-2.941,4.853,6.127):
        n=Vector((.822*k,.569,0))
        centre=Vector((3.95*k,.13,z))+n*({-3.81:1.248,-2.941:1.327,4.853:1.316,6.127:1.242}[z])
        s=plane(centre,Z,Vector((-.569*k,.822,0)),n)
        box(s,0,0,.058,.215,.106,.064,SLATE,.021,.009)
        for x in (-.066,.066):
            fastener(s,x,0,.063,.021)


def make():
    for k,name in [(-1,"Port"),(1,"Starboard")]:
        for label, fn in [
            ("service markings",service_marks),("mission shoulder",shoulder),
            ("pressure vessel",press_shell),("cockpit surround",cockpit_surround),
            ("survey prow",survey_prow),("delta",wing),("spectrometer",spectrometer),
            ("intake",intake),("nacelle",nacelle),("reaction turbine",exhaust),
            ("rudder",stabilizer),("bypass fins",augmentor),("airlock trim",pressure_lock)]:
            with section(name+" / "+label):
                fn(k)
    with section("Dorsal equipment and forward optics"):
        crown()
        aerial()
    with section("Ventral survey array and lift thrusters"):
        ventral_array()
    with section("Rear pressure frame"):
        tail_bulkhead()


def intersect(poly, limits):
    for axis,sign,x in limits:
        h=[sign*(p[axis]-x) for p in poly]
        if max(h)<=0:
            return False
        if min(h)>=0:
            continue
        reduced=[]
        for i,p in enumerate(poly):
            if (h[i-1]<0<h[i]) or (h[i]<0<h[i-1]):
                reduced.append(poly[i-1].lerp(p,h[i-1]/(h[i-1]-h[i])))
            if h[i]>=0:
                reduced.append(p)
        poly=reduced
        if not poly:
            return False
    return True


def clearance():
    width=lambda a:[(0,1,-a),(0,-1,a)]
    zones={
        "walkable cabin":width(1.7)+[(1,1,-1.05),(1,-1,1.55),(2,1,-5.30),(2,-1,5.82)],
        "open exit":width(1.13)+[(1,1,-1.03),(1,-1,1.35),(2,1,5.79)],
        "clear sky over ramp":width(1.13)+[(2,1,5.901)]}
    for b in batches:
        for label,limits in zones.items():
            inside=[intersect([b.v[j] for j in indices],limits) for indices in b.f]
            if any(inside):
                sample=b.f[inside.index(True)]
                raise AssertionError((label,b.name,sum(inside),[b.v[j] for j in sample]))
    print("Verified cabin, rear exit and full-height ramp clearance.")
    vs,opaque,windows=[],[],[]
    for b in batches:
        for m,indices in zip(b.paint,b.f):
            (windows if m==GLASS else opaque).append(tuple(i+len(vs) for i in indices))
        vs+=b.v
    eye=Vector((0,.485,-3.8))
    collision=BVHTree.FromPolygons(vs,opaque)
    windscreen=BVHTree.FromPolygons(vs,windows)
    for yaw in range(-20,21,2):
        for pitch in range(-6,25,2):
            u,v=radians(yaw),radians(pitch)
            ray=Vector((sin(u)*cos(v),sin(v),-cos(u)*cos(v)))
            hit=collision.ray_cast(eye,ray,18)[0]
            assert hit is None, ("pilot sightline",yaw,pitch,hit)
            assert windscreen.ray_cast(eye,ray,18)[0] is not None,("glass gap",yaw,pitch)
    # Paired inspection cameras also need an unobstructed view of both
    # hand controls and the helmet, throughout their visible extents.
    for k in (-1,1):
        camera=eye+3.94*Vector((k*sin(2.22)*cos(.239),sin(.239),cos(2.22)*cos(.239)))
        for x,y,z,r in [(0,.485,-3.8,.151),(-.39,.04,-4.26,.051),(.39,.04,-4.26,.051)]:
            for i in range(-1,2):
                for j in range(-1,2):
                    target=Vector((x+r*i,y+r*j,z))
                    ray=target-camera
                    hit=collision.ray_cast(camera,ray.normalized(),ray.length)[0]
                    assert hit is None,("canopy inspection",k,target,hit)
    print("336 pilot rays and 54 inspection rays clear through the windshield.")
    low=[min(v[j] for v in vs) for j in range(3)]
    high=[max(v[j] for v in vs) for j in range(3)]
    print("AABB (Godot metres):",low,high)
    assert low[0]>=-10.5 and high[0]<=10.5 and low[2]>=-11 and high[2]<=10.5
    del windscreen
    return collision


def make_meshes():
    count=0
    for b in batches:
        me=b.mesh().data
        me.calc_loop_triangles()
        print("%6d triangles, %5d verts  %s" % (len(me.loop_triangles),len(me.vertices),b.name))
        count+=len(me.loop_triangles)
    print("%d triangles assembled." % count)
    if not args.check_only:
        assert 65000<=count<=150000


def ambient_bake(tree):
    # The game's physical material consumes vertex red as ambient occlusion.
    # Per-corner samples preserve the tangent break on protruding panel rims.
    cache={}
    for b in batches:
        me=b.obj.data
        colors=me.color_attributes["Wear"]
        for p,m,tone in zip(me.polygons,b.paint,b.tone):
            if m in LIT:
                continue
            n=Vector((p.normal.x,p.normal.z,-p.normal.y))
            t=n.orthogonal().normalized()
            u=n.cross(t)
            centre=Vector((p.center.x,p.center.z,-p.center.y))
            dirs=[(n+v*1.375).normalized() for v in (t,-t,u,-u)]+[n]
            for j in p.loop_indices:
                idx=me.loops[j].vertex_index
                key=(b,idx,tuple(round(q*6) for q in n))
                if key not in cache:
                    src=b.v[idx].lerp(centre,.024)+n*.003
                    ao=0
                    for d in dirs:
                        dist=tree.ray_cast(src,d,.234)[3]
                        if dist is not None:
                            ao+=1-sqrt(dist/.234)
                    cache[key]=1-.146*ao
                gain=cache[key]*tone
                colors.data[j].color=(gain,gain,gain,1)


def export():
    if args.blend:
        # Present all named subassemblies in a three-quarter view on opening.
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type == 'VIEW_3D':
                    space=area.spaces.active
                    space.region_3d.view_distance=31
                    space.region_3d.view_location=(0,0,.43)
                    space.region_3d.view_rotation=Vector((-22,24,-17)).to_track_quat('-Z','Y')
                    space.shading.color_type='MATERIAL'
                    space.shading.show_cavity=True
                    space.overlay.show_overlays=False
        path=args.blend.resolve()
        path.parent.mkdir(parents=True,exist_ok=True)
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.wm.save_as_mainfile(filepath=str(path),compress=True)
    for b in batches:
        b.obj.select_set(True)
    bpy.context.view_layer.objects.active=batches[0].obj
    bpy.ops.object.join()
    craft=bpy.context.object
    craft.name=craft.data.name="SF-7 Vanguard Survey"
    OUT.parent.mkdir(exist_ok=True,parents=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT),export_format="GLB",export_vertex_color="ACTIVE",
        export_texcoords=True,export_yup=True,export_normals=True,export_cameras=False,
        export_lights=False,export_animations=False,use_selection=True,export_apply=True)
    data=OUT.read_bytes()
    length=struct.unpack_from("<I",data,12)[0]
    asset=json.loads(data[20:20+length])
    draws=asset["meshes"][0]["primitives"]
    triangles=sum(asset["accessors"][p["indices"]]["count"]//3 for p in draws)
    print("Exported",OUT,len(data),"bytes,",triangles,"triangles,",len(draws),"draws")
    assert len(asset["meshes"])==1 and len(draws)<45 and 65000<=triangles<=150000
    assert all("COLOR_0" in p["attributes"] for p in draws)
    assert all(k not in asset for k in ("images","cameras","animations","skins"))
    materials={m["name"]:m for m in asset["materials"]}
    assert materials[GLASS.name].get("alphaMode")=="BLEND"
    assert all("emissiveFactor" in materials[m.name] for m in LIT if m!=GLASS)


def studio():
    # Lights and camera exist only for local turntable renders, never in the GLB.
    sc.render.engine="CYCLES"
    sc.cycles.device="CPU"
    sc.cycles.samples=4 if args.quick else 10
    sc.cycles.max_bounces=4
    sc.cycles.use_denoising=True
    sc.cycles.denoising_use_gpu=False
    sc.render.resolution_x=1000 if args.quick else 1400
    sc.render.resolution_y=720 if args.quick else 1008
    sc.render.resolution_percentage=100
    sc.render.image_settings.file_format="PNG"
    sc.view_settings.view_transform="AgX"
    sc.view_settings.look="AgX - Medium High Contrast"
    sc.world=bpy.data.worlds.new("Overcast")
    sc.world.color=(.091,.139,.205)
    # Display the baked vertex tint in Blender, matching the game's material.
    for m in bpy.data.materials:
        if m not in LIT and m.node_tree:
            nodes=m.node_tree.nodes
            base=nodes.get("Principled BSDF")
            if not base:
                continue
            mix=nodes.new("ShaderNodeMixRGB")
            mix.blend_type="MULTIPLY"
            mix.inputs[0].default_value=1
            mix.inputs[1].default_value=base.inputs["Base Color"].default_value
            attr=nodes.new("ShaderNodeVertexColor")
            attr.layer_name="Wear"
            m.node_tree.links.new(attr.outputs["Color"],mix.inputs[2])
            m.node_tree.links.new(mix.outputs[0],base.inputs["Base Color"])
    for loc,power,color,size in [((-6,15,-9),5300,(1,.916,.813),9),
                                 ((8,11,13),5600,(.72,.87,1),7),
                                 ((16,3,-4),3100,(1,.946,.836),8),
                                 ((-13,-5,9),2200,(.522,.728,1),9),
                                 ((0,-3,-12),1080,(.57,.79,1),6)]:
        lamp=bpy.data.lights.new("Softbox","AREA")
        lamp.energy=power
        lamp.color=color
        lamp.shape="DISK"
        lamp.size=size
        obj=bpy.data.objects.new(lamp.name,lamp)
        sc.collection.objects.link(obj)
        obj.location=xyz(loc)
        obj.rotation_euler=(-obj.location).to_track_quat("-Z","Y").to_euler()
    data=bpy.data.cameras.new("Survey")
    cam=bpy.data.objects.new(data.name,data)
    sc.collection.objects.link(cam)
    sc.camera=cam
    args.preview.mkdir(exist_ok=True,parents=True)
    angles={
        "bow":((22,17,-24),(0,.48,0),44),
        "chase":((-13,9.3,29),(0,.44,1.25),43),
        "stern":((0,-1.21,21.5),(0,.331,6.18),34),
        "port":((-31,4,-9),(0,.61,-.3),45),
        "plan":((0,35,.01),(0,0,0),37),
        "aft":((3.182,1.324,14.4),(3.86,.132,8.815),43),
        "gate":((-.73,-.875,11),(0,.176,5.82),34),
        "horizon":((.001,.485,-3.8),(0,.485,-6),22),
        "underside":((9,-21.5,-19),(0,-.54,-1),35),
        "wing":((10,7,10),(7.22,.065,2.14),38),
        "crown":((7,13,6),(0,1.205,1.029),35),
        "ground":((12,-1.4,-14),(0,.25,-2.14),27),
        "probe":((7,.89,-11),(3.93,.107,-4.891),47),
        "canopy":((6,4.114,-10),(0,.35,-5.31),44)}
    for view in args.angles:
        position,target,focal=angles[view]
        cam.location=xyz(position)
        cam.rotation_euler=(Vector(xyz(target))-cam.location).to_track_quat("-Z","Y").to_euler()
        data.lens=focal
        sc.render.filepath=str(args.preview.resolve()/(view+".png"))
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    make()
    tree=clearance()
    make_meshes()
    if not args.quick:
        ambient_bake(tree)
    if not args.check_only:
        export()
    if args.preview:
        studio()
