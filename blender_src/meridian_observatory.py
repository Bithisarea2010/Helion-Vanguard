"""Helion Vanguard • Meridian orbital observatory and service quay.

Build the reusable, original GLB in a fresh Blender 5.2 background process.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/meridian_observatory.py
Append -- --preview /absolute/dir for review lighting and render checks,
--quick for iteration or --check-only to validate without writing the GLB.
The procedural source needs no external data.

All authored geometry uses metres with +Y up, -Z forward. Keep the scene root at
identity. Approach from +Z looking toward -Z, set the vessel's ground reference
to (0, -16, 69) and add the individual ship's landing height. Clear apron spans
x=±19 m, z=49…89 m, including an 18 m guaranteed touchdown radius.
Kinematic meshes have their hinge embodied in the exported origin. The local
rotations are zero at rest. HabitatDrum and HighGain track around Y. The two
solar wings ArrayPort and ArrayStarboard each track around local X. The other
parts stay fixed. No runtime lights, sky, camera, bodies or colliders are exported.

Station-local articulation and conservative rotating bounds, metres
    HabitatDrum  (0,0,0)         radius 44.15, y -4.14 to +4.30
    ArrayPort    (-13.5,22,0)    swept radius 13.66, x -106.08 to -13.63
    ArrayStarboard (13.5,22,0)   swept radius 13.66, x +13.63 to +106.08
    HighGain     (0,34,0)        swept radius 13.79, top y +60.65
The level marker is at (0,-16,69), with plate seams recessed up to 48 mm.
The arrival terminal ends below z=48.90 and the sides begin outside |x|=19.89.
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
OUT = ROOT / "assets/models/explore/meridian_observatory.glb"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--preview", type=Path)
parser.add_argument("--quick", action="store_true")
parser.add_argument("--check-only", action="store_true")
parser.add_argument("--views",nargs="+",help="Render a named subset, e.g. day night approach")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Meridian orbital observatory"
scene.unit_settings.system = "METRIC"
rng = random.Random(55821)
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
    if glow:
        p.inputs["Emission Color"].default_value = (*glow, 1)
        p.inputs["Emission Strength"].default_value = strength
    ink = n.new("ShaderNodeVertexColor")
    ink.layer_name = "Finish"
    ink.location = (-400, 200)
    m.node_tree.links.new(ink.outputs["Color"], p.inputs["Base Color"])
    return m


# Shared material families. The 8-bit RGB pigment, shadow and abrasion data are
# packed in glTF COLOR_0, so hundreds of panels need no individual materials.
coat = shader("Meridian | thermal control enamel", .25,.47)
alloy = shader("Meridian | titanium and multilayer foil", .68,.33)
glass = shader("Meridian | photovoltaic laminate", .42,.248)
lamp = shader("Meridian | incandescent windows", .08,.27,(1,.69,.377),2.72)
cold = shader("Meridian | utility light", .12,.25,(.43,.83,1),2.79)
amber = shader("Meridian | collision beacon", .05,.25,(1,.244,.022),4.25)
guide = shader("Meridian | luminous markings",.13,.54,(.202,.296,.321),.82)
PHOSPHOR = guide,(.65,.747,.739)
INK = coat, (.77,.78,.721)
WHITE = coat, (.633,.647,.605)
LINEN = coat, (.431,.462,.442)
PUTTY = coat, (.294,.332,.348)
SLATE = coat, (.116,.159,.189)
BLUE = coat, (.034,.166,.243)
AMBER = coat, (.875,.304,.032)
YELLOW = coat, (.822,.494,.074)
DARK = coat, (.038,.052,.062)
BLACK = coat, (.008,.013,.022)
GUN = alloy, (.118,.151,.194)
TI = alloy, (.349,.419,.455)
METAL = alloy, (.557,.617,.642)
GOLD = alloy, (.655,.307,.044)
COPPER = alloy, (.447,.134,.034)
CELL = glass, (.024,.067,.196)
INDIUM = glass,(.058,.079,.153)
GLASS = glass, (.014,.044,.067)
WARM = lamp, (.79,.512,.248)
LIGHT = cold, (.19,.454,.598)
FIRE = amber, (.795,.183,.041)
SIDES = (-1,1)
LANDING = (0,-16,69)

def tint(paint, gain):
    return paint[0], tuple(min(c * gain, 1.0) for c in paint[1])


class Batch:
    """One indexed mesh per rigid assembly. No per-button scene nodes."""

    def __init__(self, name, matrix):
        self.name = name
        self.matrix = matrix
        self.vertices, self.faces, self.paints, self.smooth = [], [], [], []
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
        obj = self.object = bpy.data.objects.new(self.name, mesh)
        scene.collection.objects.link(obj)
        obj.matrix_local = TO_BLENDER @ self.matrix @ TO_BLENDER.inverted()
        return obj


frame = Matrix.Identity(4)
body = active = Batch("StationCore", frame)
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
    """A separate origin for each kinematic axis."""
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
        layers = [(.293,.293),(1.,0.)] if bevel>=.17 else [(1.,0.)]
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


# Original Tycho studio stencil, matching the survey vessel hardware.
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


def badge(x, y, z, h, paint):
    for s in (-1, 1):
        verts = [(x+s*u*h,y+v*h,z) for u,v in ((.058,-.49),(.802,.425),(.42,.34),(.058,-.06))]
        active.add(verts, [(0,1,2,3) if s == 1 else (3,2,1,0)], paint)
    active.add([(x,y+.05*h,z),(x+.19*h,y+.36*h,z),(x-.19*h,y+.36*h,z)], [(0,1,2)],paint)


def face(x, y, z, width, height, paint, cut=0):
    outline = perimeter(width, height, cut)
    active.add([(x+a,y+b,z) for a,b in outline],[tuple(range(len(outline)))],paint)


def cylinder(x,y,z,r,h,paint,n=16,b=.055,side=None):
    """Vertical turned hardware, centered along Y."""
    with at(pose((x,y,z),rx=-90)):
        disc(0,0,.5*h,r,h,paint,n,min(b,.4*h,.45*r),side)


def shell(rows, paints, n=24, smooth=False):
    """Capped surface of revolution about the vertical axis."""
    p = [(r*cos(i*tau/n),y,-r*sin(i*tau/n)) for y,r in rows for i in range(n)]
    faces = [tuple(reversed(range(n)))]+bridge(n,len(rows))+[tuple(range(len(p)-n,len(p)))]
    colors = [paints[0]]+[c for c in paints for i in range(n)]+[paints[-1]]
    assert len(faces)==len(colors)
    active.add(p,faces,colors,[False]+[smooth]*(len(faces)-2)+[False])


def azimuth(a,r,y=0):
    return pose((r*sin(radians(a)),y,r*cos(radians(a))),ry=a)


def sweep(profile, start, end, steps, paints, cap=None):
    # The radial cross section is clockwise. Faces can alternate between
    # pressure liner, ablative blanket and sunlit aluminium rolled edges.
    n=len(profile)
    v = []
    for i in range(steps+1):
        a = radians(start+(end-start)*i/steps)
        v.extend((r*sin(a),h,r*cos(a)) for r,h in profile)
    faces = bridge(n,steps+1)
    colors = paints*steps
    if cap is not None:
        faces.extend([tuple(reversed(range(n))),tuple(range(len(v)-n,len(v)))])
        colors.extend([cap,cap])
    active.add(v,faces,colors)


def hoop(r0,r1,y,h,paint,start=0,end=360,n=48):
    u,v = y-.5*h,y+.5*h
    sweep([(r0,u),(r0,v),(r1,v),(r1,u)],start,end,n,
          [paint,tint(paint,1.08),paint,tint(paint,.76)],paint if end-start<359.99 else None)


def spar(a,b,r,paint=GUN,n=6):
    """Uncapped welded strut. Ends seat inside solid corner blocks."""
    with at(aim(a,b)):
        d=(Vector(a)-Vector(b)).length
        p=[(r*cos(tau*i/n),r*sin(tau*i/n),z) for z in (0,d) for i in range(n)]
        active.add(p,bridge(n,2),paint,n>=8)


def truss(a,b,width,height,bays,r=.13,base=GUN,brace=TI):
    """Box truss about a local Z beam. No duplicate end caps on welded joints."""
    with at(aim(a,b)):
        d = (Vector(a)-Vector(b)).length
        l,h = width*.5,height*.5
        for sx,sy in product(SIDES,SIDES):
            spar((sx*l,sy*h,0),(sx*l,sy*h,d),r,base)
        for i in range(bays+1):
            z = d*i/bays
            for sign in SIDES:
                spar((l*sign,-h,z),(l*sign,h,z),r*.72,base,5)
                spar((-l,h*sign,z),(l,h*sign,z),r*.72,base,5)
                if i==bays:
                    continue
                q = sign*(-1 if i%2 else 1)
                spar((-q*l,sign*h,z),(q*l,sign*h,z+d/bays),r*.68,brace,5)
                spar((sign*l,q*h,z),(sign*l,-q*h,z+d/bays),r*.68,brace,5)


def rivet(x,y,z,r=.086):
    disc(x,y,z+.016,r,.029,GUN,6)
    face(x,y,z+.017,.86*r,.22*r,TI)


def windows(x,y,z,w,h,n,rows=1,*,shade=BLACK):
    """Inhabited modules. Some blinds are shut even on the day side."""
    face(x,y,z,w,h,shade,.13*min(w,h))
    dx,dy = (w-.14)/n,(h-.105)/rows
    for i,j in product(range(n),range(rows)):
        u,v = x+(i-.5*(n-1))*dx,y+(j-.5*(rows-1))*dy
        light = rng.choices((WARM,LIGHT,GLASS,GUN),(56,15,20,9))[0]
        face(u,v,z+.013,dx*.68,dy*.58,light)
        if i%4==3:
            face(u-.496*dx,v,z+.012,.04,dy*.92,TI)


def radiator(x,y,z,w,h,n,vertical=False,paint=GUN):
    with at(pose((x,y,z),rz=90 if vertical else 0)):
        a,b = (h,w) if vertical else (w,h)
        block(0,0,0,a,b,.124,BLACK,.055,.022)
        for i in range(n):
            v = (i-.5*(n-1))*b/n
            face(0,v,.016,a*.911,.54*b/n,paint)
            face(0,v+.23*b/n,.022,a*.911,.08*b/n,TI)


def hazard(x,y,z,w,h,n,paint=AMBER):
    face(x,y,z,w,h,BLACK,.045)
    for i in range(n):
        xx=x+(i-.5*(n-1))*w/n
        strip(xx-.17*h,y-.39*h,xx+.17*h,y+.39*h,z+.011,.49*w/n,paint)


def beacon(x,y,z,r=.21,paint=FIRE):
    cylinder(x,y,z,r*1.14,r*.92,GUN,10,.031)
    cylinder(x,y+.84*r,z,r*.78,r,paint,10,.053)
    cylinder(x,y+1.4*r,z,r*.81,r*.22,TI,10,.023)


def habitat():
    """Balanced centrifuge around a stationary spindle, with six pressure lifts."""
    with part("HabitatDrum",pose()):
        hull = [(34.95,-1.89),(34.95,1.98),(36.28,3.44),(41.53,3.44),
                (43.15,1.94),(43.15,-1.89),(41.53,-3.39),(36.28,-3.39)]
        sweep(hull,0,360,144,[SLATE,DARK,GUN,SLATE,DARK,GUN,SLATE,DARK])
        # Bright shoulder, recessed observation galleries and a narrow utility run.
        for sign in SIDES:
            hoop(42.93,43.32,sign*1.624,.30,TI,n=144)
            hoop(34.85,35.27,sign*1.017,.226,TI,n=144)
        hoop(43.14,43.28,-.056,.215,COPPER,n=144)
        for j in range(18):
            a = 20*j
            # Every third bay receives a dedicated lift.
            coat_a = (LINEN,WHITE,WHITE)[j%3]
            coat_b = BLUE if j%3==0 else PUTTY
            upper = [(34.76,1.484),(34.72,2.127),(36.132,3.713),
                     (36.41,3.81),(41.631,3.81),(43.33,2.304),(43.43,1.798),
                     (43.14,1.716),(41.433,3.336),(36.30,3.337)]
            sweep(upper,a-8.94,a+8.94,6,[TI,coat_a,INK,coat_a,coat_a,coat_b,
                  GUN,SLATE,DARK,SLATE],GUN)
            lower = [(r,-h) for r,h in reversed(upper)]
            sweep(lower,a-8.94,a+8.94,6,[GUN,SLATE,DARK,TI,coat_a,coat_b,
                  coat_a,coat_a,TI,GUN],SLATE)
            # Radiation shield ribs bridge the service gap between modules.
            hoop(36.75,37.12,3.842,.14,TI,a-8.9,a+8.9,6)
            hoop(40.82,41.08,3.842,.14,GUN,a-8.9,a+8.9,6)
            hoop(37.51,40.44,-3.86,.19,LINEN,a-8.4,a+8.4,6)
            # Transverse inspection covers along the exposed shoulder.
            for k in SIDES:
                with at(azimuth(a,42.591,2.997*k)@pose(rx=-48*k)):
                    block(0,.0,.118,5.742,1.134,.264,PUTTY,.178,.063)
                    if j%3==0:
                        face(0,0,.123,5.348,.756,BLUE,.118)
                        label("H  "+str(j//3+1).zfill(2),0,0,.142,.394,INK,.84,.143)
                    else:
                        radiator(0,.0,.168,4.963,.716,17,True)
                    for side in SIDES:
                        face(3.399*side,0,.099,.321,.961,AMBER)
            # Gold-banded pressure bulkhead at the join.
            profile = [(34.31,-2.14),(34.31,2.19),(35.98,4.14),(41.94,4.14),
                       (43.77,2.13),(43.77,-2.13),(41.94,-4.14),(35.98,-4.14)]
            sweep(profile,a+9.34,a+10.66,1,
                  [GUN,GOLD,TI,GOLD,PUTTY,GUN,SLATE,GUN],DARK)
            for k in (-1,0,1):
                theta = a+5.73*k
                with at(azimuth(theta,43.20)):
                    block(0,.01,.163,4.08,2.907,.475,SLATE,.25,.079)
                    for t in SIDES:
                        windows(0,.718*t,.173,3.818,.94,6 if t>0 else 8)
                    face(0,.008,.182,3.68,.084,TI)
                    if k==0:
                        face(0,-1.308,.179,2.571,.084,WARM if j%3 else LIGHT)
                # Recessed inner gallery. Windows face the spindle and are
                # especially visible against the shadowed far wall.
                with at(azimuth(theta,34.92)@pose(ry=180)):
                    block(0,0,.135,3.265,1.873,.292,PUTTY,.19,.076)
                    windows(0,0,.149,2.852,1.148,6)
            # Inspection doors on upper panels, dark radiator slats below.
            with at(azimuth(a,39.13)):
                with at(pose((0,3.82,0),rx=-90)):
                    if j%3==0:
                        block(0,0,.374,7.217,3.128,.48,BLUE,.54,.144)
                        block(0,0,.45,6.638,2.482,.151,LINEN,.27,.078)
                        badge(-1.69,0,.471,1.38,BLUE)
                        label("H  "+str(j//3+1).zfill(2),.889,0,.47,.806,SLATE,.84,.15)
                    else:
                        block(0,0,.134,6.371,2.489,.229,LINEN,.236,.071)
                        radiator(0,0,.194,5.75,1.792,19,True)
                    for t in SIDES:
                        x=4.705*t
                        face(x,0,.041,.684,2.892,TI,.089)
                        strip(x,-1.17,x,1.17,.052,.203,AMBER if j%3==0 else SLATE)
                with at(pose((0,-3.952,0),rx=90)):
                    face(0,0,.012,5.158,1.486,GUN,.124)
                    for t in SIDES:
                        face(1.217*t,0,.035,1.914,.27,WARM if j%3 else LIGHT)
            with at(azimuth(a+10,43.735)):
                block(0,0,.298,1.201,3.614,.621,GUN,.114,.071)
                block(0,0,.393,.817,2.922,.183,TI,.132,.066)
                face(0,0,.405,.324,2.336,GOLD)
                if j%3==2:
                    beacon(0,2.458,-.8,.256)
        # Rotary bearing sleeve. The fixed central tunnel clears r=7.65 m.
        hoop(7.65,9.82,0,7.40,SLATE)
        for t in SIDES:
            hoop(7.65,10.156,t*3.47,.728,TI)
            hoop(7.72,9.989,t*3.932,.230,GOLD)
        for j in range(6):
            with at(pose(ry=60*j)):
                block(0,0,12.213,4.823,5.951,3.788,WHITE,.753,.229)
                block(0,0,35.888,5.247,5.676,4.717,BLUE,.919,.201)
                truss((0,0,11.86),(0,0,31.657),3.399,3.014,6,.148,TI,GUN)
                disc(0,0,31.67,1.194,20.01,LINEN,14,.123)
                for k in range(3):
                    z = 14.449+7.13*k
                    disc(0,0,z,1.368,.519,SLATE,16,.059)
                    for t in SIDES:
                        line3((t*1.821,-1.51,z-.7),(t*1.821,-1.51,z+1.605),.182,GOLD,8)
                for t in SIDES:
                    with at(pose((0,t*1.73,21.723),rx=-90*t)):
                        block(0,0,.096,2.718,6.938,.383,LINEN,.35,.114)
                        face(0,0,.11,1.945,5.959,DARK,.163)
                        for i in range(5):
                            face(.357*(i-2),0,.124,.216,5.465,TI)
                with at(pose((0,2.918,33.164),rx=-90)):
                    block(0,0,.311,3.798,3.074,.527,PUTTY,.375,.138)
                    face(0,0,.328,2.87,.27,LIGHT)


def cell_blanket(w,h,index):
    """Fold-out panel with bus bars, divided cells and foil-backed harness."""
    block(0,0,.0,w,h,.179,DARK,.164,.049)
    trim(0,0,.038,w-.043,h-.043,.203,GOLD,.14,.037)
    # Large coloured cells provide readable facets even below mip scale.
    cols,rows = 16,9
    dx,dy = (w-.737)/cols,(h-.705)/rows
    for i in range(cols):
        x=(i-(cols-1)*.5)*dx
        tone = (.8,.92,1.12,1.0,1.07,.89)[(i+index)%6]
        for j in range(rows):
            y=(j-(rows-1)*.5)*dy
            pigment = tint(CELL,tone*rng.uniform(.9,1.3))
            if (i%4,j%3)==(0,2):
                pigment = glass,(.027,.049,.139)
            face(x,y,.021,dx-.055,dy-.052,pigment)
        face(x,0,.025,.023,h-.75,SLATE)
    for i in range(5):
        x=(i-2)*4*dx
        face(x,0,.033,.077,h-.618,TI if i%2==0 else PUTTY)
    for j in range(2):
        face(0,(-1+2*j)*1.5*dy,.036,w-.647,.076,GUN)
    for s in SIDES:
        y=s*(h*.5-.132)
        block(0,y,.094,w,.172,.371,GUN,0,.048)
        face(0,y,.106,w-.20,.063,METAL)
        for t in SIDES:
            x=t*(.5*w-.165)
            block(x,y,.197,.631,.567,.601,TI,.053,.066)
            face(x,y,.208,.411,.209,AMBER)
    # Back face thermal blanket with removable power trunk.
    with at(pose((0,0,-.179),ry=180)):
        trim(0,0,.026,w-.534,h-.516,.141,TI,.122)
        for i in range(8):
            x=(i-3.5)*2*dx
            face(x,0,.017,1.926*dx,h-.921,tint(INDIUM,rng.uniform(.78,1.14)))
            face(x,0,.028,.185,h-.921,GUN)
        for s in SIDES:
            strip(0,0,s*(w*.5-.379),h*.5-.383,.036,.143,TI)
            strip(0,0,s*(w*.5-.379),-.5*h+.383,.036,.143,TI)
        block(0,0,.184,w*.913,.385,.214,GUN,0,.048)
        strip(-w*.421,0,w*.421,0,.193,.109,GOLD)


def solar(s):
    # The complete swept cylinder clears the habitat and the dish pedestal.
    root = (s*13.50,22,.0)
    with part("ArrayPort" if s<0 else "ArrayStarboard",pose(root)):
        with at(pose(rx=-21 if s<0 else -35)):
            with at(pose(ry=s*90)):
                disc(0,0,3.015,2.081,2.883,GUN,20,.103)
                disc(0,0,1.816,2.523,.619,LINEN,20,.081)
                disc(0,0,2.554,2.245,.439,GOLD,20,.093)
            truss((1.68*s,0,0),(90.84*s,0,0),1.81,1.457,21,.152,GUN,TI)
            spar((2.61*s,0,0),(91.13*s,0,0),.339,GOLD,10)
            block(4.366*s,0,1.31,4.811,3.651,2.617,WHITE,.661,.174)
            block(4.512*s,0,1.443,3.264,2.476,.311,PUTTY,.31,.101)
            radiator(4.512*s,0,1.551,2.642,1.738,8,True)
            for i in range(4):
                x = (17.557+i*21.139)*s
                for t in SIDES:
                    with at(pose((x,7.218*t,-.329))):
                        cell_blanket(20.37,11.948,i)
                    for k in SIDES:
                        u = x+9.847*k
                        block(u,.981*t,.127,.724,1.311,.796,GUN,.124,.092)
                block(x,0,1.189,3.832,1.979,2.18,PUTTY,.234,.125)
                face(x,0,1.20,2.933,.723,SLATE,.099)
                face(x,0,1.213,1.89,.178,LIGHT if i%2==0 else GOLD)
            for j in range(5):
                x = s*(6.971+j*21.139)
                block(x,0,1.076,.371,26.633,1.403,GUN,0,.082)
                face(x,0,1.087,.17,26.514,TI)
                if j%2==0:
                    for t in SIDES:
                        block(x,t*12.642,.543,.594,1.176,1.41,LINEN,.108,.082)
            block(91.641*s,0,1.27,1.859,3.185,2.511,LINEN,.341,.142)
            hazard(91.641*s,.119,1.287,1.197,.842,3)
            beacon(91.641*s,1.76,.045,.335)
            for k in SIDES:
                with at(pose((91.521*s,k*13.143,0),rx=90 if k<0 else 0)):
                    beacon(0,.049,0,.307)


def preview():
    """Reference lighting for the independent review renders, applied after export."""
    env = scene.world = bpy.data.worlds.new("Orbital rim light")
    nodes = env.node_tree.nodes
    bg = nodes.get("Background")
    lightpath = nodes.new("ShaderNodeLightPath")
    ambient = nodes.new("ShaderNodeMixRGB")
    ambient.inputs[1].default_value=(.092,.133,.202,1.)
    ambient.inputs[2].default_value=(.0023,.0045,.012,1.)
    env.node_tree.links.new(lightpath.outputs["Is Camera Ray"],ambient.inputs[0])
    env.node_tree.links.new(ambient.outputs[0],bg.inputs["Color"])
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 2 if args.quick else 4
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 2
    scene.cycles.diffuse_bounces = 1
    scene.cycles.glossy_bounces = 1
    scene.render.resolution_x = 1120 if args.quick else 1600
    scene.render.resolution_y = 630 if args.quick else 900
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"

    def sun(name,pos,color,angle):
        lamp=bpy.data.lights.new(name,"SUN")
        lamp.angle, lamp.color = radians(angle),color
        obj=bpy.data.objects.new(name,lamp)
        scene.collection.objects.link(obj)
        obj.rotation_euler = (TO_BLENDER @ -Vector(pos)).to_track_quat('-Z','Y').to_euler()
        return lamp

    key=sun("Star",(-.735,.86,.54),(1,.871,.724),2)
    rim=sun("Earthshine",(.671,.186,-.93),(.519,.711,1),8)
    camera=bpy.data.cameras.new("Survey view")
    camera.sensor_fit = 'VERTICAL'
    camera.clip_start = .062
    camera.clip_end = 1500
    scene.camera=bpy.data.objects.new("Survey view",camera)
    scene.collection.objects.link(scene.camera)
    folder=args.preview.resolve()
    folder.mkdir(exist_ok=True,parents=True)

    def photograph(name,eye,target,fov,night=False):
        if args.views and name not in args.views:
            return
        key.energy = .149 if night else 5.79
        rim.energy = 1.65 if night else 2.67
        bg.inputs["Strength"].default_value = .393 if night else .85
        camera.lens = camera.sensor_height/(2*tan(radians(.5*fov)))
        scene.camera.location = TO_BLENDER @ Vector(eye)
        scene.camera.rotation_euler = (TO_BLENDER @ (Vector(target)-Vector(eye))).to_track_quat('-Z','Y').to_euler()
        scene.render.filepath=str(folder / ("meridian-"+name+".png"))
        bpy.ops.render.render(write_still=True)

    photograph("day",(136,114,221),(0,4,12),32)
    photograph("night",(-118,52,240),(0,5,8),32,True)
    if args.views or not args.quick:
        photograph("approach",(0,4,138),(0,-3,26),54)
        photograph("apron",(13,-6.4,106),(0,-13,62),44)
        photograph("dark-apron",(-10,-8,108),(0,-11,53),41,True)
        photograph("habitat",(54,11,77),(4,1,29),38)
        photograph("dish",(42,71,68),(0,43,0),37)
        photograph("aft",(-115,68,-196),(0,5,4),33)
        photograph("keel",(-42,-53,113),(0,-18,64),43)
        photograph("quay",(0,-14.34,77),(.0,-11.8,46),53)
        photograph("zenith",(19,123,136),(0,-2,31),47)


def shaft():
    """Non-rotating centrifuge spindle, science decks and transfer bearings."""
    shell([(-34,3.8),(-32,5.25),(-29,5.25),(-27,7.17),(-21,7.17),(-19,9.186),
           (-10,9.186),(-8.87,7.26),(8.87,7.26),(10,8.35),(17.92,8.35),
           (19.518,6.062),(24.166,6.062),(26.407,4.712),(30,4.712),
           (31.08,3.4),(34,3.4)],
          [GUN,DARK,GUN,SLATE,PUTTY,DARK,GUN,GUN,SLATE,SLATE,LINEN,
           GUN,PUTTY,DARK,WHITE,TI],32)
    for t in SIDES:
        for y,r,h,color in ((4.66,8.317,.593,GUN),(5.27,8.461,.486,TI),
                            (5.836,7.553,.471,GOLD),(8.137,7.811,.564,TI)):
            cylinder(0,t*y,0,r,h,color,36)
        for i in range(12):
            with at(azimuth(i*30,7.221,t*6.919)):
                block(0,0,.146,3.413,1.87,.553,SLATE,.28,.116)
                face(0,0,.157,2.943,.879,BLACK,.132)
                face(0,0,.179,2.074,.34,LIGHT if i%3==0 else GOLD)
                for k in SIDES:
                    block(k*1.466,0,.295,.261,1.365,.475,TI,.019,.058)
    for y,r,h,col in ((9.774,8.831,.729,TI),(11.29,8.45,.342,GOLD),
                      (17.572,8.778,.581,GUN),(18.043,8.874,.327,LINEN),
                      (25.991,5.371,.387,GOLD),(29.98,5.061,.451,TI),
                      (32.443,3.831,.826,DARK),(33.79,4.137,.417,LINEN),
                      (-10.66,9.701,.663,GUN),(-18.968,9.563,.774,TI),
                      (-21.337,7.975,.68,GOLD),(-27.456,7.471,.94,TI),(-32,5.522,.947,GUN)):
        cylinder(0,y,0,r,h,col,32)
    for i in range(12):
        # Insulated companionways alternate with heat exchanger cassettes.
        with at(azimuth(30*i,8.122,13.884)):
            block(0,0,.53,4.096,6.853,1.011,LINEN,.419,.146)
            block(0,.176,.663,3.559,5.732,.485,WHITE,.352,.092)
            if i%3:
                radiator(0,.721,.759,2.856,2.159,9)
                block(0,-1.318,.787,2.849,1.316,.28,SLATE,.171,.089)
                windows(0,-1.319,.802,2.53,.783,4)
                face(0,2.31,.683,1.992,.224,BLUE)
            else:
                block(0,.137,.865,3.121,4.124,.517,BLUE,.367,.115)
                for k in SIDES:
                    windows(0,1.404*k+.139,.877,2.763,.816,5)
                badge(0,.125,.88,1.011,WHITE)
            for k in SIDES:
                block(1.919*k,-.385,.704,.183,4.371,.372,GUN,.036,.051)
        with at(azimuth(30*i,9.012,-14.781)):
            block(0,0,.872,4.429,7.401,1.541,PUTTY,.672,.215)
            block(0,.011,1.08,3.939,6.628,.511,LINEN,.482,.149)
            if i==0:
                # The main transfer spine attaches here below the swept habitat.
                continue
            if i%3==0:
                disc(0,.228,1.784,1.776,1.312,GUN,18,.152)
                disc(0,.228,1.998,1.514,.559,PUTTY,18,.082)
                disc(0,.228,2.416,1.277,.689,INDIUM,18,.109)
                arc(0,.228,2.441,1.086,.164,GOLD,20)
                arc(0,.228,2.438,.923,.197,BLACK,20)
                for k in SIDES:
                    face(0,2.572*k,1.097,2.649,.275,AMBER)
            else:
                block(0,.394,1.312,3.441,3.618,.382,SLATE,.269,.126)
                windows(0,.426,1.324,3.197,2.492,4,3)
                radiator(0,-2.16,1.206,2.784,1.086,9,True)
            for k in SIDES:
                rivet(1.702*k,-2.927,1.096,.125)
    for s in SIDES:
        # Fixed rotary transformers at both solar wing roots.
        with at(pose((0,22,0),ry=s*90)):
            disc(0,0,13.612,1.813,9.047,GUN,20,.14)
            truss((0,0,5.226),(0,0,11.816),4.411,4.039,3,.198,TI,LINEN)
            block(0,0,8.861,6.014,5.489,3.937,LINEN,.986,.252)
            block(0,0,12.29,5.381,4.669,1.417,PUTTY,.576,.117)
            disc(0,0,12.867,2.434,.871,GOLD,24,.084)
            disc(0,0,13.133,2.548,.391,SLATE,24,.091)
            for t in SIDES:
                with at(pose((0,2.443*t,6.812),rx=-90*t)):
                    face(0,0,.313,3.947,3.046,BLUE,.329)
                    for k in SIDES:
                        face(k*.758,0,.325,.431,2.261,TI)
    # Thermal vanes and folded mast in between the two transfer flanges.
    for i in range(8):
        with at(azimuth(45*i,4.621,28.093)):
            block(0,0,.581,3.409,2.983,1.034,LINEN,.277,.106)
            radiator(0,0,.724,2.686,2.143,8,True)
            if i%2==0:
                cylinder(0,2.352,.434,.239,4.839,GUN,8)
                beacon(0,4.827,.434,.192)
    for i in range(8):
        with at(azimuth(45*i,7.1,-24.373)):
            block(0,0,.41,5.082,4.627,.901,SLATE,.163,.098)
            for j in range(3):
                x=(j-1)*1.481
                cylinder(x,.141,.954,.694,4.529,GOLD if j==0 else GUN,10)
                cylinder(x,.0,.954,.797,2.735,PUTTY,10)
                for k in SIDES:
                    cylinder(x,1.434*k,.954,.841,.252,TI,10)


def high_gain():
    """Azimuth turret carrying an on-axis, prime-focus parabolic reflector."""
    with part("HighGain",pose((0,34,0))):
        for y,r,h,color in ((.510,3.271,.983,GUN),(1.2,3.554,.551,GOLD),
                           (2.064,3.169,1.228,LINEN),(2.837,3.582,.554,SLATE)):
            cylinder(0,y,0,r,h,color,24)
        with at(pose((0,3.67,0))):
            block(0,0,2.528,7.387,1.341,5.053,PUTTY,.411,.113)
            face(0,0,2.536,4.281,.631,GUN,.092)
            for s in SIDES:
                face(s*1.221,0,2.557,1.376,.224,LIGHT)
        # Trunnion is behind the dish so the visible feed stays exactly on axis.
        for s in SIDES:
            x = s*2.761
            spar((x,3.893,1.733),(x,11.169,-3.941),.437,TI,8)
            spar((x,3.893,-1.7),(x,11.169,-3.941),.531,LINEN,8)
            spar((x,7.43,-2.889),(x,6.273,-.086),.248,GOLD)
            with at(pose((x,11.016,-3.829),ry=s*90)):
                disc(0,0,.849,1.233,2.215,SLATE,16,.129)
                disc(0,0,1.209,.889,.529,TI,16,.086)
                disc(0,0,1.288,.632,.155,BLUE,12,.052)
        with at(pose((0,13.136,-.717),rx=-34)):
            disc(0,0,-.214,2.375,4.944,GUN,22,.135)
            disc(0,0,-2.738,2.795,1.442,PUTTY,24,.135)
            disc(0,0,-4.126,2.267,.994,GOLD,24,.094)
            disc(0,0,.183,2.092,1.371,TI,24,.102)
            r,depth,n,levels=13.2,4.30,48,8
            focal=r*r/(4*depth)

            def point(i,fraction,offset=0):
                return (r*fraction*cos(tau*i/n),r*fraction*sin(tau*i/n),
                        depth*fraction*fraction+offset)

            for front in (True,False):
                pts=[point(i,.135+.865*j/levels,.0 if front else -.245)
                     for j in range(levels+1) for i in range(n)]
                paints=[]
                for j,i in product(range(levels),range(n)):
                    mid = WHITE if front else PUTTY
                    paint = tint(mid,(1,.933,.919,.875)[(i//2+j//4)%4])
                    paints.append(paint)
                active.add(pts,bridge(n,levels+1,outward=not front),paints,True)
            # Fine radial panel divisions and separate rear tension spider.
            for j in range(24):
                i=2*j
                pts = [point(i+v,.135+.865*k/levels,.019)
                       for k in range(levels+1) for v in (-.033,.033)]
                active.add(pts,bridge(2,levels+1,False,False),TI)
                if j%2==0:
                    a = point(i,.145,-2.339)
                    b = point(i,.668,-1.064)
                    c = point(i,1,-.268)
                    spar(a,b,.137,TI)
                    spar(b,c,.109,GUN)
                    spar(b,point(i,.67,-.208),.117,GOLD)
                    spar(b,point(i+4,1,-.289),.069,GUN,5)
            with at(pose(rx=90)):
                hoop(r-.193,r+.081,depth-.104,.551,METAL,n=48)
                hoop(r-.064,r+.167,depth-.168,.226,GOLD,n=48)
                for f in (.35125,.675625,.891875):
                    hoop(r*f-.048,r*f+.048,depth*f*f+.037,.092,LINEN,n=48)
                hoop(r*.66,r*.682,depth*.666**2-1.081,.203,GUN,n=48)
            # Four paired arms carry a protected feedhorn to the focus.
            for i in (0,12,24,36):
                receiver=point(i,.072,focal+.299)
                for k in SIDES:
                    spar(point(i+k*1.3,.946,-.105),receiver,.083,SLATE,7)
                    block(*point(i+k*1.3,.947,.115),.441,.441,.358,GUN,.073,.065)
            disc(0,0,.248,1.829,.322,SLATE,24,.051)
            disc(0,0,.435,.952,.319,GOLD,16,.064)
            disc(0,0,focal+.167,1.007,.419,DARK,18,.065)
            disc(0,0,focal+.627,1.174,.498,GOLD,18,.067)
            disc(0,0,focal+1.516,.778,1.02,LINEN,16,.077)
            disc(0,0,focal+1.651,.561,.228,SLATE,16,.067)
            disc(0,0,focal+1.715,.212,.109,FIRE,12,.033)


def optics():
    """Shaded, serviceable segmented optical telescope under the science hub."""
    for s in SIDES:
        truss((s*3.794,-14.141,-8.173),(s*3.794,-20.264,-22.291),
              2.612,2.369,5,.159,GUN,TI)
        spar((s*4.77,-25.494,-5.616),(s*4.652,-22.13,-21.665),.351,LINEN,10)
        spar((s*4.465,-20.817,-6.989),(s*4.652,-22.13,-21.665),.195,GOLD)
    with at(pose((0,-21.649,-25.556),rx=17,ry=180)):
        disc(0,0,-1.793,5.921,3.349,PUTTY,18,.242)
        disc(0,0,-1.438,6.45,.738,GOLD,18,.155)
        disc(0,0,-.619,7.287,1.187,SLATE,24,.181)
        disc(0,0,0,7.144,.789,BLACK,24,.136)
        arc(0,0,.048,6.923,.265,GUN,24)
        # Nineteen individual optical tiles, plus a small central shadow mask.
        size = 1.316
        for i,j in product(range(-2,3),range(-2,3)):
            if abs(i+j)>2:
                continue
            x,y = 1.5*size*i, sqrt(3)*size*(j+.5*i)
            with at(pose((x,y,.0))):
                disc(0,0,.149,size*.978,.21,GUN,6,.062)
                disc(0,0,.193,size*.929,.11,
                     tint(GOLD,rng.uniform(.85,1.12)),6,.046)
        disc(0,0,.365,.743,.25,INDIUM,16,.059)
        for i in range(12):
            with at(pose(rz=i*30)):
                # Deployable multilayer shade, open on one side at the nose.
                depth = 4.1+3.474*(.5+.5*cos(tau*i/12))
                with at(pose((0,6.906,-.428),rx=-98)):
                    block(0,depth*.264,.266,3.656,depth,.421,LINEN,.176,.09)
                    face(0,depth*.264,.283,2.941,depth*.907,PUTTY,.101)
                    for k in SIDES:
                        face(k*1.286,depth*.264,.297,.11,depth*.805,TI)
                    with at(pose((0,0,-.162),ry=180)):
                        face(0,depth*.264,0,3.324,depth*.97,DARK,.103)
                with at(pose((0,6.206,-1.13),rx=-90)):
                    block(0,-.269,.571,2.541,1.227,1.047,GUN,.193,.112)
                    face(0,-.296,.596,1.851,.341,GOLD)
                if i%4==0:
                    for side in SIDES:
                        spar((1.184*side,6.411,.076),(.38*side,.802,8.118),.076,TI)
        disc(0,0,8.277,1.138,.513,SLATE,16,.077)
        disc(0,0,8.448,.846,.251,TI,16,.049)
        disc(0,0,8.539,.563,.126,DARK,12,.06)
        disc(0,0,-4.756,3.448,3.644,SLATE,16,.185)
        with at(pose(ry=180)):
            disc(0,0,8.629,3.661,.813,TI,16,.133)
            disc(0,0,9.116,2.862,.844,BLUE,16,.15)
            badge(0,0,9.135,2.298,WHITE)


def instrument_bays():
    # Power converters at the foot of the dish. Aft and forward booms carry
    # separate calibration packages to keep the optical payload isolated.
    for s in SIDES:
        with at(pose((0,22,s*5.511),ry=0 if s>0 else 180)):
            block(0,0,1.42,7.806,4.791,2.515,GUN,.524,.179)
            block(0,0,1.871,6.83,4.154,.854,WHITE,.413,.18)
            block(0,.211,2.161,5.896,2.912,.622,SLATE,.272,.106)
            if s==1:
                windows(0,.412,2.183,5.467,1.123,9)
                label("M R D   /   1 4",0,-.504,2.188,.38,INK,.869,.132)
            else:
                radiator(0,.11,2.233,4.978,2.184,16,True)
            for k in SIDES:
                block(3.178*k,-.141,2.053,.397,3.038,.612,PUTTY,.057,.097)
                rivet(3.178*k,.881,2.064,.098)
                rivet(3.178*k,-1.311,2.064,.098)
                hose([(k*2.35,-1.54,1.81),(k*2.62,-1.87,2.322),
                      (k*3.111,-2.631,2.511),(k*3.142,-3.391,1.914),
                      (k*3.031,-4.023,1.907)],.116,GOLD,3,7)
        with at(pose((0,-14.867,-1.261),ry=s*90)):
            # Instrument access and lower carousel outriggers.
            truss((0,0,11.353),(0,0,18.212),2.589,2.143,3,.141,TI,GUN)
            disc(0,0,16.015,.919,6.249,LINEN,14,.118)
            block(0,0,20.646,5.137,4.846,4.272,SLATE,.496,.189)
            block(0,0,20.936,4.425,4.113,.671,LINEN,.434,.163)
            face(0,.26,20.965,3.427,2.677,GUN,.216)
            badge(0,.346,20.997,1.453,WHITE)
            for k in SIDES:
                with at(pose((2.394*k,.0,18.511),ry=k*90)):
                    block(0,0,.324,3.737,4.064,.68,PUTTY,.291,.145)
                    windows(0,.211,.342,2.978,1.341,5)
                    face(0,-1.182,.341,2.355,.264,AMBER)
            # Radiator cassettes hang below the transfer neck. A slanted
            # outboard facet catches the planet on the unlit side.
            with at(pose((0,-2.123,18.482),rx=-18)):
                truss((0,.318,0),(0,-18.589,0),1.284,1.069,6,.126,GUN,TI)
                for k in SIDES:
                    with at(pose((k*3.563,-9.762,0),ry=k*9)):
                        block(0,0,.285,5.663,17.844,.616,LINEN,.377,.144)
                        for j in range(3):
                            y=5.769*(j-1)
                            block(0,y,.453,5.159,5.381,.39,PUTTY,.146,.091)
                            radiator(0,y,.518,4.71,4.84,16,True,TI)
                            with at(pose((0,y,-.329),ry=180)):
                                radiator(0,0,.144,4.81,5.074,17,True,GUN)
                        for t in SIDES:
                            block(t*2.722,0,.439,.194,17.714,.871,GUN,0,.041)
                            face(t*2.722,0,.448,.081,17.596,GOLD)
                block(0,-18.802,.491,12.855,.926,1.164,TI,.129,.072)
                block(0,-18.945,.768,2.228,1.504,1.718,WHITE,.257,.131)
                face(0,-18.945,.786,1.479,.422,FIRE)


def bus():
    # Shielded propellant array, service harnesses and axial tracking aids.
    for j in range(6):
        with at(azimuth(j*60+30,5.787,-32.278)):
            shell([(-3.23,.357),(-3.08,.823),(-2.611,1.21),(-2.197,1.337),
                   (1.97,1.337),(2.495,1.23),(2.942,.829),(3.112,.468)],
                  [GUN,GUN,TI,LINEN,TI,GUN,GUN],12,True)
            for t in SIDES:
                cylinder(0,t*1.736,0,1.404,.463,GOLD,14)
            block(0,-.079,1.376,.774,3.098,.298,GUN,.126,.082)
            face(0,-.076,1.395,.309,2.317,TI)
            spar((0,-3.138,.0),(0,-4.548,-.313),.203,TI,8)
            spar((0,-4.548,-.313),(0,-4.619,-2.937),.203,TI,8)
    cylinder(0,-35.487,0,2.977,4.489,SLATE,20)
    cylinder(0,-37.32,0,3.724,.879,TI,20)
    cylinder(0,-37.979,0,3.061,.638,BLUE,20)
    with at(pose((0,-38.146,0),rx=90)):
        disc(0,0,1.176,2.278,1.617,GUN,16,.139)
        disc(0,0,1.406,1.781,.651,INDIUM,16,.142)
        arc(0,0,1.418,1.533,.139,LIGHT,24)
        disc(0,0,1.818,.659,.611,TI,16,.077)


def service_neck():
    """Pressure tube and cantilevered keel between the hub and landing apron."""
    with at(pose((0,-15.31,0))):
        truss((0,0,9.12),(0,0,43.642),7.697,6.884,9,.334,GUN,TI)
        disc(0,0,43.19,2.833,34.415,LINEN,24,.142)
        for i in range(5):
            z=11.415+i*7.236
            disc(0,0,z,3.128,.789,GUN,24,.115)
            disc(0,0,z-.273,3.175,.235,GOLD,24,.066)
            for s in SIDES:
                block(3.9*s,0,z,.811,7.877,.846,PUTTY,.151,.117)
                for k in SIDES:
                    block(3.86*s,3.491*k,z+.172,1.492,1.228,1.172,LINEN,.128,.088)
        for s in SIDES:
            for j in range(3):
                x = (2.84+.677*j)*s
                line3((x,-3.577,9.194),(x,-3.577,43.071),.251,
                      (TI,GOLD,DARK)[j],10)
            block(s*3.054,3.272,43.427,.638,.518,34.405,SLATE,.051,.056)
            block(s*3.054,3.577,43.417,.401,.218,34.355,TI,.049,.048)
            for k in range(4):
                z = 14.849+7.328*k
                with at(pose((s*4.127,.366,z),ry=s*90)):
                    block(0,0,.398,5.056,2.899,.981,LINEN,.366,.138)
                    block(0,.15,.501,4.323,2.231,.254,SLATE,.171,.093)
                    if k%2:
                        radiator(0,.159,.561,3.762,1.498,13,True)
                    else:
                        windows(0,.177,.522,3.861,1.478,6,2)
                    face(0,-1.121,.412,2.563,.171,AMBER)
            truss((s*3.629,-3.417,28.735),(s*16.481,-4.393,48.922),
                  1.854,2.118,6,.189,TI,GUN)
            spar((s*4.18,-2.548,33.477),(s*15.311,-4.223,49.261),.36,LINEN,8)
        for i in range(4):
            with at(pose((0,3.197,14.61+i*7.408),rx=-90)):
                block(0,0,.359,4.219,6.552,.965,LINEN,.479,.106)
                trim(0,0,.376,3.679,5.814,.147,PUTTY,.441)
                block(0,0,.526,2.769,4.877,.312,SLATE,.409,.088)
                for s in SIDES:
                    face(.62*s,0,.548,.238,3.913,LIGHT if i%2 else WARM)


def deck_plate(i,j):
    x,y = 5*(i-3.5),5*(j-3.5)
    with at(pose((x,y,0))):
        base = (SLATE,SLATE,PUTTY)[(i+j)%3]
        center = (i-3.5)**2+(j-3.5)**2<10.3
        pigment = tint(SLATE if center else DARK,rng.uniform(.874,1.087))
        block(0,0,-.032,4.965,4.965,.485,pigment,.193,.055)
        trim(0,0,-.028,4.716,4.716,.029,tint(base,.641),.187)
        for s in SIDES:
            # Sunk latch pockets and a second non-slip step plate.
            face(1.838*s,2.182,-.03,.519,.213,GUN,.036)
            face(1.838*s,2.182,-.026,.343,.112,DARK)
            face(1.838*s,2.184,-.018,.231,.031,TI)
            for t in SIDES:
                face(2.223*s,2.018*t,-.028,.102,.127,SLATE if center else DARK,.021)
        if i in (0,7) or j in (0,7):
            for k in range(3):
                face(-1.419+k*.134,-1.272,-.028,.051,1.308,DARK)
            for k in range(2):
                face(1.427,-1.825+k*.092,-.029,.849,.036,LINEN)
        else:
            for k in range(3):
                face(-1.834+k*.158,-1.146,-.03,.089,1.946,SLATE)


def ground_graphics():
    # Nest the optical aiming rings, pad identifier and capture marks inside
    # the wear plates. Every line and lens is flush with y=-16 m or lower.
    for j in range(12):
        a=j*30
        arc(0,0,-.012,16.618,.374,AMBER if j%3==0 else WHITE,
            11,a-13.77,a+13.77)
        arc(0,0,-.014,15.917,.093,DARK,11,a-14.79,a+14.79)
        arc(0,0,-.009,14.818,.261,SLATE,10,a-11.56,a+11.56)
        if j%3:
            arc(0,0,-.006,16.794,.208,LIGHT,4,a-2.85,a+2.85)
        with at(pose(rz=-a)):
            face(0,16.181,-.006,.418,1.057,YELLOW if not j%3 else WHITE)
            for k in SIDES:
                face(.439*k,16.242,-.008,.097,.648,LINEN)
    for k in range(4):
        with at(pose(rz=k*90)):
            # Magnetic shoe index and pilot centerline.
            strip(0,7.489,0,14.817,-.009,.122,INK)
            for s in SIDES:
                face(s*1.553,12.969,-.007,2.719,.27,WHITE)
                face(s*2.88,12.56,-.007,.191,.929,WHITE)
                face(s*.538,10.43,-.007,.132,2.424,TI)
                face(s*6.151,6.251,-.011,1.344,.161,WHITE)
                face(s*6.756,5.731,-.011,.172,1.174,WHITE)
            for j in range(2):
                face(0,8.255+j*.457,-.006,.695,.178,LIGHT)
    # Large directional arrows at the open approach end.
    for s in SIDES:
        for i in range(4):
            x=s*11.947
            y=-22.173+2.38*i
            for t in SIDES:
                strip(x+t*.81,y-.309,x,y+.205,-.005,.331,LIGHT if i%2==0 else INK)
        for j in range(7):
            y=(j-3)*5.429
            face(18.813*s,y,-.021,.151,4.942,YELLOW)
            face(19.284*s,y,-.017,.118,4.938,LINEN)
            face(18.286*s,y,-.014,.174,1.836,LIGHT)
            hazard(17.459*s,y-.895,-.016,1.102,.493,4,AMBER)
    arc(0,0,-.017,5.168,.245,SLATE,56)
    disc(0,0,0,.187,.063,LIGHT,12,.028)
    for k in range(4):
        arc(0,0,-.012,4.891,.267,INK,9,k*90+6,k*90+67)
    label("14",0,.0,-.009,4.142,PHOSPHOR,.936,.154)
    face(0,-3.247,-.011,3.714,.273,AMBER)
    label("MERIDIAN",0,-18.284,-.014,1.422,PHOSPHOR,.94,.13)
    for k in SIDES:
        face(9.124*k,-18.284,-.011,4.138,.274,YELLOW)
        for y in (17.817,-17.817):
            label("D / 14",14.918*k,y,-.011,.681,LINEN,.853,.171)


def landing_deck():
    with at(pose(LANDING,rx=-90)):
        # Apron support slab and a second skin below the centreline.
        block(0,0,-.048,47.426,50.799,1.486,BLACK,3.327,.267)
        block(0,0,-1.267,45.217,49.751,.894,GUN,3.451,.271)
        for i,j in product(range(8),range(8)):
            deck_plate(i,j)
        for s in SIDES:
            block(0,s*22.322,-.089,40.431,4.576,.537,SLATE,.265,.089)
            for k in range(8):
                x=(k-3.5)*5.
                block(x,s*22.281,-.042,4.941,4.414,.345,DARK,.214,.057)
                face(x,s*22.389,-.027,4.619,3.74,SLATE,.148)
                face(x,s*23.681,-.018,3.564,.232,GUN)
                face(x,s*23.69,-.011,2.821,.101,LIGHT)
            block(s*21.653,0,-.087,3.268,40.694,.638,PUTTY,.423,.127)
            for i in range(10):
                y=(i-4.5)*4.046
                block(s*21.679,y,-.025,2.988,3.963,.249,SLATE,.17,.061)
                face(s*21.474,y,-.014,1.638,3.166,DARK,.213)
                for k in range(6):
                    face(s*21.474,y+.461*(k-2.5),-.009,1.333,.203,GUN)
            block(s*23.272,0,-.064,.629,40.162,.697,TI,.117,.091)
            for j in range(7):
                face(s*23.255,5.586*(j-3),-.037,.344,4.599,AMBER if j%2==0 else WHITE)
        ground_graphics()


def pressure_gate():
    """Arrival terminal. The machinery stops short of the approach keep-out."""
    with at(pose((0,-16,48.119))):
        # Terminal foundations run into the pressure spine and the landing raft.
        block(0,2.857,-1.082,27.15,7.228,5.977,GUN,.798,.204)
        block(0,3.727,-.635,17.274,8.255,5.411,PUTTY,1.067,.257)
        block(0,3.674,-.292,15.148,7.184,2.655,WHITE,.889,.227)
        block(0,3.743,-.114,13.269,6.531,.78,SLATE,.586,.122)
        # Separate pressure leaves are closed in this static exterior asset.
        block(0,2.413,.059,6.559,5.328,.729,TI,.605,.141)
        block(0,2.225,.237,5.984,4.85,.543,SLATE,.589,.112)
        block(0,2.032,.389,5.266,4.217,.491,BLACK,.458,.101)
        for t in SIDES:
            x=1.186*t
            block(x,1.988,.46,2.288,3.923,.611,PUTTY,.19,.076)
            block(x,1.918,.507,2.022,3.337,.241,LINEN,.193,.046)
            trim(x,1.917,.515,1.813,3.037,.067,SLATE,.156)
            block(x,2.587,.567,1.532,1.053,.168,DARK,.178,.044)
            face(x,2.587,.577,1.286,.848,GLASS,.134)
            face(x,2.84,.588,1.062,.081,WARM)
            label("01",x,1.245,.534,.581,SLATE,.794,.12)
            face(x,.627,.524,1.427,.191,AMBER)
            for y in (.844,2.056,3.267):
                block(2.421*t,y,.503,.392,.397,.482,GUN,.068,.059)
                rivet(2.421*t,y,.519,.102)
            block(2.762*t,2.111,.341,.29,3.514,.335,BLACK,.053,.041)
            face(t*2.762,2.156,.351,.143,2.675,LIGHT)
            hazard(1.11*t,4.487,.258,1.594,.309,7)
        block(0,4.514,.441,1.748,.678,.497,GUN,.177,.079)
        face(0,4.482,.451,1.031,.224,LIGHT)
        # The wide nameplate stays legible at the normal approach distance.
        block(0,6.041,.146,12.493,1.935,.643,BLUE,.31,.093)
        block(0,6.041,.225,11.774,1.553,.298,DARK,.267,.076)
        label("MERIDIAN",0,6.059,.248,.986,PHOSPHOR,.986,.158)
        for t in SIDES:
            face(t*5.013,6.033,.237,.614,.239,AMBER)
            block(t*6.844,3.168,.069,.778,5.688,.892,TI,.176,.107)
            face(t*6.844,3.351,.09,.37,4.496,SLATE,.074)
            for i in range(3):
                face(t*6.844,2.204+i*1.23,.113,.126,.783,
                     WARM if i>0 else FIRE)
            x=t*4.876
            block(x,2.454,.073,3.027,4.608,.64,GUN,.361,.114)
            block(x,2.299,.181,2.534,3.894,.343,PUTTY,.241,.077)
            radiator(x,1.334,.282,2.083,1.44,11,True)
            windows(x,3.203,.192,2.052,1.17,4,2)
            for k in SIDES:
                rivet(x+k*1.08,3.904,.206,.083)
                rivet(x+k*1.08,.687,.206,.083)
            # Dual-leaf blast deflectors flanking the arrival room.
            with at(pose((t*10.468,2.21,-.637))):
                block(0,0,.385,5.412,5.715,5.432,LINEN,.591,.207)
                block(0,.248,.561,4.826,4.488,.684,SLATE,.464,.154)
                block(0,.941,.736,4.447,2.632,.492,DARK,.374,.121)
                if t>0:
                    radiator(0,.947,.867,4.016,2.09,12,True,TI)
                else:
                    for k in range(4):
                        u=-1.324+.883*k
                        cylinder(u,.945,.724,.335,2.029,GOLD if k==1 else PUTTY,12)
                        cylinder(u,.887,.724,.357,.436,TI,12)
                for k in SIDES:
                    block(k*1.207,-1.098,.787,1.764,1.032,.568,GUN,.199,.082)
                    face(k*1.207,-1.098,.801,1.254,.344,TI)
                    face(k*1.207,-1.098,.814,.777,.133,LIGHT)
                for k in SIDES:
                    hose([(k*2.149,1.447,.533),(k*2.216,1.014,.824),
                          (k*2.154,-.317,.776),(k*1.89,-.678,.644)],
                         .106,GOLD if t>0 else GUN,3,7)
            # Pressure monitoring booths overlooking the docking circle.
            with at(pose((14.51*t,4.251,-1.957))):
                block(0,-1.699,1.11,4.951,6.28,5.574,SLATE,.741,.181)
                block(0,.675,1.716,6.962,3.794,6.183,PUTTY,.613,.177)
                block(0,.832,1.978,6.525,2.988,5.629,DARK,.377,.112)
                for i in range(4):
                    x=-2.254+1.503*i
                    face(x,.967,2.012,1.363,1.945,GLASS,.143)
                    face(x,1.418,2.027,1.094,.215,WARM)
                    face(x,.627,2.031,.715,.171,LIGHT if i==1 else GUN)
                    face(x-.085,.173,2.029,.816,.16,GUN)
                block(0,2.426,2.306,7.107,.546,6.656,WHITE,.049,.097)
                block(0,-.643,2.144,6.574,.483,6.357,LINEN,.088,.112)
                for k in SIDES:
                    face(k*2.518,-.655,2.154,.812,.161,AMBER)
                block(0,-2.416,1.354,3.852,2.477,.677,GUN,.253,.099)
                face(0,-2.366,1.369,3.43,1.813,SLATE,.128)
                label("L / 14" if t<0 else "R / 14",0,-2.324,1.392,.449,INK,.872,.147)
                hazard(0,-3.023,1.388,2.566,.296,9)
                with at(pose((t*3.013,.844,-1.02),ry=t*90)):
                    block(0,0,.443,5.486,2.629,.769,DARK,.226,.103)
                    windows(0,0,.465,4.848,1.707,6,2)
                for x in (-2.43,2.43):
                    beacon(x,2.816,1.395,.272)
                if t<0:
                    # An asymmetric survey and weather mast aft of the cabin.
                    truss((0,2.07,.046),(0,8.259,.046),1.136,1.136,4,.119,TI,GUN)
                    cylinder(0,8.178,.046,1.087,.756,LINEN,16)
                    cylinder(0,9.355,.046,.53,1.728,SLATE,16)
                    cylinder(0,12.084,.046,.112,4.387,TI,10)
                    beacon(0,14.328,.046,.218)
                    for k in SIDES:
                        spar((0,9.579,.046),(k*1.643,9.579,.046),.092,TI)
                        cylinder(k*1.643,10.079,.046,.077,1.132,TI,8,.014)
                else:
                    block(0,2.99,.975,4.281,.706,3.16,SLATE,.316,.145)
                    for i in range(4):
                        x=(i-1.5)*.939
                        block(x,3.794,.616,.692,1.523,2.446,TI,.112,.104)
                        face(x,3.797,.626,.298,1.154,GUN)
        # Outward-facing hatch awning with service ducts.
        block(0,7.742,.158,11.814,.623,5.498,LINEN,.223,.126)
        for t in SIDES:
            block(t*3.013,7.784,.271,4.613,.373,.338,GUN,.092,.063)
            face(t*3.013,7.782,.284,3.736,.162,LIGHT)
            with at(pose((t*3.47,8.084,-2.684),rx=-90)):
                radiator(0,0,.077,3.612,3.148,14,True)


def float_rail(s):
    """Pressure-service raceway and folding arresting rails outside x=±19 m."""
    x=22.871*s
    for j in range(4):
        z=53.732+j*10.214
        with at(pose((x,-15.86,z),ry=s*90)):
            block(0,.0,.751,9.693,.803,1.56,SLATE,.158,.104)
            for k in (-1,0,1):
                u=4.426*k
                block(u,.579,.264,.315,1.696,.528,TI,.053,.063)
                block(u,.27,.374,.447,.586,.728,AMBER,.061,.071)
                spar((u,.471,0),(u-1.026,.336,-1.246),.102,GUN)
            for y in (.726,1.343):
                line3((-4.506,y,0),(4.506,y,0),.089,TI,8)
            line3((-4.218,1.36,.0),(-2.884,1.36,.0),.109,
                  WARM if j%2 else LIGHT,8)
            face(0,.028,.774,6.314,.238,PUTTY)
            face(0,.028,.782,4.876,.104,LIGHT)
    for k in SIDES:
        z=69+k*20.821
        with at(pose((21.594*s,-16,z))):
            # Paired visual approach references. Reinforcement stays outside
            # the full 38 m × 40 m clear landing rectangle.
            block(0,.0,1.487,3.407,2.641,3.573,SLATE,.493,.182)
            block(0,1.973,1.171,2.249,4.281,2.669,WHITE,.386,.168)
            block(0,2.146,1.484,1.836,3.617,.665,GUN,.251,.129)
            block(0,2.527,1.627,1.381,2.421,.362,BLUE,.203,.081)
            face(0,2.692,1.647,.951,1.776,DARK,.103)
            for y in (2.119,2.648,3.179):
                face(0,y,1.664,.648,.263,LIGHT if y<3 else WARM,.062)
            hazard(0,.876,1.512,1.38,.463,5)
            cylinder(0,4.269,0,.867,.671,SLATE,16,.059)
            cylinder(0,4.696,0,.675,.347,TI,16,.048)
            beacon(0,5.123,0,.559)
            with at(pose((-1.161*s,2.29,-.192),ry=-90*s)):
                block(0,0,.137,2.101,1.611,.291,SLATE,.101,.063)
                face(0,0,.151,1.351,.337,LIGHT)
    # Pad couplers. The bright rim is deliberately intermittent.
    for j in range(3):
        with at(pose((21.533*s,-16,57.27+j*11.877),ry=-s*90)):
            block(0,.091,.963,2.779,.865,1.917,GUN,.163,.08)
            block(0,.511,.765,2.423,.556,1.528,PUTTY,.101,.064)
            block(0,.807,.581,1.617,.244,1.227,TI,.056,.055)
            face(0,.614,.78,1.642,.174,WARM)
            for t in SIDES:
                disc(t*.88,.002,1.034,.203,.178,BLACK,12,.039)
                arc(t*.88,.002,1.048,.163,.059,GOLD,14)


def aft_fairing():
    # Forward-facing landing identification and under-keel interlocks.
    with at(pose((0,-18.439,94.07))):
        block(0,0,0,39.721,3.526,3.246,GUN,.396,.177)
        block(0,-.256,.349,17.432,3.785,4.221,PUTTY,.617,.219)
        block(0,-.124,.514,15.351,2.933,.694,SLATE,.579,.154)
        badge(0,-.167,.531,1.949,INK)
        for t in SIDES:
            block(4.62*t,-.127,.629,4.163,1.428,.399,DARK,.246,.115)
            face(4.62*t,-.127,.649,3.482,.327,LIGHT)
            hazard(4.62*t,-1.109,.535,3.166,.35,9)
            x=14.198*t
            block(x,.0,.216,10.384,2.776,.455,LINEN,.27,.11)
            radiator(x,0,.313,8.925,1.91,23,True)
            for k in SIDES:
                block(x+3.983*k,0,.465,.692,2.679,.639,SLATE,.154,.118)
                face(x+3.983*k,.135,.479,.341,1.347,AMBER)
            for i in range(3):
                face(x+(i-1)*1.038,.0,.364,.721,.29,WARM)
            block(18.538*t,-1.289,-.449,4.816,1.974,3.861,GUN,.217,.132)


def lower_deck():
    for s in SIDES:
        # Primary transfer girders and the exterior truss saddle.
        truss((18.711*s,-19.457,45.429),(18.711*s,-19.457,91.317),
              4.271,3.664,9,.284,GUN,TI)
        truss((8.121*s,-20.004,45.498),(8.121*s,-20.004,91.334),
              2.946,4.936,8,.219,TI,GUN)
        # Wrapped, suspended consumables cylinders. Their rings and attachment
        # shoes are readable behind the open truss when flying beneath the pad.
        x=13.124*s
        disc(x,-20.276,89.036,2.034,39.423,PUTTY,18,.21,LINEN)
        for j in range(5):
            z=51.138+j*9.169
            disc(x,-20.276,z,2.191,.801,GUN,18,.095)
            disc(x,-20.276,z-.259,2.239,.326,GOLD,18,.056)
            block(x,-18.089,z+.147,4.754,2.088,1.217,SLATE,.247,.117)
            block(x,-22.234,z+.138,.952,.663,1.146,TI,.104,.081)
        for j in range(4):
            z=55.27+j*9.231
            with at(pose((x,-22.304,z),rx=90)):
                block(0,0,.212,2.186,7.372,.744,WHITE,.28,.126)
                face(0,0,.223,1.478,5.162,GUN,.262)
                face(0,0,.245,.532,3.479,GOLD)
        with at(pose((s*21.127,-19.314,68.064),ry=s*90)):
            for j in range(5):
                x=(j-2)*8.889
                block(x,0,.866,2.142,4.267,1.693,LINEN,.327,.15)
                block(x,.276,1.128,1.729,2.546,.617,GUN,.115,.084)
                face(x,.168,1.142,.831,1.492,SLATE,.089)
                face(x,.218,1.153,.372,.756,AMBER)
                if j==2:
                    continue
                stave_x=x+(3.397 if j<2 else -3.397)
                block(stave_x,-.312,.029,3.741,2.122,.473,SLATE,.226,.139)
                windows(stave_x,-.192,.042,3.044,1.439,5,2)
            for t in SIDES:
                block(0,t*1.871,.417,42.736,.423,1.016,PUTTY,.051,.071)
                for k in range(4):
                    face((k-1.5)*9.227,t*1.871,.433,6.532,.142,
                         AMBER if t<0 else LINEN)
        # Four lower RCS blisters and nozzle cones.
        for k in SIDES:
            with at(pose((18.847*s,-21.215,68.411+18.228*k))):
                block(0,0,2.085,4.733,3.771,4.168,SLATE,.511,.262)
                cylinder(0,-1.646,0,1.857,1.211,PUTTY,16)
                shell([(-3.772,1.325),(-3.331,1.198),(-2.684,.711),
                       (-2.506,.692),(-2.143,1.043)], [DARK,TI,GUN,GOLD],16)
                with at(pose((0,-3.777,0),rx=90)):
                    disc(0,0,.037,1.221,.355,BLACK,16)
                    arc(0,0,.053,.826,.151,GOLD,16)
            with at(pose((21.118*s,-20.712,68.411+18.228*k),ry=s*90)):
                disc(0,0,.791,1.094,1.48,GUN,16,.082)
                disc(0,0,1.193,.916,.873,TI,16,.061)
                disc(0,0,1.231,.755,.152,BLACK,16)
                arc(0,0,1.264,.641,.107,GOLD,16)
    block(0,-19.748,90.422,13.858,5.25,45.225,SLATE,1.032,.389)
    with at(pose((0,-22.334,67.64),rx=90)):
        block(0,0,.439,12.974,41.584,1.681,PUTTY,1.117,.381)
        for j in range(5):
            y=(j-2)*7.830
            block(0,y,.846,12.017,7.294,1.106,LINEN,.785,.302)
            for k in SIDES:
                block(k*2.82,y,1.071,5.119,6.387,.611,GUN,.541,.204)
                radiator(k*2.82,y,1.193,4.38,5.719,14,True,TI)
                face(k*2.82,y+2.493,1.239,2.554,.269,WARM if j%2 else LIGHT)
        for s in SIDES:
            block(6.036*s,0,1.246,.795,37.884,1.222,SLATE,.271,.162)
            for j in range(6):
                face(6.036*s,(j-2.5)*6.017,1.253,.341,3.238,TI)
    aft_fairing()


def validate():
    """Probe the usable deck, its open approach and the four kinematic envelopes."""
    deps=bpy.context.evaluated_depsgraph_get()
    blockers=[]
    closest=100.
    heights=[]
    quay=scene.objects["ServiceQuay"]
    for i,j in product(range(-38,39),range(81)):
        x,z=i*.5,49+j*.5
        result=scene.ray_cast(deps,TO_BLENDER@Vector((x,83,z)),Vector((0,0,-1)),distance=104)
        if result[4]!=quay or not -16.063<result[1].z<=-15.9995:
            blockers.append((x,z,tuple(result[1]),str(result[4])))
        heights.append(result[1].z)
    assert not blockers, (len(blockers),blockers[:7])
    for i,j in product(range(-38,39),range(41)):
        x,y=i*.5,-15.99+j*.875
        hit=scene.ray_cast(deps,TO_BLENDER@Vector((x,y,128)),Vector((0,1,0)),distance=78.99)
        assert not hit[0],("arrival",x,y,hit[4],hit[1])
    print("[Meridian] Clear apron",len(heights),"probes",min(heights),max(heights),
          "3157 horizontal approach rays clear",flush=True)
    by_name={b.name:b for b in batches}
    for b in batches:
        vertices=[b.matrix@p for p in b.vertices]
        low=tuple(round(min(p[i] for p in vertices),4) for i in range(3))
        high=tuple(round(max(p[i] for p in vertices),4) for i in range(3))
        print("  Bounds",b.name,low,high)
        if b.name=="ServiceQuay":
            for x,y,z in vertices:
                assert not (abs(x)<19 and z>49 and y>-15.9995),("quay",x,y,z)
                if z>49 and y>-15.99:
                    closest=min(closest,abs(x))
        if b.name.startswith("Array"):
            swept=max(sqrt(y*y+z*z) for x,y,z in b.vertices)
            assert swept<14.5 and min(abs(p.x) for p in vertices)>13.612
            print("  ",b.name,"swept radial limit",swept)
        if b.name in ("HabitatDrum","HighGain"):
            swept=max(sqrt(x*x+z*z) for x,y,z in b.vertices)
            print("  ",b.name,"swept radial limit",swept)
            if b.name=="HabitatDrum":
                assert swept<44.36
                assert max(abs(p.y) for p in vertices)<4.5
                assert min(sqrt(p.x*p.x+p.z*p.z) for p in vertices)>7.55
            else:
                assert min(p.y for p in vertices)>34.
    print("[Meridian] Nearest side obstruction |x|",closest)
    # Check every full revolution against fixed meshes using Blender triangle
    # intersections at 30-degree intervals.
    from mathutils.bvhtree import BVHTree
    def tree(batch,matrix):
        return BVHTree.FromPolygons([matrix@p for p in batch.vertices],batch.faces)
    fixed = [(by_name[name],tree(by_name[name],pose())) for name in ("StationCore","ServiceQuay")]
    for moving in ("HabitatDrum","HighGain","ArrayPort","ArrayStarboard"):
        batch=by_name[moving]
        axis="X" if moving.startswith("Array") else "Y"
        for a in range(0,360,30):
            turning=tree(batch,batch.matrix@Matrix.Rotation(radians(a),4,axis))
            for static,base in fixed:
                hits=base.overlap(turning)
                if hits:
                    si,mi=hits[0]
                    vertex=static.vertices[static.faces[si][0]]
                    raise AssertionError((moving,a,static.name,len(hits),tuple(vertex)))
    print("[Meridian] 96 sampled rigid assembly intersections clear",flush=True)


def service_arm():
    """Port-side handling arm, pinned in its folded position above the railing."""
    with at(pose((-21.922,-16,62.406))):
        cylinder(0,.348,0,1.228,1.636,SLATE,16,.129)
        cylinder(0,1.216,0,1.339,.441,WHITE,16,.081)
        cylinder(0,1.656,0,.958,.585,GUN,16,.056)
        pivots=[(0,2.073,0),(0,5.23,6.763),(0,5.137,-1.839)]
        for j,(a,b) in enumerate(zip(pivots,pivots[1:])):
            d = (Vector(a)-Vector(b)).length
            with at(aim(a,b)):
                block(0,0,d-.316,1.112,1.07,d-.579,YELLOW,.133,.096)
                for k in SIDES:
                    with at(pose((k*.566,0,d*.5),ry=k*90)):
                        face(0,0,.01,d-1.773,.533,SLATE,.127)
                        face(0,0,.024,d-2.563,.181,TI)
                    spar((k*.412,.693,.276),(k*.412,.693,d-.395),.111,GUN,8)
                for k in SIDES:
                    block(0,0,d*.5+k*1.52,1.276,1.303,.314,TI,.149,.061)
        for i,p in enumerate(pivots):
            for s in SIDES:
                with at(pose(p,ry=90*s)):
                    disc(0,0,.817,.768,.859,GUN,16,.116)
                    disc(0,0,.93,.582,.236,LINEN,14,.061)
                    disc(0,0,.988,.379,.117,BLUE,10,.041)
                    if i==1:
                        face(0,0,.996,.372,.113,LIGHT)
        hose([(-.684,1.796,0),(-.694,3.012,.476),(-.644,3.762,2.817),
              (-.717,5.353,5.552),(-.633,5.817,5.486),(-.614,5.746,.074),
              (-.583,5.274,-1.249)],.116,GUN,3,7)
        cylinder(0,4.228,-1.89,.364,1.603,TI,12)
        cylinder(0,3.53,-1.89,.653,.572,SLATE,12)
        for s in SIDES:
            spar((.426*s,3.392,-1.89),(.699*s,2.417,-1.89),.141,TI)
            spar((.699*s,2.417,-1.89),(.369*s,2.331,-1.89),.13,GOLD)


def finish_detail():
    """Soft contact in each rigid component, plus small changes in pigment."""
    from mathutils.bvhtree import BVHTree
    for b in batches:
        if b.name=="HighGain":
            # Keep the optical face clear of radial occlusion from its thin ribs.
            continue
        mesh=b.object.data
        points=[v.co.copy() for v in mesh.vertices]
        tree=BVHTree.FromPolygons(points,[tuple(f.vertices) for f in mesh.polygons])
        pigments=mesh.color_attributes["Finish"].data
        for f in mesh.polygons:
            material=mesh.materials[f.material_index]
            if material not in (coat,alloy):
                continue
            normal,centre=f.normal,f.center
            u=normal.orthogonal().normalized()
            v=normal.cross(u)
            rays=[normal]+[.57*normal+.82*w for w in (u,v,-u,-v)]
            for index in f.loop_indices:
                p=points[mesh.loops[index].vertex_index]
                origin=p.lerp(centre,.024)+.003*normal
                factor=1.
                for ray in rays:
                    d=tree.ray_cast(origin,ray,1.343)[3]
                    if d is not None:
                        factor-=.094*(1-d/1.343)
                x,y,z=p
                dust=.5+.3*sin(1.34*x+4.087*y-2.93*z)+.2*sin(8.97*x-3.74*y+5.23*z)
                factor*=.979-.077*dust*dust
                rgba=pigments[index].color
                pigments[index].color=(*(c*factor for c in rgba[:3]),1)


def export_station():
    bpy.ops.export_scene.gltf(filepath=str(OUT),export_format="GLB",
            export_yup=True,use_active_scene=True,export_animations=False,
            export_vertex_color="MATERIAL",export_texcoords=False)
    with OUT.open("rb") as f:
        assert f.read(4)==b"glTF"
        f.seek(12)
        size,kind=struct.unpack("<I4s",f.read(8))
        assert kind==b"JSON"
        doc=json.loads(f.read(size))
    primitives=[p for mesh in doc["meshes"] for p in mesh["primitives"]]
    triangles=sum(doc["accessors"][p["indices"]]["count"]//3 for p in primitives)
    assert triangles<=180000 and len(primitives)<45
    assert all("COLOR_0" in p["attributes"] for p in primitives)
    assert not any(doc.get(k) for k in ("images","cameras","animations","skins"))
    expected={b.name:b.matrix.translation for b in batches}
    assert set(o["name"] for o in doc["nodes"])==set(expected)
    for o in doc["nodes"]:
        assert (Vector(o.get("translation",ZERO))-expected[o["name"]]).length<.0001
        assert o.get("scale",[1,1,1])==[1,1,1] and "rotation" not in o
    print("[Meridian] GLB",OUT,OUT.stat().st_size,"bytes,",len(primitives),
          "draws,",triangles,"triangles, hinge pivots verified",flush=True)


def assemble():
    habitat()
    for sign in SIDES:
        solar(sign)
    shaft()
    high_gain()
    optics()
    instrument_bays()
    bus()
    with part("ServiceQuay",pose()):
        service_neck()
        landing_deck()
        pressure_gate()
        for s in SIDES:
            float_rail(s)
        lower_deck()
        service_arm()
    for batch in batches:
        batch.mesh()
    bpy.context.view_layer.update()
    total = sum(len(b.object.data.loop_triangles) for b in batches)
    print("[Meridian] Assembled",len(batches),"meshes,",total,"triangles")
    for b in batches:
        print("  ",b.name,len(b.object.data.loop_triangles),"triangles,",
              len(b.object.data.materials),"finishes",flush=True)


if __name__ == "__main__":
    assemble()
    validate()
    finish_detail()
    if not args.check_only:
        export_station()
    if args.preview:
        preview()
