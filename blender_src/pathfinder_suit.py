"""Pathfinder 07 — Elysian field suit, original articulated Helion Vanguard EVA equipment.
Run Blender 5.2 in a fresh background process from the project directory.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/pathfinder_suit.py
Add optional arguments after --:
    --blend blender_src/pathfinder_suit.blend    editable source with studio rig
    --preview /absolute/directory                render standing, stride and EVA poses
    --quick                                      use a smaller proof resolution
    --views front back face pack sunlit          select cameras for GLB proofs
    --check-only                                 verify via a temporary GLB
    --geometry-only                              check geometry without textures or export

The artist faces the suit, so here +X points to the wearer's left, +Y up, +Z
toward the camera. Convert those axes to (-X, Z, Y) once per mesh/translation
to produce a Blender +Y-facing figure and a Godot -Z-facing GLB with +Y up.
All joint transforms start with unit scale and identity rotation. Measurements
are in metres. Only rigid pivots are exported and no preview poses are baked in.

In Godot rotate the upper arm and thigh about +X to swing them forward.
Knee flexion is negative X. Elbow flexion is positive X. Positive Z swings
the right arm outward. For a fist, rotate the four finger pivots toward the palm
(+Z for the left hand, -Z for the right). Thumb opposition uses local +X
to guide the thumb forward. Local Y controls thumb spread. The helmet and collar
upper ring move together as Neck, which can be hidden for the first-person view.
For large pitch angles, extend the cervical bellows in the Torso frame with
Neck.position.y = .457 + .072 * smoothstep(.22,.88,absf(Neck.rotation.x)).
The local helmet sightline passes (0,.157,-.059) on the way to the outer visor.
"""
import argparse
import json
import random
import struct
import sys
from contextlib import contextmanager
from tempfile import TemporaryDirectory
from math import sin, cos, sqrt, pi, tau, radians
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a standalone Blender background job with --factory-startup.")

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/explore/pathfinder_suit.glb"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--blend", type=Path)
parser.add_argument("--preview", type=Path)
parser.add_argument("--quick", action="store_true")
parser.add_argument("--check-only", action="store_true")
parser.add_argument("--views",nargs="+")
parser.add_argument("--geometry-only",action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Pathfinder EVA"
scene.render.threads_mode = "FIXED"
scene.render.threads = 2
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
optic = finish("gold solar coating", .806, .093, (.004, .003, .002))
light = finish("ice telemetry", .14, .26, (.35, .875, 1.0), 2.45)
BLACK = fabric, (.005,.007,.012)
GRIP = fabric, (.012,.016,.024)
FLEX = fabric, (.031,.040,.051)
PAD = fabric, (.062,.076,.085)
GREY = fabric, (.157,.173,.169)
WEB = fabric, (.308,.322,.283)
CLOTH = fabric, (.694,.648,.543)
FLAX = fabric, (.391,.384,.319)
FIRE = fabric, (.869,.137,.018)
JET = shell, (.015,.021,.029)
GUN = shell, (.062,.082,.103)
SLATE = shell, (.127,.164,.197)
TI = shell, (.311,.344,.351)
STEEL = shell, (.486,.518,.513)
BONE = shell, (.714,.708,.643)
PEARL = shell, (.815,.846,.815)
CARBON = shell, (.019,.031,.047)
ORANGE = shell, (.961,.177,.019)
OCHRE = shell, (.763,.316,.051)
RED = shell, (.596,.044,.014)
BRASS = shell, (.446,.213,.058)
CYAN = light, (.137,.395,.464)
INK = shell, (.707,.795,.782)
MILK = fabric,(.862,.825,.689)
LINER = fabric,(.018,.032,.039)
BINDING = fabric,(.188,.163,.119)
THREAD = fabric,(.526,.461,.347)
SAFFRON = fabric,(.351,.128,.021)
WEB_RED = fabric,(.648,.053,.015)
WOODSMOKE = shell,(.071,.058,.043)
DURAL = shell,(.326,.391,.418)
LACQUER = shell,(.049,.101,.136)
OXIDE = shell,(.378,.067,.028)
JETBLUE = shell,(.015,.043,.063)
IVORY = shell,(.896,.887,.772)
OLED = light,(.003,.045,.055)
PHOSPHOR = light,(.47,.687,.697)
SUN = light,(.922,.569,.157)
SAPPHIRE = optic,(.009,.187,.233)
HERALDRY = fabric,(1.,1.,1.)


def tint(paint, factor):
    return paint[0], tuple(max(0., min(c*factor, 1.)) for c in paint[1])


class Joint:
    """One indexed mesh per rigid pivot. Faces are grouped by optical finish."""
    def __init__(self, name, offset, parent):
        self.name, self.offset, self.parent = name, offset, parent
        self.verts, self.faces, self.paints, self.smooth = [], [], [], []
        self.gain, self.custom, self.obj = [], [], None
        self.patch_uv = {}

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


def facet(x,y,z,r,paint,n=12,offset=0):
    current.add([(x+r*cos(i*tau/n+offset),y+r*sin(i*tau/n+offset),z)
                 for i in range(n)],[tuple(range(n))],paint)


def annulus(x,y,z,r,width,paint,n=24,a=0,b=360):
    for i in range(n):
        p,q = (radians(a+(b-a)*t/n) for t in (i,i+1))
        current.add([(x+d*cos(v),y+d*sin(v),z) for d,v in
                     ((r-width,p),(r,p),(r,q),(r-width,q))],[(0,1,2,3)],paint)


def screw(x,y,z,r=.0031):
    """Countersunk socket with a dark recess and bright burnished lip."""
    facet(x,y,z+.00015,r*1.14,CARBON,9)
    facet(x,y,z+.00032,r*.927,STEEL,9)
    facet(x,y,z+.00044,r*.46,JET,6,.34)


def seams(a,b,z,paint=THREAD,pitch=.0041,w=.00072):
    start,stop = Vector(a),Vector(b)
    n = max(1,int((stop-start).length/pitch))
    for j in range(n):
        p = start.lerp(stop,(j+.16)/n)
        q = start.lerp(stop,(j+.814)/n)
        strip(p.x,p.y,q.x,q.y,z,w,paint)


def piping(rows,angle,paint,r=.0018,n=5):
    """Raised binding following a pressure sleeve, with an angle per station."""
    path = []
    for i,row in enumerate(rows):
        y,rx,rz,x,z = (*row,0,0)[:5]
        a = radians(angle if isinstance(angle,(int,float)) else angle[i])
        path.append((x+(rx+r*.2)*sin(a),y,z+(rz+r*.2)*cos(a)))
    hose(path,r,paint,2,n)


def flexpipe(points,radius,paint,bands,n=8):
    """A changing-radius convoluted hose with two smooth attachment ends."""
    p = [Vector(x) for x in points]
    p = [p[0]]+p+[p[-1]]
    def loc(t):
        k = min(len(p)-4,int(t*(len(p)-3)))
        u = t*(len(p)-3)-k
        a,b,c,d = p[k:k+4]
        return b+.5*((c-a)*u+(2*a-5*b+4*c-d)*u*u+(3*b-a-3*c+d)*u*u*u)
    count = bands*3+1
    pts,faces,inks,gain = [],[],[],[]
    right = None
    for j in range(count):
        u = j/(count-1)
        p0 = loc(u)
        tangent = (loc(min(1.,u+.001))-loc(max(0.,u-.001))).normalized()
        if right is None:
            right = tangent.orthogonal().normalized()
        up = tangent.cross(right).normalized()
        right = up.cross(tangent)
        high = j%3!=0 or j<3 or j>count-4
        r = radius*(1. if high else .901)
        for k in range(n):
            angle = tau*k/n
            pts.append(p0+r*(cos(angle)*right+sin(angle)*up))
            gain.append(.976 if high else .617)
        if j:
            inks.extend([tint(paint,.863) if j%3==0 else paint]*n)
    current.add(pts,bridge(n,count),inks,True,gain=gain)


def buckle(x,y,z,width,height,finish=TI,t=.004):
    """Four-sided hardware with a through-hole, floating bridge and tongue."""
    w,h = width*.5,height*.5
    with at(pose((x,y,z))):
        def loop(offset,d):
            a,b = w-offset,h-offset
            r = min(.0055,a*.47,b*.44)
            return [(u,v,d) for u,v in ((-a+r,-b),(a-r,-b),(a,-b+r),(a,b-r),
                                          (a-r,b),(-a+r,b),(-a,b-r),(-a,-b+r))]
        verts = (loop(0,-t)+loop(0,-.00089)+loop(.00089,0)+
                 loop(t-.00089,0)+loop(t,-.00089)+loop(t,-t))
        verts += verts[:8]
        paints = [GUN,STEEL,finish,TI,CARBON,GUN]
        current.add(verts,bridge(8,7),[tone for tone in paints for _ in range(8)])
        strip(-w+.001,0.,w-.001,0.,.00031,t*.85,finish)
        strip(0.,-h+.001,0.,.003,.00053,.0024,STEEL)


def clamp_link(x,y,z,s=1):
    with at(pose((x,y,z))):
        block(0,0,.002,.033,.015,.006,JET,.003,.001)
        block(-.004*s,0,.004,.021,.011,.005,DURAL,.002,.0008)
        strip(-.009*s,0,.001*s,0,.0044,.003,ORANGE)
        screw(.011*s,0,.002,.0028)


def carabiner(path,r,paint):
    hose(path,r,paint,2,7)
    p,q = path[-1],path[0]
    bar(p,q,r*.757,STEEL,8)
    a,b = Vector(p),Vector(q)
    bar(a.lerp(b,.083),a.lerp(b,.65),r*1.21,BRASS,8)
    for t in (.15,.26,.4,.52):
        bar(a.lerp(b,t),a.lerp(b,t+.044),r*1.25,GUN,8)


def patch_disk(r,z):
    # The visible cloth island has purpose-made UVs on the fourth textile tile.
    count = 40
    p = [(0.,0.,z+.0013)]
    p += [(r*cos(i*tau/count),r*sin(i*tau/count),z) for i in range(count)]
    start = len(current.verts)
    current.add(p,[(0,i+1,1+(i+1)%count) for i in range(count)],HERALDRY,True)
    for i,(x,y,_) in enumerate(p):
        current.patch_uv[start+i]=(x/r*.989,y/r*.989)


def service_code(x,y,z,width,height,ink=JET):
    """Narrow and wide calibration marks, plus two locator notches."""
    step=width/43
    n=0
    for j in (2,1,1,3,2,1,1,1,3,1,2,2,1,1,2):
        sx=x-.5*width+step*(n+.5*j)
        strip(sx,y-height*.439,sx,y+height*.5,z,step*j*.93,ink)
        n+=j+1
    strip(x-width*.5,y-height*.5,x-width*.367,y-height*.5,z,.0007,ink)
    strip(x+width*.29,y-height*.5,x+width*.374,y-height*.5,z,.0007,ink)


def gauge(x,y,z,r,needle,style=0):
    with at(pose((x,y,z))):
        disc(0.,0.,.002,r,.009,GUN,18,.0012)
        facet(0.,0.,.0024,r*.927,STEEL,24)
        facet(0.,0.,.0027,r*.849,JET,24)
        annulus(0.,0.,.003,r*.703,r*.052,OXIDE if style else ORANGE,6,213,243)
        for i in range(25):
            a = radians(-53+i*11.88)
            outer = .787*r
            low = (.548 if i%4==0 else .663)*r
            strip(low*cos(a),low*sin(a),outer*cos(a),outer*sin(a),.0032,
                  r*(.062 if i%4==0 else .026),IVORY if i<21 else ORANGE)
        a = radians(needle)
        strip(-.163*r*cos(a),-.163*r*sin(a),.653*r*cos(a),.653*r*sin(a),
              .0036,r*.068,ORANGE if style else BONE)
        facet(0.,0.,.0038,.119*r,BRASS,8)
        facet(0.,0.,.0039,.064*r,GUN,7)
        label("kPa".upper() if not style else "BAR",0.,-.36*r,.0036,r*.147,BONE,.89,.158)


def satin_patch(cx,cy,z,w,h,base,edge=THREAD):
    block(cx,cy,z,w,h,.0032,base,.004,.0011)
    for k in (-1,1):
        seams((cx-.5*w+.005,cy+k*(.5*h-.0028)),
              (cx+.5*w-.005,cy+k*(.5*h-.0028)),z+.00036,edge)
        seams((cx+k*(.5*w-.003),cy-.5*h+.004),
              (cx+k*(.5*w-.003),cy+.5*h-.004),z+.00036,edge)


def pocket(w,h,c=GREY,tab=FIRE):
    """Sewn field pouch oriented in XY with a gusset and hook-and-loop flap."""
    a,b = w*.5,h*.5
    block(0.,0.,.006,w,h,.029,GRIP,.012,.005)
    block(0.,-.003,.014,w-.008,h-.013,.02,c,.011,.004)
    for k in (-1,1):
        seams((k*(a-.009),-b+.013),(k*(a-.009),b-.014),.01452,THREAD)
    seams((-a+.013,-b+.012),(a-.013,-b+.012),.01455,BINDING)
    strip(-a+.009,-b+.022,a-.009,-b+.022,.0146,.013,LINER)
    for j in range(3):
        x = (j-1)*.243*w
        strip(x,-b+.015,x,-b+.029,.0149,.0047,c)
    block(0.,b*.499,.019,w-.006,h*.43,.016,FLAX,.009,.003)
    satin_patch(.0,b*.41,.023,w*.783,h*.26,c)
    block(.0,b*.21,.025,.024,h*.446,.009,GRIP,.003,.001)
    buckle(.0,.0,.029,.029,.021,STEEL,.0034)
    strip(0.,-.005,0.,-.016,.0296,.015,tab)
    strip(-.005,-.011,.005,-.011,.03,.0017,INK)
    for k in (-1,1):
        stud(k*(a-.013),b-.013,.019,.0029)


def visor():
    """Swept, double-curved pressure dome. The laminated gold coating varies
    with film thickness at the lip. Highlights come from the scene lighting."""
    def lens(u,v,h):
        a,b = 1.227*u,.574*v
        return Vector(((.135+h)*sin(a)*cos(b),.155+(.155+h)*sin(b),
                       .009+(.151+h)*cos(a)*cos(b)))
    def uv(u,v):
        # The lower rim climbs at the temples. The upper rim fits underneath
        # the rigid sunshade and straightens as it approaches the pilot's eyes.
        a = abs(u)
        return u*(1-.085*abs(v)**7+.031*v),v*(1-.139*a**4)+.095*a*a-.018
    def coating(u,v):
        palette = ((-1.,(.043,.024,.021)),(-.84,(.259,.094,.019)),
                   (-.48,(.562,.204,.031)),(-.262,(.776,.382,.092)),
                   (-.167,(.628,.271,.039)),(-.112,(.308,.119,.024)),
                   (.024,(.078,.056,.031)),(.199,(.037,.028,.022)),
                   (.577,(.142,.077,.022)),(.89,(.241,.106,.011)),(1.,(.063,.033,.011)))
        v = max(-1.,min(.999,v+.058*u*u))
        for (lo,p),(hi,q) in zip(palette,palette[1:]):
            if v<=hi:
                t = (v-lo)/(hi-lo)
                chroma = min(1.,abs(u)**6)
                return tuple(min(1.,(a+(b-a)*t)*(1.-chroma*.756)+c*chroma)
                             for a,b,c in zip(p,q,(.022,.052,.054)))
    n = 40
    rows = [-1.,-.956,-.857,-.721,-.613,-.557,-.48,-.355,-.262,-.197,-.167,-.121,
            -.098,-.043,.005,.056,.113,.171,.29,.432,.588,.734,.831,.897,.969,1.]
    pts,colors = [],[]
    for b in rows:
        for i in range(n+1):
            a = i*2./n-1.
            u,v = uv(a,b)
            pts.append(lens(u,v,.009))
            colors.append(coating(a,b))
    current.add(pts,bridge(n+1,len(rows),closed=False),(optic,(.5,.25,.1)),True,colors=colors)
    # A true recessed seal, gold foil contact, pressure rail and sliding shield.
    n = 23
    edge = [uv(j*2/n-1,-1) for j in range(n)] + [uv(1,j*2/n-1) for j in range(n)]
    edge += [uv(1-j*2/n,1) for j in range(n)] + [uv(-1,1-j*2/n) for j in range(n)]
    profiles = [(.997,.0081),(1.003,.0098),(1.012,.0113),(1.028,.0117),
                (1.048,.010),(1.058,.01),(1.066,.0137),(1.082,.014),
                (1.105,.0136),(1.121,.009),(1.158,.006),(1.183,.002)]
    tones = [BLACK,BRASS,STEEL,GRIP,LINER,GUN,TI,DURAL,CARBON,JET,BONE]
    outs = [lens(u*(1+(t-1)*.52),v*t,d) for t,d in profiles for u,v in edge]
    current.add(outs,bridge(len(edge),len(profiles),outward=False),
                [m for m in tones for _ in edge],True)
    for k in (-1,1):
        for j in range(3):
            points = [lens(*uv(k*(.84+.018*j),v),.00955)
                      for v in (-.68,-.46,-.22,.034,.29,.516,.613)]
            hose(points,.000386,BRASS if j!=1 else STEEL,1,5)
        for t in (.26,.581,.831):
            u,v = uv(k*t,-1.)
            p = lens(u*1.04,v*1.084,.0141)
            with at(pose(p,ry=k*t*69,rx=33)):
                screw(0.,0.,.0004,.0025)
    # Recessed brow gasket in four continuous optical layers.
    panel([(.228,.136,.143,66,0,.011),(.232,.139,.147,67,0,.011),
           (.239,.138,.145,68,0,.011),(.244,.133,.141,67,0,.01),
           (.253,.119,.126,62,0,.01)], [BLACK,JET,DURAL,CARBON],28,.93)


def occipital():
    panel([(.053,.108,.107,47,0,-.013),(.074,.131,.129,63,0,-.008),
           (.096,.139,.141,64,0,-.006),(.134,.141,.15,61,0,-.005),
           (.203,.132,.146,58,0,-.006),(.242,.114,.126,59,0,-.003),
           (.265,.092,.103,57,0,-.003),(.281,.077,.092,54,0,-.003)],
          [GUN,TI,BONE,BONE,BONE,CARBON,PEARL],24,angle=180)
    with at(pose((0,.166,-.147),ry=180)):
        outline = [(-.089,-.035),(-.081,.029),(-.036,.049),
                   (.041,.049),(.081,.028),(.089,-.035),(.064,-.048),(-.064,-.048)]
        plate(outline,.011,.036,CARBON,.004)
        plate([(x*.934,y*.897) for x,y in outline],.015,.009,DURAL,.002)
        block(0.,-.001,.017,.127,.056,.011,JET,.012,.002)
        label("PF-07",0.,.004,.01751,.017,IVORY,.907,.161)
        service_code(0.,-.014,.01772,.076,.008,TI)
        for s in (-1,1):
            stud(s*.069,-.021,.015)
            strip(s*.045,.004,s*.056,.004,.01758,.006,CYAN)
            strip(s*.049,-.003,s*.056,-.003,.0176,.002,ORANGE)
        for j in range(6):
            y = -.061-.0058*j
            z = .004-j*.00136
            block(0.,y,z,.137-.006*j,.005,.025,GUN,.0017,.00076)
            strip(-.058+j*.002,y,.058-j*.002,y,z+.00027,.0019,BLACK)
        wear(0.,.037,.0148,.088,TI,13)
    for s in (-1,1):
        with at(pose((s*.092,.149,-.114),ry=s*139)):
            block(0.,0.,.018,.046,.128,.037,JET,.015,.003)
            block(0.,.007,.021,.039,.096,.014,SLATE,.012,.002)
            for i in range(5):
                y = .036-.013*i
                strip(-.012,y,.012,y,.0214,.006,CYAN if i==0 else CARBON)
            screw(.0,-.048,.018,.0027)
        with at(pose((s*.039,.242,-.12),rx=26,ry=180)):
            block(0.,0.,.008,.056,.019,.018,BONE,.004,.0015)
            strip(-.022,0.,.023,0.,.00832,.007,ORANGE)
        hose([(s*.137,.099,-.059),(s*.121,.074,-.105),(s*.077,.058,-.133),
              (s*.051,.06,-.123)],.0064,GRIP,3,7)
        hose([(s*.138,.106,-.061),(s*.119,.085,-.107),(s*.079,.067,-.134),
              (s*.051,.067,-.123)],.0037,BRASS,3,6)


def temple(s):
    """External bearing carries an optical rangefinder on one side and
    a diffuse work light on the other. The socket behind it stays accessible."""
    with at(pose((s*.125,.158,-.017),ry=s*90)):
        edge = [(-.081,-.022),(-.059,-.074),(-.022,-.089),(.052,-.069),
                (.073,-.03),(.069,.048),(.026,.079),(-.027,.073),(-.068,.046)]
        pts = [(s*x,y) for x,y in edge]
        plate(pts,.012,.043,BLACK,.005)
        plate([(x*.92,y*.934) for x,y in pts],.018,.019,GUN,.003)
        plate([(x*.89,y*.901) for x,y in pts],.024,.012,BONE,.003)
        # Recessed pivot, lock pin, indexing lugs and ear microphone.
        disc(s*.003,-.002,.028,.046,.014,CARBON,24,.002)
        facet(s*.003,-.002,.0283,.038,TI,24)
        facet(s*.003,-.002,.0286,.034,JET,24)
        annulus(s*.003,-.002,.0289,.029,.002,BRASS,23,21,317)
        disc(s*.003,-.002,.032,.019,.009,GUN,12,.001)
        facet(s*.003,-.002,.0323,.014,SLATE,8)
        screw(s*.003,-.002,.0324,.006)
        for j in range(6):
            a=radians(60*j+12)
            screw(s*.003+.0412*sin(a),-.002+.0412*cos(a),.0285,.0029)
        for j in range(12):
            a = radians(28+j*10)
            strip(s*.003+.023*sin(a),-.002+.023*cos(a),
                  s*.003+.028*sin(a),-.002+.028*cos(a),.0293,.0013,
                  ORANGE if j==4 else TI)
        with at(pose((-s*.034,-.047,.027),rz=-s*17)):
            block(0.,0.,.005,.046,.027,.014,JET,.006,.0017)
            block(0.,-.001,.008,.036,.021,.008,ORANGE,.004,.001)
            label("LOCK",0.,-.001,.0084,.0064,CARBON,.922,.189)
        clamp_link(.051*s,.034,.025,s)
        block(.051*s,-.028,.027,.018,.043,.013,TI,.004,.001)
        for i in range(5):
            y = -.04+i*.006
            strip(.046*s,y,.056*s,y,.0276,.0028,JET)
        wear(0.,.052,.0244,.082,GUN,8)
    with at(pose((s*.136,.209,.04),ry=s*13,rz=-s*8)):
        block(0.,0.,.035,.059,.067,.117,CARBON,.012,.003)
        block(.0,.004,.041,.053,.048,.024,DURAL,.011,.003)
        if s>0:
            disc(0.,.004,.048,.022,.021,JET,16,.003)
            facet(0.,.004,.0482,.0183,TI,18)
            facet(0.,.004,.0484,.016,BLACK,18)
            facet(0.,.004,.0486,.012,SAPPHIRE,18)
            facet(0.,.004,.049,.008,(optic,(.009,.025,.038)),16)
            strip(-.006,.011,.001,.012,.0494,.0014,INK)
            strip(-.012,-.025,.013,-.025,.0356,.003,ORANGE)
        else:
            block(0.,.005,.044,.046,.037,.012,JET,.008,.002)
            for i in (-1,1):
                facet(.0103*i,.005,.0445,.0086,TI)
                facet(.0103*i,.005,.0449,.0067,PHOSPHOR)
            strip(-.016,-.024,-.004,-.024,.0355,.0026,ORANGE)
            strip(.001,-.024,.016,-.024,.0355,.0026,INK)
        with at(pose((s*.028,.0,.003),ry=s*90)):
            block(0.,0.,.005,.074,.047,.009,GUN,.007,.002)
            for j in range(6):
                x = -.024+.0095*j
                strip(x-.004,-.013,x+.004,.01,.0054,.0046,BLACK)
            for i in (-1,1):
                screw(.031*i,.017,.0054,.0023)
        hose([(s*.017,.028,.013),(s*.02,.032,.037),
              (s*.017,.023,.049),(-s*.018,.023,.049),(-s*.021,.031,.034),
              (-s*.018,.028,.018)],.0024,TI,2,6)


def helmet():
    with joint("Neck",(0,.457,.006),"Torso"):
        # Overlapping diaphragms are continuous under the pivoting pressure
        # ring, including when the head tilts to sight a steep climb.
        bladder = [(-.127,.023,.022),(-.116,.046,.048),(-.108,.061,.061)]
        skin = [BLACK,LINER]
        for j in range(6):
            y = -.107+j*.0145
            w = (.069,.081,.09,.099,.107,.114)[j]
            bladder.extend([(y,w-.005,w-.006),(y+.004,w+.003,w+.002),
                            (y+.009,w+.004,w+.003),(y+.013,w-.002,w-.003)])
            skin.extend([BLACK,LINER,FLEX if j in (1,4) else GRIP,LINER])
        bladder.extend([(-.012,.119,.114),(.009,.122,.116)])
        loft(bladder,skin+[GRIP,LINER],28,.99,.013,phase=.352)
        loft([(-.058,.09,.092),(-.047,.111,.108),(-.034,.116,.111),
              (-.011,.126,.118),(.014,.122,.114),(.028,.115,.116)],
             LINER,28,.98,.054)
        for i in range(4):
            ring(.0,-.024+i*.009,.0,.122+i*.003,.117+i*.002,.0072,
                 GRIP if i!=2 else FLEX,.0013,28)
        ring(0.,.011,.0,.137,.129,.013,BLACK,.003,32)
        ring(0.,.019,.0,.141,.135,.009,TI,.002,32)
        ring(0.,.025,.0,.139,.133,.006,OXIDE,.001,32)
        # Neck datum and crown thickness retain the exact 1.750 m height.
        oval(0.,.154,-.002,.134,.157,.147,PEARL,40,25)
        loft([(.027,.121,.121),(.039,.133,.133,0,.003),(.052,.125,.133,0,.004),
              (.073,.122,.129,0,.007),(.123,.127,.121,0,.008)],
             [JET,GUN,BONE,BONE],30,.96)
        visor()
        panel([(.235,.136,.143,65,0,.011),(.241,.14,.146,68,0,.011),
               (.251,.129,.139,69,0,.009),(.266,.112,.118,63,0,.005),
               (.278,.089,.111,57,0,.003),(.291,.071,.085,51,0,-.002)],
              [GUN,BONE,PEARL,PEARL,PEARL],30,.932)
        for s in (-1,1):
            # Two formed sunshade rails sit in shallow black runners.
            track = [(s*.041,.268,.114),(s*.047,.282,.091),(s*.046,.296,.054),
                     (s*.047,.302,.008),(s*.044,.296,-.043),(s*.062,.266,-.085)]
            hose(track,.0027,GUN,3,6)
            hose([(x+s*.004,y+.001,z) for x,y,z in track],.0016,TI,3,5)
            with at(pose((s*.092,.257,.067),ry=s*49,rx=-39)):
                block(.0,.0,.013,.044,.027,.037,JET,.006,.002)
                block(.0,.0,.016,.034,.022,.012,DURAL,.004,.001)
                screw(-s*.011,.004,.016,.0026)
                strip(-.011,-.005,.011,-.005,.01642,.003,ORANGE)
            with at(pose((s*.087,.063,.106),ry=s*39,rz=s*8)):
                block(.0,.0,.009,.057,.032,.024,JET,.006,.002)
                block(.0,.002,.013,.051,.025,.009,DURAL,.006,.0016)
                for i in range(6):
                    x=-.016+.0066*i
                    strip(x-.002,-.004,x+.002,.008,.0135,.0029,BLACK)
            temple(s)
        # Machined lower breathing valve with pressure notches, thumb release
        # and a two-piece protective guard. Tapers back toward the neck seal.
        with at(pose((0,.048,.125),rx=9)):
            edge = [(-.081,.018),(-.061,-.012),(-.019,-.022),(.029,-.022),
                    (.061,-.011),(.081,.018),(.021,.029),(-.039,.028)]
            plate(edge,.023,.046,CARBON,.005)
            plate([(x*.92,y*.907) for x,y in edge],.026,.018,BONE,.003)
            block(-.009,.003,.031,.083,.034,.016,GUN,.009,.002)
            block(-.014,.003,.033,.062,.024,.009,JET,.005,.0013)
            for i in range(8):
                x = -.035+i*.0061
                strip(x-.002,-.005,x+.002,.011,.0333,.0021,SLATE)
            disc(.043,.001,.031,.015,.013,GUN,14,.001)
            facet(.043,.001,.0316,.011,ORANGE,10)
            screw(.043,.001,.032,.0047)
            screw(-.06,.006,.026)
            wear(-.004,-.016,.0266,.064,TI,9)
        with at(pose((0,.257,.135),rx=-26)):
            block(0.,.0,.019,.113,.029,.035,JET,.008,.002)
            block(0.,.0,.021,.088,.021,.013,GUN,.004,.0017)
            block(0.,.001,.023,.074,.013,.004,CARBON,.003,.0008)
            for i in (-1,1):
                for a in range(3):
                    x = i*(.01+.0097*a)
                    strip(x-.003,.001,x+.003,.001,.0234,.0042,PHOSPHOR)
                screw(i*.048,.0,.019,.0024)
            wear(0,.01,.0215,.063,TI,5)
        occipital()


def webbing(path,width,c=PAD,edging=BINDING):
    """Continuous strap over a curved volume, with folded binding and stitches.
    Paths rise from the waist, cross the shoulder and run down the back."""
    points = [Vector(v) for v in path]
    axes = []
    for i,p in enumerate(points):
        tangent = (points[min(i+1,len(points)-1)]-points[max(0,i-1)]).normalized()
        normal = X.cross(tangent).normalized()
        across = tangent.cross(normal)
        axes.append((across,normal))
    def run(j,u,d):
        a,b = axes[j]
        return points[j]+a*(width*u)+b*d
    def lap(u,d):
        return [run(i,u,d) for i in range(len(points))]
    for a,b,da,db,m in ((-.5,-.436,.0,.0013,edging),(-.436,.436,.0013,.0013,c),
                         (.436,.5,.0013,.0,edging)):
        verts=[p for pair in zip(lap(a,da),lap(b,db)) for p in pair]
        current.add(verts,bridge(2,len(points),closed=False),m,True)
    for k in (-1,1):
        for i in range(len(points)-1):
            count = max(1,int((points[i+1]-points[i]).length/.006))
            a,b = [k*(.367+t) for t in (0.,.019)]
            l,r = (run(i,t,.00172) for t in (a,b))
            lo,hi = (run(i+1,t,.00172) for t in (a,b))
            for j in range(count):
                u,v = (j+.145)/count,(j+.792)/count
                pts = [l.lerp(lo,u),r.lerp(hi,u),r.lerp(hi,v),l.lerp(lo,v)]
                current.add(pts[::k],[(0,1,2,3)],THREAD)


def pelvis():
    with joint("Pelvis",(0,.904,0),"Pathfinder"):
        # The lower bladder and quilted over-trousers share the hip bearing.
        loft([(-.097,.068,.071,0,.002),(-.071,.127,.092,0,-.006),
              (-.038,.162,.116,0,-.011),(-.014,.171,.118,0,-.013),
              (.019,.179,.122,0,-.012),(.053,.169,.107),(.098,.156,.095)],
             [LINER,FLEX,PAD,PAD,FLEX,GRIP],28,.88,.092)
        # Belt wraps around, rather than clipping into two planar pockets.
        ring(0.,.038,-.007,.187,.134,.067,GRIP,.005,32,.87)
        ring(0.,.045,-.007,.189,.135,.041,PAD,.0026,32,.87)
        for j in (21,56,88,122,151):
            for k in (-1,1):
                a = radians(j*k)
                x = .19*signed(sin(a),.87)
                z = -.007+.136*signed(cos(a),.87)
                with at(pose((x,.046,z),ry=j*k)):
                    block(0.,0.,.005,.023,.064,.014,LINER,.004,.002)
                    seams((-.007,-.026),(-.007,.026),.0053,BINDING)
                    seams((.007,-.026),(.007,.026),.0053,BINDING)
        with at(pose((0.,.044,.133))):
            block(0.,.0,.007,.117,.052,.026,JET,.009,.003)
            block(-.013,.001,.012,.082,.041,.016,TI,.007,.002)
            block(-.013,.001,.015,.069,.032,.007,SLATE,.004,.001)
            block(.034,.001,.014,.026,.037,.012,GUN,.005,.0015)
            strip(.034,-.01,.034,.013,.0146,.01,ORANGE)
            badge(-.013,.001,.0155,.018,INK)
            screw(-.043,.0,.015)
            screw(.012,.0,.015)
        for s in (-1,1):
            with at(pose((s*.128,.044,.095),ry=s*45)):
                if s>0:
                    pocket(.091,.087,PAD,WEB_RED)
                else:
                    block(0.,0.,.014,.084,.085,.044,GUN,.009,.002)
                    block(0.,.001,.018,.072,.062,.015,CARBON,.009,.002)
                    disc(.0,.004,.021,.022,.009,TI,16,.0015)
                    facet(0.,.004,.0213,.016,OXIDE)
                    screw(0.,.004,.0218,.006)
                    label("TETH",0.,-.032,.0145,.0067,INK,1.,.181)
                    hose([(0.,.003,.022),(.0,-.012,.041),(-.013,-.064,.049),
                          (.029,-.089,.061),(.04,-.045,.066)],.0046,BINDING,4,6)
                    carabiner([(.041,-.028,.06),(.018,-.033,.061),(.012,-.052,.061),
                               (.029,-.082,.06),(.052,-.08,.06),(.058,-.064,.06),
                               (.054,-.057,.06)],.0037,ORANGE)
            with at(pose((s*.177,.039,-.054),ry=s*113)):
                block(0.,0.,.018,.074,.066,.037,JET,.012,.003)
                buckle(0.,0.,.024,.06,.044,DURAL,.006)
                strip(-.01,-.015,.009,.014,.0246,.008,BINDING)
        with at(pose((0.,.038,-.132),ry=180)):
            block(0.,0.,.016,.241,.077,.032,PAD,.012,.003)
            satin_patch(.0,.0,.019,.214,.057,LINER,BINDING)
            strip(-.073,-.015,.074,-.015,.0194,.005,WEB_RED)
            label("SURVEY CORPS",0.,.006,.0197,.015,MILK,.884,.156)
            for s in (-1,1):
                buckle(s*.129,.0,.019,.032,.059,TI,.0052)


def main_valve(side):
    with at(pose((side*.119,.166,.126),ry=side*25)):
        plate([(-.041,-.037),(.029,-.037),(.044,-.022),(.044,.018),(.021,.039),
               (-.021,.039),(-.044,.017),(-.044,-.023)],.012,.043,CARBON,.004)
        disc(0.,0.,.016,.033,.011,TI,16,.002)
        disc(0.,0.,.021,.027,.009,JET,16,.001)
        disc(0.,0.,.028,.023,.012,ORANGE if side<0 else BRASS,12,.001)
        disc(0.,0.,.033,.019,.009,STEEL,10,.001)
        for j in range(4):
            a = radians(90*j+45)
            screw(.035*sin(a),.035*cos(a),.012,.0027)
        clamp_link(.001,-.031,.02,side)
    pipe = [(side*.13,.166,.155),(side*.139,.163,.178),
            (side*.154,.142,.19),(side*.155,.103,.173),
            (side*.157,.078,.147),(side*.177,.069,.082),
            (side*.182,.074,.019),(side*.179,.094,-.046),(side*.174,.129,-.15)]
    flexpipe(pipe,.014,LINER,27,9)
    for i in (0,4,7):
        a,b = Vector(pipe[i]),Vector(pipe[i+1])
        bar(a.lerp(b,.076),a.lerp(b,.41),.017,TI,12)
        bar(a.lerp(b,.148),a.lerp(b,.256),.0174,BRASS,12)
    hose([(x-side*.016,y-.008,z+.007) for x,y,z in pipe],.0048,
         ORANGE if side<0 else BINDING,3,7)
    hose([(x-side*.016,y-.013,z+.014) for x,y,z in pipe],.0031,BLACK,3,6)


def console():
    # The oxygen set includes an independent mechanical pressure instrument.
    with at(pose((0.,.245,.143),rx=-13)):
        outline = [(-.117,-.038),(-.086,-.066),(.072,-.066),(.103,-.042),(.112,.032),
                   (.089,.067),(-.091,.067),(-.117,.035)]
        plate(outline,.037,.062,GRIP,.007)
        plate([(x*.961,y*.967) for x,y in outline],.042,.016,DURAL,.003)
        plate([(x*.905,y*.882) for x,y in outline],.045,.011,CARBON,.003)
        block(-.048,.008,.048,.095,.076,.011,JET,.008,.002)
        block(-.048,.008,.049,.083,.061,.006,JETBLUE,.006,.0014)
        label("O2",-.076,.027,.0494,.0068,INK,.821,.149)
        label("97",-.046,.019,.0497,.0196,PHOSPHOR,.863,.163)
        for j in range(15):
            x = -.081+j*.00457
            strip(x,-.013,x,-.005,.0495,.0029,CYAN if j<13 else SLATE)
        for j in range(4):
            y=.011+.0045*j
            strip(-.024,y,-.019+.0014*j,y,.0498,.0021,TI)
        gauge(.047,.006,.047,.036,71)
        for s in (-1,1):
            screw(s*.092,-.032,.0453,.0032)
            screw(s*.086,.044,.0453,.0032)
        for j in range(4):
            x = -.077+j*.024
            block(x,-.037,.051,.019,.015,.01,SLATE if j!=2 else OXIDE,.003,.001)
            strip(x-.004,-.036,x+.004,-.036,.0514,.0026,INK)
        strip(-.077,.052,.041,.052,.0455,.004,ORANGE)
        label("AIR",.066,.051,.0458,.007,INK,1.,.144)
        service_code(.031,-.04,.0456,.056,.011,TI)
        for x in (-.099,.089):
            hose([(x,-.027,.044),(x,-.017,.057),(x,.028,.057),(x,.039,.043)],
                 .0028,TI,2,6)
        wear(-.004,.061,.0426,.132,STEEL,13)
    # Index handle below the instrument module with its safety gate.
    with at(pose((0.,.143,.132),rx=9)):
        block(0.,0.,.018,.112,.061,.048,JET,.012,.003)
        disc(-.012,0.,.024,.024,.009,TI,16,.002)
        disc(-.012,0.,.03,.021,.011,OXIDE,12,.002)
        block(-.012,0.,.033,.032,.012,.006,ORANGE,.003,.001)
        strip(-.024,.0,.001,.0,.0335,.0016,INK)
        strip(-.041,-.016,-.041,.014,.0184,.004,TI)
        label("PURGE",.026,.007,.0187,.0068,INK,.793,.172)
        strip(.014,-.006,.037,-.006,.0187,.004,RED)


def oxygen_bank():
    # Composite pressure bottle in its cradle. The two retaining bands hinge
    # on the pack side, opposite the removable pressure gauge and drop lever.
    with at(pose((-.148,.004,.046))):
        spine = [(-.185,.019,.019),(-.178,.036,.038),(-.159,.043,.046),
                 (-.144,.047,.049),(.118,.047,.049),(.138,.043,.046),
                 (.151,.037,.039),(.162,.023,.024)]
        loft(spine,[JET,GUN,DURAL,BONE,BONE,TI,STEEL],24)
        for j in range(6):
            ring(.0,.017+.009*j,.0,.0481,.0501,.0032,
                 FLAX if j%2==0 else PAD,.0006,24)
        ring(.0,.073,.0,.049,.051,.035,OXIDE,.002,20)
        ring(.0,.069,.0,.0496,.0517,.024,ORANGE,.002,20)
        with at(pose((.0,.07,.051))):
            block(.0,.0,.003,.053,.025,.009,ORANGE,.004,.001)
            label("O2",.0,.0,.0035,.013,JET,1.,.207)
        for y in (-.127,.106):
            ring(.0,y,.0,.051,.053,.037,BLACK,.003,20)
            ring(.0,y,.0,.053,.054,.023,TI,.002,20)
            ring(.0,y-.006,.0,.054,.055,.006,GUN,.0008,20)
            with at(pose((0.,y,.053))):
                block(0.,0.,.006,.052,.031,.023,GUN,.006,.002)
                buckle(.0,.0,.012,.043,.022,STEEL,.004)
                strip(.0,-.008,.0,.008,.0126,.012,OXIDE)
        ring(.0,.164,.0,.025,.026,.014,GUN,.0017,16)
        ring(.0,.174,.0,.019,.018,.012,BRASS,.002,12)
        ring(.0,.182,.0,.021,.022,.009,TI,.0014,12)
        block(.0,.194,.019,.044,.027,.039,GUN,.004,.0012)
        with at(pose((0.,.193,.018),rx=-7)):
            gauge(0.,.0,.007,.02,43,1)
        with at(pose((0.,-.039,.049))):
            block(.0,.0,.006,.056,.101,.017,CARBON,.009,.002)
            block(.0,.0,.008,.041,.086,.011,GUN,.006,.002)
            for i in range(8):
                y = -.032+.0091*i
                strip(-.011,y,.011,y,.00851,.0047,CYAN if i<6 else JET)
            stud(.0,-.045,.006,.0025)
            stud(.0,.045,.006,.0025)
        # Protection hoop over the brass inlet leaves room for a gloved hand.
        hose([(-.033,.126,.019),(-.037,.194,.029),(-.03,.22,.031),
              (-.011,.233,.021),(.036,.235,.009),(.049,.207,.006)],
             .0057,DURAL,3,7)
        flexpipe([(.019,.193,.004),(.049,.211,.003),(.079,.194,.011),
                  (.094,.171,.039)],.0067,LINER,9,7)
        hose([(.0,-.179,.0),(.003,-.209,.011),(.038,-.224,.035),
              (.079,-.208,.062),(.082,-.172,.076)],.0082,GRIP,3,7)


def recovery_stack():
    # Slide-out water separator. Asymmetric to the oxygen cylinder, with two
    # visible filter ends and a captive, folded emergency handle.
    with at(pose((.148,.007,.048),rz=-1)):
        block(.0,.0,.041,.104,.356,.108,JET,.032,.006)
        block(.0,.008,.048,.095,.306,.031,DURAL,.019,.004)
        block(.0,.035,.057,.086,.209,.029,PEARL,.022,.004)
        block(.0,.057,.062,.078,.131,.014,ORANGE,.012,.002)
        block(.0,.076,.065,.057,.078,.009,OXIDE,.008,.0013)
        label("H2O",.0,.093,.0655,.0129,INK,1.,.171)
        service_code(.002,.063,.0657,.043,.015,INK)
        strip(-.029,.017,.024,.017,.0626,.003,CARBON)
        for y in (.145,-.079):
            block(.0,y,.066,.112,.031,.114,GRIP,.005,.002)
            buckle(0.,y,.072,.054,.024,DURAL,.0044)
            for k in (-1,1):
                screw(.041*k,y,.0666,.0036)
        for i in range(5):
            y = -.01-i*.0092
            strip(-.025,y,.025,y,.05742,.004,TI)
        with at(pose((.0,-.119,.043))):
            block(.0,.0,.011,.078,.059,.039,SLATE,.009,.002)
            for s in (-1,1):
                disc(.017*s,0.,.016,.015,.013,GUN,12,.0016)
                facet(.017*s,.0,.0165,.011,BRASS if s>0 else TI,12)
                facet(.017*s,.0,.0167,.007,JET,10)
        for y in (.164,-.161):
            clamp_link(.0,y,.046)
        hose([(-.036,.129,.054),(-.031,.076,.076),(-.021,.04,.074),
              (.029,.04,.074),(.032,.096,.073),(.035,.119,.052)],
             .003,TI,3,6)
        # Bundled feed and purge lines, supplied by a keyed connector.
        flexpipe([(.008,.173,-.006),(.006,.207,.019),(-.018,.228,.043),
                  (-.048,.223,.059),(-.06,.186,.066)],.0078,GRIP,11,7)
        hose([(.029,.157,.0),(.027,.201,.039),(.006,.214,.058),
              (-.037,.204,.069),(-.054,.182,.063)],.0037,ORANGE,3,6)
        hose([(.012,-.163,.031),(.013,-.188,.064),(-.004,-.212,.064),
              (-.046,-.216,.056),(-.072,-.174,.043)],.007,LINER,3,7)
        with at(pose((.048,.007,.0),ry=90)):
            block(.0,.0,.009,.091,.119,.017,SLATE,.012,.003)
            strip(-.034,.046,.026,.046,.00943,.008,ORANGE)
            for i in range(5):
                strip(-.025,-.031+i*.013,.023,-.031+i*.013,.0095,.007,JET)


def backpack():
    # Pressure-vessel backplane with a removable thermal spine. Distinct oxygen
    # and water banks share its fasteners but use different cartridge geometry.
    with at(pose((0.,.178,-.159),ry=180)):
        outline = [(-.183,-.146),(-.183,.149),(-.159,.183),(-.107,.198),
                   (.11,.198),(.18,.178),(.184,-.146),(.112,-.202),(-.101,-.202)]
        block(.0,-.045,.017,.278,.303,.093,LINER,.036,.009)
        plate(outline,.037,.069,JET,.009)
        plate([(x*.978,y*.958) for x,y in outline],.052,.041,SLATE,.007)
        block(-.004,-.002,.078,.245,.394,.054,LINER,.041,.008)
        block(-.006,.015,.104,.221,.364,.075,CARBON,.032,.007)
        # Raised ceramic spine over a dark, bolted heat shield.
        core = [(-.113,-.103),(-.113,.116),(-.085,.193),(.056,.193),
                (.102,.174),(.102,-.103),(.077,-.137),(-.087,-.137)]
        plate(core,.119,.046,BONE,.006)
        plate([(x*.943,y*.958) for x,y in core],.123,.013,TI,.003)
        plate([(x*.901,y*.927) for x,y in core],.126,.011,CARBON,.003)
        # The large hull number remains legible from a moving third-person view.
        with at(pose((-.008,.119,.124))):
            block(.0,.004,.01,.208,.126,.023,JET,.019,.003)
            block(.0,.004,.014,.194,.111,.011,IVORY,.014,.002)
            block(.039,.004,.018,.103,.101,.017,BONE,.009,.002)
            label("07",.039,.014,.0186,.048,CARBON,.867,.175)
            strip(-.001,-.021,.076,-.021,.01873,.006,ORANGE)
            label("EVA",.037,-.034,.01874,.008,CARBON,.963,.152)
            block(-.053,.008,.019,.065,.092,.019,LACQUER,.009,.002)
            badge(-.053,.013,.0196,.034,IVORY)
            for j in range(3):
                x = -.079+.018*j
                strip(x,-.023,x+.011,-.023,.0197,.004,CYAN)
            for s in (-1,1):
                screw(s*.084,.047,.0144,.0032)
                screw(s*.084,-.039,.0144,.0032)
            wear(-.004,.053,.0144,.147,GUN,12)
        # Exposed heat-exchanger section, copper capillaries and outer comb.
        with at(pose((-.008,-.021,.124))):
            block(.0,.0,.009,.177,.146,.017,GUN,.017,.004)
            block(.0,.0,.013,.157,.129,.014,JET,.013,.003)
            for x in (-.059,-.036,-.006,.018,.044,.061):
                strip(x,-.051,x,.052,.0137,.004,BRASS if x<0 else TI)
            for j in range(10):
                y = -.048+j*.0109
                with at(pose((.0,y,.014),rx=7)):
                    block(.0,.0,.009,.139,.0069,.012,SLATE,.002,.0012)
                    strip(-.063,.002,.063,.002,.0093,.0012,STEEL)
            for s in (-1,1):
                screw(s*.078,.061,.009,.0031)
                screw(s*.078,-.061,.009,.0031)
                bar((s*.047,-.053,.025),(s*.047,.053,.025),.0025,GUN,6)
        # Bottom rescue pouch, quick release and line anchors.
        with at(pose((-.004,-.156,.098))):
            block(.0,.0,.024,.234,.105,.051,GRIP,.026,.007)
            block(.0,.0,.031,.221,.087,.033,SAFFRON,.018,.005)
            satin_patch(.0,.006,.036,.206,.051,OXIDE,BINDING)
            label("RESCUE",-.008,.009,.0366,.017,IVORY,.959,.171)
            strip(-.063,-.008,.058,-.008,.03673,.003,INK)
            for s in (-1,1):
                strip(s*.083,-.029,s*.083,.027,.0371,.016,GRIP)
                buckle(s*.083,-.009,.041,.028,.022,TI,.0037)
            hose([(-.061,-.027,.023),(-.059,-.038,.052),(-.031,-.052,.053),
                  (.035,-.052,.053),(.062,-.037,.051),(.062,-.025,.024)],
                 .0057,RED,3,7)
        for s in (-1,1):
            # Service hinges link the door to two longitudinal grab rails.
            x = .102*s-.005
            hose([(x,.154,.087),(x,.145,.145),(x,.109,.149),
                  (x,-.085,.15),(x,-.114,.119)],.0057,DURAL,3,7)
            for y in (.081,-.064):
                block(x,y,.155,.019,.021,.049,GUN,.005,.0015)
                screw(x,y,.1554,.0034)
            for y in (-.138,.118):
                # Attitude control bell. The black throat sits inside the
                # metal lip and remains visible as a real recess in profile.
                with at(pose((s*.199,y,.013),ry=s*74)):
                    block(0.,0.,.021,.081,.082,.054,SLATE,.017,.004)
                    disc(.0,.0,.025,.034,.014,DURAL,16,.003)
                    disc(.0,.0,.026,.027,.011,CARBON,16,.0016)
                    facet(.0,.0,.0265,.023,BLACK,16)
                    annulus(.0,.0,.0269,.02,.004,WOODSMOKE,16)
                    for j in (-1,1):
                        screw(.027*j,.028,.0214,.0026)
            block(.058*s,.188,.125,.043,.015,.013,JET,.005,.001)
            strip(.047*s,.188,.068*s,.188,.12545,.006,CYAN if s>0 else INK)
        oxygen_bank()
        recovery_stack()
        # Fold-over locator mast with its own strain-relief boot.
        with at(pose((.19,.178,.018),rz=-4)):
            block(0.,.0,.027,.049,.081,.062,GUN,.009,.002)
            block(0.,.001,.032,.032,.053,.011,JET,.004,.001)
            strip(-.008,.015,.008,.015,.0325,.007,CYAN)
            screw(.0,-.014,.033,.004)
            ring(0.,.045,.0,.015,.015,.022,TI,.0016,12)
            for i in range(4):
                ring(0.,.054+i*.008,.0,.013-.001*i,.013-.001*i,.008,
                     GRIP,.0016,10)
            bar((.0,.079,.0),(.0,.171,.0),.005,GUN,9)
            bar((.0,.159,.0),(.0,.182,.0),.007,ORANGE,10)
            bar((.0,.176,.0),(.0,.183,.0),.0076,CYAN,10)


def torso():
    with joint("Torso",(0,.078,0),"Pelvis"):
        core = [(-.044,.138,.093),(-.019,.156,.109),(.014,.161,.119),
                (.041,.164,.122),(.066,.156,.106),(.117,.157,.111),
                (.162,.176,.124),(.204,.184,.131),(.249,.193,.139),
                (.289,.193,.141),(.321,.193,.131),(.355,.181,.113),
                (.383,.145,.096),(.414,.113,.083)]
        loft(core,GREY,28,.864,.119,phase=1.871)
        # Flexible waist. Each fold is continuous, with raised pressure plies
        # and a visible inner membrane above the lumbar belt.
        rows = [(-.017,.154,.112)]
        tones = []
        for j in range(5):
            y = .004+j*.023
            radius = .167-.009*sin(j*.8)
            rows.extend([(y-.009,radius-.006,.123-.004*sin(j)),
                         (y-.004,radius+.004,.132-.004*sin(j)),
                         (y+.005,radius+.006,.134-.004*sin(j)),
                         (y+.011,radius-.004,.121-.004*sin(j))])
            tones.extend([LINER,GRIP,PAD if j!=3 else GREY,BLACK])
        loft(rows,tones,30,.833,.046,phase=2.1)
        ring(0.,.105,.0,.175,.128,.021,LINER,.004,26,.84)
        # Offset armholes, ballistic vest and a formed sternum shell. The
        # textile survives between the plates and around the shoulder pivots.
        wrap = [(.108,.17,.118),(.137,.182,.128),(.184,.193,.136),(.215,.204,.144),
                (.269,.207,.148),(.312,.202,.143),(.347,.187,.134),
                (.378,.173,.123),(.401,.148,.108),(.412,.109,.089)]
        loft(wrap,[LINER,GRIP,GREY,BINDING,FLAX,FLAX,CLOTH,CLOTH,GREY],30,.871,.078)
        vest = [(.107,.171,.124,53),(.125,.182,.135,65),(.158,.191,.144,69),
                (.207,.208,.153,72),(.255,.212,.155,70),(.314,.208,.15,67),
                (.349,.197,.14,58),(.384,.176,.129,51),(.407,.14,.116,46)]
        panel(vest,[CARBON,DURAL,BONE,BONE,PEARL,BONE,PEARL,GUN],28,.82,0,.011)
        panel([(.295,.213,.156,51),(.311,.211,.157,56),(.348,.201,.147,56),
               (.362,.194,.141,56)], [SLATE,OXIDE,ORANGE],25,.84)
        for k in (-1,1):
            main_valve(k)
            strap = [(k*.117,.106,.106),(k*.137,.158,.138),(k*.158,.202,.133),
                     (k*.159,.258,.133),(k*.148,.321,.131),(k*.136,.358,.122),
                     (k*.132,.391,.094),(k*.132,.406,.054),(k*.139,.415,.004),
                     (k*.146,.398,-.071),(k*.15,.353,-.137)]
            webbing(strap,.049,LINER,FLAX)
            with at(pose((k*.148,.303,.132),ry=k*30,rz=-k*7)):
                block(0.,.0,.008,.063,.078,.04,GRIP,.007,.002)
                buckle(.0,.017,.015,.059,.034,TI,.0052)
                block(.0,-.013,.018,.052,.041,.018,CARBON,.009,.0023)
                block(.0,-.013,.022,.038,.028,.009,SLATE,.004,.0015)
                strip(-.011,-.013,.011,-.013,.0226,.006,ORANGE)
                screw(-k*.021,-.023,.018,.0027)
                wear(0.,.031,.0153,.038,TI,6)
            with at(pose((k*.153,.238,.137),ry=k*36)):
                block(.0,.0,.003,.055,.024,.021,JET,.003,.0015)
                strip(-.018,.0,.018,.0,.0036,.007,BINDING)
                for i in (-1,1):
                    stud(.022*i,.0,.0033,.0023)
            # Guard piping and transverse shoulder seals.
            for j in (-1,1):
                hose([(k*.145,.355,.101+j*.013),(k*.159,.382,.063+j*.013),
                      (k*.166,.386,.017+j*.013),(k*.171,.369,-.054+j*.013),
                      (k*.177,.336,-.086+j*.013)],.0024,BINDING,3,6)
            with at(pose((k*.14,.065,.091),ry=k*51)):
                block(0.,.0,.005,.051,.103,.015,GRIP,.007,.002)
                buckle(.0,.001,.012,.042,.044,GUN,.005)
        console()
        # The collar base remains fixed to the torso while the pressure dome
        # turns on the rolling diaphragm in the Neck mesh.
        loft([(.374,.135,.119),(.384,.149,.136),(.392,.151,.142),
              (.399,.149,.139),(.409,.147,.14),(.419,.145,.137),
              (.427,.137,.128),(.441,.13,.124)],
             [JET,GUN,BONE,CARBON,TI,GRIP,LINER],32)
        ring(.0,.412,.003,.151,.144,.009,GUN,.0015,32)
        ring(.0,.421,.003,.147,.14,.005,STEEL,.0013,32)
        for angle in (-126,-72,-34,0,34,72,126,180):
            a = radians(angle)
            with at(pose((.151*sin(a),.409,.141*cos(a)),ry=angle)):
                block(.0,.0,.004,.036,.026,.018,JET,.006,.0014)
                block(.0,.002,.006,.027,.016,.005,TI,.003,.001)
                strip(-.008,.002,.008,.002,.0064,.004,OXIDE if angle else ORANGE)
                screw(.011,.002,.0062,.0019)
        with at(pose((0.,.352,.135),rx=-16)):
            block(.0,.0,.013,.177,.042,.034,GRIP,.006,.0016)
            satin_patch(.0,.0,.015,.172,.037,BINDING)
            label("PATHFINDER",-.021,.0,.0157,.0113,MILK,.827,.177)
            strip(.035,-.011,.035,.011,.0156,.0021,THREAD)
            label("07",.058,.0,.0157,.0156,MILK,.911,.176)
        backpack()


def gloves(side,s):
    with joint(side+"Wrist",(s*.012,-.232,.043),side+"Elbow"):
        # Palm bladder and thenar mound, with a split palmar pad and an
        # articulated dorsal restraint. The wrist bearing is a removable coupler.
        oval(.0,.0,.0,.041,.039,.045,LINER,18,11)
        palm = [(-.096,.021,.039,-s*.005,.003),(-.088,.03,.048,-s*.003,.004),
                (-.073,.033,.05,0,.005),(-.055,.031,.047,0,.004),
                (-.027,.029,.041,0,.002),(-.013,.032,.039),(.007,.033,.039)]
        loft(palm,[GRIP,LINER,PAD,LINER,FLEX,GRIP],18,.79,.048)
        oval(-s*.018,-.044,.027,.02,.031,.026,GRIP,14,9)
        for k in (-1,1):
            piping(palm,k*42,GRIP,.0016)
        ring(0.,-.011,0.,.044,.047,.023,JET,.002,20)
        ring(0.,-.017,0.,.045,.049,.008,TI,.0015,20)
        ring(0.,-.021,0.,.0446,.0484,.003,OXIDE,.00072,20)
        for j in (0,90,180,270):
            with at(pose((.044*sin(radians(j)),-.01,.047*cos(radians(j))),ry=j)):
                block(.0,.0,.003,.026,.014,.011,CARBON,.002,.001)
                strip(-.008,.0,.008,.0,.0034,.004,ORANGE)
                screw(-.009,.0,.0035,.0018)
        with at(pose((s*.024,-.056,.002),ry=s*90,rz=-s*4)):
            outline = [(-.041,-.015),(-.033,-.027),(.032,-.027),(.042,-.011),
                       (.031,.018),(.021,.027),(-.023,.027),(-.036,.016)]
            plate(outline,.011,.021,CARBON,.003)
            plate([(x*.92,y*.877) for x,y in outline],.014,.011,BONE,.002)
            block(.0,.002,.016,.045,.026,.007,SLATE,.006,.0016)
            badge(.0,.003,.0166,.0145,INK)
            for k in (-1,1):
                screw(.028*k,.0,.0145,.0029)
                strip(.025*k,-.015,.009*k,-.015,.0145,.0024,ORANGE if s<0 else TI)
            for i in range(4):
                x = (1.5-i)*.0223*s
                with at(pose((x,-.029,.01),rx=7,ry=-s*(i-1.5)*7.)):
                    block(0.,0.,.005,.019,.016,.013,JET,.004,.0016)
                    block(0.,-.002,.007,.015,.013,.008,TI,.003,.001)
                    strip(-.004,-.003,.004,-.003,.0075,.002,SLATE)
            wear(0,.019,.0144,.049,TI,7)
        with at(pose((-s*.027,-.06,.003),ry=-s*89)):
            block(.0,.0,.007,.075,.051,.018,LINER,.012,.002)
            for i in range(3):
                x=(i-1)*.021
                block(x,.0,.009,.019,.037,.008,GRIP,.005,.0013)
                for j in range(5):
                    y=-.012+.006*j
                    strip(x-.006,y-.002,x+.005,y+.001,.00945,.0023,PAD)
                seams((x-.0065,-.015),(x-.0065,.015),.0095,BINDING,.0037,.0007)
            for k in (-1,1):
                strip(-.026,k*.021,.021,k*.021,.0074,.0016,THREAD)
        # Web along the thumb gusset remains soft and continuous as it closes.
        hose([(-s*.012,-.055,.046),(-s*.017,-.062,.051),(-s*.027,-.067,.044),
              (-s*.032,-.069,.029)],.0037,LINER,3,7)
        hose([(s*.005,-.013,-.044),(s*.009,-.03,-.046),(s*.014,-.058,-.044),
              (s*.013,-.077,-.041)],.0018,BINDING,2,6)
    for i,(tag,z,y,length,r) in enumerate((
        ("Index",.037,-.083,.084,.013),("Middle",.013,-.086,.092,.0132),
        ("Ring",-.011,-.085,.087,.0125),("Little",-.033,-.079,.071,.0116))):
        with joint(side+tag,(-s*.002,y,z),side+"Wrist"):
            curl = .031+.0038*i
            rows = []
            # Preserve the shared centreline so the same fingers can wrap a
            # 31.4 mm flight stick on the separate external survey station.
            for t,scale in ((1.021,.17),(1.,.51),(.947,.82),(.873,.97),(.79,.98),
                            (.739,.931),(.711,.879),(.68,.969),(.604,1.017),(.52,.98),
                            (.465,.908),(.429,.867),(.389,.988),(.288,1.04),
                            (.173,1.052),(.047,1.06),(-.06,.76)):
                x = -s*curl*max(0.,t)**1.85
                drift = .003*t*(1.5-i)
                rows.append((-length*(t-.101*t*t*t),r*scale,r*.92*scale,x,drift))
            paints = [GRIP,GRIP,GRIP,GRIP,FLEX,LINER,BLACK,GRIP,PAD,PAD,
                      LINER,BLACK,GRIP,FLEX,GREY,PAD]
            loft(rows,paints,12,.893)
            def phalanx(t,sign):
                p = Vector((-s*curl*t**1.85,-length*(t-.101*t**3),.003*t*(1.5-i)))
                up = Vector((1.85*s*curl*t**.85,length*(1-.303*t*t),-.003*(1.5-i))).normalized()
                right = up.cross(X*sign).normalized()
                front = right.cross(up)
                return Matrix.Translation(p+r*.734*front)@axes(right,up,front)
            with at(phalanx(.206,s)):
                block(.0,.0,.0047,.016,.024,.009,PAD,.005,.0012)
                block(.0,.0,.0057,.013,.021,.004,MILK if i!=0 else FLAX,.003,.001)
                strip(-.004,.003,.004,.003,.0061,.0017,BINDING)
                strip(-.004,-.003,.004,-.003,.0061,.0017,BINDING)
            with at(phalanx(.556,s)):
                block(.0,.0,.0046,.014,.016,.007,FLEX,.003,.0012)
                strip(-.004,.003,.004,.003,.005,.0028,FIRE if i==0 else FLAX)
            with at(phalanx(.86,s)):
                block(0.,0.,.0041,.012,.012,.007,LINER,.003,.001)
                strip(-.003,0.,.003,.0,.0045,.0021,GREY)
            for t in (.241,.579,.849):
                with at(phalanx(t,-s)):
                    block(.0,.0,.0043,.014,.016,.008,GRIP,.005,.0013)
                    for j in (-1,0,1):
                        strip(-.0048,.0039*j-.0007,.0048,.0039*j+.0007,
                              .00476,.00169,PAD)
            # Fine raised side binding runs over the articulated joints.
            for k in (-1,1):
                pts = [(x,y,z+k*rz*.946) for y,rx,rz,x,z in rows[2:-1:2]]
                hose(pts,.000963,BINDING if k>0 else GRIP,1,5)
    with joint(side+"Thumb",(-s*.019,-.034,.029),side+"Wrist"):
        path = [(-s*.006,-.003,.009),(-s*.014,-.012,.025),(-s*.025,-.028,.037),
                (-s*.033,-.041,.039),(-s*.035,-.054,.035)]
        hose(path,.015,FLEX,4,12)
        oval(-s*.035,-.053,.035,.015,.017,.015,GRIP,12,8)
        for i in (0,1,2):
            a,b = path[i],path[i+1]
            with at(aim(a,b)):
                length = (Vector(a)-Vector(b)).length
                disc(0.,0.,length*.911,.0168,length*.687,PAD if i==0 else LINER,12,.0016)
                disc(0.,0.,length*.916,.01694,.003,FIRE if i==0 else GRIP,12,.0006)
        with at(pose((-s*.029,-.035,.051),rx=-16,ry=-s*18)):
            block(.0,.0,.0041,.018,.024,.01,GRIP,.005,.0014)
            for j in (-1,0,1):
                strip(-.005,j*.005,.005,j*.005,.0046,.0022,WEB)


def scanner(s):
    # The display faces the wearer when the elbow bends to survey a sample.
    with at(pose((s*.006,-.119,.083),ry=-s*13,rz=s*4,rx=-8)):
        hull = [(-.047,-.044),(-.035,-.061),(.035,-.061),(.047,-.043),
                (.047,.047),(.035,.058),(-.035,.058),(-.047,.042)]
        plate(hull,.007,.034,CARBON,.004)
        plate([(x*.92,y*.93) for x,y in hull],.01,.009,DURAL,.002)
        block(.0,.0,.013,.075,.096,.008,GUN,.009,.002)
        block(.0,.006,.015,.066,.071,.008,JET,.005,.0013)
        block(.0,.008,.016,.06,.059,.006,JETBLUE,.003,.001)
        # Sparse spectral lines with sharp paired peaks and a sampling guide.
        for j in range(5):
            y = -.013+.009*j
            strip(-.027,y,.027,y,.01626,.00049,LACQUER)
        for j in range(7):
            x = -.024+.008*j
            strip(x,-.016,x,.023,.01626,.00054,LACQUER)
        for j in range(31):
            x = -.025+.00163*j
            a = .002+.015*abs(sin(j*.46)**4)+.011*abs(cos(j*.223)**5)
            strip(x,-.014,x,-.014+a,.01655,.00094,
                  CYAN if j not in (4,11,18,24) else PHOSPHOR)
        strip(-.023,.022,.024,.022,.0167,.0011,ORANGE)
        label("SCAN",-.012,.03,.01677,.0066,INK,1.,.165)
        label("07",.018,.03,.01677,.0061,PHOSPHOR,.941,.187)
        for i in (-1,0,1):
            block(i*.019,-.037,.017,.016,.011,.008,ORANGE if i==0 else TI,.002,.001)
            strip(i*.019-.004,-.037,i*.019+.004,-.037,.01744,.0019,JET)
        for k in (-1,1):
            screw(.032*k,-.045,.0135,.0029)
            screw(.032*k,.045,.0135,.0029)
            hose([(.041*k,-.03,.008),(.046*k,-.023,.019),
                  (.046*k,.023,.019),(.041*k,.033,.008)],.0026,TI,2,6)
        strip(-.026,.05,.024,.05,.0106,.0029,ORANGE)
        wear(0,.053,.0106,.059,TI)
    with at(pose((s*.068,-.112,.032),ry=s*75)):
        block(.0,.0,.016,.064,.096,.028,CARBON,.009,.002)
        block(.0,.008,.019,.053,.071,.011,BONE,.006,.0016)
        for j in range(4):
            y = .026-j*.013
            strip(-.014,y,.014,y,.0196,.005,GUN)
        clamp_link(.0,-.035,.017,s)


def reel(s):
    # Redundant mechanical safety line has a sprung take-up drum and
    # a stowed end loop in place of another screen.
    with at(pose((s*.061,-.121,.032),ry=s*61,rz=s*7)):
        block(0.,0.,.013,.09,.118,.035,GRIP,.016,.003)
        block(0.,.001,.018,.082,.107,.013,GUN,.012,.002)
        disc(.0,.01,.024,.038,.023,JET,20,.003)
        disc(.0,.01,.031,.034,.016,TI,18,.002)
        facet(.0,.01,.0314,.029,CARBON,20)
        annulus(.0,.01,.0317,.027,.003,BRASS,20)
        disc(.0,.01,.036,.014,.006,SLATE,10,.001)
        screw(.0,.01,.0364,.006)
        for i in (-1,1):
            stud(i*.026,-.036,.018,.0032)
        strip(-.016,-.038,.016,-.038,.01847,.007,ORANGE)
        hose([(.023,.026,.026),(.038,.03,.032),(.043,.008,.034),
              (.039,-.023,.024),(.032,-.041,.019)],.0024,BRASS,3,6)
    with at(pose((0.,-.118,.088),rx=-9,ry=-s*11)):
        block(.0,.0,.003,.054,.084,.023,JET,.009,.002)
        block(.0,.0,.007,.047,.07,.008,BONE,.006,.001)
        service_code(.0,-.018,.00732,.033,.009,CARBON)
        badge(0.,.009,.00745,.022,CARBON)


def upper_arm(side,s):
    oval(s*.009,-.007,0.,.076,.086,.084,LINER,20,12)
    sleeve = [(-.294,.056,.06,s*.052,-.032),(-.283,.06,.062,s*.052,-.031),
              (-.26,.064,.068,s*.05,-.029),(-.243,.059,.067,s*.049,-.028),
              (-.226,.07,.07,s*.047,-.027),(-.211,.064,.07,s*.043,-.026),
              (-.192,.071,.077,s*.039,-.022),(-.173,.066,.073,s*.036,-.018),
              (-.146,.072,.076,s*.031,-.015),(-.125,.071,.078,s*.027,-.011),
              (-.096,.076,.081,s*.023,-.01),(-.056,.077,.087,s*.018,-.003),
              (-.009,.079,.089,s*.012,.0)]
    loft(sleeve,[GRIP,FLEX,FLAX,CLOTH,CLOTH,CLOTH,CLOTH,CLOTH,CLOTH,
                 MILK,FLAX,FLEX],20,.933,.136,phase=1.91*s)
    for k in (-1,1):
        for a,r in ((k*31,.0021),(k*36,.00091)):
            piping(sleeve[2:11],a,BINDING if r>.002 else THREAD,r)
    # Shoulder turns on a continuous textile inner sleeve. An independent
    # segmented outer yoke slides over the soft shoulder on the leading side.
    cap = [(-.086,.072,.085,s*.029,-.009),(-.069,.08,.088,s*.024,-.007),
           (-.05,.083,.092,s*.022,-.005),(-.023,.084,.095,s*.018,.0),
           (.021,.086,.092,s*.011,.0),(.048,.078,.091,s*.005,.0),
           (.069,.067,.074),(.081,.05,.058),(.091,.036,.041),
           (.095,.026,.032)]
    loft(cap,[LINER,GREY,WEB,CLOTH,CLOTH,CLOTH,FLAX,PAD,LINER],22,.846,.081,phase=.71*s)
    plate_rows = [(-.083,.084,.098,51,s*.028,-.007),(-.069,.09,.103,74,s*.025,-.006),
                  (-.049,.092,.107,84,s*.022,-.004),(-.019,.098,.107,89,s*.018,.0),
                  (.018,.097,.104,93,s*.011,.0),(.052,.09,.096,92,s*.005,.0),
                  (.076,.075,.081,85),(.088,.054,.06,73),(.094,.037,.046,59),
                  (.096,.015,.022,66)]
    panel(plate_rows,[CARBON,DURAL,BONE,BONE,PEARL,PEARL,TI,GUN,JET],22,.861,s*81,.015)
    panel([(-.062,.094,.111,58,s*.025,-.006),(-.05,.097,.112,69,s*.022,-.004),
           (.019,.102,.111,74,s*.011,.0),(.051,.092,.103,72,s*.006,.0),
           (.069,.087,.094,64)], [GUN,OXIDE if s<0 else LACQUER,ORANGE if s<0 else LACQUER,
                                  ORANGE if s<0 else PEARL],19,.866,s*83,.005)
    with at(pose((s*.098,-.007,.034),ry=s*69,rz=s*6)):
        if s>0:
            # Raised merrow binding surrounds the embroidered survey patch.
            disc(0.,0.,.017,.055,.025,GRIP,32,.002)
            disc(0.,0.,.019,.053,.007,BINDING,32,.001)
            patch_disk(.0515,.01971)
        else:
            block(.0,.0,.017,.10,.079,.029,JET,.014,.003)
            satin_patch(.0,.002,.019,.093,.068,GRIP,FLAX)
            label("HELION",.0,.021,.01957,.0087,MILK,1.,.184)
            badge(.0,-.002,.01953,.024,MILK)
            strip(-.031,-.019,.028,-.019,.01954,.003,WEB_RED)
            for k in (-1,1):
                stud(.042*k,.0,.01942,.0023)
    with at(pose((s*.047,-.021,.096),ry=s*16,rz=-s*9)):
        block(.0,.0,.011,.043,.073,.028,CARBON,.007,.002)
        block(.0,.0,.014,.034,.053,.008,TI,.005,.0012)
        block(.0,.002,.016,.026,.034,.006,JET,.004,.0011)
        for j in (-1,0,1):
            y = j*.009
            strip(-.008,y,.006,y+.005,.0164,.004,ORANGE if j==0 else SLATE)
        for k in (-1,1):
            screw(0.,.029*k,.011,.0028)
    ring(s*.036,-.152,-.017,.073,.084,.035,GRIP,.002,20)
    ring(s*.036,-.149,-.017,.074,.085,.023,WEB,.0016,20)
    with at(pose((s*.103,-.147,-.008),ry=s*84,rz=s*7)):
        if s>0:
            pocket(.083,.092,GREY,SAFFRON)
        else:
            block(.0,.0,.015,.078,.086,.025,CARBON,.014,.003)
            block(.0,.0,.019,.072,.069,.009,SLATE,.012,.002)
            for i in range(5):
                y=-.021+i*.011
                strip(-.018,y,.018,y,.0195,.0067,BLACK)
            screw(-.029,.026,.0194,.0026)
            screw(.029,-.026,.0194,.0026)
            wear(0.,.029,.01937,.051,TI,5)
    for j in range(4):
        ring(s*.052,-.242-j*.012,-.029,.069-j*.001,.075-j*.001,.0105,
             GRIP if j%2==0 else PAD,.0022,18)


def arms(side,s):
    with joint(side+"Arm",(s*.226,.357,0),"Torso"):
        upper_arm(side,s)
    with joint(side+"Elbow",(s*.052,-.289,-.032),side+"Arm"):
        oval(0.,0.,0.,.062,.064,.066,GRIP,18,11)
        panel([(-.071,.058,.057,38,s*.005,.011),(-.053,.067,.068,55,s*.004,.007),
               (-.016,.069,.075,62),(.017,.064,.067,58),(.032,.056,.059,37)],
              [GUN,SLATE,GUN,SLATE],12,.93,180)
        with at(pose((s*.057,0.,0.),ry=s*90)):
            disc(0.,0.,.011,.04,.019,GUN,16,.002)
            disc(0.,0.,.014,.029,.006,TI,14,.001)
            facet(0.,0.,.0144,.024,JET,16)
            facet(0.,0.,.0149,.017,DURAL,8)
            screw(0.,0.,.0153,.007)
            for i in range(6):
                a = radians(i*60+17)
                stud(.024*sin(a),.024*cos(a),.014,.0024,GUN)
        forearm = [(-.229,.042,.043,s*.012,.043),(-.208,.047,.049,s*.012,.039),
                   (-.191,.046,.048,s*.011,.036),(-.171,.053,.052,s*.01,.031),
                   (-.151,.048,.052,s*.008,.028),(-.134,.057,.058,s*.008,.025),
                   (-.103,.059,.062,s*.007,.017),(-.083,.063,.067,s*.006,.014),
                   (-.063,.06,.062,s*.005,.012),(-.047,.062,.066,s*.004,.01),
                   (-.033,.055,.057,s*.002,.007),(-.011,.052,.056)]
        loft(forearm,CLOTH,20,.937,.115,phase=2.3*s)
        piping(forearm[1:-1],-s*31,BINDING,.0016)
        piping(forearm[1:-1],-s*35,THREAD,.0012)
        panel([(-.186,.054,.054,56,s*.011,.033),(-.171,.058,.059,71,s*.01,.03),
               (-.125,.066,.067,78,s*.008,.022),(-.087,.069,.071,81,s*.005,.015),
               (-.064,.066,.07,73,s*.004,.012),(-.052,.065,.069,54,s*.004,.01)],
              [GUN,BONE,PEARL,OXIDE,SLATE],17,.932,s*54,.009)
        for j in range(4):
            ring(s*.012,-.185-j*.011,.035+j*.0024,.055-j*.001,.057-j*.001,.011,
                 (GRIP,TI,GUN,BONE)[j],.002,18)
        for j in (-1,1):
            with at(pose((s*.012+j*.05,-.205,.038),ry=j*90)):
                block(.0,.0,.006,.044,.032,.015,GUN,.004,.002)
                clamp_link(.0,.0,.007,s)
        if s>0:
            scanner(s)
        else:
            reel(s)
    gloves(side,s)


def outsoles():
    """Staggered chevrons, separated heel, flexible arch and protective rand."""
    welt=[(-.097,.068,.139,0,.052),(-.092,.075,.146,0,.053),
          (-.086,.077,.148,0,.054),(-.082,.078,.148,0,.054),
          (-.074,.078,.149,0,.054),(-.069,.076,.148,0,.054),
          (-.063,.073,.146,0,.054)]
    loft(welt,[BLACK,FLEX,PAD,GRIP,LINER,BLACK],24,.546)
    with at(pose((0,-.093,0),rx=90)):
        for j in range(9):
            y = -.067+.030*j
            if j==3:
                continue
            w=(.05,.065,.067,.053,.066,.071,.071,.065,.051)[j]
            t = -1 if j<3 else 1
            for sign in (-1,1):
                points = [(sign*a*w,y+b*t) for a,b in
                          ((.057,.001),(.28,.006),(.96,-.001),
                           (1.,-.01),(.65,-.014),(.34,-.009),(.207,-.011),(.07,-.008))]
                plate(points,.014,.017,BLACK,.0016)
        for k in (-1,1):
            for j in (1,2,4,5,6,7):
                x = (.075 if j!=7 else .072)*k
                block(x,-.067+.03*j,.012,.014,.018,.024,GRIP,.003,.0015)
        block(0.,.024,.005,.087,.038,.016,FLEX,.008)
        badge(0.,.024,.00545,.023,GREY)
        for k in (-1,1):
            strip(.032*k,.013,.032*k,.035,.0054,.005,LINER)


def instep(s):
    """Four opposing pairs of anchored lace ferrules and crossing tension cable."""
    controls = [(-.022,.162,.042),(-.009,.135,.041),(.003,.111,.038),(.018,.091,.032)]
    panel([(-.036,.078,.137,52,0,.051),(-.021,.078,.127,52,0,.035),
           (-.008,.076,.112,55,0,.018),(.002,.071,.101,53,0,.008),
           (.021,.067,.081,42,0,.005),(.045,.065,.078,33)],
          [FLEX,GREY,GREY,PAD,GRIP],14,.686,0,.007)
    for k in (-1,1):
        for j,(y,z,x) in enumerate(controls):
            with at(pose((k*x,y-.002,z-.003),rx=-58,ry=k*13)):
                block(0,0,.004,.026,.016,.018,GUN,.005,.002)
                disc(0.,0.,.006,.0063,.004,TI,8,.00061)
                facet(0.,0.,.0065,.0039,JET,9)
            if j==len(controls)-1:
                continue
            y1,z1,x1 = controls[j+1]
            hose([(k*x,y+.003,z),(.83*k*x,y+.009,z+.003),
                  (0.,(y+y1)/2+.013+k*.0034,(z+z1)/2+.006),
                  (-.81*k*x1,y1+.008,z1+.004),(-k*x1,y1+.003,z1)],
                 .00279,THREAD if k==1 else FLAX,3,6)
    with at(pose((0,.027,.083),rx=-29)):
        block(0.,0.,.007,.064,.023,.019,JET,.005,.002)
        strip(-.027,0.,.027,0.,.0075,.009,GRIP)
        for k in (-1,1):
            screw(.024*k,0,.008,.003)
        disc(0.,0.,.012,.013,.007,DURAL,14)
        facet(0.,0.,.0124,.0106,GUN,16)
        strip(-.007,-.001,.007,.001,.01291,.0036,ORANGE)
        for j in range(9):
            a = tau*j/9
            stud(.0116*sin(a),.0116*cos(a),.012,.0013,CARBON)


def boot(side,s):
    with joint(side+"Ankle",(s*.009,-.385,-.027),side+"Knee"):
        oval(0,.01,0,.057,.063,.071,GRIP,16,10)
        with at(pose((0,0,0),ry=s*6)):
            outsoles()
            boot_rows = [(-.068,.071,.146,0,.053),(-.052,.074,.144,0,.053),
                         (-.033,.072,.135,0,.05),(-.021,.069,.118,0,.034),
                         (-.006,.068,.099,0,.017),(.016,.064,.082,0,.004),
                         (.044,.062,.073),(.069,.06,.073)]
            loft(boot_rows,[GRIP,FLEX,GREY,GREY,FLEX,GUN,GUN],20,.622)
            # Replaceable toe cartridge, upturned debris shield, lateral rand.
            panel([(-.069,.078,.151,87,0,.052),(-.056,.077,.15,86,0,.055),
                   (-.037,.076,.145,83,0,.051),(-.031,.076,.142,66,0,.049),
                   (-.025,.074,.133,44,0,.046),(-.026,.073,.125,31,0,.04)],
                  [JET,GUN,TI,SLATE,GUN],16,.613,0,.011)
            with at(pose((0,-.046,.205),rx=-16)):
                block(0,0,.003,.073,.023,.012,GUN,.007,.0017)
                wear(0,.007,.00334,.062,TI,9)
                for k in (-1,1):
                    screw(k*.029,0.,.0034,.00286)
                strip(-.017,0,.017,0,.0035,.0048,DURAL)
            instep(s)
            panel([(-.072,.078,.143,73,0,.048),(-.047,.076,.142,69,0,.045),
                   (-.026,.073,.124,63,0,.029),(.008,.066,.094,57,0,.006)],
                  [JET,SLATE,BONE],14,.7,180,.009)
            with at(pose((s*.062,-.017,.009),ry=s*90)):
                plate([(-.087,-.044),(-.11,-.029),(-.102,-.017),(-.056,.016),
                       (-.013,.028),(.023,.026),(.051,-.039)],.013,.024,GRIP,.004)
                for j in range(3):
                    a=-.068+.015*j
                    strip(a,-.028,a+.017,-.008,.01339,.0049,GREY)
                disc(0.,0.,.017,.026,.007,SLATE,16,.0016)
                facet(0.,0.,.0175,.022,JET,20)
                screw(0.,0.,.018,.012)
                annulus(0.,0.,.018,.019,.0027,OXIDE,14,55,217)
                for j in range(5):
                    a=j*tau/5
                    stud(.022*cos(a),.022*sin(a),.0176,.0023,TI)
            with at(pose((0,-.036,-.093),ry=180,rx=-7)):
                block(0,0,.009,.088,.05,.024,JET,.009,.003)
                block(0,.001,.012,.079,.041,.009,GUN,.006,.002)
                for t in range(3):
                    block(0,-.011+t*.011,.015,.057,.0068,.006,
                          TI if t==2 else CARBON,.003,.0011)
                for k in (-1,1):
                    screw(k*.032,.0,.0122,.0033)
                strip(-.017,-.011,.017,-.011,.0154,.003,ORANGE)
                wear(0,.018,.01226,.066,TI)
        # Compliant bellows slide under the gaiter in dorsiflexion.
        for j in range(3):
            ring(0.,.047+j*.011,.001,.071-j*.002,.085-j*.003,.012,
                 (GUN,TI,GRIP)[j],.0024,18)
        for k in (-1,1):
            with at(pose((.061*k,.056,.031),ry=k*64)):
                block(0.,0.,.009,.052,.043,.019,GUN,.009,.003)
                clamp_link(.0,.0,.009,k)


def tube_magazine():
    """Two dust-sealed sample capsules retained by a padded thigh cradle."""
    block(0.,-.001,.01,.126,.159,.053,GRIP,.016,.005)
    block(.0,.0,.016,.12,.145,.019,GREY,.013,.004)
    for k in (-1,1):
        seams((.054*k,-.057),(.054*k,.058),.0165,THREAD)
        with at(pose((k*.026,-.004,.031))):
            tones = [GUN,DURAL,GUN,SLATE,IVORY,GUN,TI,OXIDE if k==1 else BRASS,
                     TI,GUN,SLATE]
            loft([(-.063,.014,.014),(-.06,.02,.02),(-.056,.02,.02),
                  (-.049,.021,.021),(-.043,.021,.021),(.036,.021,.021),
                  (.042,.022,.022),(.047,.022,.022),(.058,.021,.021),
                  (.06,.023,.023),(.071,.023,.023),(.074,.019,.019)],
                 tones,16)
            for i in range(10):
                a = tau*i/10
                with at(pose((.023*sin(a),.066,.023*cos(a)),ry=i*36)):
                    strip(.0,-.004,.0,.004,.0002,.0045,DURAL)
            block(.0,.004,.0216,.024,.044,.005,PAD,.004)
            label("01" if k==1 else "02",.0,.01,.022,.01,INK,.93,.144)
            for j in range(7):
                x = (j-3)*.00228
                strip(x,-.011,x,-.003,.02205,.00071+.00022*(j%3),FLAX)
            with at(pose((.0,.0742,.0),rx=-90)):
                facet(.0,.0,.0,.0122,JET,12)
                facet(.0,.0,.0004,.00782,ORANGE if k>0 else OCHRE,10)
    for k in (-1,1):
        y = .036*k-.006
        block(0.,y,.0536,.102,.017,.024,LINER,.006,.003)
        strip(-.043,y,.044,y,.0541,.0097,BINDING)
        seams((-.04,y+.005),(.045,y+.005),.0544,THREAD)
        buckle(0.,y,.0569,.027,.02,TI,.0034)
        strip(0.,y-.007,0.,y+.007,.0574,.006,OXIDE)
    block(.0,-.064,.055,.115,.019,.054,GUN,.005,.002)
    strip(-.042,-.064,.043,-.064,.0554,.011,IVORY)
    label("E  /  SAMPLE",-.003,-.064,.05572,.006,CARBON,.92,.187)
    for k in (-1,1):
        stud(.048*k,-.064,.055,.0023,TI)


def core_sampler():
    """Collapsible sampler with a rubber pressure grip and captive safety bail."""
    block(.0,.0,.012,.123,.164,.063,GRIP,.016,.004)
    block(.0,-.004,.018,.107,.144,.024,FLAX,.009,.003)
    with at(pose((.033,-.003,.023),rz=3)):
        block(.0,.0,.009,.044,.129,.026,LINER,.007,.002)
        block(.0,.0,.012,.038,.115,.016,WEB,.004,.0013)
        satin_patch(.0,.033,.016,.03,.046,PAD)
        label("BIO",.0,.033,.0165,.0067,INK,1.,.139)
        for k in (-1,1):
            seams((k*.014,-.052),(k*.014,.003),.01238,BINDING)
        block(.0,-.02,.018,.042,.023,.013,GRIP,.004)
        buckle(0.,-.02,.022,.032,.024,TI,.0036)
        strip(.0,-.033,.0,-.011,.0224,.0077,SAFFRON)
    with at(pose((-.02,.0,.035),rz=-4)):
        rows=[(-.089,.013,.013),(-.084,.018,.018),(-.078,.018,.018),
              (-.073,.015,.015),(-.036,.015,.015),(-.028,.021,.021),
              (-.021,.021,.021),(-.015,.026,.026),(.0,.026,.026),
              (.007,.02,.02),(.066,.02,.02),(.071,.023,.023),
              (.082,.023,.023),(.087,.018,.018)]
        loft(rows,[SLATE,GUN,STEEL,TI,JET,ORANGE,STEEL,LACQUER,GUN,GRIP,
                   SLATE,ORANGE,GUN],16)
        for i in range(6):
            ring(.0,.013+i*.009,.0,.021,.021,.005,PAD,.0014,14)
        with at(pose((.0,.0875,.0),rx=-90)):
            facet(.0,.0,.0,.014,TI)
            screw(.0,.0,.0004,.007)
        block(.0,-.011,.0265,.023,.022,.009,JET,.005)
        facet(.0,-.011,.027,.006,OXIDE)
        bar((-.021,.082,.0),(-.041,.082,.0),.0062,TI,9)
        hose([(-.04,.082,.0),(-.048,.081,.013),(-.041,.061,.024),
              (-.029,.05,.024),(-.025,.003,.018),(-.03,-.051,.019)],
             .00228,LINER,3,6)
        # Locking half-sleeve. Exposes the grip and cutter replacement index.
        panel([(-.081,.027,.029,105),(-.071,.029,.03,109),
               (-.056,.028,.029,101),(-.033,.026,.029,89),(-.025,.026,.028,61)],
              [GUN,OXIDE,DURAL,TI],12,.72,0,.007)
        block(.0,-.051,.03,.028,.033,.012,CARBON,.004)
        for i in range(4):
            y = -.061+i*.006
            strip(-.01,y,.009,y+.002,.03043,.00246,OXIDE if i==3 else STEEL)
        block(.0,.018,.024,.074,.015,.026,JET,.005)
        clamp_link(.006,.018,.024,-1)
        for i in (-1,1):
            screw(.03*i,.018,.024,.0031)


def thigh_assembly(s):
    oval(0.,-.023,.0,.091,.092,.107,FLEX,18,11)
    thigh = [(-.403,.064,.071,s*.01,.018),(-.376,.073,.081,s*.01,.018),
             (-.359,.07,.078,s*.01,.018),(-.343,.08,.086,s*.009,.019),
             (-.318,.074,.081,s*.008,.017),(-.298,.082,.087,s*.007,.017),
             (-.267,.079,.089,s*.007,.017),(-.227,.082,.098,s*.007,.014),
             (-.191,.086,.102,s*.006,.011),(-.171,.082,.101,s*.005,.009),
             (-.139,.091,.114,s*.004,.004),(-.102,.089,.111,s*.003,.001),
             (-.081,.094,.114,s*.002,-.004),(-.042,.09,.11,0.,-.008),(-.008,.083,.102)]
    loft(thigh,[FLEX,PAD,PAD,FLAX,CLOTH,CLOTH,CLOTH,CLOTH,CLOTH,CLOTH,
                CLOTH,FLAX,GREY,PAD],24,.91,.128,phase=.83*s)
    # Oblique restraint over the load-bearing quadriceps and a lower tourniquet.
    with at(pose((s*.004,-.096,0.),rz=-s*9)):
        ring(.0,.0,.0,.1,.125,.034,GRIP,.003,22,.91)
        ring(.0,-.003,.0,.101,.126,.019,GREY,.002,22,.91)
        with at(pose((s*.028,.0,.118),ry=s*12)):
            block(0.,0.,.008,.075,.039,.026,LINER,.005,.002)
            buckle(0.,.0,.014,.06,.034,DURAL,.0046)
            strip(-.009,.0,.009,.0,.015,.013,BINDING)
    ring(s*.008,-.287,.016,.088,.097,.032,LINER,.002,20)
    ring(s*.008,-.287,.016,.089,.098,.021,PAD,.0016,20)
    ring(s*.008,-.29,.016,.0896,.099,.009,SAFFRON if s>0 else FLAX,.001,20)
    for a in (64,120,125,-26,-29):
        piping(thigh[3:12],s*a,FLAX if a in (120,-26) else THREAD,
               .00213 if a in (120,-26) else .0012)
    panel([(-.269,.086,.095,31,s*.007,.017),(-.239,.091,.107,44,s*.007,.014),
           (-.188,.093,.11,44,s*.006,.011),(-.15,.095,.118,31,s*.006,.003)],
          [GREY,FLAX,CLOTH],12,.92,s*15)
    with at(pose((s*.067,-.199,.081),ry=s*47,rz=-s*6)):
        if s>0:
            core_sampler()
        else:
            tube_magazine()
    # Restrained rear map pocket below the harness. Flat stitching keeps this
    # surface clear of a seat bolster when the hips fold to ninety degrees.
    with at(pose((s*.038,-.196,-.08),ry=180-s*23,rx=9)):
        block(.0,.0,.013,.107,.127,.027,FLAX,.019,.005)
        satin_patch(.0,-.012,.016,.093,.085,CLOTH,BINDING)
        block(.0,.032,.021,.101,.044,.016,WEB,.008,.003)
        for k in (-1,1):
            strip(.031*k,.043,.031*k,.007,.02141,.013,GREY)
            stud(.031*k,.016,.0216,.0038,GUN)
            seams((k*.023,.017),(k*.023,.05),.02141,THREAD)
        strip(-.038,-.037,.038,-.037,.01647,.0049,FLAX)
    with at(pose((s*.089,-.288,-.011),ry=s*104)):
        block(.0,.0,.009,.058,.045,.02,JET,.007,.002)
        buckle(.0,.0,.014,.049,.032,STEEL,.005)
        strip(-.013,.0,.013,.0,.0145,.009,OXIDE)
    for j in range(4):
        ring(s*.01,-.341-j*.014,.018,.082-j*.001,.089-j*.001,.012,
             GRIP if j%2==0 else PAD,.003,18)


def patella(s):
    """Floating cupped knee protector and a bolted lateral hinge."""
    oval(.0,.0,.0,.074,.076,.082,GRIP,20,12)
    panel([(-.079,.077,.087,31),(-.057,.087,.099,59),(-.026,.091,.101,77),
           (.022,.091,.101,79),(.054,.084,.093,67),(.066,.077,.085,41)],
          [FLEX,GREY,GRIP,GREY,FLEX],18,.873,0,.013)
    cap = [(-.089,.075,.091,26),(-.076,.084,.104,48),(-.055,.087,.109,63),
           (-.024,.091,.112,69),(.013,.09,.112,67),(.044,.088,.108,55),
           (.057,.083,.101,42),(.062,.079,.094,28)]
    panel(cap,[CARBON,TI,PEARL,BONE,BONE,IVORY,GUN],18,.799,0,.014)
    panel([(-.068,.086,.107,33),(-.049,.091,.114,44),(-.029,.094,.116,47),
           (-.004,.095,.117,51),(.029,.092,.116,47),(.044,.085,.111,27)],
          [WOODSMOKE,GUN,SLATE,GUN,TI],14,.819,0,.01)
    panel([(-.046,.094,.116,22),(-.034,.095,.119,31),(-.003,.1,.122,41),
           (.018,.096,.121,36),(.029,.093,.119,28)], [JET,GRIP,PAD,JET],12,.78,0,.006)
    for k in (-1,1):
        for j in range(3):
            y = -.026+.014*j
            with at(pose((.021*k,y,.119-.001*abs(j-1)),ry=11*k)):
                block(.0,.0,.005,.041,.009,.011,GRIP,.003,.0019)
        with at(pose((.067*k,-.011,.092),ry=42*k)):
            screw(.0,.018,.006,.0037)
            screw(.0,-.018,.006,.0037)
            strip(.0,-.011,.0,.011,.0064,.004,OXIDE)
    with at(pose((s*.068,-.002,.0),ry=s*90)):
        disc(0.,0.,.014,.049,.026,GUN,18,.003)
        disc(0.,0.,.019,.038,.009,TI,16,.002)
        facet(0.,0.,.01943,.033,JET,18)
        annulus(0.,0.,.01988,.031,.0037,BRASS,20)
        disc(.0,.0,.022,.023,.005,SLATE,16,.0014)
        facet(.0,.0,.0223,.0159,JET,9)
        screw(.0,.0,.0224,.011)
        for j in range(7):
            a = tau*j/7
            stud(.042*cos(a),.042*sin(a),.014,.0035,TI)
    # Behind the knee a separate dark membrane bridges the torsion ring.
    panel([(-.061,.069,.076,44),(-.046,.075,.081,56),
           (.017,.076,.085,61),(.032,.076,.084,42)],
          [GREY,LINER,PAD],14,.936,180,.007)
    for j in range(4):
        t = -.038+j*.014
        panel([(t,.077,.086,37),(t+.004,.079,.088,47),
               (t+.009,.078,.086,39)], [PAD,GRIP],10,.91,180,.002)


def greave(s):
    """Shin shell, ripstop calf, recessed gaiter and rear rescue loop."""
    calf = [(-.39,.047,.055,s*.009,-.027),(-.355,.053,.066,s*.009,-.027),
            (-.336,.054,.062,s*.009,-.028),(-.312,.062,.069,s*.009,-.026),
            (-.288,.057,.065,s*.009,-.026),(-.263,.062,.073,s*.008,-.024),
            (-.229,.063,.078,s*.007,-.023),(-.191,.071,.085,s*.006,-.022),
            (-.164,.075,.091,s*.005,-.021),(-.123,.074,.089,s*.004,-.013),
            (-.103,.069,.081,s*.003,-.009),(-.08,.07,.08,s*.002,-.005),
            (-.059,.063,.069,0,-.002),(-.031,.066,.071,0,0)]
    loft(calf,[GRIP,FLEX,FLEX,PAD,PAD,GREY,CLOTH,CLOTH,CLOTH,CLOTH,FLAX,FLEX,GRIP],
         22,.96,.122,phase=2.1*s)
    for k in (-1,1):
        piping(calf[2:-1],k*121,FLAX,.0025,6)
        piping(calf[2:-1],k*125,THREAD,.0011,5)
    panel([(-.32,.066,.079,31,s*.009,-.024),(-.292,.069,.081,55,s*.009,-.023),
           (-.228,.073,.089,72,s*.006,-.024),(-.152,.08,.096,72,s*.004,-.014),
           (-.109,.079,.095,68,s*.002,-.005),(-.081,.074,.09,52,s*.002,-.003)],
          [CARBON,PAD,GREY,FLAX,GRIP],16,.93,0,.009)
    panel([(-.301,.069,.083,42,s*.009,-.024),(-.288,.072,.089,57,s*.009,-.023),
           (-.233,.077,.096,63,s*.006,-.024),(-.155,.085,.103,67,s*.004,-.014),
           (-.106,.084,.102,61,s*.002,-.005),(-.094,.076,.097,47,s*.002,-.003)],
          [GUN,BONE,BONE,PEARL,TI],16,.9,0,.01)
    # Faceted lower tibial rib and reflective strip follow the bone angle.
    panel([(-.279,.075,.092,19,s*.008,-.022),(-.252,.079,.102,23,s*.008,-.023),
           (-.215,.084,.106,26,s*.007,-.024),(-.135,.088,.112,34,s*.004,-.012),
           (-.114,.087,.108,27,s*.003,-.005)],
          [SLATE,TI,BONE,DURAL],10,.79,s*7,.009)
    panel([(-.278,.076,.092,5,s*.008,-.022),(-.236,.081,.099,9,s*.007,-.024),
           (-.139,.089,.109,11,s*.004,-.012),(-.117,.086,.105,9,s*.003,-.005)],
          [GUN,LACQUER,OXIDE],5,.953,s*41,.004)
    ring(s*.007,-.233,-.023,.081,.111,.026,GRIP,.002,22)
    ring(s*.007,-.233,-.023,.082,.112,.015,GREY,.002,22)
    ring(s*.009,-.309,-.026,.075,.085,.021,GRIP,.002,18)
    ring(s*.009,-.309,-.026,.076,.086,.009,FLAX,.0013,18)
    with at(pose((s*.079,-.233,-.023),ry=s*92)):
        block(0.,0.,.012,.076,.039,.022,LINER,.008,.002)
        buckle(.0,.0,.019,.063,.034,GUN,.005)
        strip(-.023,.0,.024,.0,.01956,.01,FLAX)
        clamp_link(.0,.0,.0197,s)
    with at(pose((s*.012,-.163,.095),rx=-13)):
        block(.0,.0,.007,.063,.084,.026,GUN,.014,.003)
        block(.0,-.003,.012,.054,.067,.017,IVORY,.008,.002)
        strip(-.018,.017,.018,.017,.01255,.014,GUN)
        label("M-07",.0,.017,.01293,.0071,IVORY,1.,.181)
        for j in range(3):
            y = -.018+j*.009
            strip(-.012,y,.012,y,.01258,.0037,OXIDE if j==2 else SLATE)
        wear(.0,-.029,.01253,.043,GUN,5)
        for k in (-1,1):
            screw(k*.022,-.019,.0121,.0029)
            stud(k*.019,.035,.007,.0026,TI)
    # Soft rear gaiter, buckled loop, silver identification tape.
    panel([(-.281,.068,.084,26,s*.009,-.023),(-.261,.072,.089,34,s*.008,-.022),
           (-.226,.074,.091,42,s*.007,-.021),(-.167,.081,.099,38,s*.005,-.019),
           (-.11,.079,.094,34,s*.004,-.012),(-.09,.075,.09,27,s*.002,-.008)],
          [GUN,GREY,GREY,WEB,FLAX],12,.91,180,.004)
    with at(pose((s*.006,-.165,-.117),ry=180)):
        block(.0,.0,.004,.069,.079,.026,GRIP,.011,.002)
        satin_patch(.0,.0,.008,.062,.066,GREY,FLAX)
        for j in range(3):
            strip(-.022,-.02+.009*j,.022,-.02+.009*j,.00861,.006,
                  WEB_RED if j==2 else MILK)
        strip(.0,.006,.0,.028,.00861,.025,GRIP)
        buckle(.0,.021,.013,.043,.024,TI,.0034)
        strip(-.012,.019,.012,.019,.0134,.006,BINDING)
        wear(.0,-.018,.00894,.044,FLAX,4)


def legs(side,s):
    with joint(side+"Leg",(s*.098,0,0),"Pelvis"):
        thigh_assembly(s)
    with joint(side+"Knee",(s*.01,-.412,.018),side+"Leg"):
        patella(s)
        greave(s)
    boot(side,s)


def mission_badge(x,y):
    """Embroidered Elysian Survey Corps insignia. Everything, including type,
    comes from the same vector stencil as the engraved instrument labels."""
    import numpy as np
    radius = np.hypot(x,y)
    angle = np.arctan2(x,y)
    rgb = np.broadcast_to(np.array((.012,.018,.026),dtype=np.float32),(*x.shape,3)).copy()
    h = np.zeros_like(x)
    flax = (.824,.767,.543)
    thread = (.612,.677,.601)
    fire = (.84,.172,.028)
    gold = (.867,.452,.092)
    blue = (.051,.242,.266)
    sky = (.029,.099,.149)
    navy = (.007,.013,.024)
    def stitch(mask,c,d=0.):
        rgb[mask] = c
        h[mask] = d
    def draw_line(x0,y0,x1,y1,w,c,d=.24):
        dx,dy = x1-x0,y1-y0
        den = max(dx*dx+dy*dy,.000001)
        t = np.clip(((x-x0)*dx+(y-y0)*dy)/den,0.,1.)
        stitch((x-x0-dx*t)**2+(y-y0-dy*t)**2<w*w,c,d)
    def around(word,amount,r,height,down=False):
        for i,char in enumerate(word):
            t = (i-(len(word)-1)*.5)*amount/len(word)
            if down:
                cx,cy = r*sin(t),-r*cos(t)
                a = t
            else:
                cx,cy = r*sin(t),r*cos(t)
                a = -t
            def char_pos(p,q):
                u,v = (int(p)-2)*height/6,(int(q)-3)*height/6
                return cx+cos(a)*u-sin(a)*v,cy+sin(a)*u+cos(a)*v
            for line in LETTERS.get(char,"").split():
                pts = [char_pos(p,q) for p,q in zip(line[::2],line[1::2])]
                for a1,b1 in zip(pts,pts[1:]):
                    draw_line(*a1,*b1,.0108,flax,.39)
    stitch(radius<.995,navy)
    stitch(radius<.969,gold,.17)
    stitch(radius<.912,navy)
    stitch(radius<.89,sky)
    stitch(radius<.865,navy,.073)
    stitch(radius<.652,thread,.18)
    stitch(radius<.627,sky)
    stitch((radius<.617)&(y<.193),blue,.073)
    # Planet, two rising moons and a needle of morning light.
    for a,b,r,c in ((-.222,.226,.221,fire),(.199,.427,.055,flax),(.315,.349,.026,gold)):
        stitch((x-a)**2+(y-b)**2<r*r,c,.127)
    limb = y-.174*x*x+.057*x
    stitch((radius<.619)&(limb<.108),gold,.184)
    stitch((radius<.619)&(limb<.082),sky,.206)
    stitch((radius<.619)&(limb<-.013),navy,.236)
    for j in range(3):
        stitch((radius<.614)&(abs(limb+.081+.057*j)<.008),blue,.298)
    # Original split-V insignia. It grows out of the night side of the planet.
    for sign in (-1,1):
        a,b = sign*.031,-.395
        c,d = sign*.387,.132
        draw_line(a,b,c,d,.037,flax,.369)
        draw_line(sign*.027,-.307,sign*.204,.089,.023,thread,.392)
        for t in (0.,.174,.348):
            stickx,sticky = sign*.768*cos(t),-.768*sin(t)
            stitch((x-stickx)**2+(y-sticky)**2<.025**2,fire,.34)
    for xy in ((.09,.266),(.412,.22),(-.49,.241)):
        a,b=xy
        draw_line(a,b-.032,a,b+.032,.006,thread)
        draw_line(a-.029,b,a+.029,b,.006,thread)
    around("HELION SURVEY",2.73,.764,.127)
    around("ELYSIAN 07",2.024,.768,.123,True)
    yarn = .47+.53*np.cos(415*radius-.73*np.sin(138*angle))
    rib = (.5+.5*np.cos(286*angle+22*radius))**1.7
    h += np.where(radius>.921,.231*rib,.137*yarn)
    rgb *= (1.-.12*yarn-.04*rib)[:,:,None]
    return rgb,h


def textile_normals():
    """Metric micro-surfaces. Four optical zones per 1024² atlas share a
    single draw over the pressure garment and a second over the hard shell."""
    import numpy as np
    n = 512
    y,x = np.indices((n,n),dtype=np.float32)
    u,v = tau*x/n,tau*y/n
    rng_map = np.random.default_rng(744103)
    def texture(material,name,buf,data,i):
        image = bpy.data.images.new(name,n*2,n*2,alpha=False)
        image.colorspace_settings.name = "Non-Color" if data else "sRGB"
        rgba = np.ones((n*2,n*2,4),dtype=np.float32)
        rgba[:,:,:3] = np.clip(buf,0.,1.)
        image.pixels.foreach_set(rgba.ravel())
        image.update()
        image.pack()
        node = material.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = image
        node.location = (-943,383-332*i)
        return node.outputs["Color"]
    def facet(m,name,layers):
        tree = m.node_tree
        nodes = tree.nodes
        link = tree.links.new
        p = nodes["Principled BSDF"]
        base,normal,values = [texture(m,name+suffix,layer,index!=0,index)
                              for index,(suffix,layer) in enumerate(zip((" Pigment",""," MR"),layers))]
        vc = next(node for node in nodes if node.type=="VERTEX_COLOR")
        vc.location = (-757,567)
        modulate = nodes.new("ShaderNodeMix")
        modulate.location=(-327,342)
        modulate.data_type = "RGBA"
        modulate.blend_type = "MULTIPLY"
        modulate.inputs[0].default_value = 1.
        link(base,modulate.inputs[6])
        link(vc.outputs["Color"],modulate.inputs[7])
        link(modulate.outputs[2],p.inputs["Base Color"])
        tangent = nodes.new("ShaderNodeNormalMap")
        tangent.location = (-305,-238)
        tangent.uv_map = "Metric"
        link(normal,tangent.inputs["Color"])
        link(tangent.outputs["Normal"],p.inputs["Normal"])
        packed = nodes.new("ShaderNodeSeparateColor")
        packed.location = (-509,-34)
        link(values,packed.inputs["Color"])
        link(packed.outputs["Green"],p.inputs["Roughness"])
        link(packed.outputs["Blue"],p.inputs["Metallic"])
    def noise(s):
        grid = rng_map.normal(0.,1.,(s+1,s+1)).astype(np.float32)
        a,b = x*s/n,y*s/n
        i,j = a.astype(np.int32),b.astype(np.int32)
        du,dv = a-i,b-j
        du,dv = du*du*(3.-2.*du),dv*dv*(3.-2.*dv)
        return ((1.-dv)*((1.-du)*grid[j,i]+du*grid[j,i+1])+
                dv*((1.-du)*grid[j+1,i]+du*grid[j+1,i+1])).astype(np.float32)
    for mater,name in ((fabric,"Pathfinder_Aramid"),(shell,"Pathfinder_Ceramic")):
        layers = [np.zeros((n*2,n*2,3),dtype=np.float32) for i in range(3)]
        for zone in range(4):
            rough = np.ones_like(x)
            metals = np.zeros_like(x)
            rng_tones = rng_map.normal(size=x.shape).astype(np.float32)
            dunes = .5*noise(7)+.33*noise(18)+.21*noise(41)+.137*noise(91)
            grit = .53*noise(216)+.47*rng_tones
            patina = np.minimum(np.maximum(.032-dunes*.074,0.)**1.39,.31)
            pitting = np.minimum(np.maximum(.64*grit-.71,0.)**1.371,.98)
            if mater==fabric:
                if zone==0:
                    # Ripstop grid over a plain warp and weft. Slight skew in
                    # the weave prevents the impression of a hard printed grid.
                    a = 109*u+.396*dunes
                    b = 113*v+1.966*np.sin(u)+.366*grit
                    bias = .58+.391*np.cos(a*.5)*np.sin(.5*b)
                    thread = np.cos(a)*bias+np.cos(b)*(1.-bias)
                    raised = np.maximum(0.,np.cos(21.*u+.117*dunes))**13
                    raised += np.maximum(0.,np.cos(19.*v+.183*dunes))**13
                    h = .217*thread+.189*raised+.046*grit+.107*dunes
                    albedo = .894+.069*thread+.047*raised+.03*grit-.87*patina-.163*pitting
                    rough = .776+.069*thread+.037*dunes
                elif zone==1:
                    # Diagonal load-bearing webbing with alternating twill.
                    twill = np.sin(u*115.-68.*v+.47*dunes)*np.cos(71*v)
                    rib = np.maximum(0.,np.sin(53.*u+.12*dunes))**5
                    stock = .57*np.cos(139*v)+.39*np.cos(99*u)
                    h = .254*twill+.196*rib+.157*stock+.047*grit
                    albedo = .822+.136*twill+.091*rib+.049*stock-.68*patina-.083*pitting
                    rough = .694+.091*stock+.041*grit
                elif zone==2:
                    # Raised alternating lozenges on rubberized palm and seal.
                    dot = np.maximum(0.,np.sin(44*(u-v))*np.sin(44*(u+v)))
                    edges = np.minimum(1.,dot*3.6)
                    h = .197*edges+.062*grit+.055*dunes
                    albedo = .852+.089*edges+.037*dunes-.224*pitting
                    rough = .558+.064*grit-.091*edges
                else:
                    albedo,h = mission_badge(2.*x/n-1.,2.*y/n-1.)
                    twill = np.sin(u*119.-24.*v)*np.cos(19.*u+78.*v)
                    h += .171*twill
                    albedo *= (.881+.124*twill+.024*grit)[:,:,None]
                    rough = .711+.085*twill
                if albedo.ndim==2:
                    albedo = np.stack((albedo,albedo-.266*patina,albedo-.47*patina),axis=-1)
            else:
                # Buried primer under sprayed ceramic, bead-blasted gunmetal,
                # machined titanium and high-visibility powder coating.
                rake = (0.,.11,.36,-.52)[zone]
                scratch = np.zeros_like(x)
                for _ in range((119,113,88,157)[zone]):
                    x0,y0 = rng_map.uniform(0.,n,2)
                    a = rake+rng_map.normal(0.,.386)
                    w = rng_map.uniform(.23,.72)
                    length = rng_map.uniform(2.4,22.)
                    k = int(length*1.72)+2
                    yy = slice(max(0,int(y0)-k),min(n,int(y0)+k))
                    xx = slice(max(0,int(x0)-k),min(n,int(x0)+k))
                    du,dv = x[yy,xx]-x0,y[yy,xx]-y0
                    across = du*cos(a)+dv*sin(a)
                    along = dv*cos(a)-du*sin(a)
                    scratch[yy,xx] += np.exp(-((along/length)**2+(across/w)**2))
                abrade = np.minimum(1.,scratch+pitting*.204)
                brush = np.sin(199.*u+.31*dunes)+.27*np.cos(173.*u)
                grain = (.042,.076,.025,.052)[zone]
                h = .027*dunes+grain*grit-.143*abrade
                rough = (.378,.487,.302,.383)[zone]+.067*dunes+.039*grit+.176*abrade
                metals = (.127,.493,.812,.233)[zone]+.157*abrade
                base = .923+.021*grit+.021*dunes-.162*abrade-.746*patina
                if zone==2:
                    h += .057*brush
                    base += .048*brush
                    rough += .064*brush
                albedo = np.stack((base,base-.19*patina,base-.51*patina),axis=-1)
            dy,dx = np.gradient(h)
            normal = np.stack((-dx,-dy,np.ones_like(h)),axis=-1)
            normal /= np.linalg.norm(normal,axis=-1,keepdims=True)
            data = np.stack((np.ones_like(h),rough,metals),axis=-1)
            a,b = zone%2*n,zone//2*n
            for layer,arr in zip(layers,(albedo,np.round(normal*64.+64.)/128.,np.round(data*76.)/76.)):
                layer[b:b+n,a:a+n] = arr
        facet(mater,name,layers)


def zone_for(paint):
    material,pigment = paint
    if material==fabric:
        if paint==HERALDRY:
            return 3
        if paint in (BLACK,GRIP,LINER):
            return 2
        if paint in (FLEX,PAD,GREY,WEB,BINDING,SAFFRON,WEB_RED):
            return 1
        return 0
    if paint in (TI,STEEL,DURAL,BRASS,WOODSMOKE):
        return 2
    if paint in (ORANGE,OCHRE,RED,OXIDE):
        return 3
    return 0 if sum(pigment)>1.16 else 1


def microdetail(obj):
    """Metric UV scale, local contact shadows and use marks in baked pigment."""
    from mathutils.bvhtree import BVHTree
    part = joints[obj.name]
    mesh = obj.data
    coords = [v.co.copy() for v in mesh.vertices]
    tree = BVHTree.FromPolygons(coords,[tuple(f.vertices) for f in mesh.polygons])
    uv = mesh.uv_layers.new(name="Metric")
    colors = mesh.color_attributes["Pigment"].data
    centre = sum((Vector(v) for v in obj.bound_box),Vector())*.125
    scale = max(obj.dimensions)*1.087
    samples = {}
    near_ground = obj.name.endswith(("Knee","Ankle"))
    for f in mesh.polygons:
        material = mesh.materials[f.material_index]
        zone = zone_for(part.paints[f.index])
        offset_u,offset_v = (zone%2)*.5+.25,(zone//2)*.5+.25
        normal = f.normal
        midpoint = f.center
        major = max(range(3),key=lambda j: abs(normal[j]))
        u,v = (major+1)%3, (major+2)%3
        axis = normal.orthogonal().normalized()
        cross = normal.cross(axis)
        rays = [normal]+[normal*.56+.83*w for w in (axis,-axis,cross,-cross)]
        binormal = tuple(round(v*8.) for v in normal)
        for corner in f.loop_indices:
            idx = mesh.loops[corner].vertex_index
            p = coords[idx]
            if idx in part.patch_uv:
                a,b = part.patch_uv[idx]
                uv.data[corner].uv = .75+.25*a,.75+.25*b
            else:
                q = p-centre
                uv.data[corner].uv = offset_u+.5*q[u]/scale,offset_v+.5*q[v]/scale
            if material not in (shell,fabric):
                continue
            key = idx,binormal
            if key not in samples:
                start = p.lerp(midpoint,.043)+normal*.00022
                shade = 1.
                for ray in rays:
                    d = tree.ray_cast(start,ray,.046)[3]
                    if d is not None:
                        shade -= .141*(1-d/.046)
                x,y,z = p
                rub = .5+.25*sin(67*x+17*y+8*z)+.25*sin(98*z+52*y+sin(62*x))
                dirt = .5+.5*sin(219*x+50*y+105*z+sin(81*y+71*z))
                shade *= .982-.077*rub*rub-.064*dirt**3
                dust = .013*(rub + dirt*dirt)
                if near_ground:
                    shade *= .922-.145*rub
                    dust += (.087+.155*dirt**3)*(.5+.5*rub)
                samples[key] = (shade,dust)
            shade,dust = samples[key]
            rgba = colors[corner].color
            colors[corner].color = (*(max(.002,c*shade*(1.-dust)+soil*dust)
                for c,soil in zip(rgba[:3],(.161,.105,.067))),1.)


def demonstration(name):
    """Pose rigid pivots using Godot's local YXZ axes. All rotations in degrees."""
    def turn(key, x=0, y=0, z=0):
        obj = joints[key].obj
        obj.rotation_mode='QUATERNION'
        obj.rotation_quaternion=(Matrix.Rotation(radians(y),3,'Z')
                                 @ Matrix.Rotation(radians(x),3,'X')
                                 @ Matrix.Rotation(radians(z),3,(0,-1,0))).to_quaternion()
        if key=="Neck":
            # The neck telescopes inside the textile seal as the cervical
            # spine extends. This is a preview pose, never an exported scale.
            t = max(0.,min(1.,(abs(radians(x))-.22)/.66))
            obj.location.z = .457+.072*t*t*(3.-2*t)
    for key in joints:
        turn(key)
    hip = joints["Pelvis"].obj
    hip.location = TO_BLENDER @ Vector((0,.904,0))
    joints["Neck"].obj.hide_render = False
    if name not in ("neutral","source"):
        for side,s in (("Left",1),("Right",-1)):
            turn(side+"Arm",.25,.0,-3.552*s)
            turn(side+"Elbow",6.016)
            for i, key in enumerate(("Index","Middle","Ring","Little","Thumb")):
                turn(side+key,0.,0.,(6.,8.,8.,9.,3.)[i]*s)
    if name=="stride":
        turn("Pelvis",0,-6,2)
        turn("Torso",-7,11,-2)
        turn("Neck",4.58,-2)
        turn("LeftLeg",35)
        turn("LeftKnee",-25)
        turn("LeftAnkle",-10)
        turn("RightLeg",-12)
        turn("RightKnee",-36)
        turn("RightAnkle",36)
        turn("LeftArm",-21,0,-6)
        turn("LeftElbow",28)
        turn("RightArm",27,0,6)
        turn("RightElbow",28)
        bpy.context.view_layer.update()
        hip.location.z -= min((o.obj.matrix_world@p.co).z for o in joints.values()
                              if o.name.endswith("Ankle") for p in o.obj.data.vertices)
    elif name=="EVA":
        turn("Pelvis",-31,8,-14)
        turn("Torso",-9,-9,5)
        turn("Neck",21,-23,10)
        turn("LeftLeg",55,19,-18)
        turn("LeftKnee",-79)
        turn("LeftAnkle",17)
        turn("RightLeg",16,-9,7)
        turn("RightKnee",-46)
        turn("RightAnkle",-8)
        turn("LeftArm",67,21,-24)
        turn("LeftElbow",42)
        turn("LeftWrist",4,13,-8)
        turn("RightArm",43,-11,32)
        turn("RightElbow",59)
        turn("RightWrist",13,-12,-11)
        for i, key in enumerate(("Index","Middle","Ring","Little")):
            turn("Left"+key,0,0,14+i*6)
            turn("Right"+key,0,0,-14-i*4)
    elif name in ("palms","pov"):
        turn("LeftArm",28,0,-9.28)
        turn("LeftElbow",59)
        turn("LeftWrist",7,19.5,-6.59)
        turn("RightArm",28,0,9.28)
        turn("RightElbow",72.77)
        turn("RightWrist",7,-19.5,-6.59)
        if name=="pov":
            joints["Neck"].obj.hide_render = True
    elif name=="sunlit":
        turn("Torso",-2,3)
        turn("Neck",5,-13,-4)
        turn("LeftElbow",12)
        turn("RightElbow",9)
    elif name=="swim":
        hip.location.z = .936
        turn("Pelvis",-66.5,2.4,4.2)
        turn("Torso",1.3,-2.,-3.)
        turn("Neck",48.13,.91,-4.2)
        turn("LeftLeg",14.,-4.81,-7.85)
        turn("RightLeg",-5.,4.81,7.85)
        turn("LeftKnee",-35.)
        turn("RightKnee",-2.5)
        turn("LeftAnkle",-38.,0,-2.98)
        turn("RightAnkle",-38.,0,2.98)
        turn("LeftArm",131.21,10.89,-25.79)
        turn("RightArm",21.77,-10.89,25.79)
        turn("LeftElbow",22.35,-8.02)
        turn("RightElbow",67.61,8.02)
        turn("LeftWrist",7.45,0.,8.02)
        turn("RightWrist",-13.18,0.,-8.02)
    elif name in ("high","low","high_base","low_base","extended"):
        tilt = 56.15 if name=="extended" else (39.535 if name.startswith("high") else -36.096)
        turn("Neck",tilt)
        if name.endswith("_base"):
            joints["Neck"].obj.location.z = .457
    bpy.context.view_layer.update()


def studio_world():
    """Procedural horizon and sky for the visor. Studio-only, no baked lights."""
    env = scene.world = bpy.data.worlds.new("Polar twilight")
    tree = env.node_tree
    link = tree.links.new
    def node(kind,pos):
        n = tree.nodes.new("ShaderNode"+kind)
        n.location = pos
        return n
    def math(operation,x,y,pos):
        n = node("Math",pos)
        n.operation = operation
        for i,k in enumerate((x,y)):
            if isinstance(k,float):
                n.inputs[i].default_value = k
            else:
                link(k,n.inputs[i])
        return n.outputs[0]
    def gradient(value,points,pos):
        curve = node("ValToRGB",pos)
        markers = curve.color_ramp.elements
        markers.remove(markers[1])
        for i,(p,c) in enumerate(points):
            m = markers.new(p) if i else markers[0]
            m.position = p
            m.color = (*c,1.)
        link(value,curve.inputs[0])
        return curve.outputs[0]
    coords = node("TexCoord",(-1760,183))
    z = node("SeparateXYZ",(-1500,540))
    link(coords.outputs["Generated"],z.inputs[0])
    noise = node("TexNoise",(-1540,-52))
    noise.inputs["Scale"].default_value = 4.7
    noise.inputs["Detail"].default_value = 5.
    noise.inputs["Roughness"].default_value = .679
    link(coords.outputs["Generated"],noise.inputs["Vector"])
    scale = math("MULTIPLY",z.outputs["Z"],.5,(-1280,498))
    camera = math("ADD",scale,.5,(-1030,535))
    horizon = math("ADD",scale,.433,(-1030,328))
    terrain = math("MULTIPLY",noise.outputs["Fac"],.137,(-1250,95))
    ridge = math("ADD",terrain,horizon,(-828,203))
    sky = gradient(ridge,(
        (.0,(.031,.026,.021)),(.15,(.106,.084,.061)),(.36,(.191,.125,.081)),
        (.446,(.057,.042,.038)),(.461,(.093,.081,.075)),(.467,(.023,.022,.021)),
        (.479,(.039,.039,.037)),(.49,(.071,.055,.046)),(.495,(.12,.083,.061)),
        (.498,(1.8,1.05,.55)),(.519,(1.1,.78,.54)),(.614,(.212,.327,.518)),
        (.801,(.063,.128,.241)),(1.,(.043,.061,.099))),(-585,183))
    backdrop = gradient(camera,(
        (.0,(.018,.027,.039)),(.367,(.055,.084,.112)),
        (.509,(.038,.059,.084)),(.715,(.014,.026,.051)),(1.,(.008,.015,.022))),
        (-580,545))
    path = node("LightPath",(-299,755))
    mix = node("MixRGB",(-251,258))
    link(path.outputs["Is Camera Ray"],mix.inputs[0])
    link(sky,mix.inputs[1])
    link(backdrop,mix.inputs[2])
    bg = tree.nodes["Background"]
    link(mix.outputs[0],bg.inputs["Color"])
    bg.inputs["Strength"].default_value = .72


def preview(editable=False):
    """Render the reimported GLB. The optional editable scene keeps the original meshes."""
    rig = bpy.data.collections.new("Inspection rig")
    scene.collection.children.link(rig)
    studio_world()
    scene.render.engine = "CYCLES"
    scene.cycles.device = 'CPU'
    scene.render.threads_mode = 'FIXED'
    scene.render.threads = 2
    scene.cycles.samples = 2 if args.quick else 6
    scene.cycles.use_denoising = True
    scene.cycles.denoising_use_gpu = False
    scene.cycles.max_bounces = 3
    scene.cycles.diffuse_bounces = 1
    scene.cycles.glossy_bounces = 2
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"

    def point(obj, pos, target):
        obj.location = TO_BLENDER @ Vector(pos)
        obj.rotation_euler = (TO_BLENDER @ (Vector(target)-Vector(pos))).to_track_quat('-Z','Y').to_euler()

    def area(name,pos,target,power,size,color,height=None):
        lamp = bpy.data.lights.new(name,"AREA")
        lamp.energy,lamp.color,lamp.shape,lamp.size = power,color,"DISK",size
        if height:
            lamp.shape = 'RECTANGLE'
            lamp.size_y = height
        obj = bpy.data.objects.new(name, lamp)
        rig.objects.link(obj)
        point(obj,pos,target)
        return lamp

    key = area("Late sun",(-1.68,2.4,1.73),(0,1.09,0),153,.653,(1.,.762,.524))
    fill = area("Blue bounce",(1.52,1.51,.91),(0,1.16,0),53,.29,(.566,.741,1.),2.3)
    rim = area("Limb light",(.6,2.31,-1.62),(0,1.18,0),146,.73,(.56,.81,1.))
    aft = area("Port warm",(-1.47,.93,-1.23),(0,.75,0),68,.7,(1.,.51,.22))
    area("Deck bounce",(.3,.08,1.73),(0,.95,0),12,1.43,(.68,.74,.822))
    # A finite studio pad gives real contact shadows without hiding the horizon.
    floor = bpy.data.meshes.new("Landing plate")
    floor.from_pydata([(-33.,-33.,-.00018),(33.,-33.,-.00018),(33.,33.,-.00018),
                       (-33.,33.,-.00018)],[],[(0,1,2,3)])
    floor.update()
    ground = bpy.data.objects.new("Shadow pad",floor)
    rig.objects.link(ground)
    mat = bpy.data.materials.new("Deck | carbon")
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (.033,.043,.056,1.)
    bsdf.inputs["Roughness"].default_value = .749
    bsdf.inputs["Metallic"].default_value = .196
    floor.materials.append(mat)
    camera = bpy.data.cameras.new("Portrait")
    scene.camera = bpy.data.objects.new("Portrait",camera)
    rig.objects.link(scene.camera)
    camera.sensor_fit = 'VERTICAL'
    camera.clip_start = .036
    camera.clip_end = 51

    def aim_camera(pos,target,height,size):
        camera.lens = camera.sensor_height*(Vector(pos)-Vector(target)).length/height
        point(scene.camera,pos,target)
        scene.render.resolution_x,scene.render.resolution_y = size

    profiles = {
        "front":("standing",(1.32,1.29,3.54),(0,.882,0),1.979,(1030,1450)),
        "side":("neutral",(-2.74,1.01,1.08),(0,.869,-.04),2.02,(1030,1450)),
        "back":("stride",(-1.27,1.37,-3.35),(0,.87,-.08),2.024,(1030,1450)),
        "pack":("standing",(.42,1.52,-2.62),(0,1.247,-.168),.787,(1152,1160)),
        "face":("standing",(1.22,1.662,2.05),(.027,1.507,.04),.569,(1440,1120)),
        "crest":("standing",(1.183,1.56,.533),(.264,1.386,.053),.286,(1256,1004)),
        "chest":("standing",(-.41,1.51,1.53),(0.,1.227,.122),.504,(1256,1004)),
        "field":("standing",(-.259,.91,1.63),(0.,.709,.042),.507,(1256,1004)),
        "boots":("standing",(.593,.385,1.03),(0.,.156,.039),.461,(1200,940)),
        "EVA":("EVA",(2.75,1.34,2.1),(0,.885,.03),1.886,(1460,1190)),
        "swim":("swim",(3.17,1.59,1.41),(.0,1.012,.12),1.693,(1664,1080)),
        "hands":("palms",(.706,1.33,.75),(.31,1.21,.395),.358,(1120,870)),
        "pov":("pov",(0,1.58,.129),(0,1.129,.689),.986,(1440,810)),
        "sunlit":("sunlit",(1.34,1.471,2.149),(.012,1.379,.023),.862,(1584,1080)),
    }
    for pose_id in ("high","high_base","low","low_base","extended"):
        profiles[pose_id] = (pose_id,(2.21,1.556,.507),(.0,1.506,.0),.667,(1060,974))
    aim_camera(*profiles["front"][1:])
    scene.render.filepath="//pathfinder-mk2-front.png"
    if editable:
        for screen in bpy.data.screens:
            for viewport in screen.areas:
                if viewport.type == "VIEW_3D":
                    space = viewport.spaces.active
                    space.region_3d.view_perspective="CAMERA"
                    space.shading.color_type="VERTEX"
                    space.overlay.show_overlays=False
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()),compress=True)
        return
    folder = args.preview.resolve()
    folder.mkdir(exist_ok=True,parents=True)
    views = args.views or (["front"] if args.quick else
                           ["front","back","sunlit","face","pack","hands","EVA","pov"])
    for view in views:
        name,pos,focus,height,size = profiles[view]
        demonstration(name)
        ground.hide_render = view not in ("front","side","back","boots")
        key.color = (1.,.595,.279) if view=="sunlit" else (1.,.762,.524)
        key.energy = 235 if view=="sunlit" else 153
        fill.energy = 27 if view=="sunlit" else 53
        rim.energy = 95 if view=="sunlit" else 146
        aft.energy = 119 if view=="sunlit" else 68
        if args.quick:
            size = tuple(round(v*.64) for v in size)
        aim_camera(pos,focus,height,size)
        scene.render.filepath = str(folder / ("pathfinder-mk2-"+view+".png"))
        bpy.ops.render.render(write_still=True)


def validate_reimport(path,count):
    """Check the actual deployed meshes and material inputs in a clean scene."""
    global scene
    from math import isfinite
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 2
    bpy.ops.import_scene.gltf(filepath=str(path),merge_vertices=False)
    bpy.context.view_layer.update()
    assert set(o.name for o in scene.objects)==set(joints)
    low,high = [float("inf")]*3,[float("-inf")]*3
    tiny = triangles = 0
    for part in joints.values():
        obj = part.obj = scene.objects[part.name]
        assert (obj.parent.name if obj.parent else None)==part.parent
        assert (obj.location-TO_BLENDER@Vector(part.offset)).length<.000002
        assert (obj.scale-Vector((1,1,1))).length<.00001
        assert abs(obj.matrix_local.to_quaternion().w)>.999999
        if obj.type!="MESH":
            continue
        mesh = obj.data
        mesh.calc_loop_triangles()
        assert len(mesh.uv_layers)==1 and len(mesh.color_attributes)==1
        assert not mesh.validate(verbose=True),part.name
        triangles += len(mesh.loop_triangles)
        tiny += sum(t.area < 1.e-12 for t in mesh.loop_triangles)
        for v in mesh.vertices:
            p = obj.matrix_world@v.co
            for i,c in enumerate((p.x,p.z,-p.y)):
                assert isfinite(c)
                low[i] = min(c,low[i])
                high[i] = max(c,high[i])
    assert abs(low[1])<.000002 and abs(high[1]-1.75)<.000002
    assert triangles==count and tiny==0,(triangles,count,tiny)
    for m in bpy.data.materials:
        if m.name.startswith("PF |"):
            nodes = m.node_tree.nodes
            p = next(n for n in nodes if n.type=="BSDF_PRINCIPLED")
            assert p.inputs["Base Color"].is_linked
            if m.name in ("PF | aramid and boots","PF | satin ceramic"):
                assert all(p.inputs[k].is_linked for k in ("Metallic","Roughness","Normal"))
                images = set(n.image for n in nodes if n.type=="TEX_IMAGE")
                assert len(images)==3 and all(tuple(im.size)==(1024,1024) for im in images)
                assert any(n.type in ("VERTEX_COLOR","ATTRIBUTE") for n in nodes)
    for name in ("stride","EVA","swim","palms","high","low","extended","neutral"):
        demonstration(name)
        for part in joints.values():
            assert abs(part.obj.matrix_world.to_3x3().determinant()-1.)<.00001
    print("[Pathfinder] reimport verified",triangles,"triangles, 26 transforms, 8 poses, 6 x 1024² maps")
    print("[Pathfinder] metre bounds +Y up, -Z forward",low,high)


def publish():
    for obj in joints.values():
        obj.build()
    bpy.context.view_layer.update()
    if not args.geometry_only:
        textile_normals()
    count = 0
    for obj in joints.values():
        if obj.obj.type == 'MESH':
            if not args.geometry_only:
                microdetail(obj.obj)
            obj.obj.data.calc_loop_triangles()
            tris = len(obj.obj.data.loop_triangles)
            print(obj.name,tris,"triangles",len(obj.obj.data.materials),"finishes")
            count += tris
    # Catch unit, orientation or hierarchy regressions before writing any file.
    heights = [(o.obj.matrix_world @ p.co).z for o in joints.values() if o.obj.type=="MESH"
               for p in o.obj.data.vertices]
    assert abs(min(heights)) < .00001 and abs(max(heights)-1.75) < .00001
    assert len(joints)==26 and count<=170000
    assert sum(len(o.obj.data.materials) for o in joints.values() if o.obj.type=="MESH") < 45
    print("[Pathfinder]",count,"triangles",min(heights),"to",max(heights),"metres")
    if args.geometry_only:
        return
    with TemporaryDirectory(prefix="suit-") as directory:
        path = Path(directory)/OUT.name if args.check_only else OUT
        bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",
            export_yup=True,use_active_scene=True,export_animations=False,
            export_vertex_color="ACTIVE",export_texcoords=True)
        with path.open("rb") as f:
            f.seek(12)
            size,kind = struct.unpack("<I4s",f.read(8))
            assert kind==b"JSON"
            doc=json.loads(f.read(size))
        print("MAPS",[(im["name"],doc["bufferViews"][im["bufferView"]]["byteLength"]) for im in doc["images"]])
        assert len(doc["images"])==6
        assert not doc.get('cameras') and not doc.get('animations')
        assert len(doc["nodes"])==len(joints)
        primitives=[p for mesh in doc["meshes"] for p in mesh["primitives"]]
        assert all("COLOR_0" in p["attributes"] for p in primitives)
        assert count<=170000 and len(primitives)<45
        print("[Pathfinder] GLB",path,path.stat().st_size,"bytes,",len(primitives),"draws")
        if args.blend:
            preview(editable=True)
        validate_reimport(path,count)
        if args.preview:
            preview()


pelvis()
torso()
helmet()
for side, sign in (("Left",1),("Right",-1)):
    arms(side, sign)
    legs(side, sign)
publish()
