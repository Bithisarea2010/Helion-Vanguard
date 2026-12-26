"""Reproduce the original seated Pathfinder for the eight survey canopies.

  blender -b --factory-startup --threads 2 --python-exit-code 1 \
    --python blender_src/survey_crew.py

Append -- --check-only to run the full fit test without replacing the seat.
The lightweight two-map suit below is a frozen project-authored rig. Preserve
its proportions and mesh ordering for the original Tycho finger and seat fit.
The walking suit is a separate model built by pathfinder_suit.py.

The body exists only inside this process's temporary workshop. The only asset
this command can publish is assets/models/explore/survey_pilot.glb, after
survey_pilot.py has checked it against the cabin and all eight survey hulls.
Run survey_pilot.py -- --reimport --preview /absolute/dir for studio stills.
"""
from hashlib import sha256
from tempfile import TemporaryDirectory
import argparse
import json
import random
import struct
import sys
from contextlib import contextmanager
from math import sin, cos, sqrt, pi, tau, radians
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a standalone Blender background job with --factory-startup.")

HERE = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check-only", action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Pathfinder EVA"
scene.unit_settings.system = 'METRIC'
ZERO = (0, 0, 0)
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
TO_BLENDER = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))
rng = random.Random(7103)


def pose(pos=ZERO, *, rx=0, ry=0, rz=0):
    return (Matrix.Translation(pos) @ Matrix.Rotation(radians(ry), 4, 'Y')
            @ Matrix.Rotation(radians(rx), 4, 'X') @ Matrix.Rotation(radians(rz), 4, 'Z'))


def axes(x, y, z):
    return Matrix((x, y, z)).transposed().to_4x4()


def aim(a, b):
    z = (Vector(b) - Vector(a)).normalized()
    x = (Y if abs(z.y)<.96 else Z).cross(z).normalized()
    return Matrix.Translation(a) @ axes(x, z.cross(x), z)


def finish(name, metal, rough, emit=None, strength=1):
    m = bpy.data.materials.new("PF | " + name)
    m.use_backface_culling = True
    p = m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    if emit:
        p.inputs["Emission Color"].default_value = (*emit, 1)
        p.inputs["Emission Strength"].default_value = strength
    pigment = m.node_tree.nodes.new("ShaderNodeVertexColor")
    pigment.layer_name = "Pigment"
    pigment.location = (-400, 200)
    m.node_tree.links.new(pigment.outputs["Color"], p.inputs["Base Color"])
    return m


# Shared finishes and linear pigments. Seam shading and visor gradients travel
# as native glTF vertex colors, without per-limb texture loads.
fabric = finish("aramid and boots", .025, .81)
shell = finish("satin ceramic", .25, .435)
optic = finish("gold solar coating", .81, .137, (.012, .008, .004))
light = finish("ice telemetry", .14, .26, (.35, .875, 1.0), 2.45)
BLACK = fabric, (.006, .009, .014)
GRIP = fabric, (.014, .022, .029)
FLEX = fabric, (.029, .042, .054)
PAD = fabric, (.051, .067, .079)
GREY = fabric, (.112, .153, .167)
WEB = fabric, (.231, .286, .292)
CLOTH = fabric, (.443, .463, .459)
FLAX = fabric, (.291, .319, .312)
FIRE = fabric, (.78, .146, .023)
JET = shell, (.015, .027, .036)
GUN = shell, (.067, .095, .118)
SLATE = shell, (.139, .186, .207)
TI = shell, (.295, .342, .352)
STEEL = shell, (.462, .532, .543)
BONE = shell, (.669, .657, .582)
PEARL = shell, (.508, .551, .55)
CARBON = shell, (.024, .044, .061)
ORANGE = shell, (.883, .174, .027)
OCHRE = shell, (.763, .316, .051)
RED = shell, (.596, .044, .014)
BRASS = shell, (.446, .213, .058)
CYAN = light, (.137, .395, .464)
INK = shell, (.707, .795, .782)


def tint(paint, factor):
    return paint[0], tuple(max(0., min(c*factor, 1.)) for c in paint[1])


class Joint:
    """One indexed mesh per rigid pivot. Faces are grouped by optical finish."""
    def __init__(self, name, offset, parent):
        self.name, self.offset, self.parent = name, offset, parent
        self.verts, self.faces, self.paints, self.smooth = [], [], [], []
        self.gain, self.custom, self.obj = [], [], None

    def add(self, verts, faces, paint, smooth=False, gain=None, colors=None):
        k = len(self.verts)
        self.verts.extend(frame @ Vector(p) for p in verts)
        self.gain.extend(gain if gain is not None else [1.]*len(verts))
        self.custom.extend(colors if colors is not None else [None]*len(verts))
        for i, face in enumerate(faces):
            self.faces.append(tuple(k+a for a in face))
            self.paints.append(paint[i] if isinstance(paint, list) else paint)
            self.smooth.append(smooth[i] if isinstance(smooth, list) else smooth)

    def build(self):
        mesh = None
        if self.verts:
            mesh = bpy.data.meshes.new(self.name)
            mesh.from_pydata([TO_BLENDER @ v for v in self.verts], [], self.faces)
            if mesh.validate(verbose=True):
                raise RuntimeError("Invalid generated mesh " + self.name)
            mesh.update()
            mats = list(dict.fromkeys(m for m, rgb in self.paints))
            for m in mats:
                mesh.materials.append(m)
            color = mesh.color_attributes.new(name="Pigment", type="BYTE_COLOR", domain="CORNER")
            for f, (m, rgb), smooth in zip(mesh.polygons, self.paints, self.smooth):
                f.material_index = mats.index(m)
                f.use_smooth = smooth
                for i in f.loop_indices:
                    vid = mesh.loops[i].vertex_index
                    shade = self.custom[vid] or rgb
                    color.data[i].color = (*(min(c*self.gain[vid],1.) for c in shade),1.)
        self.obj = bpy.data.objects.new(self.name, mesh)
        scene.collection.objects.link(self.obj)
        if self.parent is not None:
            self.obj.parent = joints[self.parent].obj
        self.obj.location = TO_BLENDER @ Vector(self.offset)
        return self.obj


joints = {"Pathfinder": Joint("Pathfinder", ZERO, None)}
current, frame = None, Matrix.Identity(4)


@contextmanager
def joint(name, offset, parent):
    global current, frame
    previous, base = current, frame
    assert name not in joints and parent in joints
    current = joints[name] = Joint(name, offset, parent)
    frame = Matrix.Identity(4)
    try:
        yield
    finally:
        current, frame = previous, base


@contextmanager
def at(matrix):
    global frame
    old = frame
    frame = frame @ matrix
    try:
        yield
    finally:
        frame = old


def bridge(n, layers, closed=True, outward=True):
    faces = []
    for layer in range(layers-1):
        a = layer*n
        for i in range(n if closed else n-1):
            b = a + (i+1) % n
            f = (a+i,b,b+n,a+i+n)
            faces.append(f if outward else f[::-1])
    return faces


def signed(v, exponent):
    return (1 if v>=0 else -1)*abs(v)**exponent


def loft(rows, paint, n=20, power=1, wrinkle=0, cap=True, phase=0, smooth=True):
    """Continuous elliptical or softly squared horizontal sections.
    Rows are (height, halfwidth, halfdepth, x, z). The variable contact folds
    pinch alternately along the seams instead of scaling a perfect cylinder.
    """
    # Subdivide along the warp only where a flexible pressure sleeve calls for
    # fine ripples. Narrow creases get their own loops and real changing normals.
    cloth = wrinkle >= .08 and n >= 16
    if cloth:
        raw = [(*r,0,0)[:5] for r in rows]
        rows = [tuple(a+(b-a)*t for a,b in zip(start,end))
                for start,end in zip(raw,raw[1:]) for t in (0.,.25,.5,.75)] + [raw[-1]]
        if isinstance(paint,list):
            paint = [m for m in paint for _ in range(4)]
    pts, gain = [], []
    for j,row in enumerate(rows):
        y, rx, rz, x, z = (*row,0,0)[:5]
        for i in range(n):
            angle = i*tau/n
            a, b = signed(sin(angle),power), signed(cos(angle),power)
            radial = 1.
            dy = 0.
            if wrinkle:
                edge = min(1., j*.65, (len(rows)-1-j)*.65)
                bias = (sin(2.32*j+phase+sin(angle*3))*.41 +
                        cos(3*angle+phase+.55*j)*.22 + cos(7*angle-.7*j)*.17)
                seam = abs(sin(angle+.25))**60
                if cloth:
                    sweep = 1.41*j + .79*sin(2*angle+phase+.18*j) + .395*cos(3*angle-.071*j)
                    ridge = (.5+.5*cos(sweep))**2.5
                    pucker = (.56+.34*sin(3*angle+.18*j+phase)+.10*cos(6*angle))
                    radial -= edge*wrinkle*(.09+ridge*pucker*.79+.21*seam+.098*bias)
                    dy = edge*wrinkle*min(rx,rz)*(.74*sin(2*angle+phase+.15*j)+.32*cos(3*angle+j*.12))
                else:
                    radial += edge*wrinkle*(bias-.33*seam)
                    dy = edge*wrinkle*min(rx,rz)*(.5*sin(angle*2+phase+.37*j)+.29*cos(3*angle+j*.45))
            pts.append((x+rx*a*radial, y+dy, z+rz*b*radial))
            gain.append(1+2.35*(radial-1.))
    faces = bridge(n,len(rows))
    inks = [c for c in paint for _ in range(n)] if isinstance(paint,list) else [paint]*len(faces)
    smooths = [smooth]*len(faces)
    if cap:
        faces.extend([tuple(reversed(range(n))),tuple(range(len(pts)-n,len(pts)))])
        inks.extend([inks[0],inks[-1]])
        smooths.extend([False,False])
    current.add(pts,faces,inks,smooths,gain=gain)


def oval(x,y,z,rx,ry,rz,paint,n=16,bands=10,power=1):
    rows = []
    for j in range(bands+1):
        a = -pi*.5 + pi*j/bands
        r = max(.035,abs(cos(a))**power)
        rows.append((y+ry*signed(sin(a),power),rx*r,rz*r,x,z))
    loft(rows,paint,n,power=power)


def ring(x,y,z,rx,rz,h,paint,edge=.002,n=20,power=1):
    edge = min(edge,h*.42,rx*.26,rz*.26)
    rows = [(y-h*.5,rx-edge,rz-edge,x,z),(y-h*.5+edge,rx,rz,x,z),
            (y+h*.5-edge,rx,rz,x,z),(y+h*.5,rx-edge,rz-edge,x,z)]
    loft(rows,paint,n,power=power)


def disc(x,y,z,r,d,paint,n=12,bevel=.001):
    with at(pose((x,y,z-d*.5),rx=90)):
        ring(0,0,0,r,r,d,paint,bevel,n)


def bar(a,b,r,paint,n=10):
    with at(aim(a,b)):
        length = (Vector(b)-Vector(a)).length
        disc(0,0,length,r,length,paint,n,min(.001,length*.1))


def hose(path,radius,paint,steps=3,n=8):
    p = [Vector(v) for v in path]
    p = [p[0]] + p + [p[-1]]
    curve = []
    for k in range(len(p)-3):
        a,b,c,d = p[k:k+4]
        for j in range(steps):
            t = j/steps
            curve.append(b + .5*((c-a)*t + (2*a-5*b+4*c-d)*t*t + (3*b-a-3*c+d)*t**3))
    curve.append(p[-1])
    pts, right = [], None
    for i, v in enumerate(curve):
        tangent = (curve[min(i+1,len(curve)-1)] - curve[max(i-1,0)]).normalized()
        if right is None:
            right = (Y if abs(tangent.y) < .9 else Z).cross(tangent)
        up = tangent.cross(right).normalized()
        right = up.cross(tangent)
        pts.extend(v + radius*(cos(j*tau/n)*right + sin(j*tau/n)*up) for j in range(n))
    current.add(pts,bridge(n,len(curve)),paint,True)


def plate(points,z,d,paint,b=.002):
    """A bevelled pressure plate aligned to the local XY plane."""
    p = [Vector(v) for v in points]
    if sum(a.x*c.y-c.x*a.y for a,c in zip(p,p[1:]+p[:1]))<0:
        p.reverse()
    b = min(b,d*.7)
    n = len(p)
    verts = [(v.x,v.y,z-d) for v in p] + [(v.x,v.y,z-b) for v in p]
    faces = [tuple(reversed(range(n)))] + bridge(n,2)
    paints = [tint(paint,.76)]*(n+1)
    if b:
        def inward(a):
            return Vector((-a.y,a.x)).normalized()
        for i,v in enumerate(p):
            first, second = inward(v-p[i-1]), inward(p[(i+1)%n]-v)
            inset = (first+second)*(b/max(.3,1+first.dot(second)))
            verts.append((v.x+inset.x,v.y+inset.y,z))
        faces += [tuple(j+n for j in f) for f in bridge(n,2)]
        paints += [tint(paint,1.16)]*n
    faces.append(tuple(range(len(verts)-n,len(verts))))
    current.add(verts,faces,paints+[paint])


def block(x,y,z,w,h,d,paint,cut=0,bevel=.001):
    a,b = w*.5,h*.5
    c = min(cut,a*.98,b*.98)
    if not c:
        pts = [(-a,-b),(a,-b),(a,b),(-a,b)]
    else:
        pts = [(-a+c,-b),(a-c,-b),(a,-b+c),(a,b-c),
               (a-c,b),(-a+c,b),(-a,b-c),(-a,-b+c)]
    plate([(x+p,y+q) for p,q in pts],z,d,paint,bevel)


def strip(x1,y1,x2,y2,z,width,paint):
    length = max(.00001,sqrt((x1-x2)**2+(y1-y2)**2))
    nx,ny = (y1-y2)*.5*width/length,(x2-x1)*.5*width/length
    current.add([(x1-nx,y1-ny,z),(x2-nx,y2-ny,z),(x2+nx,y2+ny,z),(x1+nx,y1+ny,z)],
                [(0,1,2,3)],paint)


def stud(x,y,z,r=.0035,paint=GUN):
    pts = [(x+r*cos(tau*i/8),y+r*sin(tau*i/8),z+.00025) for i in range(8)]
    current.add(pts,[tuple(range(8))],paint)
    a = rng.uniform(-1.3,1.3)
    dx,dy = .66*r*cos(a),.66*r*sin(a)
    strip(x-dx,y-dy,x+dx,y+dy,z+.0004,.31*r,BLACK)


def badge(x,y,z,h,paint):
    for s in (-1,1):
        verts = [(x+s*u*h,y+v*h,z) for u,v in ((.058,-.49),(.802,.425),(.42,.34),(.058,-.06))]
        current.add(verts,[(0,1,2,3) if s==1 else (3,2,1,0)],paint)
    current.add([(x,y+.05*h,z),(x+.19*h,y+.36*h,z),(x-.19*h,y+.36*h,z)],[(0,1,2)],paint)


def wear(x,y,z,w,paint,count=6):
    for _ in range(count):
        u, v = x+rng.uniform(-.45,.45)*w, y+rng.uniform(-.001,.001)
        length = rng.uniform(.002,.008)
        current.add([(u,v,z),(u+length,v,z),(u+.54*length,v+rng.uniform(.0005,.0015),z)],
                    [(0,1,2)],tint(paint,rng.uniform(.6,1.2)))


# Original flight-deck stencil, retained here to keep both source scripts standalone.

LETTERS = {
    'A':'0004264440 0242', 'B':'00063645443303 3342413000', 'C':'463606000040',
    'D':'00063645413000', 'E':'46060040 0333', 'F':'000646 0333', 'G':'460600404323',
    'H':'0006 0343 4046','I':'06163646 2620 0040','J':'46413010',
    'K':'0006 460340', 'L':'060040', 'M':'0006234640', 'N':'00064046',
    'O':'010516364541301001','P':'00063645433303','Q':'010516364541301001 2240',
    'R':'00063645433303 2340','S':'46160504133342413000','T':'0646 2620',
    'U':'060110304146','V':'062046','W':'0610233046','X':'0640 0046','Y':'062346 2320',
    'Z':'06460040','0':'010516364541301001 1234','1':'052620 0040',
    '2':'051636454433010040','3':'063645433313 3342413000','4':'42023630',
    '5':'4606033342413000','6':'46360501103041423303','7':'064620',
    '8':'133344453616050413 133342413010010213','9':'444536160504133344413000',
    '/':'0046','-':'0343','+':'0343 2521','.':'2021',':':'2122 2425',
}


def label(word, x, y, z, height, paint=INK, stretch=1, weight=.115):
    unit = height/6
    step = unit*6.7*stretch
    for i, char in enumerate(word):
        ox = x + (i-(len(word)-1)*.5)*step - 2*unit*stretch
        for path in LETTERS.get(char, '').split():
            pts = [(ox+int(p)*unit*stretch,y+(int(q)-3)*unit) for p,q in zip(path[::2],path[1::2])]
            for a, b in zip(pts, pts[1:]):
                if a != b:
                    strip(*a,*b,z,weight*height,paint)


def panel(rows, paint, n=14, power=1, angle=0, thickness=.003):
    """Wrap a shaped patch around a tapered pressure shell. Each row has
    y, x- and z-radii, the angular half-span, optional x and z offsets.
    """
    pts, gain = [], []
    for row in rows:
        y,rx,rz,spread,x,z = (*row,0,0)[:6]
        for j in range(n+1):
            t = j*2/n-1
            a = radians(angle+t*spread)
            pts.append((x+signed(sin(a),power)*rx,y,z+signed(cos(a),power)*rz))
            gain.append(.79 if j in (0,n) else 1.)
    faces = bridge(n+1,len(rows),closed=False)
    count = len(faces)
    if isinstance(paint,list):
        colors = [c for c in paint for _ in range(n)]
    else:
        colors = [paint]*count
    if thickness:
        w, k = n+1, len(pts)-1
        rim = [*range(n),*range(n,k,w),*range(k,k-n,-1),*range(k-n,0,-w)]
        for idx in rim:
            row = (*rows[idx//w],0,0)
            p = Vector(pts[idx])
            pts.append(p - Vector((p.x-row[4],0,p.z-row[5])).normalized()*thickness)
            gain.append(.62)
        start = k+1
        for j,p in enumerate(rim):
            nxt = (j+1)%len(rim)
            faces.append((p,start+j,start+nxt,rim[nxt]))
            colors.append(colors[0])
    current.add(pts,faces,colors,[True]*count+[False]*(len(faces)-count),gain=gain)


def visor():
    # Laminate follows the helmet ellipsoid. Compound curvature removes the
    # need for a flat change of direction at the temples. The solar coating
    # brightens at oblique angles and grades from smoke to amber at eye level.
    h, w, cy = .151, .136, .157
    lat, lon = .632, 1.174

    def xyz(u,v,d):
        a,b = u*lon,v*lat
        return ((w+d)*sin(a)*cos(b),cy+(h+d)*sin(b),(.149+d)*cos(a)*cos(b)+.01)

    def edge(v):
        return 1-.141*abs(v)**6+.012*v

    def uv(u,v):
        return edge(v)*u,v*(1-.072*abs(u)**6)

    def glaze(u,v):
        strata = [(-1.,(.033,.014,.009)),(-.79,(.151,.055,.018)),(-.48,(.343,.138,.032)),
                  (-.24,(.75,.315,.054)),(-.077,(1.,.51,.086)),(.01,(.67,.229,.037)),
                  (.092,(.144,.049,.023)),(.25,(.041,.025,.024)),(.54,(.109,.041,.016)),
                  (1.,(.364,.116,.024))]
        v = max(-1.,min(.999,v+.093*u*u))
        for (lo,p),(hi,q) in zip(strata,strata[1:]):
            if v<=hi:
                t = (v-lo)/(hi-lo)
                return tuple(min(1.,(a+(b-a)*t)*(1-.32*abs(u)**3)) for a,b in zip(p,q))

    res = 32
    levels = [-1,-.93,-.81,-.65,-.48,-.35,-.24,-.17,-.135,-.105,-.077,-.048,-.015,.01,.04,
              .067,.092,.13,.19,.25,.35,.47,.59,.712,.83,.935,1]
    pts, colors = [], []
    for v in levels:
        for i in range(res+1):
            p,q = uv(i*2/res-1,v)
            pts.append(xyz(p,q,.009))
            colors.append(glaze(p,q))
    current.add(pts,bridge(res+1,len(levels),closed=False),(optic,(.5,.25,.1)),True,colors=colors)

    # Perimeter seal, retaining ring, and externally replaceable sun shield.
    n = 22
    outline = [uv(j*2/n-1,-1) for j in range(n)] + [uv(1,j*2/n-1) for j in range(n)]
    outline += [uv(1-j*2/n,1) for j in range(n)] + [uv(-1,1-j*2/n) for j in range(n)]
    profiles = [(.997,.0085),(1.003,.011),(1.027,.0115),(1.042,.009),(1.069,.010),
                (1.091,.0117),(1.114,.0117),(1.129,.006),(1.166,.002)]
    shades = [BLACK,BRASS,JET,GRIP,TI,GUN,BLACK,PEARL]
    points = [xyz(u*(1+(t-1)*.65),v*t,d) for t,d in profiles for u,v in outline]
    # The profiles grow outwards, so turn the quads back toward the viewer.
    current.add(points,bridge(len(outline),len(profiles),outward=False),
                [c for c in shades for _ in outline],True)
    # Fine heater bus lines sit outside the central field of view.
    for s in (-1,1):
        for j in range(3):
            p = s*(.868+.017*j)
            path = [xyz(p,v,.00936) for v in (-.68,-.46,-.22,.03,.24)]
            hose(path,.00043,BRASS,1,5)


def helmet():
    with joint("Neck",(0,.457,.006),"Torso"):
        oval(0,-.013,0,.124,.056,.117,BLACK,22,10)
        ring(0,.01,0,.137,.129,.03,BLACK,.003,32)
        ring(0,.016,0,.143,.137,.011,TI,.0025,32)
        ring(0,.027,0,.137,.132,.013,JET,.002,32)
        ring(0,.033,0,.134,.131,.004,ORANGE,.001,32)
        # Outer crown ends at 1.75 m. Lower helmet shell meets the neck seal.
        oval(0,.157,.01,.136,.154,.149,PEARL,36,23)
        loft([(.032,.115,.12,0,.003),(.043,.12,.128,0,.005),(.055,.108,.118,0,.006),
              (.069,.104,.11,0,.009),(.112,.118,.126,0,.01)],BONE,30,.97)
        visor()
        panel([(.247,.108,.117,60,0,.01),(.255,.108,.118,59,0,.009),
               (.262,.107,.116,60,0,.008),(.271,.097,.108,55,0,.007),
               (.282,.083,.094,41,0,.007)], [JET,GUN,BONE,BONE],24)
        # Recessed cap seams and removable solar-filter track. The crown
        # can slide back into the shell without covering the side lamps.
        for s in (-1,1):
            track = [(s*.044,.276,.106),(s*.047,.291,.071),(s*.046,.301,.025),
                     (s*.047,.298,-.023),(s*.055,.28,-.056),(s*.078,.239,-.082)]
            hose(track,.0017,GUN,3,6)
            hose([(x+s*.004,y-.001,z) for x,y,z in track],.0012,TI,3,5)
            with at(pose((s*.085,.264,.063),ry=s*55,rx=-39)):
                block(0,0,.013,.043,.027,.02,GUN,.005,.002)
                strip(-.011,0,.011,0,.0135,.005,ORANGE)
                stud(-s*.015,.006,.013,.0022)
        # Chin piece and oxygen purge.
        with at(pose((0,.047,.127),rx=8)):
            plate([(-.063,.014),(-.045,-.012),(-.022,-.021),(.022,-.021),
                   (.045,-.012),(.063,.014),(.027,.024),(-.027,.024)],.016,.031,GUN,.003)
            block(0,.003,.019,.071,.029,.012,JET,.009,.0015)
            for i in range(5):
                x = (i-2)*.011
                strip(x-.004,-.003,x+.004,.01,.0193,.003,TI)
            for s in (-1,1):
                stud(s*.041,.007,.016,.003)
        # Conformal brow light, twin temple latches and a small sun-filter lock.
        with at(pose((0,.261,.119),rx=-31)):
            block(0,0,.017,.089,.033,.031,JET,.011,.003)
            block(0,.001,.02,.067,.021,.005,TI,.003,.0015)
            block(0,.001,.022,.061,.013,.004,CARBON,.002,.001)
            for i in range(-2,3):
                strip(i*.011,.012,i*.011+.004,.012,.02,.0015,TI)
            wear(0,.013,.0175,.073,TI,5)
            for s in (-1,1):
                strip(s*.006,.001,s*.025,.001,.0224,.005,CYAN)
                stud(s*.037,.001,.017,.0025)
        for s in (-1,1):
            # Layered acoustic transducer with a recessed keystone fastener.
            with at(pose((s*.128,.151,-.016),ry=s*90)):
                disc(0,0,.009,.077,.022,BLACK,24,.003)
                disc(0,0,.015,.069,.015,GUN,22,.002)
                disc(0,0,.027,.063,.016,BONE,20,.003)
                disc(0,0,.03,.044,.007,SLATE,16,.002)
                disc(0,0,.034,.036,.007,JET,16,.002)
                disc(0,0,.035,.021,.004,GUN,8,.001)
                for i in range(-5,6):
                    a=radians(i*14)
                    strip(.026*sin(a),.026*cos(a),.033*sin(a),.033*cos(a),.0345,.0018,
                          ORANGE if i==0 else TI)
                stud(0,0,.035,.008,TI)
                for j in range(5):
                    a=radians(72*j+18)
                    stud(.053*sin(a),.053*cos(a),.027,.003)
                block(-s*.045,-.036,.025,.045,.051,.035,ORANGE,.008,.002)
                strip(-s*.06,-.035,-s*.035,-.035,.0254,.004,BONE)
                for j in range(3):
                    x=-s*(.035+j*.011)
                    strip(x,-.048,x+s*.004,-.042,.0256,.0022,JET)
            with at(pose((s*.131,.213,.049),ry=s*65,rz=s*8)):
                block(0,0,.014,.038,.057,.024,GUN,.01,.002)
                block(0,.008,.016,.028,.029,.006,JET,.005,.0015)
                disc(0,.008,.019,.009,.005,CYAN,10,.001)
                strip(-.009,-.016,.009,-.016,.0145,.003,ORANGE)
            with at(pose((s*.094,.049,.081),ry=s*43)):
                block(0,0,.01,.063,.029,.026,GUN,.006,.002)
                for i in range(5):
                    x=(i-2)*.008
                    strip(x-.002,-.006,x+.002,.006,.0105,.003,BLACK)
            path = [(s*.142,.094,-.044),(s*.127,.072,-.084),
                    (s*.084,.054,-.121),(s*.055,.045,-.119)]
            hose(path,.008,GRIP)
            hose([(x,y+.012,z+.003) for x,y,z in path],.004,BRASS)
        # Back of the helmet is visible through an entire third-person walk.
        panel([(.06,.13,.132,59,0,.007),(.083,.136,.139,55,0,.009),
               (.133,.141,.15,53,0,.008),(.19,.139,.149,57,0,.008),
               (.227,.126,.137,51,0,.008),(.258,.106,.114,42,0,.009)],
              [GUN,BONE,BONE,BONE,TI],20,angle=180)
        with at(pose((0,.145,-.138),ry=180)):
            block(0,0,.011,.15,.074,.031,PEARL,.023,.003)
            block(0,.004,.014,.132,.052,.009,JET,.012,.002)
            label("P 07",0,.007,.0145,.014,INK,.93,.145)
            for s in (-1,1):
                strip(s*.041,.007,s*.055,.007,.0146,.005,CYAN)
                stud(s*.056,-.014,.014)
            block(0,-.047,.004,.112,.019,.026,GUN,.005,.0015)
            for i in range(7):
                x = (i-3)*.013
                strip(x-.002,-.053,x+.002,-.041,.0045,.005,BLACK)
            for j in range(2):
                block(0,.053+j*.014,.003-j*.006,.071-j*.014,.008,.03,ORANGE,.003)
            wear(0,.027,.0145,.106,GUN,7)
        for s in (-1,1):
            with at(pose((s*.082,.175,-.104),ry=s*142)):
                block(0,0,.017,.041,.087,.033,JET,.012,.003)
                block(0,.005,.019,.027,.061,.01,GUN,.006,.0015)
                for j in range(4):
                    y=-.015+j*.013
                    strip(-.007,y,.007,y,.0196,.004,CYAN if j==3 else TI)


def pelvis():
    with joint("Pelvis",(0,.904,0),"Pathfinder"):
        # A textile gusset between the two leg bearings.
        loft([(-.095,.071,.071,0,.002),(-.066,.136,.096,0,-.006),
              (-.033,.169,.116,0,-.013),(.015,.178,.124,0,-.011),
              (.056,.169,.108),(.098,.156,.095)],FLEX,24,.84,.081)
        ring(0,.045,-.004,.184,.131,.056,GRIP,.005,24,.84)
        ring(0,.069,-.004,.181,.127,.009,GUN,.0015,24,.85)
        ring(0,.022,-.004,.183,.127,.008,GUN,.0015,24,.85)
        block(0,.044,.133,.122,.057,.027,GUN,.012,.003)
        block(0,.044,.137,.076,.044,.012,JET,.006,.003)
        badge(0,.044,.1376,.028,ORANGE)
        for s in (-1,1):
            stud(s*.049,.043,.133)
            with at(pose((s*.139,.048,.083),ry=s*45)):
                block(0,0,.027,.093,.092,.055,GRIP,.012,.004)
                block(0,-.016,.031,.083,.051,.011,GREY,.009,.002)
                block(0,.021,.036,.091,.04,.019,WEB,.01,.004)
                block(0,.002,.037,.023,.042,.007,GRIP,.005,.002)
                strip(-.006,.002,.006,.002,.0376,.004,ORANGE)
            with at(pose((s*.166,.024,-.042),ry=s*106)):
                block(0,0,.029,.091,.081,.049,GUN,.014,.002)
                disc(0,0,.037,.029,.011,TI,12,.002)
                disc(0,0,.04,.022,.006,GUN,8,.0015)
                stud(0,0,.04,.008,TI)
        with at(pose((0,.039,-.124),ry=180)):
            block(0,0,.023,.22,.07,.036,SLATE,.012,.003)
            block(0,0,.027,.152,.042,.012,BLACK,.012,.002)
            for i in range(-4,5):
                strip(i*.014-.004,-.011,i*.014+.004,.011,.0274,.007,ORANGE)


def backpack():
    # Compact regenerative PLSS. Its centre channel is deliberately darker
    # than the tanks and helmet to keep the silhouette legible from a distance.
    with at(pose((0,.241,-.158),ry=180)):
        outline = [(-.174,-.144),(-.174,.159),(-.13,.221),(.13,.221),
                   (.174,.159),(.174,-.144),(.127,-.188),(-.127,-.188)]
        plate(outline,.037,.107,JET,.009)
        block(0,.006,.084,.269,.392,.074,GUN,.047,.01)
        block(0,.008,.103,.219,.414,.048,PEARL,.029,.006)
        block(0,-.011,.111,.197,.306,.025,JET,.022,.004)
        # Multiple sections keep the central heat sink recessed.
        block(0,-.052,.114,.166,.133,.008,GUN,.012,.002)
        for i in range(7):
            y = -.103+i*.017
            block(0,y,.12,.143,.01,.011,SLATE,.003,.0015)
            strip(-.062,y+.002,.062,y+.002,.12035,.0016,TI)
        block(0,.083,.118,.165,.078,.017,SLATE,.016,.003)
        block(0,.083,.121,.149,.063,.008,JET,.013,.002)
        badge(0,.082,.1215,.04,BONE)
        for s in (-1,1):
            strip(s*.046,.082,s*.063,.082,.1217,.0056,CYAN)
            strip(s*.046,.071,s*.057,.071,.1217,.0025,ORANGE)
        block(0,.172,.12,.208,.058,.031,BONE,.011,.002)
        label("PATHFINDER",0,.173,.1207,.015,JET,.88,.18)
        strip(-.075,.155,.075,.155,.1206,.003,ORANGE)
        wear(0,.194,.1205,.184,SLATE,7)
        block(0,-.152,.129,.229,.058,.044,ORANGE,.017,.004)
        block(0,-.152,.135,.178,.032,.01,JET,.007,.002)
        label("EVA  /  07",0,-.152,.1356,.0127,BONE,1,.15)
        for s in (-1,1):
            # Recessed main loop and independent emergency oxygen cylinder.
            x = s*.148
            tank = [(-.157,.034,.037),(-.145,.044,.048),(-.132,.047,.052),
                    (.128,.047,.052),(.146,.041,.046),(.16,.021,.024)]
            with at(pose((x,.001,.056))):
                loft(tank,BONE,18,.97)
                for y in (-.118,.095):
                    ring(0,y,0,.052,.056,.033,JET,.003,18)
                    ring(0,y,0,.053,.057,.016,TI,.002,18)
                ring(0,.056,0,.048,.053,.031,ORANGE,.002,18)
                ring(0,.027,0,.048,.053,.008,RED,.001,18)
                ring(0,.164,0,.021,.023,.017,GUN,.002,12)
                ring(0,.179,0,.014,.016,.017,BRASS,.002,12)
                block(0,-.042,.054,.03,.096,.008,GUN,.007,.0015)
                for j in range(5):
                    y=-.074+j*.015
                    strip(-.008,y,.008,y,.0544,.005,CYAN if j<3 else BLACK)
                # Split keeper rings, pressure test decals and tank IDs.
                with at(pose((0,.055,.053),rz=0)):
                    block(0,0,.003,.054,.023,.008,ORANGE,.003,.001)
                    label("A1" if s<0 else "A2",0,0,.0036,.012,JET,1,.168)
                for y in (-.118,.095):
                    block(0,y,.059,.042,.026,.008,GUN,.005,.0015)
                    stud(-.011,y,.059,.0034,TI)
                    stud(.011,y,.059,.0034,TI)
                hose([(0,.186,0),(-s*.017,.214,.007),(-s*.051,.221,.01),
                      (-s*.081,.212,.025),(-s*.099,.19,.031)],.008,GRIP,3,7)
                hose([(0,-.156,0),(s*.003,-.197,.002),(-s*.024,-.216,.024),
                      (-s*.065,-.201,.035),(-s*.072,-.167,.04)],.009,GRIP,3,7)
            # Shoulder and hip cold-gas ports with flared, recessed nozzles.
            for y in (-.122,.132):
                with at(pose((s*.191,y,.014),ry=s*66)):
                    block(0,0,.023,.082,.082,.047,CARBON,.016,.003)
                    disc(0,0,.034,.031,.019,SLATE,12,.002)
                    disc(0,0,.036,.022,.006,JET,12,.001)
                    disc(0,0,.037,.013,.003,BLACK,10,.001)
            for y in (-.136,.129):
                stud(s*.082,y,.112,.004,TI)
            stud(s*.089,.172,.12)
            # Grab rails stay clear of both the suit bearings and heat sink.
            hose([(s*.083,-.193,.061),(s*.095,-.185,.127),(s*.064,-.186,.151),
                  (s*.022,-.183,.154),(s*.018,-.179,.122)],.007,GUN,2,7)
        # A flexible antenna on the pack, with a ceramic strain-relief base.
        block(.128,.201,.015,.048,.099,.063,JET,.012,.003)
        for s in (-1,1):
            for j in range(4):
                y = -.092+j*.029
                strip(s*.077,y,s*.077,y+.009,.1147,.003,TI)
            for y in (-.153,.171):
                wear(s*.056,y+.018,.1294 if y<0 else .1204,.054,TI,5)
            hose([(s*.109,.151,.093),(s*.119,.135,.108),(s*.115,.071,.122),
                  (s*.106,.013,.127),(s*.113,-.08,.121),(s*.102,-.124,.111)],
                 .0045,GRIP,3,7)
            for y in (.072,-.075):
                block(s*.113,y,.128,.021,.019,.035,GUN,.005,.001)
                stud(s*.113,y,.128,.003,TI)
        bar((.128,.223,-.016),(.14,.357,-.016),.006,GUN,8)
        bar((.139,.344,-.016),(.142,.376,-.016),.008,ORANGE,8)
        bar((.127,.211,-.016),(.131,.263,-.016),.013,SLATE,8)
        strip(.117,.228,.139,.228,.0156,.004,CYAN)


def torso():
    with joint("Torso",(0,.078,0),"Pelvis"):
        # Soft pressure core flares from an articulated waist into the clavicles.
        core = [(-.032,.14,.097),(-.018,.158,.112),(.003,.166,.117),
                (.026,.168,.117),(.054,.163,.114),(.095,.157,.102),
                (.143,.169,.119),(.18,.184,.127),(.211,.195,.129),
                (.252,.207,.136),(.289,.208,.135),(.334,.207,.128),
                (.359,.188,.113),(.392,.133,.096),(.414,.103,.083)]
        loft(core,PAD,24,.86,.075)
        # Flexible horizontal webbing at the waist.
        for j in range(4):
            y=.018+j*.031
            ring(0,y,0,.177-.004*sin(j),.127-.004*sin(j),.018,
                 FLEX if j!=2 else GRIP,.003,24,.84)
        # Chest shell with integrated storm collar and raised pressure piping.
        wrap = [(.116,.17,.117),(.139,.177,.125),(.194,.196,.135),
                (.263,.211,.144),(.315,.204,.139),(.355,.19,.127),
                (.387,.17,.114),(.405,.13,.102)]
        loft(wrap,[JET,SLATE,PEARL,PEARL,PEARL,BONE,BONE],24,.81)
        panel([(.237,.211,.148,84),(.259,.215,.15,85),(.309,.217,.151,85),
               (.334,.21,.145,79),(.363,.196,.135,70),(.378,.183,.122,57)],
              [GUN,BONE,BONE,ORANGE,ORANGE],24,power=.82)
        loft([(.38,.141,.129),(.393,.154,.143),(.405,.161,.148),
              (.42,.151,.142),(.433,.14,.132),(.44,.135,.126)],
             [JET,GUN,BONE,BONE,SLATE],28)
        ring(0,.432,.002,.148,.142,.014,JET,.002,32)
        ring(0,.426,.002,.149,.143,.005,TI,.001,32)
        ring(0,.441,.003,.141,.137,.006,TI,.001,32)
        # Cross-chest retention straps follow the sternum shape.
        for s in (-1,1):
            panel([(.164,.198,.142,7),(.235,.216,.155,6.8),(.293,.221,.157,7),
                   (.351,.206,.149,6.5),(.389,.181,.124,7)],GRIP,5,.82,s*43,.004)
            panel([(.172,.201,.145,4.6),(.234,.22,.157,4.1),(.291,.224,.16,4.9),
                   (.356,.208,.151,4.3),(.389,.183,.125,4.1)],GREY,4,.82,s*43,.002)
            with at(pose((s*.146,.312,.127),ry=s*32,rz=-s*9)):
                block(0,0,.013,.061,.058,.028,GUN,.009,.002)
                block(0,0,.016,.045,.039,.008,JET,.005,.0015)
                strip(-.015,.002,.015,.002,.0165,.004,ORANGE)
                wear(0,.024,.0134,.048,TI,4)
                stud(s*.019,-.016,.016)
            with at(pose((s*.119,.182,.119),ry=s*25)):
                block(0,0,.021,.088,.076,.039,JET,.016,.003)
                disc(0,0,.029,.033,.014,TI,12,.002)
                disc(0,0,.035,.026,.008,CARBON,12,.001)
                disc(0,0,.04,.019,.009,ORANGE if s<0 else BRASS,10,.002)
                stud(0,.023,.035,.003)
            # Lower oxygen and coolant return lines terminate above the belt.
            chain = [(s*.137,.182,.155),(s*.157,.155,.167),(s*.173,.095,.138),
                     (s*.182,.07,.059),(s*.174,.082,-.048),(s*.153,.136,-.144)]
            hose(chain,.012,GRIP,4,8)
            for j in (0,3):
                a,b = Vector(chain[j]), Vector(chain[j+1])
                bar(a.lerp(b,.08),a.lerp(b,.59),.0165,TI,10)
                bar(a.lerp(b,.31),a.lerp(b,.42),.0167,BRASS,10)
            hose([(x-s*.015,y-.006,z+.008) for x,y,z in chain],.0045,BRASS,3,6)
        # Sloped chest telemetry module and low-profile emergency valve.
        with at(pose((0,.266,.143),rx=-9)):
            block(0,0,.034,.209,.132,.064,JET,.023,.006)
            block(0,.002,.04,.19,.112,.018,SLATE,.017,.003)
            block(0,.005,.044,.165,.084,.009,CARBON,.011,.002)
            badge(-.048,.013,.0445,.038,INK)
            label("O2",.038,.023,.0446,.011,INK,1,.15)
            for j in range(5):
                x=.009+j*.014
                strip(x,-.007,x,.009,.0446,.007,CYAN if j!=4 else GUN)
            strip(-.067,-.023,.063,-.023,.0447,.003,ORANGE)
            for s in (-1,1):
                stud(s*.081,-.033,.04)
                stud(s*.081,.037,.04)
            for i in range(5):
                x=(i-2)*.027
                block(x,-.049,.045,.019,.012,.006,ORANGE if i==0 else GUN,.002,.001)
            wear(0,.052,.0406,.143,TI)
            for s in (-1,1):
                wear(.069*s,-.033,.0445,.029,GUN,4)
        # Needle valves are protected by a slotted collar retaining plate.
        for s in (-1,1):
            with at(pose((s*.085,.407,.106),ry=s*32,rx=-18)):
                block(0,0,.021,.063,.034,.03,GUN,.006,.002)
                block(0,0,.023,.039,.022,.008,JET,.004,.0015)
                strip(-.014,0,.014,0,.0236,.004,TI)
                stud(-s*.024,0,.021,.003)
        with at(pose((0,.363,.129),rx=-19)):
            block(0,0,.023,.103,.034,.037,ORANGE,.006,.003)
            label("VANGUARD",0,0,.0236,.009,JET,.98,.18)
        with at(pose((0,.145,.143),rx=9)):
            block(0,0,.027,.107,.079,.053,GUN,.013,.003)
            disc(0,0,.033,.031,.009,BLACK,12,.002)
            disc(0,0,.036,.022,.007,ORANGE,10,.002)
            strip(-.012,0,.012,0,.0365,.006,BONE)
        backpack()


def gloves(side, s):
    with joint(side+"Wrist",(s*.012,-.232,.043),side+"Elbow"):
        # The thumb mound and hard palm plate follow the thenar arc. The
        # outboard wrist bearing carries the wrist-computer locking stud.
        oval(0,0,0,.041,.039,.045,GRIP,14,9)
        loft([(-.097,.021,.039,-s*.005,.003),(-.088,.03,.048,-s*.003,.004),
              (-.073,.033,.05,0,.005),(-.055,.031,.047,0,.004),
              (-.027,.029,.041,0,.002),(-.013,.032,.039),(.007,.033,.039)],
             [GRIP,GRIP,PAD,FLEX,GRIP,GRIP],14,.79,.049)
        oval(-s*.018,-.044,.027,.02,.031,.026,GRIP,10,7)
        ring(0,-.013,0,.045,.049,.022,JET,.002,16)
        ring(0,-.017,0,.046,.05,.009,ORANGE,.0015,16)
        with at(pose((s*.024,-.058,.002),ry=s*90,rz=-s*4)):
            block(0,0,.012,.074,.054,.018,GUN,.011,.002)
            block(0,.001,.014,.063,.037,.006,PEARL,.009,.002)
            badge(0,.001,.0144,.024,JET)
            for i in range(4):
                x = (i-1.5)*.021
                block(x,-.027,.012,.016,.018,.022,GUN,.004,.0015)
                strip(x-.004,-.027,x+.004,-.027,.0126,.002,TI)
            wear(0,.014,.0144,.055,TI,5)
        with at(pose((-s*.027,-.062,.003),ry=-s*90)):
            block(0,0,.007,.063,.045,.012,BLACK,.012,.002)
            for i in range(4):
                y = -.013+.009*i
                strip(-.017,y,.017,y+.003,.0075,.002,PAD)
            for s1 in (-1,1):
                strip(s1*.021,-.013,s1*.021,.012,.0076,.002,FLEX)
    # Independent metacarpal hinges. Each articulated finger is modelled in
    # a relaxed curl, with a continuous glove over all three phalanges.
    for i,(name,z,y,length,r) in enumerate((
        ("Index",.037,-.083,.084,.013),("Middle",.013,-.086,.092,.0132),
        ("Ring",-.011,-.085,.087,.0125),("Little",-.033,-.079,.071,.0116))):
        with joint(side+name,(-s*.002,y,z),side+"Wrist"):
            curl = .031+.0038*i
            rows = []
            for t,scale in ((1.021,.17),(1.,.49),(.947,.82),(.87,.97),(.72,.93),(.68,.87),
                           (.61,.97),(.48,.97),(.44,.9),(.36,1.),(.17,1.04),(.05,1.06),(-.06,.76)):
                x = -s*curl*max(0.,t)**1.85
                drift = .003*t*(1.5-i)
                rows.append((-length*(t-.101*t*t*t),r*scale,r*.92*scale,x,drift))
            paints = [BLACK,BLACK,GRIP,GRIP,BLACK,BLACK,PAD,BLACK,GRIP,FLEX,PAD,PAD]
            loft(rows,paints,10,.88)
            def phalanx(t, sign):
                # Align to this finger's own centreline and bend tangent.
                centre = Vector((-s*curl*t**1.85,-length*(t-.101*t**3),.003*t*(1.5-i)))
                up = Vector((1.85*s*curl*t**.85,length*(1-.303*t*t),-.003*(1.5-i))).normalized()
                right = up.cross(X*sign).normalized()
                front = right.cross(up)
                return Matrix.Translation(centre+r*.68*front) @ axes(right,up,front)
            with at(phalanx(.58,-s)):
                block(0,0,.004,.014,.022,.011,BLACK,.005,.002)
                for j in range(3):
                    strip(-.004,-.005+.005*j,.004,-.005+.005*j,.0045,.0017,PAD)
            with at(phalanx(.214,s)):
                block(0,0,.006,.015,.022,.009,FLAX,.004,.001)
                strip(-.005,.004,.005,.004,.0065,.002,GREY)
            with at(phalanx(.55,s)):
                block(0,0,.005,.013,.013,.009,PAD,.003,.001)
                strip(-.004,0,.004,0,.0054,.002,WEB)
    with joint(side+"Thumb",(-s*.019,-.034,.029),side+"Wrist"):
        path = [(-s*.006,-.003,.009),(-s*.014,-.012,.025),(-s*.025,-.028,.037),
                (-s*.033,-.041,.039),(-s*.035,-.054,.035)]
        hose(path,.015,FLEX,3,10)
        oval(-s*.035,-.053,.035,.015,.017,.015,GRIP,10,6)
        with at(aim(path[1],path[2])):
            disc(0,0,.019,.016,.015,PAD,10,.0015)
        with at(aim(path[2],path[3])):
            disc(0,0,.01,.0158,.006,BLACK,10,.001)


def arms(side, s):
    with joint(side+"Arm",(s*.226,.357,0),"Torso"):
        # Upper arm axis diverges from the body for a neutral, unloaded stance.
        oval(s*.009,-.007,0,.086,.093,.092,GRIP,16,10)
        sleeve = [(-.299,.056,.06,s*.052,-.032),(-.283,.06,.062,s*.052,-.031),
                  (-.26,.064,.068,s*.05,-.029),(-.243,.059,.067,s*.049,-.028),
                  (-.226,.07,.07,s*.047,-.027),(-.214,.065,.071,s*.044,-.026),
                  (-.19,.071,.076,s*.039,-.021),(-.17,.064,.069,s*.036,-.018),
                  (-.148,.071,.08,s*.032,-.015),(-.123,.067,.077,s*.029,-.011),
                  (-.092,.073,.081,s*.023,-.01),(-.056,.077,.087,s*.018,-.003),
                  (-.009,.081,.09,s*.012,0)]
        loft(sleeve,CLOTH,18,.96,.104,phase=1.6*s)
        # Overlapping shoulder cap and a matte under-lip at the armhole.
        cap = [(-.103,.074,.087,s*.029,-.009),(-.092,.084,.095,s*.024,-.007),
               (-.075,.086,.097,s*.022,-.005),(-.039,.091,.102,s*.018,0),
               (.009,.092,.099,s*.011,0),(.05,.084,.091,s*.005,0),
               (.073,.068,.074),(.087,.047,.052),(.092,.025,.025)]
        loft(cap,[JET,GUN,BONE,BONE,BONE,PEARL,PEARL,PEARL],20,.85)
        panel([(-.062,.091,.106,67,s*.023,-.003),(-.045,.093,.106,81,s*.019,0),
               (-.021,.096,.107,82,s*.016,0),(.017,.097,.104,84,s*.01,0),
               (.047,.091,.098,76,s*.004,0),(.064,.079,.087,63,s*.002,0)],
              [GUN,ORANGE,ORANGE,ORANGE,ORANGE] if s>0 else [GUN,BONE,BONE,GUN,ORANGE],
              16,.86,s*85)
        with at(pose((s*.108,-.009,0),ry=s*90,rz=s*8)):
            block(0,0,.008,.103,.071,.023,JET,.017,.003)
            block(0,0,.011,.088,.058,.008,GUN,.012,.002)
            if s>0:
                badge(0,.001,.0115,.043,BONE)
            else:
                label("07",0,.001,.0115,.028,BONE,1,.15)
            for u in (-1,1):
                stud(.042*u,.001,.011)
            wear(0,-.029,.0085,.079,TI,6)
        for t in (-1,1):
            # Two oblique seams flank the removable mission badge.
            panel([(-.058,.092,.109,1.8,s*.023,-.003),(-.035,.097,.111,1.9,s*.017,0),
                   (.018,.099,.107,1.9,s*.01,0),(.049,.093,.1,1.7,s*.004,0)],
                  GUN,3,.86,s*85+t*44,.0015)
        with at(pose((s*.063,-.021,.096),ry=s*27,rz=-s*13)):
            block(0,0,.01,.05,.041,.027,CARBON,.009,.002)
            for j in range(3):
                x = -.012+j*.012
                strip(x-.004,-.01,x+.004,.01,.0106,.004,ORANGE if not j else TI)
            wear(0,.016,.0104,.029,TI,4)
        ring(s*.036,-.164,-.017,.077,.085,.022,GRIP,.003,16)
        ring(s*.036,-.164,-.017,.078,.086,.01,ORANGE if s<0 else TI,.001,16)
        # Pocket on the left arm, pressure relief ports on the other.
        with at(pose((s*.103,-.147,-.008),ry=s*81,rz=s*7)):
            if s>0:
                block(0,0,.023,.084,.086,.035,PAD,.017,.004)
                block(0,-.013,.029,.076,.049,.013,GREY,.009,.003)
                block(0,.019,.034,.084,.033,.015,WEB,.01,.003)
                block(0,.004,.038,.019,.039,.007,GRIP,.005,.002)
                strip(-.005,.006,.005,.006,.0384,.004,FIRE)
            else:
                block(0,0,.014,.079,.068,.028,GUN,.015,.003)
                for i in range(4):
                    y=-.017+i*.011
                    strip(-.023,y,.023,y,.0145,.006,BLACK)
                wear(0,.028,.0144,.053,TI)
        # Pressure-garment seams wrap into the elbow bearing.
        hose([(s*.067,-.095,.071),(s*.08,-.125,.049),(s*.081,-.189,.041),
              (s*.079,-.226,.035),(s*.08,-.247,.018)],.0024,FLAX,2,5)
        for j in range(3):
            ring(s*.052,-.249-j*.015,-.029,.071-j*.001,.077-j*.001,.012,
                 GRIP if j!=1 else PAD,.002,14)
    with joint(side+"Elbow",(s*.052,-.289,-.032),side+"Arm"):
        oval(0,0,0,.062,.064,.066,GRIP,16,10)
        panel([(-.071,.058,.057,38,s*.005,.011),(-.053,.067,.068,55,s*.004,.007),
               (-.016,.069,.075,62),(.017,.064,.067,58),(.032,.056,.059,37)],
              [GUN,SLATE,GUN,SLATE],12,.93,180)
        with at(pose((s*.057,0,0),ry=s*90)):
            disc(0,0,.011,.04,.019,GUN,14,.002)
            disc(0,0,.014,.029,.006,TI,12,.001)
            disc(0,0,.017,.018,.007,JET,10,.0015)
            stud(0,0,.017,.006,SLATE)
            for i in range(6):
                a = radians(i*60+17)
                stud(.024*sin(a),.024*cos(a),.014,.0024,GUN)
        forearm = [(-.229,.042,.043,s*.012,.043),(-.208,.047,.049,s*.012,.039),
                   (-.191,.046,.048,s*.011,.036),(-.171,.053,.052,s*.01,.031),
                   (-.151,.048,.052,s*.008,.028),(-.134,.057,.058,s*.008,.025),
                   (-.103,.059,.062,s*.007,.017),(-.083,.063,.067,s*.006,.014),
                   (-.063,.06,.062,s*.005,.012),(-.047,.062,.066,s*.004,.01),
                   (-.033,.055,.057,s*.002,.007),(-.011,.052,.056)]
        loft(forearm,CLOTH,18,.96,.085,phase=2.3*s)
        panel([(-.188,.056,.057,62,s*.011,.033),(-.171,.059,.059,72,s*.01,.03),
               (-.124,.068,.067,81,s*.008,.022),(-.086,.07,.071,82,s*.005,.015),
               (-.064,.067,.071,73,s*.004,.012),(-.049,.067,.069,59,s*.004,.01)],
              [GUN,BONE,BONE,ORANGE,SLATE],16,.94,s*72)
        for j in range(3):
            ring(s*.012,-.187-j*.015,.035+j*.003,.057-j*.001,.059-j*.001,.015,
                 (JET,ORANGE,TI)[j],.0025,16)
        with at(pose((s*.066,-.12,.034),ry=s*73,rz=s*7)):
            if s>0:
                block(0,0,.022,.087,.111,.032,CARBON,.012,.003)
                block(0,.003,.026,.072,.089,.009,GUN,.008,.002)
                block(0,.009,.028,.06,.062,.009,JET,.005,.0015)
                for j in range(5):
                    y = .029-j*.01
                    strip(-.022,y,.022-j*.005,y,.0286,.004,CYAN if j<3 else SLATE)
                for j in (-1,0,1):
                    block(j*.018,-.034,.029,.013,.012,.007,ORANGE if not j else TI,.002,.001)
            else:
                block(0,0,.008,.076,.087,.018,GUN,.012,.002)
                block(0,.003,.01,.061,.071,.01,PEARL,.009,.002)
                badge(0,.005,.0105,.032,GUN)
                strip(-.02,-.018,.02,-.018,.0106,.004,ORANGE)
    gloves(side, s)


def boot(side, s):
    with joint(side+"Ankle",(s*.009,-.385,-.027),side+"Knee"):
        # Forefoot, arch relief and deeper heel with genuine flat contact
        # patches at y=0 after the ankle transform.
        oval(0,.01,0,.057,.063,.071,GRIP,14,9)
        with at(pose((0,0,0),ry=s*6)):
            welt = [(-.096,.071,.139,0,.052),(-.088,.076,.146,0,.053),
                    (-.076,.077,.148,0,.054),(-.068,.073,.146,0,.054),
                    (-.06,.071,.142,0,.055)]
            loft(welt,[BLACK,FLEX,GRIP,GUN],20,.55)
            with at(pose((0,-.093,0),rx=90)):
                for j in range(8):
                    y=-.061+.033*j
                    w=(.095,.128,.126,.112,.129,.135,.129,.104)[j]
                    for sign in (-1,1):
                        block(sign*.245*w,y,.014,.456*w,.024,.016,BLACK,.005,.002)
            boot_rows = [(-.065,.071,.146,0,.053),(-.049,.073,.144,0,.053),
                         (-.033,.072,.135,0,.05),(-.021,.069,.118,0,.034),
                         (-.006,.068,.099,0,.017),(.016,.064,.082,0,.004),
                         (.044,.062,.073),(.069,.06,.073)]
            loft(boot_rows,[GRIP,FLEX,GREY,GREY,FLEX,GUN,GUN],18,.62)
            # Moulded sole guard and replaceable toe plate.
            panel([(-.066,.077,.15,72,0,.052),(-.05,.076,.149,69,0,.054),
                   (-.033,.074,.143,65,0,.049),(-.028,.071,.134,53,0,.043)],
                  [GUN,TI,SLATE],12,.62)
            for i in range(3):
                with at(pose((0,-.014+.014*i,.124-.032*i),rx=-63)):
                    block(0,0,.01,.101,.023,.02,JET,.006,.003)
                    strip(-.036,0,.036,0,.0105,.004,TI if i!=1 else ORANGE)
            panel([(-.073,.078,.143,61,0,.048),(-.047,.076,.142,69,0,.045),
                   (-.026,.073,.124,63,0,.029),(.008,.066,.094,57,0,.006)],
                  [JET,SLATE,BONE],12,.7,180)
            with at(pose((s*.063,-.015,.01),ry=s*90)):
                block(0,0,.013,.121,.049,.024,GRIP,.012,.003)
                block(0,.002,.017,.089,.032,.011,GUN,.005,.002)
                strip(-.03,.001,.024,.001,.0175,.009,ORANGE)
        ring(0,.031,.003,.073,.088,.021,JET,.003,18)
        ring(0,.044,.003,.074,.087,.014,TI,.002,18)
        ring(0,.053,.003,.073,.086,.009,ORANGE,.002,18)
        with at(pose((0,.032,.088))):
            block(0,0,.007,.067,.039,.019,JET,.009,.002)
            for u in (-1,1):
                stud(u*.019,0,.007,.005,TI)
            strip(-.009,0,.009,0,.0075,.005,ORANGE)
        with at(pose((0,-.035,-.092),ry=180,rx=-7)):
            block(0,0,.008,.083,.045,.023,GUN,.01,.002)
            strip(-.026,.006,.026,.006,.0085,.006,BONE)
            strip(-.021,-.006,.021,-.006,.0085,.003,ORANGE)
            wear(0,-.014,.0086,.074,TI)
        with at(pose((0,-.045,.2),rx=-15)):
            block(0,0,.006,.085,.025,.023,GUN,.007,.0015)
            wear(0,.008,.0063,.071,TI,8)
            strip(-.018,0,.018,0,.0065,.004,TI)


def legs(side, s):
    with joint(side+"Leg",(s*.098,0,0),"Pelvis"):
        oval(0,-.023,0,.091,.092,.107,FLEX,16,10)
        thigh = [(-.403,.064,.071,s*.01,.018),(-.376,.073,.081,s*.01,.018),
                 (-.359,.07,.078,s*.01,.018),(-.343,.08,.086,s*.009,.019),
                 (-.318,.074,.081,s*.008,.017),(-.298,.082,.087,s*.007,.017),
                 (-.267,.079,.089,s*.007,.017),(-.227,.082,.098,s*.007,.014),
                 (-.191,.086,.102,s*.006,.011),(-.171,.082,.101,s*.005,.009),
                 (-.139,.091,.114,s*.004,.004),(-.102,.089,.111,s*.003,.001),
                 (-.081,.094,.114,s*.002,-.004),(-.042,.09,.11,0,-.008),(-.008,.083,.102)]
        loft(thigh,[FLEX,PAD,PAD,FLAX,CLOTH,CLOTH,CLOTH,CLOTH,CLOTH,CLOTH,
                    CLOTH,FLAX,GREY,PAD],20,.91,.086,phase=.83*s)
        # Oblique restraint over the load-bearing quadriceps.
        with at(pose((s*.004,-.096,0),rz=-s*9)):
            ring(0,0,0,.1,.125,.034,GRIP,.003,18,.91)
            ring(0,-.003,0,.101,.126,.019,GREY,.002,18,.91)
        ring(s*.008,-.287,.016,.088,.097,.029,JET,.002,18)
        ring(s*.008,-.287,.016,.089,.098,.013,ORANGE if s>0 else TI,.001,18)
        for t in (64,120):
            a = radians(t)
            path = [(x+s*(rx+.001)*sin(a),y,z+(rz+.001)*cos(a))
                    for y,rx,rz,x,z in thigh[3:12]]
            hose(path,.0024,FLAX,2,5)
        panel([(-.269,.086,.095,31,s*.007,.017),(-.239,.091,.107,44,s*.007,.014),
               (-.188,.093,.11,44,s*.006,.011),(-.15,.095,.118,31,s*.006,.003)],
              [FLAX,CLOTH,CLOTH],10,.92)
        # Double-stitched reinforcement on the inside of the front panel.
        for angle in (-s*27,-s*30):
            panel([(-.263,.089,.099,1.1,s*.007,.017),(-.239,.093,.109,1.1,s*.007,.014),
                   (-.188,.095,.112,1.1,s*.006,.011),(-.154,.096,.119,1.1,s*.006,.004)],
                  FLAX,3,.92,angle,.003)
        # A textile cargo pouch and a sealed emergency locator.
        with at(pose((s*.063,-.203,.079),ry=s*45,rz=-s*6)):
            block(0,0,.028,.123,.161,.059,GRIP,.02,.005)
            if s>0:
                block(0,-.014,.038,.113,.121,.021,GREY,.014,.004)
                for i in range(3):
                    y = -.053+.024*i
                    block(0,y,.041,.086,.017,.008,PAD,.004,.002)
                block(0,.044,.047,.118,.063,.041,WEB,.012,.004)
                block(0,.02,.052,.033,.062,.013,GRIP,.005,.002)
                strip(-.01,.021,.01,.021,.0526,.006,ORANGE)
                wear(0,.069,.0475,.086,FLAX)
            else:
                block(0,0,.035,.114,.145,.025,GUN,.017,.003)
                block(0,.007,.041,.103,.119,.012,PEARL,.012,.002)
                block(0,.037,.048,.083,.037,.017,ORANGE,.007,.0015)
                label("LOC",0,.037,.0486,.012,BLACK,1,.16)
                for i in range(3):
                    y=-.03+.013*i
                    strip(-.03,y,.03,y,.0415,.007,JET)
                stud(-.042,.002,.041)
                stud(.042,.002,.041)
        for j in range(3):
            ring(s*.01,-.35-j*.015,.018,.082-j*.001,.089-j*.001,.012,
                 GRIP if j!=1 else PAD,.002,16)
    with joint(side+"Knee",(s*.01,-.412,.018),side+"Leg"):
        oval(0,0,0,.073,.076,.082,GRIP,18,11)
        # Kneecap follows the shin, leaving the sleeve free at full flexion.
        cap = [(-.087,.077,.086,29),(-.072,.081,.099,49),
               (-.023,.087,.107,69),(.026,.082,.105,62),(.055,.078,.095,43),
               (.065,.074,.087,29)]
        panel(cap,[JET,SLATE,BONE,PEARL,TI],14,.79,0,.012)
        panel([(-.048,.084,.106,26),(-.037,.088,.111,35),
               (-.005,.09,.113,44),(.028,.086,.109,39),(.041,.084,.108,23)],
              [JET,GUN,GUN,SLATE],12,.82,0,.007)
        with at(pose((0,-.008,.111),rx=-2)):
            block(0,0,.004,.073,.043,.012,CARBON,.011,.002)
            strip(-.022,-.009,.022,-.009,.0044,.003,ORANGE)
            for j in range(-2,3):
                x = j*.009
                strip(x-.002,.002,x+.002,.011,.0046,.003,SLATE)
            wear(0,.017,.0044,.053,TI,8)
        with at(pose((s*.066,-.002,0),ry=s*90)):
            disc(0,0,.014,.049,.026,GUN,16,.003)
            disc(0,0,.019,.033,.008,TI,14,.002)
            disc(0,0,.023,.023,.007,JET,10,.002)
            stud(0,0,.023,.008,SLATE)
        # Taper the calf muscle into the ankle. Recess at the Achilles.
        calf = [(-.39,.047,.055,s*.009,-.027),(-.355,.053,.066,s*.009,-.027),
                (-.336,.054,.062,s*.009,-.028),(-.312,.062,.069,s*.009,-.026),
                (-.288,.057,.065,s*.009,-.026),(-.263,.062,.073,s*.008,-.024),
                (-.229,.063,.078,s*.007,-.023),(-.191,.071,.085,s*.006,-.022),
                (-.164,.075,.091,s*.005,-.021),(-.123,.074,.089,s*.004,-.013),
                (-.103,.069,.081,s*.003,-.009),(-.08,.07,.08,s*.002,-.005),
                (-.059,.063,.069,0,-.002),(-.031,.066,.071,0,0)]
        loft(calf,[GRIP,FLEX,FLEX,PAD,PAD,GREY,CLOTH,CLOTH,CLOTH,CLOTH,FLAX,FLEX,GRIP],
             18,.96,.092,phase=2.1*s)
        panel([(-.313,.064,.077,42,s*.009,-.024),(-.293,.068,.079,61,s*.009,-.023),
               (-.227,.073,.089,72,s*.006,-.024),(-.15,.08,.095,67,s*.004,-.014),
               (-.107,.078,.09,61,s*.002,-.005),(-.089,.074,.087,43,s*.002,-.003)],
              [GUN,BONE,BONE,PEARL,GUN],16,.93,0,.009)
        panel([(-.28,.071,.081,8,s*.008,-.022),(-.22,.076,.093,11,s*.007,-.024),
               (-.13,.084,.098,13,s*.004,-.012),(-.11,.082,.093,10,s*.003,-.005)],
              [GUN,TI,ORANGE],6,.93,s*29,.003)
        for t in (-1,1):
            panel([(-.272,.07,.079,2.1,s*.008,-.022),(-.22,.075,.092,2,s*.007,-.024),
                   (-.137,.083,.096,2,s*.004,-.012)],TI,3,.94,t*49,.001)
        ring(s*.007,-.226,-.023,.079,.099,.024,GUN,.002,18)
        ring(s*.007,-.226,-.023,.080,.1,.01,ORANGE if s<0 else TI,.001,18)
        ring(s*.009,-.309,-.026,.075,.085,.018,GRIP,.002,16)
        with at(pose((s*.077,-.226,-.023),ry=s*92)):
            block(0,0,.013,.076,.045,.02,JET,.008,.002)
            strip(-.024,.001,.024,.001,.0135,.009,TI)
        with at(pose((s*.005,-.169,.078),rx=-14)):
            block(0,0,.007,.063,.071,.024,PEARL,.012,.002)
            block(0,.008,.009,.043,.039,.005,GUN,.006,.0015)
            for j in range(3):
                strip(-.012,-.002+j*.009,.012,-.002+j*.009,.0094,.004,BLACK)
            wear(0,-.025,.0074,.048,GUN)
            stud(-.021,-.023,.007)
            stud(.021,-.023,.007)
        # Rear calf shield and sewn-in reflective bands.
        panel([(-.293,.068,.084,29,s*.009,-.023),(-.261,.072,.089,34,s*.008,-.022),
               (-.226,.074,.091,42,s*.007,-.021),(-.167,.081,.099,38,s*.005,-.019),
               (-.11,.079,.094,34,s*.004,-.012),(-.09,.075,.09,27,s*.002,-.008)],
              [GUN,GREY,GREY,WEB,FLAX],12,.91,180,.004)
        with at(pose((s*.006,-.165,-.117),ry=180)):
            block(0,0,.004,.042,.058,.021,GRIP,.008,.002)
            for j in range(4):
                strip(-.012,-.015+.01*j,.012,-.015+.01*j,.0044,.004,
                      FIRE if j==3 else WEB)
    boot(side, s)



def textile_normals():
    """Author two seamless, small tangent maps entirely in Blender.
    The weave uses crossing warp and weft under a reinforced ripstop grid.
    The shell is fine-grained paint disturbed by scattered hairline abrasions.
    """
    import numpy as np

    n = 256
    y,x = np.mgrid[0:n,0:n]
    randoms = np.random.default_rng(152)
    u,v = tau*x/n, tau*y/n
    rib_x, rib_y = np.cos(16*u), np.cos(16*v)
    interleave = np.sin(32*u)*np.cos(32*v)
    weave = ((.24+.085*interleave)*np.cos(64*u) + (.24-.085*interleave)*np.cos(64*v)
             + .29*np.maximum(rib_x,.0)**4 + .29*np.maximum(rib_y,.0)**4)
    weave += randoms.normal(0,.039,(n,n))
    paint = randoms.normal(0,.029,(n,n))
    for j in range(94):
        x0,y0 = randoms.uniform(0,n,2)
        dx,dy = (x-x0+n/2)%n-n/2, (y-y0+n/2)%n-n/2
        a = randoms.normal(0,.43)
        length = randoms.uniform(2,12)
        across,along = dx*cos(a)+dy*sin(a), dy*cos(a)-dx*sin(a)
        paint -= .16*np.exp(-((along/length)**2+(across/.64)**2))

    def apply(m,name,height):
        du = np.roll(height,1,1)-np.roll(height,-1,1)
        dv = np.roll(height,1,0)-np.roll(height,-1,0)
        tangent = np.stack((du,dv,np.ones_like(du)),axis=-1)
        tangent /= np.linalg.norm(tangent,axis=-1,keepdims=True)
        rgba = np.ones((n,n,4),dtype=np.float32)
        rgba[:,:,:3] = .5+.5*tangent
        image = bpy.data.images.new(name,n,n,alpha=False)
        image.colorspace_settings.name = "Non-Color"
        image.pixels.foreach_set(rgba.ravel())
        image.update()
        image.pack()
        tree = m.node_tree
        sample = tree.nodes.new("ShaderNodeTexImage")
        sample.image = image
        sample.location = (-620,-150)
        normal = tree.nodes.new("ShaderNodeNormalMap")
        normal.location = (-300,-150)
        normal.uv_map = "Metric"
        tree.links.new(sample.outputs["Color"], normal.inputs["Color"])
        tree.links.new(normal.outputs["Normal"],tree.nodes["Principled BSDF"].inputs["Normal"])

    apply(fabric,"Pathfinder_Aramid",weave)
    apply(shell,"Pathfinder_Ceramic",paint)


def microdetail(obj):
    """Metric UV scale, local contact shadows and use marks in baked pigment.
    Estimate contact only inside each independently articulated element.
    """
    from mathutils.bvhtree import BVHTree

    mesh = obj.data
    coords = [v.co.copy() for v in mesh.vertices]
    tree = BVHTree.FromPolygons(coords,[tuple(f.vertices) for f in mesh.polygons])
    uv = mesh.uv_layers.new(name="Metric")
    colors = mesh.color_attributes["Pigment"].data
    for f in mesh.polygons:
        material = mesh.materials[f.material_index]
        scale = .136 if material==fabric else .248
        normal = f.normal
        centre = f.center
        major = max(range(3),key=lambda j: abs(normal[j]))
        u,v = (major+1)%3, (major+2)%3
        axis = normal.orthogonal().normalized()
        cross = normal.cross(axis)
        rays = [normal]+[normal*.56+.83*w for w in (axis,-axis,cross,-cross)]
        for corner in f.loop_indices:
            p = coords[mesh.loops[corner].vertex_index]
            uv.data[corner].uv=(p[u]/scale,p[v]/scale)
            if material not in (shell,fabric):
                continue
            start = p.lerp(centre,.045)+normal*.00022
            shade = 1.
            for ray in rays:
                d = tree.ray_cast(start,ray,.041)[3]
                if d is not None:
                    shade -= .126*(1-d/.041)
            x,y,z = p
            scuff = .5+.25*sin(67*x+17*y+8*z)+.25*sin(98*z+52*y+sin(62*x))
            dust = .5+.5*sin(219*x+50*y+105*z+sin(81*y+71*z))
            shade *= .97-.089*scuff*scuff-.062*dust*dust*dust
            if obj.name.endswith(("Knee","Ankle")):
                shade *= .917-.145*scuff
            rgba = colors[corner].color
            colors[corner].color = (*(c*shade for c in rgba[:3]),1)


def export_body(path):
    for obj in joints.values():
        obj.build()
    bpy.context.view_layer.update()
    textile_normals()
    count = 0
    for obj in joints.values():
        if obj.obj.type == 'MESH':
            microdetail(obj.obj)
            tris = len(obj.obj.data.loop_triangles)
            print(obj.name,tris,"triangles",len(obj.obj.data.materials),"finishes")
            count += tris
    # Catch unit, orientation or hierarchy regressions before writing any file.
    heights = [(o.obj.matrix_world @ p.co).z for o in joints.values() if o.obj.type=="MESH"
               for p in o.obj.data.vertices]
    assert abs(min(heights)) < .00001 and abs(max(heights)-1.75) < .00001
    assert len(joints)==26 and count<=80000
    assert sum(len(o.obj.data.materials) for o in joints.values() if o.obj.type=="MESH") < 45
    print("[Pathfinder]",count,"triangles",min(heights),"to",max(heights),"metres")
    bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",
        export_yup=True,use_active_scene=True,export_animations=False,
        export_vertex_color="MATERIAL",export_texcoords=True)
    with path.open("rb") as f:
        f.seek(12)
        size,kind = struct.unpack("<I4s",f.read(8))
        assert kind==b"JSON"
        doc=json.loads(f.read(size))
    assert {im['name'] for im in doc['images']} == {'Pathfinder_Aramid','Pathfinder_Ceramic'}
    assert not doc.get('cameras') and not doc.get('animations')
    assert len(doc["nodes"])==len(joints)
    primitives=[p for mesh in doc["meshes"] for p in mesh["primitives"]]
    assert all("COLOR_0" in p["attributes"] for p in primitives)
    assert count<=80000 and len(primitives)<45
    print("[Pathfinder] GLB",path,path.stat().st_size,"bytes,",len(primitives),"draws")


def main():
    sys.path.insert(0, str(HERE))
    sys.dont_write_bytecode = True
    import survey_pilot as seat

    target = HERE.parent / "assets/models/explore/survey_pilot.glb"
    if seat.OUT != target:
        raise RuntimeError("The survey pilot and rig must be in the same project.")
    # Keep both intermediate GLBs inside the ignored Blender source directory.
    # This avoids exposing the disposable body to Godot's file watcher.
    with TemporaryDirectory(dir=HERE, prefix=".survey-crew-") as directory:
        stage = Path(directory)
        pelvis()
        torso()
        helmet()
        for side, sign in (("Left",1),("Right",-1)):
            arms(side, sign)
            legs(side, sign)
        export_body(stage / "pathfinder_suit.glb")
        candidate = stage / target.name
        # The seating tools load their source suit from ASSET. Restore the
        # real asset directory before checking the eight production canopies.
        original = seat.ASSET
        try:
            seat.ASSET = stage
            seat.bake(candidate)
        finally:
            seat.ASSET = original
        seat.checks(candidate)
        print("[Survey crew] validated", candidate.name,
              candidate.stat().st_size, "bytes", sha256(candidate.read_bytes()).hexdigest())
        if not args.check_only:
            candidate.replace(target)
            print("[Survey crew] wrote", target)


if __name__ == "__main__":
    main()
