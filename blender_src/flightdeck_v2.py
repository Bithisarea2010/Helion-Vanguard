"""Helion Vanguard • Tycho pattern flight deck, revision 2.

Author the original GLB in a clean Blender 5.2 process:
    blender -b --factory-startup --python-exit-code 1 --python blender_src/flightdeck_v2.py
Optional arguments after --:
    --blend blender_src/flightdeck_v2.blend   editable model and pilot camera
    --preview /absolute/dir           render through the pilot camera and from the cabin
    --quick                           small preview, skip extra angles
    --check-only                      preview without writing the project asset

The assembly's rest origin is the pilot's eye. Coordinates below are in metres,
right/up/aft. They are mapped into Blender's Z-up system once per node. A final
glTF export brings them back to +Y up, -Z forward. Intended vertical FOV is 68°.
The screens are independent quads with a +Z normal and top-left glTF UV origin.
    ScreenCenter                   380 × 166 mm
    ScreenPort / ScreenStarboard   300 × 168.75 mm
The needles sit inside inclined dial frames. Change only local Z rotation,
from +120° at zero to -120° at full scale. Yoke pitches about X, its child
YokeWheel banks about Z. Throttle pitches about X. Tested travel is ±0.16,
±0.35 and ±0.34 radians respectively.
No external textures, fonts or other asset dependencies.
"""
import argparse
import json
from itertools import product
import random
import struct
import sys
from contextlib import contextmanager
from math import cos, sin, tau, radians, sqrt, tan
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a standalone Blender background job with --factory-startup.")

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/flightdeck_v2.glb"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--blend", type=Path)
parser.add_argument("--preview", type=Path)
parser.add_argument("--quick", action="store_true")
parser.add_argument("--check-only", action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Tycho flight deck"
scene.unit_settings.system = "METRIC"
rng = random.Random(25307)
ZERO = (0, 0, 0)
TO_BLENDER = Matrix.Rotation(tau / 4, 4, "X")


def pose(pos=ZERO, *, rx=0, ry=0, rz=0):
    return (Matrix.Translation(pos) @ Matrix.Rotation(radians(ry), 4, 'Y')
            @ Matrix.Rotation(radians(rx), 4, 'X') @ Matrix.Rotation(radians(rz), 4, 'Z'))


def local_axes(right, up, front):
    return Matrix((right, up, front)).transposed().to_4x4()


def aim(start, end):
    forward = (Vector(end) - Vector(start)).normalized()
    right = Vector((0, 1, 0) if abs(forward.y) < .96 else (0, 0, 1)).cross(forward).normalized()
    return Matrix.Translation(start) @ local_axes(right, forward.cross(right), forward)


def shader(name, metal, rough, glow=None, strength=1):
    m = bpy.data.materials.new(name)
    m.use_backface_culling = True
    n = m.node_tree.nodes
    p = n.get("Principled BSDF")
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    if name.endswith('glass'):
        p.inputs['Specular IOR Level'].default_value = .035
    if glow:
        p.inputs["Emission Color"].default_value = (*glow, 1)
        p.inputs["Emission Strength"].default_value = strength
    ink = n.new("ShaderNodeVertexColor")
    ink.layer_name = "Finish"
    ink.location = (-400, 200)
    m.node_tree.links.new(ink.outputs["Color"], p.inputs["Base Color"])
    return m


# Shared finishes. Pigments and local soiling are stored in glTF COLOR_0.
enamel = shader("FD | powder coat", .30, .42)
rubber = shader("FD | woven grips and elastomer", .025, .67)
alloy = shader("FD | vapour-deposited metal", .76, .31)
print_mat = shader("FD | photoluminescent legends", .1, .52, (.13, .18, .19), .48)
ice = shader("FD | frost guides", .12, .29, (.26, .8, 1), 2.45)
warm = shader("FD | sodium guides", .15, .29, (1, .32, .036), 2.1)
idle = shader("FD | powered glass", .07, .64, (.008, .053, .071), 1)
BLACK = rubber, (.005, .008, .013)
GRIP = rubber, (.020, .025, .030)
PAD = rubber, (.043, .055, .061)
JET = enamel, (.014, .022, .029)
NAVY = enamel, (.030, .047, .062)
SLATE = enamel, (.069, .092, .114)
STONE = enamel, (.133, .160, .168)
BONE = enamel, (.52, .51, .442)
AMBER = enamel, (.77, .188, .019)
RED = enamel, (.54, .039, .017)
INDIGO = alloy, (.042, .061, .080)
GUN = alloy, (.107, .145, .182)
TI = alloy, (.255, .305, .321)
STEEL = alloy, (.48, .54, .56)
BRASS = alloy, (.53, .265, .093)
INK = print_mat, (.56, .63, .63)
FADE = print_mat, (.215, .275, .293)
CYAN = ice, (.085, .34, .41)
GOLD = warm, (.42, .103, .017)
LCD = idle, (.003, .014, .022)


def tint(paint, gain):
    return paint[0], tuple(min(c * gain, 1.0) for c in paint[1])


class Batch:
    """One indexed mesh per rigid assembly. No per-button scene nodes."""

    def __init__(self, name, matrix, parent=None):
        self.name = name
        self.matrix = matrix
        self.parent = parent
        self.vertices, self.faces, self.paints, self.smooth = [], [], [], []
        self.uv = None
        self.object = None

    def add(self, verts, faces, paint, smooth=False):
        start = len(self.vertices)
        self.vertices.extend(frame @ Vector(p) for p in verts)
        for i, face in enumerate(faces):
            self.faces.append(tuple(j + start for j in face))
            self.paints.append(paint[i] if isinstance(paint, list) else paint)
            self.smooth.append(smooth[i] if isinstance(smooth, list) else smooth)

    def mesh(self):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata([TO_BLENDER @ v for v in self.vertices], [], self.faces)
        if mesh.validate(verbose=True):
            raise RuntimeError("Invalid generated geometry in " + self.name)
        mesh.update()
        mats = list(dict.fromkeys(m for m, rgb in self.paints))
        for m in mats:
            mesh.materials.append(m)
        colors = mesh.color_attributes.new(name="Finish", type="BYTE_COLOR", domain="CORNER")
        for f, (m, rgb), smooth in zip(mesh.polygons, self.paints, self.smooth):
            f.material_index = mats.index(m)
            f.use_smooth = smooth
            for i in f.loop_indices:
                colors.data[i].color = (*rgb, 1)
        if self.uv:
            tex = mesh.uv_layers.new(name="Panel")
            for corner in mesh.loops:
                tex.data[corner.index].uv = self.uv[corner.vertex_index]
        obj = self.object = bpy.data.objects.new(self.name, mesh)
        scene.collection.objects.link(obj)
        if self.parent is not None:
            obj.parent = self.parent.object
        obj.matrix_local = TO_BLENDER @ self.matrix @ TO_BLENDER.inverted()
        return obj


frame = Matrix.Identity(4)
body = active = Batch("FlightDeck", frame)
batches = [body]


@contextmanager
def at(matrix):
    global frame
    previous = frame
    frame = frame @ matrix
    try:
        yield
    finally:
        frame = previous


@contextmanager
def part(name, matrix, parent=False):
    """Use a separate local origin for a control or display."""
    global active, frame
    previous, base = active, frame
    active = Batch(name, base @ matrix, previous if parent else None)
    batches.append(active)
    frame = Matrix.Identity(4)
    try:
        yield
    finally:
        active, frame = previous, base


def bridge(n, layers, closed=True, outward=True):
    faces = []
    for layer in range(layers - 1):
        a = layer * n
        for i in range(n if closed else n - 1):
            b = a + (i + 1) % n
            f = (a + i, b, b + n, a + i + n)
            faces.append(f if outward else f[::-1])
    return faces


def perimeter(w, h, cut=0):
    a, b = .5 * w, .5 * h
    c = min(cut, a * .98, b * .98)
    if not c:
        return [(-a, -b), (a, -b), (a, b), (-a, b)]
    return [(-a+c, -b), (a-c, -b), (a, -b+c), (a, b-c),
            (a-c, b), (-a+c, b), (-a, b-c), (-a, -b+c)]


def plate(points, z, depth, paint, bevel=0, *, lip=None):
    """Extrude a shaped face with a mitred highlight around the camera side."""
    p = [Vector(v) for v in points]
    if sum(a.x*b.y - b.x*a.y for a, b in zip(p, p[1:] + p[:1])) < 0:
        p.reverse()
    n = len(p)
    verts = [(a.x, a.y, z-depth) for a in p] + [(a.x, a.y, z-bevel) for a in p]
    faces = [tuple(reversed(range(n)))] + bridge(n, 2)
    paints = [tint(paint, .67)] + [tint(paint, .81)]*n
    if bevel:
        def inward(a):
            return Vector((-a.y, a.x)).normalized()
        offsets = []
        for i, v in enumerate(p):
            first, second = inward(v - p[i-1]), inward(p[(i+1) % n] - v)
            inset = (first + second) * (bevel / max(.3, 1 + first.dot(second)))
            offsets.append(inset)
        # Wider fillets catch two highlights. Screw heads and switch caps get
        # one simple bevel, so a row of tiny keys doesn't waste geometry.
        layers = [(.293,.293),(1.,0.)] if bevel>=.004 else [(1.,0.)]
        for j,(scale,dz) in enumerate(layers):
            for v,offset in zip(p,offsets):
                a = v + scale*offset
                verts.append((a.x,a.y,z-bevel*dz))
            faces += [tuple(k+n*(j+1) for k in f) for f in bridge(n,2)]
            paints += [lip or tint(paint, 1.12+.11*j)] * n
    faces.append(tuple(range(len(verts)-n, len(verts))))
    active.add(verts, faces, paints + [paint])


def block(x, y, z, w, h, d, paint, cut=0, bevel=0, lip=None):
    plate([(x+a, y+b) for a, b in perimeter(w, h, cut)], z, d, paint, bevel, lip=lip)


def trim(x, y, z, w, h, width, paint, cut=0, rise=0):
    outer = perimeter(w, h, cut)
    inner = perimeter(w-2*width, h-2*width, max(cut-.55*width, .0001) if cut else 0)
    verts = [(x+a,y+b,z-rise) for a,b in outer] + [(x+a,y+b,z) for a,b in inner]
    active.add(verts, bridge(len(outer), 2), paint)


def strip(x1, y1, x2, y2, z, width, paint):
    length = max(.00001, sqrt((x1-x2)**2 + (y1-y2)**2))
    nx, ny = (y1-y2)*.5*width/length, (x2-x1)*.5*width/length
    active.add([(x1-nx,y1-ny,z),(x2-nx,y2-ny,z),(x2+nx,y2+ny,z),(x1+nx,y1+ny,z)],
               [(0,1,2,3)], paint)


def disc(x, y, z, r, depth, paint, n=16, bevel=0, side=None):
    """A turned cylinder with smooth walls and hard cap normals."""
    profile = [(r, z-depth), (r, z-bevel)]
    if bevel:
        profile.append((r-bevel, z))
    pts = [(x+radius*cos(i*tau/n), y+radius*sin(i*tau/n), level)
           for radius, level in profile for i in range(n)]
    walls = bridge(n, len(profile))
    faces = [tuple(reversed(range(n)))] + walls + [tuple(range(len(pts)-n,len(pts)))]
    colors = [paint] + [side or tint(paint, .84)] * n
    if bevel:
        colors += [tint(paint, 1.27)]*n
    active.add(pts, faces, colors + [paint], [False] + [n >= 12]*len(walls) + [False])


def arc(x, y, z, r, width, paint, n=24, start=0, end=360, rise=0):
    # Positive dial angles start at twelve and proceed clockwise.
    points = []
    for i in range(n+1):
        a = radians(start + (end-start)*i/n)
        points.extend([(x+t*sin(a), y+t*cos(a), h) for t,h in [(r,z-rise),(r-width,z)]])
    faces = [(i,i+1,i+3,i+2) for i in range(0,n*2,2)]
    active.add(points, faces, paint)


def line3(start, end, radius, paint, n=10):
    with at(aim(start, end)):
        length = (Vector(end)-Vector(start)).length
        disc(0, 0, length, radius, length, paint, n)


def hose(path, radius, paint, steps=4, n=8):
    """Centrally supported spline with a parallel-transported cross section."""
    p = [Vector(v) for v in path]
    p = [p[0]] + p + [p[-1]]
    curve = []
    for k in range(len(p)-3):
        a, b, c, d = p[k:k+4]
        for j in range(steps):
            t = j/steps
            curve.append(b + .5*((c-a)*t + (2*a-5*b+4*c-d)*t*t + (3*b-a-3*c+d)*t**3))
    curve.append(p[-1])
    pts, right = [], None
    for i, v in enumerate(curve):
        tangent = (curve[min(i+1,len(curve)-1)] - curve[max(i-1,0)]).normalized()
        if right is None:
            right = Vector((0,1,0) if abs(tangent.y) < .9 else (0,0,1)).cross(tangent)
        up = tangent.cross(right).normalized()
        right = up.cross(tangent)
        pts.extend(v + radius*(cos(j*tau/n)*right + sin(j*tau/n)*up) for j in range(n))
    active.add(pts, bridge(n,len(curve)), paint, True)


# Single-line vector lettering, drawn for this model on a four-by-six grid.
# Each glyph is a list of pen paths. The ink stays sharp during free-look.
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


def captive(x, y, z, radius=.005, paint=TI):
    disc(x,y,z+.00075,radius,.0012,paint,8,side=BLACK)
    a = rng.uniform(-1.3,1.3)
    dx,dy = .66*radius*cos(a), .66*radius*sin(a)
    strip(x-dx,y-dy,x+dx,y+dy,z+.00093,.35*radius,BLACK)


def louvers(x, y, z, w, h, count, vertical=False):
    with at(pose((x,y,z), rz=90 if vertical else 0)):
        block(0,0,.001,w,h,.0019,BLACK,.005)
        pitch = (h-.004)/count
        for i in range(count):
            cy = -.5*h + .002 + (i+.5)*pitch
            block(0,cy,.004,w*.87,pitch*.46,.0032,GUN,0,pitch*.13)


def rotary(x, y, z, radius, angle=0, cap=GUN, pointer=INK):
    with at(pose((x,y,z), rz=angle)):
        disc(0,0,.003,radius*1.17,.0035,BLACK)
        disc(0,0,.013,radius,.012,cap,16,.002,GRIP)
        arc(0,0,.01325,radius*.74,.001,TI)
        strip(0,radius*.4,0,radius*.88,.0135,.002,pointer)
        for i in range(10):
            a = tau*i/10
            px,py = radius*sin(a),radius*cos(a)
            strip(.79*px,.79*py,.96*px,.96*py,.0128,.001,BLACK)


def chips(x, y, z, width, count, paint=TI):
    """Fretting along the edges of handled parts, not a uniform noise layer."""
    for _ in range(count):
        u = x + rng.uniform(-.45,.45)*width
        v = y + rng.uniform(-.001,.001)
        length = rng.uniform(.002,.012)
        active.add([(u,v,z),(u+length,v,z),(u+.53*length,v+rng.uniform(.0005,.0017),z)],
                   [(0,1,2)],tint(paint,rng.uniform(.56,1.2)))


def badge(x, y, z, h, paint):
    for s in (-1, 1):
        verts = [(x+s*u*h,y+v*h,z) for u,v in ((.058,-.49),(.802,.425),(.42,.34),(.058,-.06))]
        active.add(verts, [(0,1,2,3) if s == 1 else (3,2,1,0)], paint)
    active.add([(x,y+.05*h,z),(x+.19*h,y+.36*h,z),(x-.19*h,y+.36*h,z)], [(0,1,2)],paint)


def display(name, w, h, words):
    """A recessed optical stack, serviceable bezel and replaceable LCD plane."""
    a, b = .5*w, .5*h
    block(0,0,-.014,w+.087,h+.094,.102,JET,.023,.005)
    block(0,0,-.007,w+.077,h+.082,.013,SLATE,.014,.003)
    block(0,0,-.002,w+.038,h+.032,.006,BLACK,.007,.002)
    trim(0,0,.006,w+.029,h+.026,.010,INDIGO,.007,.0065)
    trim(0,0,.0062,w+.029,h+.026,.0015,TI,.007)
    with part(name,pose()):
        active.uv = [(0,0),(1,0),(1,1),(0,1)]
        active.add([(-a,-b,0),(a,-b,0),(a,b,0),(-a,b,0)],[(0,1,2,3)],LCD)
    for s in (-1, 1):
        block(s*(a+.028),.001,-.003,.022,h+.023,.006,NAVY,.005,.0015)
        for j in range(4):
            y=(j-1.5)*.043
            x=s*(a+.028)
            block(x,y,.002,.017,.031,.006,GRIP,.003,.0015)
            if j==3:
                strip(x-.004,y,x+.004,y,.0024,.002,CYAN if s<0 else INK)
            else:
                strip(x-.004,y,x+.004,y,.0024,.0016,FADE)
        for side in (-1, 1):
            captive(s*(a+.025),side*(b+.022),-.0068)
    block(0,b+.026,-.004,w+.015,.021,.005,JET,.005,.001)
    label(words,0,b+.026,-.0034,.0115,INK,.93,.14)
    for s in (-1,1):
        strip(s*a*.94,b+.026,s*a*.61,b+.026,-.0035,.0018,TI)
        strip(s*a*.9,b+.026,s*a*.8,b+.026,-.003,.0026,AMBER)
    for j in range(7):
        x=(j-3)*w*.133
        y=-b-.026
        block(x,y,.0005,w*.116,.019,.008,NAVY if j not in (0,6) else GUN,.003,.0018)
        strip(x-.004,y,x+.004,y,.001,.002,INK if j!=3 else GOLD)
    for s in (-1,1):
        rotary(s*(a+.001),-b-.026,-.006,.010,32*s)


def dial(tag, title, x, y, r, value):
    """Black instrument face, spun bezel, printed scale and balanced needle."""
    with at(pose((x,y,.004))):
        disc(0,0,-.002,r*1.09,.017,BLACK,24,.002)
        disc(0,0,.004,r*1.025,.008,TI,32,.002,INDIGO)
        disc(0,0,.006,r*.944,.0026,BLACK,32)
        arc(0,0,.0061,r*.97,r*.07,GUN,32,rise=.0018)
        arc(0,0,.00628,r*.922,.0017,TI,32)
        arc(0,0,.00635,r*.875,r*.053,AMBER,8,68,124)
        arc(0,0,.00634,r*.875,r*.024,FADE,30,-123,64)
        for j in range(25):
            a = radians(j*10-120)
            major = j%3==0
            outer,inner = .817*r,(.617 if major else .728)*r
            strip(inner*sin(a),inner*cos(a),outer*sin(a),outer*cos(a),.0066,
                  r*(.048 if major else .029),GOLD if j>19 and major else INK)
        label(title,0,-.443*r,.0067,r*.18,INK,1,.155)
        label("0",-.39*r,-.20*r,.0067,r*.15,FADE)
        label("1",.39*r,-.20*r,.0067,r*.15,FADE)
        strip(-r*.21,-r*.64,r*.21,-r*.64,.0068,.002,CYAN)
        with part("Dial_"+tag,pose((0,0,.007))):
            disc(0,0,.007,r*.129,.007,TI,12,.001)
            disc(0,0,.008,r*.077,.0012,INDIGO,10)
            with part("Needle_"+tag,pose((0,0,.002),rz=120-240*value),parent=True):
                active.add([(-.044*r,-.18*r,0),(.044*r,-.18*r,0),(.019*r,.75*r,0),(-.019*r,.75*r,0)],
                           [(0,1,2,3)], GOLD)


def avionics():
    # Structural ramp below the window. All top surfaces stay clear of the sight.
    outline = [(-.93,-.91),(-.93,-.37),(-.70,-.316),(-.27,-.319),
               (.27,-.319),(.70,-.316),(.93,-.37),(.93,-.91)]
    plate(outline,-1.012,.274,JET,.019)
    with at(pose((0,-.385,-.915),rx=-18)):
        hull = [(-.432,-.36),(-.414,.066),(-.346,.132),(-.249,.137),(-.192,.156),
                (.192,.156),(.249,.137),(.346,.132),(.414,.066),(.432,-.36)]
        plate(hull,-.048,.198,INDIGO,.011)
        block(0,-.003,-.016,.791,.268,.097,SLATE,.049,.008)
        # Recessed glare shield, black instrument wells and replaceable upper lip.
        plate([(-.253,.121),(-.215,.153),(.215,.153),(.253,.121),
               (.219,.119),(-.219,.119)],.021,.17,GRIP,.006)
        block(0,.134,.023,.411,.022,.021,JET,.006,.003)
        badge(0,.135,.0235,.016,INK)
        for s in (-1,1):
            block(s*.138,.135,.024,.094,.004,.002,TI)
            strip(s*.086,.135,s*.068,.135,.0235,.0035,CYAN)
            chips(s*.107,.145,.0234,.133,5)
            block(s*.307,0,-.01,.132,.231,.021,JET,.024,.003,GUN)
            for u in (-1,1):
                captive(s*.307+u*.046,.099,-.0097)
                captive(s*.307+u*.046,-.1,-.0097)
            plate([(s*.228,.106),(s*.261,.128),(s*.352,.128),
                   (s*.389,.102),(s*.371,.081),(s*.24,.085)],.003,.076,GUN,.005)
            for i in range(8):
                x = s*(.265+i*.0115)
                strip(x-.003,.098,x+.003,.115,.00335,.005,BLACK)
        display("ScreenCenter",.38,.166,"NAV  /  TRACK")
        dial("spd","VEL",-.307,.015,.057,.59)
        dial("pwr","PWR",.307,.043,.041,.88)
        dial("heat","TMP",.307,-.054,.041,.23)
        for i in range(5):
            x=-.351+i*.022
            block(x,-.073,-.005,.017,.029,.006,GRIP,.003,.001)
            strip(x-.005,-.073,x+.005,-.073,-.0046,.005,CYAN if i==0 else FADE)
        # Under-screen heat sink and the redundant autopilot input box.
        block(0,-.212,-.018,.478,.158,.061,NAVY,.021,.006)
        louvers(0,-.161,-.018,.19,.04,5)
        for s in (-1,1):
            block(s*.166,-.163,-.009,.12,.048,.013,JET,.005,.001)
            for i in range(3):
                x = s*(.125+i*.038)
                block(x,-.163,.006,.028,.034,.016,SLATE if i < 2 else AMBER,.003,.002)
                strip(x-.007,-.163,x+.007,-.163,.0063,.0018,INK)
            louvers(s*.31,-.162,-.042,.118,.049,5)
    # Splayed side wings angle the glass toward the pilot.
    for s,name,words in ((-1,"ScreenPort","SHIP  /  SYS"),(1,"ScreenStarboard","TAC  /  BUS")):
        with at(pose((s*.573,-.374,-.85),rx=-16,ry=-s*25)):
            block(0,-.037,-.036,.433,.398,.215,INDIGO,.049,.009)
            block(0,0,-.021,.417,.294,.041,STONE,.034,.006)
            display(name,.3,.16875,words)
            block(0,.134,.019,.399,.034,.105,GRIP,.013,.005)
            block(0,.135,.021,.342,.019,.013,GUN,.008,.003)
            strip(-.125,.135,.125,.135,.0214,.0024,INDIGO)
            for u in (-1,1):
                strip(u*.120,.135,u*.148,.135,.0218,.0032,GOLD)
                captive(u*.179,.134,.019)
                chips(u*.11,.141,.0214,.072,4)
            block(0,-.165,-.005,.37,.064,.039,JET,.012,.003)
            louvers(0,-.164,-.004,.088,.041,5)
            for u in (-1,1):
                rotary(u*.152,-.165,-.004,.021,u*37)
                for j in range(2):
                    x=u*(.068+j*.031)
                    block(x,-.165,.003,.024,.039,.008,NAVY,.004,.003)
                    strip(x-.005,-.158,x+.005,-.158,.0035,.003,CYAN if j==0 else INK)


def ribbon(points, section, paints, *, cap=None):
    """Sweep a radial profile along the canopy arch with shared mitred corners."""
    path = [Vector(v) for v in points]
    vertices = []
    for i, p in enumerate(path):
        normals = []
        for j in (i-1,i):
            if 0 <= j < len(path)-1:
                normals.append(Vector((0,0,1)).cross(path[j+1]-path[j]).normalized())
        outward = (normals[0]+normals[-1])/(1+normals[0].dot(normals[-1]))
        vertices.extend(p + delta*outward + Vector((0,0,depth)) for delta,depth in section)
    n = len(section)
    faces = bridge(n,len(path))
    colors = paints*(len(path)-1)
    if cap:
        faces.extend([tuple(reversed(range(n))),tuple(range(len(vertices)-n,len(vertices)))])
        colors.extend([cap,cap])
    active.add(vertices, faces, colors)


def panel_run(a,b):
    # Local X along the rail, Y across the rail, Z toward the pilot.
    a,b = Vector(a),Vector(b)
    right = (b-a).normalized()
    up = Vector((0,0,1)).cross(right).normalized()
    return Matrix.Translation((a+b)*.5) @ local_axes(right,up,right.cross(up))


def arch():
    # The taper opens the sky at the centre, with separate quarter lights on
    # either side. The outer and inner channels are one continuous pressure bow.
    half = [(.269,.553,-.843),(.486,.519,-.851),(.621,.454,-.862),(.772,.281,-.878),
            (.838,.134,-.897),(.891,-.098,-.938),(.861,-.271,-.956),(.721,-.358,-.942)]
    path = [(-x,y,z) for x,y,z in half[::-1]] + half
    profile = [(-.063,-.041),(-.052,-.066),(.031,-.066),(.063,-.040),(.063,.008),(.052,.026),
               (.039,.039),(-.014,.039),(-.024,.033),(-.032,.012),(-.047,.012),(-.063,-.006)]
    ribbon(path,profile,[INDIGO,BLACK,SLATE,NAVY,GUN,SLATE,NAVY,GUN,INDIGO,BLACK,GUN,JET],cap=INDIGO)
    ribbon(path,[(-.07,-.044),(-.063,-.047),(-.061,-.008),(-.067,-.013)],
           [BLACK,GRIP,TI,GRIP])
    ribbon(path,[(-.046,.009),(-.034,.009),(-.034,.014),(-.043,.014)],
           [GRIP,GUN,TI,BLACK])
    ribbon(path,[(.039,.02),(.066,.007),(.072,.012),(.046,.036)],
           [INDIGO,INDIGO,GUN,BLACK])
    for i,(a,b) in enumerate(zip(path,path[1:])):
        k = abs(i-len(half)+1)
        length = (Vector(a)-Vector(b)).length
        with at(panel_run(a,b)):
            block(0,.01,.045,length-.014,.048,.009,SLATE if k%3 else GUN,.008,.003)
            strip(-.34*length,-.007,.34*length,-.007,.04525,.0015,TI)
            for s in (-1,1):
                captive(s*(.5*length-.018),.012,.0451,.0055,GUN)
            if k in (1,3,5):
                block(0,.011,.046,.68*length,.017,.004,BLACK,.005,.0015)
                block(0,.011,.0475,.61*length,.006,.003,CYAN if k==1 else TI,.002)
                for j in (-1,1):
                    strip(j*.167*length,.007,j*.167*length,.015,.0478,.0022,INDIGO)
            if k in (2,4,6):
                for j in range(5):
                    x = (j-2)*.012
                    strip(x-.004,.001,x+.004,.021,.0456,.005,BLACK)
            if k in (3,5):
                for s in (-1,1):
                    a1 = s*length*.354
                    strip(a1,-.037,a1-s*.048,-.037,.0143,.003,GOLD)
            if k in (0,1,6):
                chips(0,.029,.0453,length*.8,7)
            # Captive ceramic inserts in the inboard channel. Along this face
            # the viewer is looking almost tangent to the arch, so keep the
            # stripes narrow and avoid tiny lettering.
            with at(pose((0,-.067,-.026),rx=90)):
                if k < 6:
                    block(0,0,.005,length-.013,.03,.012,INDIGO,.005,.0015)
                    block(0,0,.006,.743*length,.017,.002,JET,.003,.001)
                    strip(-.34*length,.001,.34*length,.001,.0063,.0045,
                          TI if k in (0,3,5) else GUN)
                    for side in (-1,1):
                        z = .5*length-.018
                        captive(z*side,0,.0054,.0045,GUN)
                        if k in (0,2,4):
                            strip(side*.318*length,0,side*.195*length,0,.0068,.00465,
                                  GOLD if k == 4 else CYAN)
                    if k==3:
                        for j in range(7):
                            q=(j-3)*.016
                            strip(q,-.008,q+.006,.008,.0069,.004,AMBER)
            if k in (3,5):
                # The outer channel contains a pair of replaceable luminous
                # capsules, protected by a metal centre divider and endcaps.
                strip(-.068,.011,-.043,.011,.048,.004,CYAN)
                strip(.043,.011,.068,.011,.048,.004,CYAN)
                for side in (-1,1):
                    strip(side*.018,.006,side*.018,.016,.0479,.0028,BLACK)
    # Centre locking plate and its pair of recessed latch cams.
    with at(pose((0,.509,-.823))):
        plate([(-.177,.043),(-.129,-.018),(-.071,-.04),(.071,-.04),(.129,-.018),(.177,.043)],
              .027,.057,INDIGO,.006)
        block(0,-.0005,.033,.178,.051,.014,JET,.012,.004)
        badge(0,-.004,.034,.027,INK)
        strip(-.03,-.031,.03,-.031,.0277,.003,AMBER)
        for s in (-1,1):
            block(s*.137,.015,.039,.037,.036,.023,AMBER,.006,.003)
            captive(s*.137,.015,.039,.006,TI)
            strip(s*.033,-.006,s*.068,-.006,.034,.003,CYAN)
            strip(s*.033,-.0005,s*.06,-.0005,.034,.002,FADE)
    for s in (-1,1):
        # Braided service loops are fixed to ferrules beneath the corner cams.
        for j,mat in enumerate((JET,BRASS,GRIP)):
            a = .014*j
            hose([(s*(.792+a),.232,-.874),(s*(.858+a),.143,-.856),
                  (s*(.91+a),.029,-.858),(s*(.942+a),-.11,-.884),
                  (s*(.923+a),-.17,-.864),(s*.855,-.21,-.831)], .006 if j==1 else .008,mat)
        with at(pose((s*.94,-.045,-.865),rz=s*10)):
            block(0,0,.027,.093,.028,.052,GUN,.005,.004)
            for u in (-1,1):
                captive(u*.035,0,.027,.004)
            strip(-.017,0,.017,0,.0273,.006,AMBER)
        with at(pose((s*.882,-.167,-.844),ry=-s*17,rz=-s*8)):
            block(0,0,.019,.147,.152,.151,JET,.033,.007)
            block(0,0,.027,.119,.13,.017,GUN,.025,.004)
            disc(0,.009,.038,.049,.016,INDIGO,24,.005)
            arc(0,.009,.0384,.042,.002,TI,28,-127,127)
            for i in range(-5,6):
                a = radians(i*21)
                strip(.037*sin(a),.009+.037*cos(a),.043*sin(a),.009+.043*cos(a),.0387,.0019,
                      INK if i else GOLD)
            disc(0,.009,.047,.034,.016,TI,20,.003)
            disc(0,.009,.056,.024,.012,JET,16,.003)
            disc(0,.009,.062,.015,.011,BRASS,6,.002)
            captive(0,.009,.062,.009,GUN)
            for j in range(4):
                a = radians(j*90+45)
                captive(.057*sin(a),.009+.057*cos(a),.027)
            strip(-.026,-.049,.026,-.049,.0274,.004,AMBER)
            start, end = (s*.051,.063,-.016),(s*.013,.319,-.032)
            line3(start,end,.014,TI)
            line3(start,(s*.033,.194,-.024),.023,INDIGO)
            line3((s*.035,.178,-.024),(s*.033,.194,-.024),.023,BRASS)
        # Roof rails tie the front bow and the rear hoop together.
        with at(pose((s*.531,.509,-.229),rx=-3,ry=-s*4)):
            block(0,0,.631,.087,.096,1.26,NAVY,.019,.01)
            block(-s*.04,-.03,.62,.016,.028,1.22,GUN,.004)
            block(0,-.051,.591,.022,.005,1.12,BLACK)
            with at(pose((0,-.054,-.514),rx=90)):
                for j in range(4):
                    y = .036*j
                    strip(-.018,y,.018,y+.01,.001,.007,AMBER if j==0 else GUN)


def thumb_switch(x, y, z, color):
    disc(x,y,z+.003,.011,.004,BLACK,12)
    disc(x,y,z+.007,.009,.005,color,12,.0016)
    strip(x-.004,y,x+.004,y,z+.0074,.00145,INK)


def yoke():
    # The pitch shaft turns inside a stationary bellows under the seat.
    base = (0,-.712,-.574)
    with at(pose(base)):
        block(0,-.091,.082,.211,.235,.161,INDIGO,.039,.009)
        for i in range(5):
            block(0,-.067+i*.016,.071-i*.005,.184-.014*i,.015,.145-.012*i,GRIP,.003,.003)
    with part("Yoke",pose(base)):
        block(0,.122,.037,.064,.272,.091,GUN,.018,.006)
        block(0,.123,.039,.041,.201,.008,JET,.012)
        for y in (.053,.192):
            disc(0,y,.0401,.006,.003,TI,8)
            strip(-.003,y-.001,.003,y+.001,.0405,.002,JET)
        for j in range(3):
            strip(-.01,.102+.019*j,.01,.111+.019*j,.0396,.005,TI)
        disc(0,.28,.009,.071,.071,INDIGO,24,.007)
        disc(0,.28,.022,.053,.015,TI,24,.004)
        with part("YokeWheel",pose((0,.28,0)),parent=True):
            spine = [(-.17,.029),(-.143,.029),(-.102,.003),(-.06,.029),
                     (.06,.029),(.102,.003),(.143,.029),(.17,.029),
                     (.181,-.039),(.12,-.07),(.079,-.067),(.038,-.048),
                     (-.038,-.048),(-.079,-.067),(-.12,-.07),(-.181,-.039)]
            # Keep the grips off the screen corners even at full bank.
            grip_x = .213
            span = grip_x - .168
            spine = [(x+(span if x>0 else -span) if abs(x)>.113 else x,y) for x,y in spine]
            plate(spine,.036,.057,INDIGO,.006)
            plate([(-.063,.015),(-.039,.044),(.039,.044),(.063,.015),
                   (.035,-.042),(-.035,-.042)],.052,.031,GUN,.005)
            block(0,.002,.058,.081,.064,.014,GRIP,.013,.004)
            badge(0,.003,.0588,.038,BONE)
            trim(0,.002,.0585,.072,.054,.0014,GUN,.009)
            for s in (-1,1):
                plate([(s*.05,-.011),(s*.102,-.019),(s*(.136+span),.008),
                       (s*(.155+span),-.028),(s*(.111+span),-.051),(s*.07,-.044)],.042,.011,TI,.002)
                captive(s*.082,-.029,.0423,.0055,GUN)
                for j in range(5):
                    x = s*(.103+.009*j)
                    strip(x,-.034,x+s*.006,-.022,.0424,.0035,INDIGO)
                chips(s*.095,-.041,.0422,.037,3,STEEL)
                with at(pose((s*grip_x,-.003,.009),rz=-s*9)):
                    # Separate thumb pad, finger guard, trigger and trim lever.
                    block(0,-.007,.036,.067,.185,.062,GRIP,.018,.009)
                    block(s*.014,-.017,.043,.039,.111,.029,BLACK,.011,.006)
                    for j in range(6):
                        strip(s*.003,-.049+j*.014,s*.026,-.056+j*.014,.0434,.0026,PAD)
                    block(-s*.008,.028,-.024,.053,.073,.028,SLATE,.012,.005)
                    block(-s*.015,.047,-.053,.026,.057,.015,RED,.008,.003)
                    block(-s*.009,.053,.039,.079,.071,.075,GUN,.014,.006)
                    block(-s*.009,.053,.042,.067,.059,.009,JET,.012,.003)
                    thumb_switch(-s*.022,.064,.042,AMBER if s<0 else RED)
                    thumb_switch(s*.003,.036,.042,SLATE)
                    for j in range(3):
                        strip(s*.002,.058+j*.005,s*.013,.058+j*.005,.0423,.002,
                              BONE if j!=2 else AMBER)
                    # Thumb-rest covers are wrapped around the top instead of
                    # ending at the front face, so their finish reads from above.
                    with at(pose((-.009*s,.084,0),rx=-84)):
                        block(0,0,.009,.058,.055,.016,INDIGO,.007,.003)
                        block(0,0,.012,.041,.034,.006,AMBER if s<0 else JET,.006,.003)
                        strip(-.012,0,.012,0,.0123,.002,BONE)
                        if s>0:
                            strip(0,-.009,0,.009,.0123,.002,BONE)
                    captive(-s*.025,.032,.043,.004)


def throttle():
    pivot = (-.597,-.516,-.455)
    with at(pose(pivot,rx=-78)):
        block(0,0,.044,.194,.324,.123,INDIGO,.024,.007)
        block(0,0,.049,.078,.297,.009,BLACK,.026,.004)
        for s in (-1,1):
            strip(s*.054,-.112,s*.054,.118,.045,.002,TI)
            for i in range(11):
                strip(s*.054,-.112+.023*i,s*(.078 if i%5==0 else .066),-.112+.023*i,
                      .0452,.0027,AMBER if i>8 else BONE)
    with part("Throttle",pose(pivot)):
        block(0,.103,.015,.047,.236,.043,GUN,.012,.004)
        block(0,.121,.019,.027,.154,.009,JET,.007,.003)
        block(0,.218,.048,.142,.077,.102,GRIP,.022,.009)
        for s in (-1,1):
            with at(pose((s*.069,.217,0),ry=s*90)):
                block(0,0,.007,.083,.061,.012,TI,.013,.004)
                disc(0,0,.011,.018,.006,INDIGO,18,.003)
                disc(0,0,.014,.01,.005,AMBER,12,.0014)
        block(0,.219,.051,.108,.053,.016,INDIGO,.011,.003)
        for j in range(3):
            strip(-.025,.207+.011*j,.025,.207+.011*j,.0513,.003,GUN)
        with at(pose((0,.25,0),rx=-87)):
            block(0,0,.011,.123,.084,.013,GUN,.013,.004)
            block(0,0,.016,.093,.069,.009,AMBER,.008,.003)
            strip(-.033,.016,.033,.016,.0164,.002,BLACK)
            label("THR",0,-.004,.0164,.015,BLACK,1,.15)
            chips(0,.03,.0161,.084,8)


def tumbler(x,y,z,color,flip=False):
    disc(x,y,z+.002,.014,.003,TI,8)
    disc(x,y,z+.006,.009,.006,BLACK,12)
    with at(pose((x,y,z+.004),rx=32 if flip else -32)):
        disc(0,0,.025,.005,.025,STEEL,8)
        disc(0,0,.028,.007,.014,color,10,.0015)


def side_stations():
    for s in (-1,1):
        # Recessed annunciator bank beside each MFD.
        with at(pose((s*.804,-.333,-.702),ry=-s*43,rx=-23)):
            block(0,-.067,-.018,.205,.425,.207,JET,.028,.006)
            block(0,-.036,-.006,.193,.342,.017,SLATE,.018,.006)
            block(0,-.028,.002,.162,.291,.015,NAVY,.013,.004)
            block(0,.108,.019,.178,.047,.093,INDIGO,.013,.005)
            for u in (-1,1):
                captive(u*.071,.108,.0193)
                strip(u*.029,.108,u*.054,.108,.0194,.004,AMBER)
            label("RCS" if s<0 else "AUX",0,.108,.0196,.012,INK,1,.148)
            block(0,.045,.007,.144,.069,.009,GRIP,.006,.002)
            for i in range(4):
                x = (i-1.5)*.033
                block(x,.045,.013,.025,.056,.016,JET,.004,.002)
                for j in range(5):
                    lit = j < ([3,4,0,2] if s<0 else [1,2,4,4])[i]
                    strip(x-.007,.027+.009*j,x+.007,.027+.009*j,.0133,.0045,
                          (CYAN if i<3 else GOLD) if lit else GUN)
            louvers(0,-.016,.002,.147,.036,4)
            for i in range(3):
                x = (i-1)*.046
                block(x,-.076,.007,.041,.055,.008,GRIP,.006,.002)
                tumbler(x,-.079,.007,AMBER if i==0 else STEEL,i==2)
                strip(x-.009,-.058,x+.009,-.058,.0075,.0029,INK)
            for u in (-1,1):
                rotary(u*.04,-.141,.003,.021,47*u)
        # Armrests wrap backwards from the wing instruments.
        with at(pose((s*.562,-.641,-.114),rx=-86)):
            block(0,.057,.072,.46,1.226,.265,INDIGO,.114,.021)
            block(0,.054,.091,.408,1.201,.045,NAVY,.097,.012)
            block(0,-.196,.114,.327,.665,.049,GRIP,.073,.014)
            for i in range(9):
                strip(-.127,-.413+.052*i,.127,-.413+.052*i,.1145,.007,PAD)
            block(s*.174,.251,.126,.053,.595,.064,GUN,.013,.004)
            strip(s*.174,.072,s*.174,.448,.1264,.009,BLACK)
            strip(s*.174,.148,s*.174,.35,.127,.003,CYAN)
            if s>0:
                block(0,.321,.112,.29,.298,.039,INDIGO,.022,.006)
                for j in range(3):
                    rotary(.084,.233+.084*j,.112,.022,j*47)
                    for i in range(3):
                        x = -.102+.054*i
                        y = .233+.084*j
                        block(x,y,.115,.041,.062,.007,JET,.005,.002)
                        tumbler(x,y,.115,TI if i>0 else RED,(i+j)%3==0)
            else:
                for i in range(5):
                    block(.082,.214+i*.061,.125,.043,.043,.023,JET,.007,.002)
                    strip(.072,.214+i*.061,.092,.214+i*.061,.1254,.003,INK)
        # Interlocking mount for the end of the canopy piston. Covers the
        # ferrules but leaves the centre of the polished rod exposed.
        with at(pose((s*.862,.142,-.831),ry=-s*20,rz=s*14)):
            block(0,.019,.033,.147,.081,.083,INDIGO,.012,.005)
            block(s*.021,0,.047,.097,.083,.071,GUN,.016,.005)
            disc(s*.021,0,.052,.026,.008,JET,16,.003)
            arc(s*.021,0,.0523,.024,.0022,AMBER,19,-125,125)
            disc(s*.021,0,.055,.017,.007,TI,12,.002)
            captive(s*.021,0,.055,.008,GUN)
            for j in range(5):
                x = (j-2)*.012 * s
                strip(x-.004,.038,x+.004,.05,.0335,.005,AMBER)
            with at(pose((-s*.045,.015,.0336),rz=s*90)):
                block(0,0,.001,.046,.026,.002,JET,.003)
                label("LCK",0,0,.0013,.0086,INK,1,.161)
            for x in (-.032,.032):
                captive(s*.021+x,-.029,.0471,.004,TI)
        with at(pose((s*.805,-.589,-.346),ry=-s*90,rz=-s*12)):
            block(0,-.28,.036,1.26,.785,.139,NAVY,.104,.013)
            block(0,.015,.053,1.21,.17,.117,INDIGO,.044,.007)
            block(0,.059,.061,1.151,.062,.016,GUN,.013,.004)
            strip(-.473,.06,.473,.06,.0615,.012,BLACK)
            strip(-.344,.06,.344,.06,.062,.0036,AMBER)
            for v in range(5):
                captive(-.515+.255*v,.003,.0532,.006)
            label("CANOPY",0,-.015,.0535,.016,FADE)


def aft_frame():
    # Aft pressure frame, horizontal sill and the two reinforced corner posts.
    half = [(.398,.564,.298),(.623,.514,.300),(.756,.336,.306),(.797,-.232,.342),
            (.770,-.704,.357)]
    path = [(-x,y,z) for x,y,z in half[::-1]] + half
    profile = [(-.048,-.062),(.018,-.062),(.058,-.017),(.058,.027),(.028,.056),
               (-.041,.056),(-.066,.028),(-.066,-.017)]
    ribbon(path,profile,[INDIGO,SLATE,GUN,NAVY,GUN,SLATE,INDIGO,GUN],cap=GUN)
    ribbon(path,[(-.03,.053),(.017,.053),(.022,.061),(-.039,.061)],
           [BLACK,TI,JET,TI])
    for s in (-1,1):
        block(.55*s,.523,.349,.144,.123,.149,INDIGO,.02,.008)
        captive(.55*s,.523,.35,.013)
        for j in range(3):
            strip(s*(.313+.044*j),.566,s*(.291+.044*j),.596,.365,.019,AMBER)
        with at(pose((s*.773,.064,.39),rz=s*5)):
            block(0,0,.026,.148,.483,.097,JET,.047,.009)
            block(0,0,.033,.106,.424,.014,SLATE,.018,.004)
            block(0,0,.036,.042,.298,.012,BLACK,.012,.003)
            strip(0,-.116,0,.116,.0364,.008,CYAN)
            for u in (-1,1):
                captive(0,u*.178,.0334,.009)
        # A small secondary bow at the outer edge of each quarter light.
        quarter = [(s*.525,.51,-.819),(s*.738,.514,-.688),(s*.956,.373,-.641),
                   (s*1.011,.019,-.692),(s*.951,-.199,-.764),(s*.873,-.294,-.824)]
        if s < 0:
            quarter.reverse()
        ribbon(quarter,[(-.021,-.021),(.023,-.021),(.033,.016),(.011,.026),(-.021,.021)],
               [INDIGO,SLATE,GUN,NAVY,JET],cap=GUN)
        ribbon(quarter,[(-.016,.016),(-.006,.016),(-.007,.0235),(-.017,.022)],
               [BLACK,INDIGO,TI,INDIGO])
        line3((s*.927,-.22,-.79),(s*.82,-.365,-.59),.031,GUN)
        line3((s*.974,.334,-.648),(s*.753,.346,.315),.025,INDIGO)
        hose([(s*.875,.428,-.663),(s*.858,.388,-.441),(s*.777,.338,.096),
              (s*.751,.348,.306)],.013,BLACK)
        # Exposed high-pressure transfer pipe across the sill.
        for j in (-1,1):
            hose([(s*.776,-.365,-.779),(s*.802,-.368,-.642),
                  (s*.818,-.358+j*.014,-.122),(s*.78,-.331+j*.014,.22),
                  (s*.759,-.36,.346)],.012,BRASS if j==1 else GRIP)
        for z in (-.58,-.16,.247):
            block(s*.798,-.432,z,.067,.196,.036,GUN,.013,.004)
            block(s*.798,-.355,z,.106,.085,.043,INDIGO,.017,.007)
            captive(s*.798,-.353,z+.001,.009)


def seat_and_floor():
    # Deck, seat rails and rudder pedals. The fixed plinth reaches the survey
    # compartment deck 1.51 m below the lens.
    block(0,-1.435,.378,1.667,.148,1.642,INDIGO,.055,.013)
    block(0,-1.365,.355,1.579,.059,1.567,GRIP,.019,.008)
    block(0,-.983,-.893,1.644,.811,.342,JET,.102,.018)
    block(0,-1.161,.179,.461,.401,.762,NAVY,.057,.015)
    block(0,-.975,.261,.598,.158,.789,GUN,.036,.013)
    block(0,-.864,.277,.598,.144,.757,INDIGO,.047,.017)
    with at(pose((0,-.815,-.099),rx=-84)):
        block(0,0,.057,.579,.613,.134,GRIP,.068,.025)
        for i in range(6):
            block(0,-.21+i*.085,.072,.428,.08,.031,PAD,.016,.009)
    for s in (-1,1):
        block(s*.61,-1.014,.338,.412,.693,1.257,SLATE,.079,.011)
        block(s*.61,-1.013,.355,.339,.603,.023,JET,.062,.007)
        louvers(s*.61,-1.174,.356,.246,.172,9)
        block(s*.61,-.883,.362,.28,.218,.019,NAVY,.033,.006)
        for j in range(2):
            x=s*(.55+.12*j)
            disc(x,-.878,.377,.046,.026,GUN,12,.006)
            disc(x,-.878,.381,.036,.011,INDIGO,12,.004)
            captive(x,-.878,.382,.018)
        block(s*.287,-1.207,.184,.078,.304,.891,GUN,.026,.007)
        with at(pose((s*.171,-1.177,-.78),rx=-24)):
            block(0,0,.07,.159,.319,.082,INDIGO,.037,.011)
            block(0,0,.08,.126,.284,.029,GRIP,.021,.006)
            for i in range(10):
                strip(-.045,-.116+i*.025,.045,-.116+i*.025,.081,.008,GUN)
        # Lumbar support drive, piston rods, red release catches.
        line3((s*.221,-1.315,.266),(s*.221,-.786,.259),.032,TI)
        line3((s*.221,-1.31,.266),(s*.221,-1.024,.266),.049,INDIGO)
        line3((s*.221,-1.04,.266),(s*.221,-1.01,.266),.05,AMBER)
        block(s*.304,-.843,.189,.067,.123,.401,INDIGO,.019,.007)
        block(s*.301,-.812,.204,.051,.056,.091,RED,.008,.004)
        captive(s*.301,-.812,.204,.008)
        with at(pose((s*.58,-.611,.472),ry=-s*6)):
            block(0,0,.073,.405,.21,.191,INDIGO,.04,.008)
            block(0,0,.081,.335,.164,.024,GUN,.024,.004)
            block(0,.026,.086,.293,.074,.009,JET,.01,.002)
            label("OXY / REG" if s<0 else "AUX / PWR",0,.027,.087,.019)
            strip(-.103,-.041,.103,-.041,.082,.009,INDIGO)
            strip(-.091,-.041,-.031,-.041,.083,.005,CYAN)
            for u in (-1,1):
                captive(.138*u,-.041,.082,.008)
        for j in range(2):
            hose([(s*(.553+.113*j),-.878,.37),(s*(.547+.118*j),-.832,.449),
                  (s*(.521+.139*j),-.746,.455),(s*(.531+.128*j),-.696,.451)],.018,
                 BRASS if j else GRIP)
    # Reclined, split hard shell with head restraints, sewn bolsters and
    # segmented pads. The broad stern-facing service cover reads from the hatch.
    with at(pose((0,-.335,.24),rx=8)):
        hull = [(-.237,-.453),(-.317,-.264),(-.312,.108),(-.239,.256),
                (-.173,.295),(.173,.295),(.239,.256),(.312,.108),
                (.317,-.264),(.237,-.453)]
        plate(hull,.077,.152,INDIGO,.019)
        with at(pose((0,0,-.062),ry=180)):
            block(0,-.1,.052,.418,.635,.066,GRIP,.04,.015)
            for i in range(6):
                block(0,-.339+i*.096,.068,.362,.088,.034,PAD,.014,.009)
            for s in (-1,1):
                block(s*.228,-.086,.126,.097,.593,.139,GRIP,.043,.019)
                strip(s*.217,-.285,s*.217,.128,.127,.005,AMBER)
                block(s*.164,.235,.093,.083,.113,.1,TI,.019,.006)
        block(0,.38,.054,.369,.309,.182,JET,.077,.018)
        with at(pose((0,.384,-.116),ry=180)):
            block(0,0,.044,.297,.211,.086,PAD,.049,.018)
        block(0,.388,.072,.31,.227,.029,SLATE,.04,.005)
        block(0,.405,.081,.229,.147,.019,JET,.028,.004)
        badge(0,.41,.082,.078,BONE)
        strip(-.104,.309,.104,.309,.073,.005,AMBER)
        block(0,-.062,.121,.453,.643,.057,NAVY,.067,.009)
        block(0,-.062,.13,.399,.583,.018,GUN,.047,.006)
        block(0,.079,.139,.341,.226,.018,INDIGO,.032,.006)
        label("TYCHO",0,.118,.1395,.034,BONE,1.02,.16)
        label("FLIGHT  07",0,.044,.1395,.018,FADE)
        for s in (-1,1):
            strip(s*.037,-.004,s*.119,-.004,.1396,.005,AMBER)
            for y in (-.289,.166):
                captive(s*.17,y,.13,.009)
            hose([(s*.107,.261,.04),(s*.173,.227,.102),(s*.228,.154,.122),
                  (s*.24,-.216,.099),(s*.209,-.314,.116),(s*.104,-.386,.088)],.016,GRIP)
            for j in range(2):
                block(s*.241,.069-j*.226,.137,.077,.035,.092,TI,.006,.003)
                captive(s*.24,.069-j*.226,.138,.007,GUN)
            block(s*.243,-.333,.127,.034,.114,.109,AMBER,.009,.004)
        louvers(0,-.143,.131,.256,.122,7)
        block(0,-.258,.137,.239,.04,.012,JET,.008,.002)
        strip(-.084,-.258,.084,-.258,.138,.007,CYAN)


def bake_cavities(obj):
    """Short-range occlusion helps the fasteners and panel reveals survive
    unshadowed practical lights. Bake it on the fixed chassis, in linear RGB.
    Avoid secondary textures, polluting the movable parts or tinting glazing.
    """
    from mathutils.bvhtree import BVHTree

    mesh = obj.data
    coords = [v.co.copy() for v in mesh.vertices]
    tree = BVHTree.FromPolygons(coords,[tuple(f.vertices) for f in mesh.polygons])
    colors = mesh.color_attributes["Finish"].data
    radius = .061
    for f in mesh.polygons:
        if mesh.materials[f.material_index] not in (enamel,alloy,rubber):
            continue
        normal = f.normal
        # The cone contains one normal ray and a shallow ring of six.
        u = normal.orthogonal().normalized()
        v = normal.cross(u)
        rays = [normal] + [normal*.5 + .866*(u*cos(i*tau/6)+v*sin(i*tau/6)) for i in range(6)]
        centre = f.center
        for corner in f.loop_indices:
            p = coords[mesh.loops[corner].vertex_index]
            start = p.lerp(centre,.025) + normal*.00022
            visibility = 1.0
            for ray in rays:
                d = tree.ray_cast(start,ray,radius)[3]
                if d is not None:
                    visibility -= .097 * (1 - d/radius)
            if visibility < 1:
                rgba = colors[corner].color
                colors[corner].color = (*(v*visibility for v in rgba[:3]),1)


def check_sightlines():
    """Trace real mesh hits from the eye to the screens and the boresight."""
    deps = bpy.context.evaluated_depsgraph_get()
    origin = Vector(ZERO)
    screens = [b for b in batches if b.uv]
    assert len(screens) == 3
    pivots = [scene.objects[key] for key in ("Yoke", "YokeWheel", "Throttle")]
    rest = [obj.matrix_local.copy() for obj in pivots]
    tests = [(0, 0, 0), *product((-.16, .16), (-.35, .35), (-.34, .34))]
    checks = 0
    for angles in tests:
        for obj, transform, angle, axis in zip(pivots, rest, angles, "XYX"):
            obj.matrix_local = transform @ Matrix.Rotation(angle, 4, axis)
        bpy.context.view_layer.update()
        assert not scene.ray_cast(deps, origin, Vector((0, 1, 0)), distance=3)[0]
        for screen in screens:
            for i, j in product(range(-8, 9), range(-4, 5)):
                point = screen.vertices[2].copy()
                point.x *= i*.119
                point.y *= j*.236
                ray = (screen.object.matrix_world @ (TO_BLENDER @ point)).normalized()
                hit = scene.ray_cast(deps, origin, ray, distance=2)[4]
                assert hit == screen.object, f"{screen.name} obstructed at {angles} by {hit}"
                checks += 1
    for obj, transform in zip(pivots, rest):
        obj.matrix_local = transform
    bpy.context.view_layer.update()
    print("[FlightDeck]", checks, "clear screen rays and", len(tests), "clear boresight rays")


def studio():
    """Add the optional inspection rig after exporting the model-only GLB."""
    rig = bpy.data.collections.new("Studio lighting and pilot camera")
    scene.collection.children.link(rig)
    env = scene.world = bpy.data.worlds.new("Review lighting")
    nodes = env.node_tree.nodes
    bg = nodes.get("Background")
    bg.inputs["Color"].default_value = (.101,.18,.3,1)
    bg.inputs["Strength"].default_value = .41
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 2 if args.quick else 5
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 2
    scene.cycles.diffuse_bounces = 1
    scene.cycles.glossy_bounces = 1
    scene.render.resolution_x = 1440 if args.quick else 1920
    scene.render.resolution_y = 810 if args.quick else 1080
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"

    def area(name, pos, target, power, size, color):
        lamp = bpy.data.lights.new(name,"AREA")
        lamp.energy, lamp.color, lamp.shape, lamp.size = power,color,"DISK",size
        obj = bpy.data.objects.new(name, lamp)
        rig.objects.link(obj)
        obj.location = TO_BLENDER @ Vector(pos)
        obj.rotation_euler = (TO_BLENDER @ (Vector(target)-Vector(pos))).to_track_quat('-Z','Y').to_euler()

    area("Cockpit overhead",(.04,.39,-.06),(0,-.32,-.8),18,.76,(.64,.8,1))
    area("Port warm",(-1.48,.63,-.61),(0,-.4,-.78),55,.54,(1,.61,.32))
    area("Starboard cold",(1.13,.37,-1.7),(0,-.11,-.57),115,1.34,(.57,.79,1))
    area("Binnacle",(0,-.29,-.65),(0,-.41,-.5),1.2,.27,(.19,.66,1))
    area("Aft fill",(-.11,.40,1.4),(0,-.64,.032),44,.73,(1,.84,.59))
    camera = bpy.data.cameras.new("Pilot")
    camera.sensor_fit = 'VERTICAL'
    camera.clip_start = .1
    camera.clip_end = 12
    scene.camera = bpy.data.objects.new("Pilot",camera)
    rig.objects.link(scene.camera)
    scene.camera.matrix_world = TO_BLENDER
    camera.lens = camera.sensor_height/(2*tan(radians(34)))
    scene.render.filepath = "//flightdeck.png"
    if args.blend:
        for screen in bpy.data.screens:
            for viewport in screen.areas:
                if viewport.type == "VIEW_3D":
                    space = viewport.spaces.active
                    space.region_3d.view_perspective = "CAMERA"
                    space.shading.color_type = "VERTEX"
                    space.overlay.show_overlays = False
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()), compress=True)
    if not args.preview:
        return
    folder = args.preview.resolve()
    folder.mkdir(exist_ok=True, parents=True)

    def photograph(name, pos=ZERO, rot=0, tilt=0, fov=68):
        camera.lens = camera.sensor_height/(2*tan(radians(.5*fov)))
        scene.camera.matrix_world = TO_BLENDER @ pose(pos,ry=rot,rx=tilt)
        scene.render.filepath = str(folder / (name+".png"))
        bpy.ops.render.render(write_still=True)

    photograph("flightdeck")
    if not args.quick:
        photograph("controls",(.025,-.098,-.055),0,-25,49)
        photograph("approach",(.72,.18,1.89),16,-17,58)


def publish():
    for batch in batches:
        batch.mesh()
    bpy.context.view_layer.update()
    check_sightlines()
    bake_cavities(body.object)
    print("[FlightDeck] Validated",len(batches),"rigid meshes",
          sum(len(b.object.data.loop_triangles) for b in batches),"triangles")
    if not args.check_only:
        bpy.ops.export_scene.gltf(filepath=str(OUT),export_format="GLB",
            export_yup=True,use_active_scene=True,export_animations=False,
            export_vertex_color="MATERIAL",export_texcoords=True)
        with OUT.open("rb") as f:
            f.seek(12)
            size, kind = struct.unpack("<I4s",f.read(8))
            assert kind == b"JSON"
            doc = json.loads(f.read(size))
        assert not doc.get("images")
        primitives = [p for mesh in doc["meshes"] for p in mesh["primitives"]]
        assert all("COLOR_0" in p["attributes"] for p in primitives)
        assert not doc.get("cameras") and len(doc["nodes"]) == len(batches)
        for mesh in doc["meshes"]:
            if mesh["name"].startswith("Screen"):
                assert len(mesh["primitives"]) == 1
                assert "TEXCOORD_0" in mesh["primitives"][0]["attributes"]
        print("[FlightDeck] GLB",OUT,OUT.stat().st_size,"bytes,",len(primitives),"draws")
    if args.preview or args.blend:
        studio()


avionics()
arch()
yoke()
throttle()
side_stations()
aft_frame()
seat_and_floor()
publish()
