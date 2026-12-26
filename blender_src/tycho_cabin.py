"""Helion Vanguard • Tycho pattern survey cabin.

Generate in a new Blender 5.2 background process from the project directory.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/tycho_cabin.py
    Append -- --blend blender_src/tycho_cabin.blend --preview /absolute/dir for an editable
    copy and first-person render checks. --quick limits preview size and sample count.
    --check-only skips writing the GLB and allows iterative work away from live imports.

Metres, +Y up, -Z forward. No hull, doors, ramp, collisions or second flight deck.
For render checks only, flightdeck_v2.glb is brought in after export and save, with
its eye origin at (0, .485, -3.8). The three 16:9 screen planes have a centered
origin, +Z local normal and glTF UV (0, 0) in the upper left viewed from inside.
    CabinFlight   720 × 405 mm     port         (-1.325, .48, -1.8)
    CabinPower    720 × 405 mm     starboard    ( 1.325, .48, -1.8)
    CabinAir      480 × 270 mm     port         (-1.370, .46,  3.1)
The outer window rings are open with no transmission shader. Two circular ports
are centered at (±1.65, .52, .28). The low rear sill is flush with deck level.
All textures and lettering are authored here. Geometry helpers and control
hardware are shared in design with blender_src/flightdeck_v2.py.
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
OUT = ROOT / "assets/models/explore/tycho_cabin.glb"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--blend", type=Path)
parser.add_argument("--preview", type=Path)
parser.add_argument("--quick", action="store_true")
parser.add_argument("--check-only", action="store_true")
parser.add_argument("--views",nargs="+",help="Render a named subset, e.g. forward pilot rescue")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Tycho survey cabin"
scene.unit_settings.system = "METRIC"
rng = random.Random(36881)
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
enamel = shader("Tycho | powder coat", .26, .435)
rubber = shader("Tycho | elastomer", .025, .67)
tread = shader("Tycho | basalt tread", .15, .55)
alloy = shader("Tycho | vapour-deposited metal", .71, .35)
print_mat = shader("Tycho | photoluminescent legends", .1, .52, (.13, .18, .19), .48)
ice = shader("Tycho | frost guides", .12, .29, (.25, .75, 1), 3.25)
warm = shader("Tycho | sodium guides", .15, .29, (1, .27, .034), 3.1)
idle = shader("Tycho | powered glass", .07, .64, (.008, .066, .104), 1)
fabric = shader("Tycho | fireproof canvas", .015, .79)
white = shader("Tycho | cabin phosphor", .02, .38, (1,.87,.64), 5.3)
BLACK = rubber, (.005, .008, .013)
GRIP = rubber, (.020, .025, .030)
PAD = tread, (.057, .071, .078)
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
LAMP = white, (.68,.59,.45)
CANVAS = fabric, (.362,.372,.315)
OLIVE = fabric, (.177,.180,.116)
WEB = fabric, (.057,.064,.058)
RESCUE = fabric, (.612,.148,.037)
FAWN = enamel, (.31,.339,.312)
BASIL = enamel, (.084,.211,.202)
RUST = enamel, (.392,.063,.021)
SKY = enamel, (.066,.225,.327)
LCD = idle, (.003, .014, .022)


def tint(paint, gain):
    return paint[0], tuple(min(c * gain, 1.0) for c in paint[1])


class Batch:
    """One indexed mesh per rigid assembly. No per-button scene nodes."""

    def __init__(self, name, matrix):
        self.name = name
        self.matrix = matrix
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
        obj.matrix_local = TO_BLENDER @ self.matrix @ TO_BLENDER.inverted()
        return obj


frame = Matrix.Identity(4)
body = active = Batch("CabinDeck", frame)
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
def part(name, matrix):
    """Use a separate origin for each bay group and optical surface."""
    global active, frame
    previous, base = active, frame
    active = Batch(name, base @ matrix)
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
        layers = [(.293,.293),(1.,0.)] if bevel>=.009 else [(1.,0.)]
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


# Fixed ship references and longitudinal pressure frames.
SIDES = (-1, 1)
RIBS = (-3.265, -.64, 1.20, 2.44, 3.98, 5.68)
FLOOR = -1.03
ROOF = 1.52
FORE = -5.3
AFT = 5.88
EYE = (0, .485, -3.8)


def face(x, y, z, width, height, paint, cut=0):
    outline = perimeter(width, height, cut)
    active.add([(x+a,y+b,z) for a,b in outline],[tuple(range(len(outline)))],paint)


def rivet(x, y, z, radius=.009, paint=TI):
    # Flush captive fasteners along non-removable seams.
    verts = [(x+radius*sin(i*tau/8),y+radius*cos(i*tau/8),z) for i in range(8)]
    active.add(verts,[tuple(reversed(range(8)))],paint)
    a = rng.uniform(-1.5,1.5)
    u,v = radius*.65*cos(a),radius*.65*sin(a)
    strip(x-u,y-v,x+u,y+v,z+.0004,.37*radius,BLACK)


def diagonal_marks(x, y, z, count, h, paint=AMBER, direction=1):
    for i in range(count):
        tx = x + (i-.5*(count-1))*h*.67
        strip(tx-h*.25*direction,y-h*.5,tx+h*.25*direction,y+h*.5,z,h*.32,paint)


def grate(x, y, z, w, h, n, paint=GUN, vertical=False):
    """Sunken radiator blades with a stepped highlight on their rolled lips."""
    with at(pose((x,y,z),rz=90 if vertical else 0)):
        a,b = (h,w) if vertical else (w,h)
        block(0,0,-.013,a,b,.018,BLACK,.011,.002)
        trim(0,0,.0,a,b,.009,INDIGO,.014,-.003)
        pitch = (b-.022)/n
        for i in range(n):
            cy = -.5*b+.011+(i+.5)*pitch
            l,r = -.5*a+.014,.5*a-.014
            active.add([(u,cy+v*pitch,d) for v,d in
                        ((-.39,-.012),(-.06,.0),(.075,-.0008),(.20,-.009)) for u in (l,r)],
                       [(0,1,3,2),(2,3,5,4),(4,5,7,6)],
                       [tint(paint,.66),tint(paint,1.55),paint])


def pull(x, y, z, w, color=TI):
    """A flush D-ring in a shallow pocket on a removable cover."""
    h = w*.44
    face(x,y,z,w,h,BLACK,.15*h)
    face(x,y,z+.0005,w*.81,h*.72,GRIP,.14*h)
    for s in SIDES:
        strip(x+s*w*.25,y+.11*h,x+s*w*.32,y-h*.21,z+.0017,w*.08,color)
    strip(x-w*.255,y+.11*h,x+w*.255,y+.11*h,z+.0017,w*.081,color)
    strip(x-w*.34,y-.22*h,x+w*.34,y-.22*h,z+.0019,w*.075,GUN)


def stave(x,y,z,w,h,paint,depth=.014,bevel=.004):
    """Fixture embedded in a black gasket with a silver reflector and diffuser."""
    cut = min(w,h)*.26
    block(x,y,z-.002,w+.038,h+.032,depth,BLACK,cut+.009,bevel)
    trim(x,y,z-.001,w+.020,h+.016,.005,TI,cut+.006)
    face(x,y,z,w,h,paint,cut)


def handle(a, b, z, rise=.068, r=.014, color=TI):
    """Removable tubular handhold with sockets at both ends."""
    ax,ay = a
    bx,by = b
    u,v = (bx-ax)*.12,(by-ay)*.12
    hose([(ax,ay,z),(ax,ay,z+rise*.74),(ax+u*.44,ay+v*.44,z+rise),
          (bx-u*.44,by-v*.44,z+rise),(bx,by,z+rise*.74),(bx,by,z)],r,color,3,10)
    for x,y in (a,b):
        disc(x,y,z+.016,r*1.72,.019,INDIGO,12,.003)
        disc(x,y,z+.022,r*1.25,.007,TI,12,.002)


def hatch(depth, index):
    # Recessed plate stack terminates at the nominal floor. Along the outer
    # edge of the aisle, removable comb inserts cover a continuous drain run.
    unit = depth-.012
    block(0,0,-.013,1.34,unit,.028,SLATE,.061,.006)
    cap = (.775,1.01,1.07,.88)[index%4]
    block(0,0,-.007,1.241,unit-.083,.013,tint(STONE,cap),.092,.005)
    trim(0,0,-.0065,1.192,unit-.140,.008,INDIGO,.076)
    block(0,0,-.0012,1.079,unit-.218,.011,PAD,.085,.006)
    with at(pose((0,0,.0))):
        for s in SIDES:
            for t in SIDES:
                rivet(s*.611,t*(unit*.5-.127),-.0062,.012)
                rivet(s*.487,t*(unit*.5-.064),-.0062,.009)
            pull(s*.335,.5*unit-.086,-.0056,.119)
            for k in range(3):
                length = unit*.30
                x = s*(.48-k*.029)
                block(x,-.082,.0,.013,length,.012,BLACK,.005,.002)
            chips(.418*s,-unit*.5+.076,-.0059,.129,5)
            # Low-profile tie-down eyes with a recessed thread.
            for k in SIDES:
                x,y = s*.576,k*(unit*.206)
                face(x,y,-.0060,.059,.113,INDIGO,.013)
                face(x,y,-.0056,.042,.084,GUN,.011)
                rivet(x,y,-.005,.014,TI)
            # Fixed track and contrasting edge key.
            block(.743*s,0,-.009,.122,unit,.034,INDIGO,.009,.004)
            block(.743*s,0,-.003,.094,unit-.008,.015,SLATE,.007,.003)
            strip(s*.716,-.5*unit+.018,s*.716,.5*unit-.018,-.002,.011,FAWN)
            if index not in (0,1):
                stave(.757*s,0,-.0005,.013,unit*.38,GOLD if index>7 else CYAN,.011,.002)
            block(.976*s,0,-.001,.302,unit,.044,STONE,.023,.009)
            trim(.976*s,0,-.0004,.220,unit-.11,.006,GUN,.036)
            for t in SIDES:
                a = t*(.5*unit-.078)
                chips(.979*s,a-t*.034,-.00031,.152,6,SLATE)
                face(s*.974,a,-.0004,.078,.026,JET,.009)
                rivet(s*.896,a,-.0007,.008)
            block(s*1.387,0,-.021,.515,unit,.038,INDIGO,.021,.005)
            grate(s*1.205,0,-.004,.126,unit-.041,15)
            block(s*1.454,0,-.008,.341,unit,.023,JET,.017,.007)
    if index in (2,4,7,9):
        # Directional inserts on alternate outer runner plates.
        for s in SIDES:
            cx = s*.976
            for j in range(3):
                y = .039*(j-1)
                for k in SIDES:
                    strip(cx,y+.012,cx+.046*k,y-.012,-.00015,.013,
                          AMBER if j==2 else SLATE)
        label("D / "+str(index).zfill(2),-.284,-.5*unit+.081,-.006,.023,FAWN,.8)
        diagonal_marks(.342,-.5*unit+.08,-.006,5,.019)


def deck():
    with at(pose((0,FLOOR,.29),rx=-90)):
        block(0,0,-.036,3.396,AFT-FORE,.083,JET)
    spacing = (FORE,-4.30,-3.265,-1.96,-.64,.28,1.20,2.44,3.21,3.98,5.17)
    for i,(a,b) in enumerate(zip(spacing,spacing[1:])):
        with at(pose((0,FLOOR,(a+b)*.5),rx=-90)):
            hatch(b-a,i)
    # Airlock threshold. The lowest geometry in the opening is exactly flush.
    with at(pose((0,FLOOR,5.525),rx=-90)):
        block(0,0,-.008,3.294,.700,.034,INDIGO,.018,.005)
        block(0,.154,-.003,2.292,.339,.022,STONE,.037,.006)
        for i in range(-4,5):
            x=i*.237
            block(x,.16,-.001,.203,.208,.012,GRIP,.032,.006)
            for j in range(4):
                face(x,.099+j*.041,-.0004,.166,.014,PAD,.005)
        block(0,-.128,-.0014,2.299,.181,.026,TI,.019,.007)
        label("STAND CLEAR",0,-.128,-.00075,.043,INDIGO,.97,.135)
        for s in SIDES:
            face(s*.71,-.128,-.00075,.690,.114,INDIGO,.009)
            diagonal_marks(.712*s,-.128,.0,14,.067,AMBER,s)
        block(0,-.274,-.003,2.251,.077,.016,BLACK,.009,.003)
        for s in SIDES:
            stave(s*.82,-.274,-.001,.449,.014,GOLD)


def overhead():
    with part("Overhead",pose()):
        with at(pose((0,ROOF,.29),rx=90)):
            block(0,0,-.071,3.396,AFT-FORE,.057,JET)
            for s in SIDES:
                block(1.33*s,0,-.053,.662,AFT-FORE,.03,SLATE)
                for i in range(2):
                    x=s*(.355+.030*i)
                    block(x,0,-.018,.021,AFT-FORE,.070,TI if i==0 else INDIGO,0,.005)
        spacing = (FORE,-4.30,-3.265,-1.96,-.64,.28,1.20,2.44,3.21,3.98,5.68)
        for i,(a,b) in enumerate(zip(spacing,spacing[1:])):
            d = b-a-.024
            with at(pose((0,ROOF,(a+b)*.5),rx=90)):
                block(0,0,-.035,.662,d,.039,INDIGO,.041,.009)
                if i%3==1:
                    grate(0,0,-.014,.526,d-.127,int(d/.037),GUN)
                    for x in (-.105,.105):
                        block(x,0,-.008,.014,d-.111,.030,STONE,.003,.003)
                else:
                    block(0,0,-.012,.588,d-.062,.031,NAVY,.067,.012)
                    trim(0,0,-.011,.527,d-.128,.009,SLATE,.059)
                    for s in SIDES:
                        rivet(.245*s,d*.5-.147,-.010)
                        rivet(.245*s,-d*.5+.147,-.010)
                        face(.126*s,0,-.011,.039,d*.466,JET,.013)
                        strip(.111*s,-d*.213,.111*s,d*.213,-.010,.006,GUN)
                for s in SIDES:
                    with at(pose((s*.727,0,0))):
                        block(0,0,-.042,.612,d,.036,SLATE,.039,.012)
                        block(0,0,-.017,.565,d-.042,.036,FAWN,.046,.013)
                        trim(0,0,-.015,.423,d-.155,.009,STONE,.054)
                        if i in (0,5,8):
                            block(0,.044,-.008,.373,d-.354,.016,STONE,.053,.007)
                            grate(0,.044,-.003,.279,d-.416,6,GUN,True)
                            stave(0,-d*.5+.152,-.006,.26,.025,CYAN,.016)
                        else:
                            # Recessed luminaire, split optic and thermal fins.
                            length = d-.297
                            block(0,0,-.011,.363,length+.058,.022,NAVY,.052,.006)
                            block(0,0,-.005,.308,length,.017,JET,.024,.004)
                            for v in SIDES:
                                stave(v*.057,0,0,.085,length-.070,LAMP,.015)
                            for k in range(3):
                                y=(k-1)*(length-.146)*.46
                                face(s*.132,y,-.002,.008,.036,TI)
                        for t in SIDES:
                            rivet(t*.211,.5*d-.067,-.016)
                            rivet(t*.211,-.5*d+.067,-.016)
                        block(.465*s,0,-.031,.277,d,.037,NAVY,.017,.007)
                        block(.409*s,0,-.010,.112,d,.034,STONE,.013,.008)
        # Recessed frame flanges run across the vault between roof panels.
        for z in RIBS[:-1]:
            with at(pose((0,ROOF,z),rx=90)):
                block(0,0,-.003,2.318,.086,.092,GUN,.021,.009)
                for s in SIDES:
                    strip(s*.348,0,s*.939,0,-.002,.011,INDIGO)
                    rivet(s*.124,0,-.002,.011)


def wall(s, z):
    # Wall face +Z points into the cabin, signed local X runs along the ship.
    return pose((s*1.65,0,z),ry=-s*90)


def rib(s, z, number):
    # Each interrupted arch turns into the flush roof crossbeam at x=±1.07 m.
    joint = [(1.267,-1.03),(1.267,-.838),(1.462,-.619),
             (1.462,.916),(1.407,1.143),(1.169,1.447),(1.057,1.447)]
    if s < 0:
        joint.reverse()
    path = [(x*s,y,z) for x,y in joint]
    hull = [(-.085,-.082),(.062,-.082),(.082,-.062),(.082,.061),(.056,.085),
            (-.079,.085),(-.104,.059),(-.104,-.055)]
    ribbon(path,hull,[STONE,SLATE,INDIGO,NAVY,STONE,FAWN,SLATE,FAWN],cap=GUN)
    for t in SIDES:
        sec = [(d,t*a) for d,a in ((-.058,.082),(.036,.082),(.028,.100),(-.047,.100))]
        ribbon(path,sec if t>0 else sec[::-1],[INDIGO,GUN,SLATE,INDIGO],cap=GUN)
        edge = [(d,t*a) for d,a in ((-.043,.098),(-.026,.098),(-.022,.104),(-.050,.104))]
        ribbon(path,edge if t>0 else edge[::-1],[JET,TI,TI,JET])
    with at(wall(s,z)):
        block(0,.177,.167,.208,1.997,.191,INDIGO,.044,.013)
        block(0,.338,.322,.173,1.107,.046,STONE,.023,.009)
        block(0,.646,.343,.142,.491,.039,FAWN,.029,.010)
        block(0,.677,.346,.114,.367,.008,INDIGO,.017,.003)
        stave(0,.691,.349,.029,.259,CYAN if number<4 else GOLD)
        for t in SIDES:
            captive(.038*t,.442,.344,.008,GUN)
        block(0,.034,.325,.125,.546,.042,NAVY,.013,.009)
        handle((0,-.157),(0,.285),.325,.103,.021,AMBER if number in (0,4) else TI)
        block(0,-.393,.321,.171,.267,.040,BONE,.015,.008)
        face(0,-.348,.322,.149,.112,NAVY,.008)
        label(str(number+1).zfill(2),0,-.35,.323,.063,BONE,.79,.162)
        diagonal_marks(0,-.472,.322,5,.029,AMBER)
        block(0,-.909,.507,.206,.242,.416,INDIGO,.014,.013)
        block(0,-.921,.513,.147,.162,.019,SLATE,.016,.005)
        stave(0,-.920,.515,.085,.014,GOLD,.013,.002)


def services(s, z, width, index):
    # Conduits under a canted fascia. Black and brass lines terminate under
    # each frame so the copper never traverses an open window or doorway.
    with at(wall(s,z)):
        for y,r,d,c in ((1.205,.038,.127,INDIGO),(1.268,.021,.131,BRASS),
                        (1.319,.024,.125,GUN),(1.385,.033,.163,GRIP)):
            line3((-.5*width,y,d),(.5*width,y,d),r,c,12)
        for t in SIDES:
            x = t*width*.298
            block(x,1.276,.206,.044,.292,.137,TI,.018,.006)
            block(x,1.284,.216,.026,.186,.018,NAVY,.006,.003)
            captive(x,1.17,.208,.009,GUN)
        with at(pose((0,1.322,.368),rx=39)):
            d = width-.193
            block(0,0,.0,d,.288,.159,NAVY,.025,.013)
            block(0,0,.017,d-.044,.247,.038,STONE,.033,.009)
            if index in (0,2,4):
                grate(0,-.039,.028,d-.157,.103,max(8,int(d/.042)),GUN,True)
                for k in SIDES:
                    stave(k*(.25*d-.029),.066,.022,.429*d,.020,LAMP)
            else:
                center = d*.38
                for k in SIDES:
                    grate(center*k,0,.025,.147*d,.143,5)
                stave(0,0,.027,d*.453,.069,LAMP)
            for k,t in product(SIDES,SIDES):
                rivet(k*(.5*d-.052),t*.079,.0175)
        # Recessed kick plates and high-visibility route markers.
        block(0,-.892,.309,width-.174,.276,.324,JET,.028,.011)
        block(0,-.844,.339,width-.243,.138,.047,STONE,.018,.008)
        strip(-.5*width+.16,-.889,.5*width-.16,-.889,.340,.007,TI)
        stave(0,-.824,.342,width*.46,.018,CYAN if index<3 else GOLD)
        for t in SIDES:
            x = t*(width*.5-.19)
            rivet(x,-.833,.340,.012)


def observation_port(s):
    """Machine an actual clear opening through the pressure liner."""
    # Filler panels leave a 1.2 m square around the pressure flange.
    block(0,-.555,0,1.84,.950,.084,SLATE)
    block(0,1.320,0,1.84,.400,.084,SLATE)
    for k in SIDES:
        block(k*.76,.52,0,.32,1.20,.084,SLATE)
    with at(pose((0,.52,0))):
        # Annulus from outer square through the spigot and both seals.
        profile = [(None,-.084),(None,0),(.575,.0),(.565,.048),(.542,.080),
                   (.516,.080),(.510,.092),(.465,.095),(.454,.108),(.439,.109),
                   (.429,.101),(.426,.061),(.413,.037),(.412,.012),(.404,.007),
                   (.402,-.060),(.416,-.084),(None,-.084)]
        n = 48
        p = []
        for r,z in profile:
            for i in range(n):
                u,v = cos(i*tau/n),sin(i*tau/n)
                rho = r or .60/max(abs(u),abs(v))
                p.append((u*rho,v*rho,z))
        mats = (SLATE,SLATE,INDIGO,STONE,FAWN,GUN,SLATE,TI,STEEL,GUN,
                INDIGO,JET,GRIP,TI,GUN,STEEL,SLATE)
        active.add(p,bridge(n,len(profile)),[c for c in mats for _ in range(n)])
        for k in range(16):
            a = tau*(k+.5)/16
            ux,uy = cos(a),sin(a)
            disc(.488*ux,.488*uy,.101,.017,.011,INDIGO,10,.002)
            captive(.488*ux,.488*uy,.102,.010)
        for k in range(4):
            a = 90*k
            arc(0,0,.081,.535,.013,AMBER,7,a-23,a+23)
            arc(0,0,.110,.449,.004,CYAN,7,a-7,a+7)
        for t in SIDES:
            # Removable dog-leg cover over the porthole shutter mechanism.
            contour = [(.374,.541),(.685,.541),(.763,.464),(.763,-.415),
                       (.681,-.501),(.424,-.501),(.404,-.467),(.565,-.273),
                       (.593,-.159),(.593,.219),(.528,.365),(.372,.494)]
            plate([(u*t,v) for u,v in contour],.035,.051,NAVY,.008)
            for k in SIDES:
                rivet(.711*t,.394*k,.036,.011)
                rivet(.526*t,.466*k,.036,.008)
            face(.709*t,.019,.036,.029,.493,INDIGO,.009)
            strip(.710*t,-.174,.710*t,.158,.037,.006,GUN)
            diagonal_marks(t*.597,.435,.036,4,.034,FAWN,direction=t)
            chips(.595*t,-.468,.036,.128,9)
            block(.604*t,0,.119,.135,.614,.145,SLATE,.043,.012)
            block(.604*t,0,.128,.096,.477,.026,STONE,.023,.007)
            handle((t*.604,-.169),(t*.604,.169),.128,.089,.018,GUN)
            for k in SIDES:
                rivet(.604*t,k*.213,.129,.013,INDIGO)
        block(0,-.583,.175,1.088,.078,.213,NAVY,.013,.008)
        stave(0,-.583,.176,.354,.012,CYAN)
        label("P / 01" if s<0 else "S / 02",-.376,-.583,.176,.025,INK,.83)
        for i in range(3):
            block(.320+i*.046,-.583,.182,.033,.036,.014,TI,.003,.003)


def fuses(x,y,z,columns,lines,step=.043):
    """Bank of pull-to-release breakers."""
    width,height = columns*step+.021,lines*step+.019
    block(x,y,z,width,height,.025,JET,.014,.005)
    for i,j in product(range(columns),range(lines)):
        u,v = x+(i-.5*(columns-1))*step, y+(j-.5*(lines-1))*step
        face(u,v,z+.0006,step*.86,step*.84,SLATE,.003)
        disc(u,v,z+.007,step*.249,.010,INDIGO,8)
        disc(u,v,z+.012,step*.189,.007,AMBER if i%5==1 and j==1 else GRIP,8)
        if i%3==0:
            face(u,v,z+.0128,.003,.008,FAWN)


def bar_meter(x,y,z,n,pitch,width,value):
    block(x,y,z,width+.015,n*pitch+.019,.015,BLACK,.005,.002)
    for i in range(n):
        paint = (CYAN if i<n-2 else GOLD) if value>i else INDIGO
        face(x,y+(i-.5*(n-1))*pitch,z+.0008,width,pitch*.68,paint)


def cassette(x,y,z,w,h,base,tag,status):
    # Standard two-handle line-replaceable unit.
    with at(pose((x,y,z))):
        block(0,0,-.013,w,h,.173,JET,.021,.005)
        block(0,0,0,w-.017,h-.018,.023,base,.018,.006)
        for t in SIDES:
            u=t*(w*.5-.061)
            block(u,0,.008,.057,h-.058,.01,INDIGO,.012,.003)
            handle((u,-.28*h),(u,.28*h),.008,.036,.009,TI)
            for k in SIDES:
                rivet(u+k*.031,h*.5-.024,.0008,.006,GUN)
        grate(-w*.124,0,.009,w*.381,h-.065,9,GUN,True)
        face(.205*w,0,.001,w*.181,h-.075,NAVY,.005)
        label(tag,.205*w,.017,.002,.0135,INK,.79)
        face(.203*w,-.016,.002,.074,.011,INDIGO,.003)
        face(.182*w,-.016,.003,.025,.005,status)
        face(.216*w,-.016,.003,.018,.005,GUN)
        chips(0,h*.5-.018,.0007,w*.66,8)


def panel_keys():
    for k in range(3):
        for j in range(11):
            x = .038*(j-5)
            y = .038*(k-1)+.012
            color = STONE if j in (0,10) else NAVY
            block(x,y,.021,.034,.033,.016,AMBER if k==2 and j==0 else color,.004,.002)
            face(x,y+.003,.0215,.009,.0023,INK if j!=10 else CYAN)
    block(.016,-.069,.021,.23,.033,.014,SLATE,.006,.003)
    face(.016,-.069,.022,.036,.002,FADE)


def command_pod(s):
    # Offset bay. Extra longitudinal length on the flight-deck side houses
    # a removable engineering patch panel separate from the optical stack.
    with at(wall(s,-1.80)):
        block(-.148*s,.203,.096,2.414,1.956,.114,JET,.083,.013)
        block(0,.485,.154,1.867,1.322,.091,SLATE,.121,.016)
        trim(0,.485,.155,1.794,1.247,.018,INDIGO,.102)
        block(0,.513,.218,1.545,.907,.124,FAWN,.112,.017)
        block(0,.491,.275,1.472,.785,.089,INDIGO,.072,.014)
        block(0,.486,.293,1.403,.659,.031,NAVY,.055,.009)
        # Recessed twin-light eyebrow and index bolts.
        block(0,.865,.385,1.492,.095,.193,SLATE,.024,.014)
        block(0,.857,.392,1.321,.049,.019,JET,.018,.006)
        for t in SIDES:
            stave(.361*t,.858,.394,.337,.009,LAMP,.012,.002)
            rivet(.711*t,.866,.386,.011)
        label("NAV  /  L" if s<0 else "EPS  /  R",0,.857,.394,.021,INK)
        with at(pose((0,.48,.325))):
            display("CabinFlight" if s<0 else "CabinPower",.72,.405,
                    "INERTIAL NAVIGATION" if s<0 else "POWER DISTRIBUTION")
        for t in SIDES:
            x = t*.552
            block(x,.483,.305,.236,.496,.035,SLATE,.023,.005)
            if s==t:
                for j in range(3):
                    bar_meter(x+.053*(j-1),.533,.31,12,.019,.030,[7,9,11][j])
                    rotary(x+.054*(j-1),.345,.311,.019,(-60,30,67)[j],TI)
                label("BUS  1  2  3",x,.697,.307,.014,INK,.76)
            else:
                grate(x,.626,.311,.152,.128,7)
                block(x,.415,.315,.16,.228,.027,GUN,.016,.005)
                fuses(x,.415,.323,3,4,.041)
            for k in SIDES:
                captive(x+.101*k,.260,.305,.006)
                captive(x+.101*k,.706,.305,.006)
            # Structural guards behind the sloping desk.
            block(t*.756,.023,.451,.113,.455,.352,STONE,.051,.016)
            block(t*.756,.023,.462,.072,.354,.028,SLATE,.019,.006)
            handle((t*.756,-.069),(t*.756,.131),.462,.063,.014,AMBER)
            block(t*.81,.656,.189,.096,.61,.094,STONE,.027,.009)
            for k in SIDES:
                rivet(.810*t,.656+.254*k,.19,.012)
        block(0,-.061,.339,1.448,.28,.181,INDIGO,.022,.012)
        with at(pose((0,.088,.399),rx=-53)):
            block(0,0,0,1.440,.363,.149,SLATE,.041,.013)
            block(0,0,.006,1.377,.288,.019,JET,.026,.008)
            block(0,0,.011,.467,.219,.009,GUN,.013,.003)
            panel_keys()
            for k in SIDES:
                x=k*.472
                block(x,0,.011,.394,.218,.019,NAVY,.021,.004)
                for j in range(3):
                    u=x+(j-1)*.112
                    rotary(u,.037,.012,.038,rng.uniform(-85,85),TI if j==0 else SLATE)
                    block(u,-.064,.026,.094,.035,.019,GRIP,.008,.003)
                    face(u,-.064,.027,.033,.004,INK if j else (GOLD if k==s else CYAN))
            for side in SIDES:
                for j,key in enumerate(("AZ","TRIM","ALT") if s<0 else ("BUS","LINK","AUX")):
                    ux = side*.472+(j-1)*.112
                    label(key,ux,-.018,.012,.009,FADE,.83)
                for x in (.287,.657):
                    rivet(side*x,-.128,.007,.006,TI)
            chips(0,-.157,.0007,1.21,17,GUN)
        # Tower and dual lower electronics drawers with braided power lines.
        block(0,-.452,.219,1.490,.627,.171,JET,.067,.017)
        for t in SIDES:
            for j in range(2):
                cassette(t*.352,-.355-.226*j,.292,.681,.213,
                         STONE if j==0 else SLATE,("GYR " if s<0 else "FDR ")+str(j+2+t),
                         GOLD if j else CYAN)
            for j in range(3):
                x=t*(.773+.039*j)
                hose([(x,-.045,.202),(x,-.209,.233),(x,-.347,.241),
                      (x+.023*t,-.490,.207),(x,-.655,.19),(x,-.79,.179)],
                     .015, (BRASS,BLACK,GUN)[j],3)
            for v in (-.356,-.607):
                block(t*.812,v,.262,.154,.039,.127,TI,.006,.004)
                rivet(t*.812,v,.263,.009,INDIGO)
        x = -s*1.117
        block(x,.167,.185,.326,1.781,.114,SLATE,.051,.013)
        block(x,.366,.214,.268,1.163,.044,NAVY,.051,.009)
        grate(x,.752,.220,.196,.221,8)
        handle((x,.023),(x,.458),.214,.097,.022,TI)
        stave(x,-.137,.217,.132,.013,GOLD)
        block(x,-.438,.223,.267,.376,.052,GUN,.027,.009)
        grate(x,-.438,.231,.186,.281,11)


def cockpit_transition():
    """Solid cheeks below the window belt and hardware aft of the canopy."""
    block(0,-.565,-5.195,3.396,.93,.105,INDIGO,.024,.009)
    block(0,-.150,-5.181,3.396,.086,.117,SLATE,.012,.007)
    block(0,1.467,-5.188,3.396,.122,.111,SLATE,.018,.012)
    for s in SIDES:
        with at(wall(s,-4.279)):
            block(0,-.565,.0,2.04,.930,.084,NAVY,.013,.008)
            block(0,-.137,.034,2.04,.076,.111,SLATE,.011,.007)
            block(0,-.142,.036,1.944,.034,.012,INDIGO,.004,.002)
            block(0,1.478,.0,2.04,.116,.084,SLATE,.014,.009)
        # Continue the inner pressure liner from the last bay to the window
        # jamb. Relief behind the upper and lower sill prevents coplanar faces.
        with at(wall(s,-3.3325)):
            block(0,.245,-.007,.135,2.55,.077,INDIGO)
        # Outer buttresses meet both the survey cabin and Tycho's rear hoop.
        block(s*.818,-.612,-3.35,.049,.793,.143,JET,.008,.004)
        plate([(s*u,v) for u,v in ((.805,-1.03),(1.634,-1.03),(1.634,1.52),
              (1.11,1.52),(.862,1.226),(.796,.878),(.82,.273),(.805,.048))],
              -3.321,.078,NAVY,.009)
        with at(pose((s*1.082,.04,-3.3))):
            block(0,-.511,.0,.483,1.108,.116,INDIGO,.076,.015)
            block(0,-.527,.036,.413,.959,.092,SLATE,.064,.017)
            block(0,-.445,.044,.349,.661,.036,NAVY,.028,.007)
            grate(0,-.588,.051,.294,.256,10)
            block(0,-.284,.058,.259,.211,.029,STONE,.023,.009)
            face(0,-.284,.059,.212,.15,JET,.012)
            block(0,-.274,.082,.153,.058,.032,GUN,.011,.005)
            face(0,-.272,.083,.077,.014,AMBER)
            for k in SIDES:
                rivet(.153*k,-.873,.037,.011)
                rivet(.153*k,-.143,.045,.009)
            chips(0,-.084,.037,.294,7)
            # Dual escape release with a soft-booted loom below.
            block(0,.558,.009,.388,.958,.098,STONE,.072,.014)
            block(0,.524,.033,.325,.799,.049,FAWN,.049,.012)
            block(0,.449,.047,.247,.549,.034,JET,.042,.008)
            handle((0,.241),(0,.653),.047,.098,.021,AMBER)
            block(0,.81,.039,.249,.096,.014,INDIGO,.017,.004)
            label("RELEASE",0,.811,.040,.026,INK,.84)
            for j in range(3):
                x = (.033*j-.033)*s
                hose([(x,.166,.024),(x,.096,.105),(x-.041*s,.052,.098),
                      (x-.129*s,.012,.064),(x-.129*s,-.119,.043)],
                     .014,GRIP if j else BRASS,3)
            block(-.118*s,-.021,.096,.147,.039,.102,TI,.007,.004)
            captive(-.112*s,-.021,.096,.009,GUN)
            diagonal_marks(.027,-.006,.010,3,.04,AMBER)
        with at(pose((s*.899,.493,-3.391),rz=s*5)):
            block(0,0,.066,.160,.775,.128,INDIGO,.027,.014)
            block(0,0,.078,.099,.718,.023,GUN,.022,.005)
            for j in range(4):
                captive(0,.097+.068*j,.079,.011,INDIGO)
            stave(0,-.154,.081,.013,.238,CYAN)
    header = [(-1.419,1.52),(1.419,1.52),(1.417,.907),(.962,.873),(.832,.882),
              (.687,1.056),(.44,1.101),(-.44,1.101),(-.687,1.056),(-.832,.882),
              (-.962,.873),(-1.417,.907)]
    plate(header,-3.304,.095,INDIGO,.011)
    curve = [(-.913,.659,-3.347),(-.862,.895,-3.347),(-.677,1.102,-3.347),
             (-.395,1.157,-3.347),(.395,1.157,-3.347),(.677,1.102,-3.347),
             (.862,.895,-3.347),(.913,.659,-3.347)]
    ribbon(curve,[(-.037,-.031),(.043,-.031),(.066,.043),(.045,.088),
           (-.038,.088),(-.061,.066),(-.061,.016)],
           [INDIGO,SLATE,TI,FAWN,STONE,GUN,SLATE],cap=GUN)
    ribbon(curve,[(-.011,.086),(.016,.086),(.022,.095),(-.019,.095)],
           [INDIGO,TI,SLATE,TI])
    block(0,1.349,-3.275,1.567,.262,.064,SLATE,.061,.013)
    block(0,1.352,-3.254,1.268,.216,.051,NAVY,.041,.009)
    block(0,1.353,-3.244,1.182,.157,.028,INDIGO,.024,.005)
    for s in SIDES:
        grate(s*.876,1.294,-3.286,.161,.172,7)
        captive(s*.677,1.36,-3.273,.014)
        stave(s*.339,1.161,-3.242,.207,.014,LAMP)
    # Reserved dark central plate for the game's own flight-deck sign.


def pressure_jamb():
    """Rear jamb. Sliding leaves, sill linkage and boarding ramp live in Godot."""
    with at(pose((0,0,AFT),ry=180)):
        block(0,1.449,.144,3.396,.178,.144,INDIGO)
        block(0,1.431,.166,2.499,.146,.039,STONE,.017,.008)
        block(0,1.433,.192,1.533,.134,.042,NAVY,.025,.009)
        for t in SIDES:
            x = t*1.413
            with at(pose((x,.245,0))):
                block(0,0,.204,.566,2.55,.204,INDIGO)
                block(-.028*t,-.044,.247,.482,2.439,.067,BONE,.034,.012)
                block(-.046*t,-.038,.267,.351,2.279,.055,NAVY,.054,.013)
                block(-.042*t,.056,.285,.283,1.998,.039,GUN,.063,.009)
                block(-.042*t,.048,.295,.213,1.919,.016,INDIGO,.031,.006)
                for k in SIDES:
                    stave(-.036*t,.739*k+.051,.302,.058,.372,GOLD)
                    rivet(.121*t,.977*k,.268,.014)
                handle((-.079*t,-.363),(-.079*t,.203),.295,.108,.023,AMBER)
                block(-.042*t,.419,.319,.195,.211,.058,SLATE,.014,.007)
                face(-.042*t,.419,.320,.157,.168,JET,.011)
                diagonal_marks(-.042*t,.461,.321,4,.038,GOLD,t)
                label("SEAL",-.042*t,.386,.321,.022,INK,.83)
                for k in range(8):
                    y=-.896+.261*k
                    rivet(-.241*t,y,.248,.01,INDIGO)
                # Recessed guide key and flexible pressure seal.
                block(-.256*t,-.034,.174,.034,2.481,.089,GRIP)
            stave(t*.951,1.433,.169,.237,.015,GOLD)
            for k in SIDES:
                rivet(t*(1.125+.036*k),1.433,.167,.009,INDIGO)


def duffel(x,y,z,w,h,d,cloth,tag):
    """Quilted pressure-resistant stash bag, sewn gusset and captive straps."""
    n = 40
    a,b = w*.5,h*.5
    with at(pose((x,y,z))):
        def power(t,p=.34):
            return (-1 if t<0 else 1)*abs(t)**p

        phase = rng.uniform(.0,tau)
        shape = [(.82,-1),(.98,-.84),(1,-.60),(1.016,-.51),(.994,-.493),
                 (1,-.44),(.98,-.25),(.916,-.092),(.87,-.077),(.81,-.048),
                 (.66,-.018),(.30,0)]
        p = []
        for j,(scale,depth) in enumerate(shape):
            for i in range(n):
                theta = i*tau/n
                u,v = power(cos(theta)),power(sin(theta))
                ripple = .008*cos(11*theta+phase+.3*j)+.007*sin(23*theta+.6*j)
                folds = (.5+.5*cos(8*theta+phase))*sin(17*theta+.36*j)
                v += (1-abs(v))*.025*sin(4*theta+phase)
                p.append((a*u*(scale+ripple),b*v*(scale+ripple+.041*abs(u)*folds),
                          d*(depth+.032*folds*scale)+.003*cos(9*theta)))
        faces = bridge(n,len(shape))
        paints = [cloth if j not in (2,3,7) else tint(cloth,.52)
                  for j in range(len(shape)-1) for i in range(n)]
        active.add(p,faces+[tuple(range(len(p)-n,len(p)))],paints+[cloth],True)
        for t in SIDES:
            x0 = .59*a*t
            straps = []
            for v,depth in [(-1.04,-.88),(-1.04,-.41),(-1.03,-.17),(-.82,.011),
                            (-.28,.031),(.47,.046),(.82,.011),(1.028,-.174),
                            (1.054,-.52),(1.046,-.83)]:
                straps.extend([(x0+dx,v*b,d*depth) for dx in (-.023,-.017,.017,.023)])
            active.add(straps,bridge(4,10,closed=False),[OLIVE,WEB,OLIVE]*9,True)
            with at(pose((x0,-b*.18,.031*d))):
                block(0,0,.013,.067,.079,.023,GRIP,.009,.005)
                face(0,0,.014,.052,.054,TI,.006)
                face(0,0,.015,.037,.023,INDIGO,.004)
                for k in SIDES:
                    rivet(.023*k,.0,.016,.004,BLACK)
            block(t*a*.87,-.076*b,-d*.032,.049,.156,.044,WEB,.021,.008)
        block(0,0,.009,w*.366,h*.46,.029,tint(cloth,.86),.018,.006)
        trim(0,0,.010,w*.32,h*.35,.002,WEB,.013)
        face(0,.026*h,.011,w*.284,min(.049,h*.24),WEB,.006)
        label(tag,0,.026*h,.012,min(.022,w*.26/max(1,len(tag))),CANVAS,.84)
        if w>.50:
            strip(-.116*w,-.102*h,.068*w,-.102*h,.012,.007,RESCUE)
            for i in range(3):
                face(w*.089+i*.011,-.102*h,.012,.006,.007,WEB)
        grab = [(u*a,v*b,depth*d) for u,v,depth in
                ((-.38,.47,-.044),(-.32,.67,.015),(-.20,.74,.071),
                 (.18,.72,.079),(.32,.68,.032),(.38,.47,-.04))]
        hose(grab,.012,WEB,3,8)


def window_storage(s):
    block(0,-.418,.077,1.596,.599,.095,INDIGO,.039,.013)
    block(0,-.708,.362,1.515,.107,.342,SLATE,.014,.009)
    block(0,-.674,.384,1.479,.044,.058,TI,.009,.006)
    for k in SIDES:
        block(k*.714,-.426,.292,.061,.477,.244,GUN,.018,.009)
        rivet(k*.712,-.628,.293,.012)
    with at(pose((.306*s,-.452,.0))):
        # Warm field cloth and cool wall liner keep a clear light-dark split.
        duffel(0,0,.369,.648,.402,.277,OLIVE if s==1 else CANVAS,"PATCH  03")
    with at(pose((-.373*s,-.439,0))):
        block(0,0,.294,.512,.435,.249,STONE,.051,.011)
        block(0,0,.328,.476,.384,.059,BASIL if s>0 else RUST,.036,.009)
        trim(0,0,.329,.381,.292,.009,SLATE,.036)
        for k in SIDES:
            block(k*.157,0,.348,.039,.387,.043,GUN,.009,.005)
            rivet(k*.157,.142,.349,.009)
            rivet(k*.157,-.142,.349,.009)
        face(0,.0,.330,.225,.124,JET,.012)
        label("RIG  2" if s>0 else "MED  1",0,.0,.331,.033,INK,.89)
        face(0,-.097,.329,.183,.017,AMBER)
        chips(0,.178,.329,.329,14)
    for t in SIDES:
        block(t*.401,-.736,.371,.623,.023,.039,INDIGO,.006,.003)
        diagonal_marks(t*.401,-.735,.372,5,.018,AMBER)


def crew_lockers(s):
    block(0,.204,.13,.988,1.900,.126,INDIGO,.055,.014)
    block(0,.204,.214,.945,1.847,.133,STONE,.061,.012)
    for k in SIDES:
        with at(pose((k*.228,.214,.217))):
            block(0,0,.017,.441,1.771,.054,JET,.029,.008)
            if s==-1 and k==1:
                # Missing cover exposes two secured supply rolls.
                for j,color in enumerate((OLIVE,WEB,RESCUE)):
                    y=(j-1)*.551
                    block(0,y-.255,.198,.421,.035,.188,GUN,.005,.004)
                    duffel(0,y-.024,.226,.360,.431,.184,color,("A 12","B 09","C 20")[j])
                continue
            base = BONE if s!=k else FAWN
            block(0,0,.041,.414,1.752,.071,base,.032,.009)
            trim(0,0,.042,.361,1.636,.006,STONE,.029)
            block(0,.537,.052,.311,.464,.023,tint(base,.88),.027,.007)
            grate(0,.659,.055,.238,.137,6)
            face(0,.441,.053,.249,.129,NAVY,.013)
            label(("P" if s<0 else "S")+" / "+("03" if k<0 else "04"),
                  0,.441,.054,.042,INK,.76,.14)
            face(0,.349,.053,.186,.018,AMBER if s==k else BASIL)
            handle((-k*.101,-.213),(-k*.101,.179),.041,.066,.016,INDIGO)
            for y in (-.556,-.430):
                face(-k*.082,y,.042,.144,.069,STONE,.011)
                pull(-k*.082,y,.043,.118,GUN)
            for j in range(3):
                x = k*(.048+.036*j)
                block(x,-.195,.049,.016,.868,.018,STONE,.006,.003)
            for t in SIDES:
                block(k*.197,t*.604,.054,.034,.166,.057,GUN,.007,.003)
                for yy in (-.056,.056):
                    rivet(k*.194,t*.604+yy,.055,.007)
            chips(0,-.846,.042,.36,18)
            chips(0,.307,.053,.212,9)
            diagonal_marks(.043,-.748,.042,4,.043,STONE)


def spindle(x,z,rows,paints,n=20):
    """Turned pressure hardware about world vertical in bay-local axes."""
    p = [(x+r*cos(a*tau/n),y,z-r*sin(a*tau/n)) for y,r in rows for a in range(n)]
    faces = [tuple(reversed(range(n)))]+bridge(n,len(rows))+[tuple(range(len(p)-n,len(p)))]
    colors = [paints[0]]+[c for c in paints for i in range(n)]+[paints[-1]]
    assert len(faces)==len(colors)
    active.add(p,faces,colors,[False]+[True]*(len(faces)-2)+[False])


def ferrule(x,y,z,r,h,paint=STEEL,n=12):
    with at(pose((x,y,z),rx=-90)):
        disc(0,0,.5*h,r,h,paint,n,min(.003,h*.21))


def bottle(x,y,z,r,h,paint,tag):
    """Composite overwrapped reservoir with domed ends and a raised collar."""
    profile = [(-.50,.36),(-.49,.62),(-.461,.83),(-.41,.961),(-.359,1),(.334,1),
               (.362,.969),(.402,.884),(.438,.731),(.469,.48),(.483,.286),(.5,.253)]
    spindle(x,z,[(y+h*u,r*v) for u,v in profile],[paint]*(len(profile)-1),24)
    ferrule(x,y+h*.515,z,r*.296,h*.091,GUN)
    ferrule(x,y+h*.556,z,r*.201,h*.084,BRASS,8)
    ferrule(x,y-h*.479,z,r*.687,h*.058,GRIP)
    for k in SIDES:
        cy = y+k*.268*h
        block(x,cy,z,r*2.15,h*.087,z-.039,INDIGO,.014,.006)
        ferrule(x,cy,z,r*1.038,h*.075,GRIP,24)
        ferrule(x,cy,z,r*1.065,h*.047,TI,24)
        block(x-.264*r,cy,z+r*1.086,.468*r,.074*h,.036,GUN,.009,.005)
        rivet(x-.264*r,cy,z+r*1.0865,.009,INDIGO)
    for f in (.158,.17):
        ferrule(x,y+f*h,z,r+.0018,.006,BONE,24)
    ferrule(x,y-.111*h,z,r+.002,.011,AMBER,24)
    with at(pose((x,y+.03*h,z+r))):
        block(0,0,.006,r*1.042,h*.197,.038,INDIGO,.017,.004)
        face(0,0,.007,r*.913,h*.133,FAWN,.007)
        label(tag,0,h*.009,.008,r*.221,NAVY,.79,.152)
        strip(-r*.279,-h*.03,r*.304,-h*.03,.008,.005,STONE)
        for i in range(7):
            xx = (i-3)*r*.075
            strip(xx,-h*.045,xx,-h*.029,.008,.002 if i%2 else .004,NAVY)


def manometer(x,y,z,r,value):
    """Mechanical backup gauge, bent needle and two alarm bands."""
    disc(x,y,z,r,.038,INDIGO,24,.005)
    arc(x,y,z+.004,r*.94,r*.099,TI,32,rise=.003)
    disc(x,y,z+.002,r*.809,.007,BONE,24)
    for start,end,c in ((-123,-60,AMBER),(-56,58,BASIL),(62,121,RED)):
        arc(x,y,z+.0027,r*.73,r*.112,c,9,start,end)
    for k in range(13):
        a = radians(k*20-120)
        strip(x+r*.475*sin(a),y+r*.475*cos(a),
              x+r*.663*sin(a),y+r*.663*cos(a),z+.0034,r*.025,INDIGO)
    label("BAR",x,y-.35*r,z+.0026,r*.127,NAVY,.83)
    a = radians(value)
    strip(x-r*.16*sin(a),y-r*.16*cos(a),
          x+r*.696*sin(a),y+r*.696*cos(a),z+.005,r*.051,RED)
    disc(x,y,z+.006,r*.098,.005,INDIGO,8)


def tap(x,y,z,r,color):
    disc(x,y,z,r*.21,.119,GUN,12,.004)
    p = [(x+r*cos(i*tau/24),y+r*sin(i*tau/24),z) for i in range(25)]
    hose(p,r*.111,color,1,8)
    for i in range(3):
        a = tau*i/3
        line3((x,y,z-.013),(x+r*cos(a),y+r*sin(a),z),r*.077,color,8)
    disc(x,y,z+.013,r*.206,.026,color,12,.004)
    disc(x,y,z+.021,r*.127,.018,STEEL,6,.002)


def atmosphere():
    """Port atmosphere service station and emergency oxygen bypass."""
    block(0,.204,.128,1.261,1.866,.148,SLATE,.061,.013)
    block(0,.568,.181,1.164,1.031,.066,STONE,.054,.013)
    block(0,.473,.229,1.077,.604,.086,INDIGO,.041,.013)
    block(.11,.46,.253,.637,.453,.053,SLATE,.039,.011)
    with at(pose((.11,.46,.28))):
        display("CabinAir",.48,.27,"ATMOSPHERE")
    block(-.345,.467,.245,.238,.447,.041,SKY,.021,.005)
    manometer(-.345,.551,.271,.084,-17)
    for k in SIDES:
        rotary(-.345+.053*k,.349,.251,.032,k*38,SLATE)
    block(0,.822,.318,1.124,.087,.164,GUN,.018,.009)
    stave(0,.822,.321,.663,.014,CYAN)
    for k in SIDES:
        grate(k*.265,.961,.191,.43,.115,14,GUN,True)
        rivet(.469*k,.824,.319,.013)
    block(0,.092,.211,1.046,.147,.106,NAVY,.019,.009)
    label("ECLSS  /  AIR RETURN",-.085,.094,.212,.031,INK,.94)
    diagonal_marks(.366,.097,.212,5,.037,CYAN)
    block(0,-.343,.157,1.149,.658,.059,INDIGO,.038,.009)
    for j in range(3):
        x=(j-1)*.349
        block(x,-.335,.221,.313,.529,.099,STONE,.036,.012)
        block(x,-.335,.239,.278,.484,.038,FAWN,.026,.008)
        grate(x,-.432,.247,.211,.216,10,GUN,True)
        pull(x,-.258,.241,.124,GUN)
        label("C "+str(j+1),x,-.154,.240,.032,INDIGO)
        for k in SIDES:
            rivet(x+k*.113,-.132,.240,.008,GUN)
        chips(x,-.553,.240,.247,6)
    for k in SIDES:
        hose([(.541*k,-.652,.195),(.553*k,-.378,.253),(.545*k,.093,.267),
              (.546*k,.179,.269),(.501*k,.227,.259),(.493*k,.317,.188)],
             .022,BRASS if k==1 else GRIP,3)
        for y in (-.533,-.173,.124):
            block(k*.539,y,.292,.097,.041,.172,TI,.011,.004)
            rivet(k*.543,y,.293,.009,GUN)


def coolant():
    # Starboard service side. The two vessels share one header and return.
    block(0,.179,.085,1.236,1.859,.076,SLATE,.051,.011)
    block(0,.118,.119,1.136,1.620,.063,NAVY,.050,.011)
    for t in SIDES:
        x = .248*t
        block(x,-.013,.152,.429,1.229,.045,INDIGO,.049,.008)
        bottle(x,-.045,.323,.162,.908,BASIL if t==-1 else FAWN,
               "HX " + ("A" if t<0 else "B"))
        block(x,-.565,.441,.388,.123,.331,SLATE,.018,.009)
        block(x,-.565,.463,.312,.067,.039,GUN,.014,.006)
        for k in SIDES:
            rivet(x+.124*k,-.565,.464,.010)
        hose([(x,.474,.323),(x,.548,.323),(.293*t,.599,.318),
              (.424*t,.64,.313),(.491*t,.645,.225),(.492*t,.666,.141)],
             .025,BRASS,4,10)
        ferrule(x,.516,.323,.039,.044,GUN,8)
        block(x,.581,.336,.113,.123,.171,TI,.022,.009)
        tap(x,.578,.414,.098,AMBER if t==1 else SKY)
        for j in range(2):
            u=t*(.513+.042*j)
            line3((u,-.583,.164),(u,.729,.164),.019,TI if j==0 else GUN)
        for y in (-.514,-.121,.189,.512):
            block(.535*t,y,.204,.124,.038,.103,GUN,.006,.003)
            rivet(.535*t,y,.205,.008)
    block(0,.883,.248,1.126,.336,.184,STONE,.043,.013)
    block(0,.876,.272,1.058,.267,.043,SLATE,.028,.007)
    for k in SIDES:
        manometer(.362*k,.876,.306,.095,9*k)
        bar_meter(.209*k,.884,.284,8,.021,.049,5 if k<0 else 6)
    face(0,.889,.273,.279,.155,INDIGO,.009)
    label("THERMAL",0,.912,.274,.032,INK,.91)
    stave(0,.844,.276,.149,.009,GOLD,.011,.002)
    line3((0,.761,.241),(0,.657,.241),.025,BRASS)
    line3((-.269,.656,.241),(.269,.656,.241),.025,BRASS)


def emergency_frame(caption):
    block(0,.204,.074,1.416,1.875,.079,INDIGO,.057,.014)
    block(0,.197,.147,1.337,1.837,.113,STONE,.046,.017)
    block(0,.128,.169,1.253,1.597,.062,JET,.063,.012)
    block(0,.993,.227,1.233,.167,.119,RUST,.024,.009)
    block(0,.998,.234,1.017,.123,.029,INDIGO,.019,.006)
    label(caption,0,.998,.235,.031,INK,.94,.13)
    for k in SIDES:
        stave(k*.434,.998,.237,.073,.018,GOLD)
        for t in SIDES:
            rivet(k*.551,.998+t*.052,.228,.009)
        for j in range(5):
            rivet(.644*k,-.516+.306*j,.148,.01,GUN)
        chips(.266*k,.934,.228,.492,13)
    for k in SIDES:
        block(k*.117,-.684,.283,.091,.092,.218,GUN,.018,.006)
        rivet(k*.117,-.682,.284,.013)


def suppression():
    emergency_frame("FIRE  /  RESCUE")
    with at(pose((-.252,.034,.0))):
        block(0,.046,.202,.647,1.357,.069,SLATE,.062,.012)
        block(0,.136,.208,.557,1.113,.027,INDIGO,.043,.009)
        # One-hand pull extinguisher, pressure gauge, safety pin and horn.
        bottle(-.044,-.047,.375,.138,.755,RED,"FIRE")
        block(-.044,-.466,.502,.394,.071,.357,INDIGO,.015,.007)
        strip(-.208,-.468,.122,-.468,.503,.023,AMBER)
        chips(-.041,-.467,.504,.268,17,SLATE)
        for k in SIDES:
            rivet(-.044+.144*k,-.466,.504)
        block(-.044,.389,.405,.126,.069,.083,BRASS,.013,.005)
        manometer(-.044,.391,.442,.041,12)
        with at(pose((-.044,.463,.372),rz=-11)):
            block(-.058,0,.022,.229,.028,.055,GRIP,.008,.004)
            block(-.104,.026,.015,.175,.023,.041,TI,.005,.003)
            block(.031,-.032,.024,.067,.083,.051,GUN,.009,.005)
            captive(.039,-.021,.025,.01)
            strip(.026,-.036,.092,-.069,.026,.008,AMBER)
            arc(.115,-.086,.026,.031,.006,AMBER,19)
        hose([(.021,.388,.369),(.122,.408,.404),(.201,.371,.431),
              (.208,.233,.436),(.174,.143,.441),(.165,.049,.424)],
             .022,GRIP,4,10)
        spindle(.165,.424,[(-.178,.057),(-.157,.056),(.016,.029),(.037,.022),(.071,.021)],
                [GUN,NAVY,INDIGO,TI],16)
        ferrule(.165,.061,.424,.028,.037,BRASS)
        block(.170,-.068,.469,.102,.049,.303,GUN,.008,.003)
        rivet(.170,-.068,.470,.011)
        label("PULL   PIN",0,.622,.209,.029,INK,.95)
        for k in SIDES:
            diagonal_marks(.198*k,.622,.209,3,.036,AMBER)
        stave(0,.763,.182,.172,.012,GOLD)
    with at(pose((.333,.12,0))):
        block(0,0,.245,.523,1.499,.101,GUN,.036,.009)
        block(0,.154,.341,.479,1.071,.133,FAWN,.049,.015)
        block(0,.175,.353,.423,.937,.029,BONE,.036,.009)
        trim(0,.175,.354,.358,.865,.008,STONE,.032)
        face(0,.432,.355,.283,.228,RUST,.022)
        badge(0,.479,.357,.071,BONE)
        label("RESCUE",0,.375,.357,.036,INK,.95,.136)
        handle((-.124,-.153),(-.124,.225),.354,.059,.015,INDIGO)
        for i in range(4):
            face(.063,.195-.038*i,.355,.124,.013,GUN)
        label("R / 02",.071,-.073,.355,.019,INDIGO)
        for k in SIDES:
            block(.206,.175+.332*k,.364,.051,.172,.047,GUN,.009,.006)
            rivet(.206,.175+.392*k,.365)
            rivet(.206,.175+.272*k,.365)
        block(0,-.55,.309,.464,.259,.102,INDIGO,.026,.007)
        grate(0,-.55,.319,.366,.181,11,GUN,True)
        chips(0,-.293,.354,.316,17)


def oxygen_station():
    emergency_frame("O2  /  SUIT UMBILICAL")
    with at(pose((-.183,.384,0))):
        # Four active turns on a B-style reel with an open, four-spoke flange.
        disc(0,0,.233,.391,.089,GUN,40,.009)
        disc(0,0,.402,.262,.184,INDIGO,32,.009)
        coil = []
        for j in range(129):
            a = tau*j/32
            coil.append((.29*sin(a),-.29*cos(a),.265+.167*j/128))
        coil.extend([(.264,-.296,.425),(.376,-.393,.408),(.372,-.695,.314),
                     (.442,-.781,.344),(.581,-.752,.365),(.622,-.556,.362)])
        hose(coil,.0205,AMBER,2,8)
        # Second dark band gives the hose a braided casing.
        for j in range(12):
            i = 3+10*j
            line3(coil[i],coil[i+1],.0229,GRIP,10)
        rim = [(.354,.436),(.357,.462),(.349,.476),(.324,.476),
               (.316,.469),(.316,.436),(.354,.436)]
        p = [(r*cos(i*tau/44),r*sin(i*tau/44),z) for r,z in rim for i in range(44)]
        active.add(p,bridge(44,len(rim)),[m for m in (GUN,TI,SLATE,GUN,INDIGO,INDIGO)
                                            for _ in range(44)])
        for k in range(4):
            with at(pose(rz=45+90*k)):
                block(0,.202,.476,.084,.269,.026,SLATE,.012,.005)
                face(0,.198,.477,.026,.173,GUN,.011)
                captive(0,.337,.477,.011)
        disc(0,0,.489,.111,.094,GUN,28,.007)
        disc(0,0,.502,.087,.025,SLATE,24,.005)
        label("O2",0,.0,.503,.051,INK)
        arc(0,0,.503,.072,.006,CYAN,16,-61,64)
        arc(0,0,.503,.072,.006,TI,16,121,236)
        disc(.213,.213,.529,.023,.058,GRIP,12,.003)
        disc(.213,.213,.543,.031,.023,TI,16,.003)
    # Polarized supply coupling with isolation sleeve.
    block(.446,.177,.293,.229,1.281,.181,SLATE,.024,.009)
    block(.446,.234,.319,.161,.963,.061,INDIGO,.014,.005)
    manometer(.446,.544,.36,.069,3)
    spindle(.439,.362,[(-.207,.032),(-.156,.027),(-.135,.045),(.032,.042),
                       (.056,.048),(.088,.037),(.134,.039)],
            [GRIP,GUN,SLATE,GUN,TI,INDIGO],16)
    ferrule(.439,-.165,.362,.039,.037,TI,10)
    ferrule(.439,.038,.362,.057,.032,BRASS,8)
    block(.439,.152,.429,.136,.089,.129,TI,.019,.009)
    block(.439,.152,.435,.109,.067,.013,NAVY,.013,.003)
    face(.439,.152,.436,.059,.014,CYAN)
    block(.439,-.083,.424,.134,.036,.122,STEEL,.013,.006)
    rivet(.439,-.083,.425,.009,GUN)
    label("LOCK",.443,.334,.32,.022,INK,.87)
    for i in range(4):
        face(.401+.028*i,.281,.32,.016,.024,GOLD if i==3 else TI)
    # Tether case and a spare filter bank.
    block(-.216,-.386,.261,.691,.458,.128,NAVY,.036,.013)
    block(-.216,-.374,.287,.655,.375,.047,STONE,.031,.008)
    for t in SIDES:
        grate(-.216+.186*t,-.373,.295,.185,.282,7,GUN,True)
    tap(-.216,-.369,.373,.111,AMBER)
    stave(-.216,-.516,.289,.141,.018,CYAN)


def side_bays(s):
    with part("PortBays" if s<0 else "StarboardBays",pose()):
        for i,(a,b) in enumerate(zip(RIBS,RIBS[1:])):
            z = (a+b)*.5
            width = b-a
            with at(wall(s,z)):
                if i==1:
                    observation_port(s)
                    window_storage(s)
                else:
                    block(0,.245,0,width,2.55,.084,SLATE)
                if i>=2:
                    block(0,.213,.053,width-.195,1.928,.062,JET,.042,.013)
                if i==2:
                    crew_lockers(s)
                elif i==3:
                    if s<0:
                        atmosphere()
                    else:
                        coolant()
                elif i==4:
                    if s<0:
                        oxygen_station()
                    else:
                        suppression()
            services(s,z,width,i)
        command_pod(s)


def normal_tiles():
    """Four toroidally periodic 256-square normal tiles, made in Blender."""
    import numpy as np
    n = 256
    y,x = np.mgrid[0:n,0:n]
    noise = np.random.default_rng(362)
    u,v = tau*x/n,tau*y/n
    # Scratches on the high-contact painted and spun-metal surfaces.
    coat = noise.normal(0,.026,(n,n))
    mill = noise.normal(0,.009,(n,n)) + noise.normal(0,.029,(n,1))
    for j in range(127):
        x0,y0 = noise.uniform(0,n,2)
        dx,dy = (x-x0+n/2)%n-n/2,(y-y0+n/2)%n-n/2
        a = noise.normal(.22,.62)
        along,across = dx*cos(a)+dy*sin(a),dy*cos(a)-dx*sin(a)
        length,width = noise.uniform(3,14),noise.uniform(.46,.93)
        stroke = np.exp(-((along/length)**2+(across/width)**2))
        coat -= .187*stroke
        mill -= .141*stroke
    # Bias twill and transverse ripstop stitching.
    interleave = np.sin(32*u)*np.cos(32*v)
    cloth = ((.24+.085*interleave)*np.cos(64*u) + (.24-.085*interleave)*np.cos(64*v)
             +.275*np.maximum(np.cos(8*(u+v)),0)**6+.17*np.maximum(np.cos(16*v),0)**6)
    cloth += noise.normal(0,.041,(n,n))
    # Crosshatching is deliberately broad enough to remain visible in low
    # grazing light along the aisle as the mip level changes.
    ridges = np.maximum(np.cos(5*(u+v)),np.cos(5*(u-v)))
    rubberized = .57*np.tanh(3.1*(.635-ridges)) + noise.normal(0,.036,(n,n))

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
        tree.links.new(sample.outputs["Color"],normal.inputs["Color"])
        tree.links.new(normal.outputs["Normal"],tree.nodes["Principled BSDF"].inputs["Normal"])

    apply(fabric,"Tycho_Canvas",cloth)
    apply(enamel,"Tycho_Powdercoat",coat)
    apply(alloy,"Tycho_Satin",mill)
    apply(tread,"Tycho_Grip",rubberized)


def microdetail():
    """Metric UV scale, dust, handling wear and contact shadows baked to pigment."""
    from mathutils.bvhtree import BVHTree
    all_p,all_f = [],[]
    fixed = [b.object for b in batches if not b.uv]
    for obj in fixed:
        n = len(all_p)
        all_p.extend(v.co.copy() for v in obj.data.vertices)
        all_f.extend([j+n for j in f.vertices] for f in obj.data.polygons)
    tree = BVHTree.FromPolygons(all_p,all_f)
    scales = {fabric:.153,tread:.224,enamel:.324,alloy:.287}
    for obj in fixed:
        mesh = obj.data
        coords = [v.co.copy() for v in mesh.vertices]
        uv = mesh.uv_layers.new(name="Metric")
        colors = mesh.color_attributes["Finish"].data
        for f in mesh.polygons:
            material = mesh.materials[f.material_index]
            scale = scales.get(material,.327)
            normal,centre = f.normal,f.center
            major = max(range(3),key=lambda j: abs(normal[j]))
            u,v = (major+1)%3,(major+2)%3
            axis = normal.orthogonal().normalized()
            cross = normal.cross(axis)
            rays = [normal]+[normal*.56+.83*w for w in (axis,-axis,cross,-cross)]
            for corner in f.loop_indices:
                p = coords[mesh.loops[corner].vertex_index]
                uv.data[corner].uv=(p[u]/scale,p[v]/scale)
                if material not in (enamel,alloy,rubber,tread,fabric):
                    continue
                start = p.lerp(centre,.019)+normal*.00025
                shade = 1.
                for ray in rays:
                    d = tree.ray_cast(start,ray,.09)[3]
                    if d is not None:
                        shade -= .126*(1-d/.09)
                x,y,z = p
                scuff = .5+.25*sin(39*x+17*y+8*z)+.25*sin(46*z+52*y+sin(62*x))
                dust = .5+.5*sin(119*x+50*y+105*z+sin(81*y+71*z))
                shade *= .98-.081*scuff*scuff-.053*dust*dust*dust
                if z<-.60:
                    shade *= .971-.128*scuff
                rgba = colors[corner].color
                colors[corner].color = (*(c*shade for c in rgba[:3]),1)
    print("[Cabin] Baked contact and material wear",len(all_p),"vertices,",
          len(all_f),"faces, 4 packed normal textures")


def validate():
    """Check aisle volume, pilot sightlines, service apertures and screen UVs."""
    deps = bpy.context.evaluated_depsgraph_get()
    blockers = []
    for b in batches:
        for v in b.vertices:
            x,y,z = b.matrix @ v
            if (abs(x) < 1.05 and -3.0201<z<5.68 and FLOOR+.00005 < y < ROOF-.00005
                    or abs(x)<1.12995 and z>5.67 and FLOOR+.00005 < y < 1.34995
                    or z<FORE-.0001 or z>AFT+.0001):
                blockers.append((b.name,tuple(round(q,4) for q in (x,y,z))))
    assert not blockers, (len(blockers),blockers[:12])

    def ray(origin,target):
        direction = Vector(target)-Vector(origin)
        return scene.ray_cast(deps,TO_BLENDER @ Vector(origin),
                              TO_BLENDER @ direction.normalized(),distance=direction.length+.001)[4]

    # Sweep the full width and length of the walkable strip. The only lower
    # overhead is the rear aperture's 192 mm deep pressure jamb.
    for i,j in product(range(-22,23),range(176)):
        x,z = i*1.049/22, -3.019+8.898*j/175
        start = TO_BLENDER @ Vector((x,.4,z))
        for sign in SIDES:
            hit,p,_,_,_,_ = scene.ray_cast(deps,start,Vector((0,0,sign)),distance=2.)
            assert hit, ("missing ceiling or deck",x,z,sign)
            if sign<0:
                assert -1.161 < p.z < FLOOR+.0002, ("floor",x,z,p.z)
            else:
                cap = ROOF if z<5.68 else 1.35
                assert cap-.0002 < p.z < 1.713, ("ceiling",x,z,p.z)
    # Front and cheek glazing. Trace from the exact cockpit eye through the
    # external cabin opening, before any flight-deck hardware is brought in.
    for h,v in product(range(-90,91,3),range(-12,23,2)):
        point = Vector(EYE)+pose(rx=v,ry=h).to_3x3()@Vector((0,0,-3))
        hit = ray(EYE,point)
        assert not hit, ("sightline",h,v,hit)
    for s,i,j in product(SIDES,range(-8,9),range(15)):
        point = (s*1.691,.245+.151*i,-3.399+.0095*j)
        assert ray((0,point[1],point[2]),point), ("cheek seam",point)
    for s,i,j in product(SIDES,range(-10,11),range(-10,11)):
        y,z = .52+i*.037,.28+j*.037
        if i*i+j*j<100:
            hit = ray((0,y,z),(s*2,y,z))
            assert not hit, ("port",s,i,j,hit)
    for i,j in product(range(-32,33),range(65)):
        x,y = i*1.129/32,-1.029+2.378*j/64
        hit = ray((x,y,5.48),(x,y,6.2))
        assert not hit, ("aperture",x,y,hit)
    panels = [b for b in batches if b.uv]
    assert len(panels)==3
    for b in panels:
        x,y,z = b.matrix.translation
        w,h,_ = b.vertices[2]
        print("[Cabin] Panel",b.name,(x,y,z),round(2*w,4),round(2*h,4))
        for i,j in product(range(-10,11),range(-6,7)):
            point = b.matrix @ Vector((w*i*.0998,h*j*.998/6,0))
            hit = ray((0,.565,z),point)
            assert hit==b.object, ("screen",b.name,i,j,hit)
    print("[Cabin] Clear aisle, aperture, pilot field, ports and all active panels")


def export_cabin():
    """Inspect the emitted JSON, geometry counts and binary panel attributes."""
    bpy.ops.export_scene.gltf(filepath=str(OUT),export_format="GLB",
            export_yup=True,use_active_scene=True,export_animations=False,
            export_vertex_color="MATERIAL",export_texcoords=True)
    with OUT.open("rb") as f:
        assert f.read(4)==b"glTF"
        f.seek(12)
        size, kind = struct.unpack("<I4s",f.read(8))
        assert kind==b"JSON"
        doc = json.loads(f.read(size))
        size, kind = struct.unpack("<I4s",f.read(8))
        assert kind==b"BIN\x00"
        blob = f.read(size)
        assert len(blob)==size
    primitives = [p for mesh in doc["meshes"] for p in mesh["primitives"]]
    triangles = sum(doc["accessors"][p["indices"]]["count"]//3 for p in primitives)
    assert 100000<=triangles<=175000 and len(primitives)<45
    assert len(doc["images"])==4 and all("bufferView" in im for im in doc["images"])
    assert sum("normalTexture" in mat for mat in doc["materials"])==4
    assert all("COLOR_0" in p["attributes"] for p in primitives)
    assert all("TEXCOORD_0" in p["attributes"] for p in primitives)
    assert not doc.get("cameras") and not doc.get("animations")
    assert set(o["name"] for o in doc["nodes"])==set(b.name for b in batches)

    def coordinates(index,length):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        base = view.get("byteOffset",0)+a.get("byteOffset",0)
        stride = view.get("byteStride",length*4)
        assert a["componentType"]==5126 and a["count"]==4
        return [struct.unpack_from("<"+"f"*length,blob,base+stride*i) for i in range(4)]

    for node in doc["nodes"]:
        if node["name"] not in ("CabinAir","CabinFlight","CabinPower"):
            continue
        mesh = doc["meshes"][node["mesh"]]
        assert len(mesh["primitives"])==1
        attr = mesh["primitives"][0]["attributes"]
        xyz = coordinates(attr["POSITION"],3)
        tex = coordinates(attr["TEXCOORD_0"],2)
        normals = coordinates(attr["NORMAL"],3)
        for (x,y,z),(u,v),n in zip(xyz,tex,normals):
            assert (u,v)==(float(x>0),float(y<0))
            assert abs(z)<.00001 and n[2]>.9999
        assert node.get("scale",[1,1,1])==[1,1,1]
    print("[Cabin] GLB",OUT,OUT.stat().st_size,"bytes,",len(primitives),
          "draws,",triangles,"triangles, 3 verified optical surfaces")


def studio():
    """Save an editable, unoccupied cabin. Only previews load the separate deck."""
    rig = bpy.data.collections.new("Cabin lighting reference")
    scene.collection.children.link(rig)
    env = scene.world = bpy.data.worlds.new("Review lighting")
    bg = env.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (.101,.18,.3,1)
    bg.inputs["Strength"].default_value = .58
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 2 if args.quick else 4
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 2
    scene.cycles.diffuse_bounces = 1
    scene.cycles.glossy_bounces = 1
    scene.render.resolution_x = 1024 if args.quick else 1600
    scene.render.resolution_y = 576 if args.quick else 900
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"

    def area(name,pos,target,power,size,color):
        lamp = bpy.data.lights.new(name,"AREA")
        lamp.energy, lamp.color, lamp.shape, lamp.size = power,color,"DISK",size
        obj = bpy.data.objects.new(name, lamp)
        rig.objects.link(obj)
        obj.location = TO_BLENDER @ Vector(pos)
        obj.rotation_euler = (TO_BLENDER @ (Vector(target)-Vector(pos))).to_track_quat('-Z','Y').to_euler()

    for i,z in enumerate((-3.9,-1.8,.28,2.50,4.79)):
        area("Ceiling "+str(i),(.0,1.30,z),(0,-.7,z-.13),66,1.38,
             ((.56,.75,1.),(1,.79,.51),(.61,.79,1),(1,.81,.65),(1,.66,.40))[i])
    area("Cockpit rim",(-1.86,.87,-5.65),(0,.1,-3.15),245,1.75,(.52,.71,1))
    area("Port sky",(-2.01,.54,.27),(1.2,.271,.76),84,.81,(.39,.68,1))
    area("Aft sky",(-.34,.64,6.52),(-.39,-.17,4.62),148,2.16,(.65,.83,1))
    camera = bpy.data.cameras.new("Standing eye")
    camera.sensor_fit = 'VERTICAL'
    camera.clip_start = .062
    camera.clip_end = 17
    scene.camera = bpy.data.objects.new("Standing eye",camera)
    rig.objects.link(scene.camera)
    scene.camera.matrix_world = TO_BLENDER @ pose((.19,.556,3.6),ry=3,rx=-8)
    camera.lens = camera.sensor_height/(2*tan(radians(32)))
    scene.render.filepath = "//tycho-cabin.png"
    if args.blend:
        for screen in bpy.data.screens:
            for viewport in screen.areas:
                if viewport.type == "VIEW_3D":
                    space = viewport.spaces.active
                    space.region_3d.view_perspective = "CAMERA"
                    space.shading.color_type = "VERTEX"
                    space.overlay.show_overlays = False
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()),compress=True)
    if not args.preview:
        return
    folder = args.preview.resolve()
    folder.mkdir(exist_ok=True,parents=True)
    deck_path = ROOT / "assets/models/flightdeck_v2.glb"
    if deck_path.exists():
        own = set(scene.objects)
        bpy.ops.import_scene.gltf(filepath=str(deck_path))
        for obj in [o for o in scene.objects if o not in own and not o.parent]:
            obj.location += TO_BLENDER @ Vector(EYE)

    def photograph(name, pos=ZERO, rot=0, tilt=0, fov=64):
        if args.views and name not in args.views:
            return
        camera.lens = camera.sensor_height/(2*tan(radians(.5*fov)))
        scene.camera.matrix_world = TO_BLENDER @ pose(pos,ry=rot,rx=tilt)
        scene.render.filepath = str(folder / ("cabin-"+name+".png"))
        bpy.ops.render.render(write_still=True)

    photograph("forward",(.19,.556,2.59),4,-8,61)
    photograph("aft",(-.13,.554,-1.17),182,-9,59)
    if not args.quick or args.views:
        photograph("pilot",EYE,0,0,68)
        photograph("navigation",(.203,.532,-1.314),66,-9,53)
        photograph("lockers",(.321,.577,3.894),73,-12,56)
        photograph("port",(.403,.568,-.721),112,-4,52)
        photograph("fit",(.0,.564,-1.117),0,-10,62)
        photograph("oxygen",(.127,.510,4.14),114,-11,60)
        photograph("rescue",(-.314,.521,4.19),-112,-9,59)
        photograph("thermal",(-.252,.455,2.638),-109,-9,57)
        photograph("roof",(.0,.576,1.14),180,44,78)
        photograph("oblique",EYE,-45,0,68)


def assemble():
    deck()
    overhead()
    for s in SIDES:
        side_bays(s)
    with part("PressureFrames",pose()):
        cockpit_transition()
        pressure_jamb()
        for i,z in enumerate(RIBS[:-1]):
            for s in SIDES:
                rib(s,z,i)
    for batch in batches:
        batch.mesh()
    bpy.context.view_layer.update()
    total = sum(len(b.object.data.loop_triangles) for b in batches)
    print("[Cabin] Assembled",len(batches),"meshes,",total,"triangles")
    for b in batches:
        print("  ",b.name,len(b.object.data.loop_triangles),"triangles,",
              len(b.object.data.materials),"finishes")


if __name__ == "__main__":
    assemble()
    validate()
    normal_tiles()
    microdetail()
    if not args.check_only:
        export_cabin()
    if args.preview or args.blend:
        studio()
