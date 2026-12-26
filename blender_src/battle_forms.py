"""Original battle fleet geometry. All dimensions below are Godot-local metres.

Use battle_foundry.py to build. Each part stays a single indexed mesh, with
connected rings for bevels, solid end caps and a small shared material palette.
"""
from math import cos, sin, tau, sqrt
from random import Random
from mathutils import Vector

X = Vector((1, 0, 0))
Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))
SIDES = (-1, 1)

# Hard-surface palette. The same small set is used across each faction.
DARK, GUN, SKIN, PLATE, EDGE, PAINT, MARK, LAMP, JET, GLASS, SHIELD, CORE = range(12)


def lerp(a, b, t):
    return a + (b - a) * t


def octagon(x, y, w, h, cut):
    a, b = .5*w, .5*h
    d = min(a*.91, b*.91, cut)
    if d <= 0:
        return [(x-a,y-b), (x+a,y-b), (x+a,y+b), (x-a,y+b)]
    return [(x-a+d,y-b), (x+a-d,y-b), (x+a,y-b+d), (x+a,y+b-d),
            (x+a-d,y+b), (x-a+d,y+b), (x-a,y+b-d), (x-a,y-b+d)]


class Form:
    """One logical part, including curved surfaces and recessed channels."""
    def __init__(self, lo, hi, seed=17):
        self.lo, self.hi = Vector(lo), Vector(hi)
        self.span = self.hi-self.lo
        self.rng = Random(seed)
        self.vertices, self.faces, self.tags = [], [], []

    def ids(self, vertices):
        start = len(self.vertices)
        self.vertices.extend(Vector(v) for v in vertices)
        return list(range(start,len(self.vertices)))

    def face(self, ids, mat):
        self.faces.append(tuple(ids))
        self.tags.append(mat)

    def skin(self, first, last, mat, loop=True):
        """Join consecutive transverse rings with an outward skin."""
        for i in range(len(first)-(0 if loop else 1)):
            j = (i+1) % len(first)
            m = mat[i] if isinstance(mat,(tuple,list)) else mat
            if m is not None:
                self.face([first[i],first[j],last[j],last[i]],m)

    def loft(self, loops, mat, caps=True):
        first = self.ids(loops[0])
        if caps:
            self.face(first[::-1],mat[0] if isinstance(mat,list) else mat)
        for k, pts in enumerate(loops[1:]):
            nxt = self.ids(pts)
            self.skin(first,nxt,mat[k] if isinstance(mat,list) else mat)
            first = nxt
        if caps:
            self.face(first,mat[-1] if isinstance(mat,list) else mat)

    def plane(self, center, u=X, v=Y):
        return Plane(self,Vector(center),u,v)

    def top(self, center, side=1):
        return self.plane(center,X,-side*Z)

    def side(self, center, side=1):
        return self.plane(center,-side*Z,Y)

    def front(self, center, side=-1):
        return self.plane(center,side*X,Y)

    def box(self, center, w, h, length, mat, cut=0., bevel=0., lip=None):
        self.top(center).pad(0,0,w,length,h,mat,cut,bevel,lip,z=-h*.5)

    def rod(self, a, b, r, mat=GUN, n=6, tip=None):
        a,b = Vector(a),Vector(b)
        normal = (b-a).normalized()
        u = normal.cross(Y if abs(normal.y)<.8 else Z).normalized()
        frame = self.plane(a,u,normal.cross(u))
        frame.turn([(r,0.),(r if tip is None else tip,(b-a).length)],mat,n=n)

    def bounds(self):
        return tuple(Vector(op(p[i] for p in self.vertices) for i in range(3)) for op in (min,max))

    def fit(self):
        """Map physical extremities to the existing collider envelope."""
        a,b = self.bounds()
        scale = Vector(self.span[i]/(b[i]-a[i]) for i in range(3))
        self.vertices = [self.lo+(v-a)*scale for v in self.vertices]
        return scale

    def inside(self, margin=.0005):
        a,b = self.bounds()
        return (a-self.lo).length < margin and (b-self.hi).length < margin


class Plane:
    """Right-handed fabrication plane with its own local depth direction."""
    __slots__ = ("f","p","u","v","n")

    def __init__(self, f, p, u, v):
        self.f,self.p = f,p
        self.u = u.normalized()
        self.n = self.u.cross(v).normalized()
        self.v = self.n.cross(self.u)

    def at(self,x=0.,y=0.,z=0.):
        return self.p+self.u*x+self.v*y+self.n*z

    def moved(self,x=0.,y=0.,z=0.,angle=0.):
        return Plane(self.f,self.at(x,y,z),self.u*cos(angle)+self.v*sin(angle),
                     self.v*cos(angle)-self.u*sin(angle))

    def poly(self,pts,h,m,b=0.,lip=None,z=0.,wall=None):
        """Closed extruded plate. The small bevel carries its own highlight."""
        if sum(x*v-y*u for (x,y),(u,v) in zip(pts,pts[1:]+pts[:1]))<0:
            pts = pts[::-1]
        lid = m if lip is None else lip
        side = m if wall is None else wall
        bottom = self.f.ids(self.at(x,y,z) for x,y in pts)
        self.f.face(bottom[::-1],side)
        if b>0:
            shoulder = self.f.ids(self.at(x,y,z+h-min(b,.8*h)) for x,y in pts)
            self.f.skin(bottom,shoulder,side)
            inset = []
            for i,(x,y) in enumerate(pts):
                d = Vector((x,y))
                a = (Vector(pts[i-1])-d).normalized()
                c = (Vector(pts[(i+1)%len(pts)])-d).normalized()
                s = max(.16,abs(a.x*c.y-a.y*c.x))
                q = (a+c)*min(b/s, .34*min((Vector(pts[i-1])-d).length,
                                          (Vector(pts[(i+1)%len(pts)])-d).length))
                inset.append(self.at(x+q.x,y+q.y,z+h))
            upper = self.f.ids(inset)
            self.f.skin(shoulder,upper,lid)
        else:
            upper = self.f.ids(self.at(x,y,z+h) for x,y in pts)
            self.f.skin(bottom,upper,side)
        self.f.face(upper,m)

    def pad(self,x,y,w,l,h,m,c=0.,b=0.,lip=None,z=0.,wall=None):
        self.poly(octagon(x,y,w,l,c),h,m,b,lip,z,wall)

    def patch(self,pts,m,z=.001):
        if sum(x*v-y*u for (x,y),(u,v) in zip(pts,pts[1:]+pts[:1]))<0:
            pts = pts[::-1]
        self.f.face(self.f.ids(self.at(x,y,z) for x,y in pts),m)

    def mark(self,x,y,w,h,m,z=.001,c=0.):
        self.patch(octagon(x,y,w,h,c),m,z)

    def stroke(self,a,b,w,m,z=.001):
        x,y = a
        u,v = b
        length = max(1e-8, sqrt((x-u)**2+(y-v)**2))
        d,e = (v-y)*w*.5/length,(x-u)*w*.5/length
        self.patch([(x+d,y+e),(u+d,v+e),(u-d,v-e),(x-d,y-e)],m,z)

    def turn(self,profile,m,n=16,begin=0.,end=tau,closed=False):
        """Revolve a section in local radius/depth space, following the profile."""
        full = abs(end-begin-tau)<1e-5
        xy = [(cos(lerp(begin,end,i/n)),sin(lerp(begin,end,i/n)))
              for i in range(n+(0 if full else 1))]
        rings = [self.f.ids(self.at(r*x,r*y,z) for x,y in xy) for r,z in profile]
        for j in range(len(rings)-(0 if closed else 1)):
            self.f.skin(rings[j],rings[(j+1)%len(rings)],
                        m[j] if isinstance(m,list) else m,full)
        if closed and not full:
            self.f.face([q[0] for q in rings],m[0] if isinstance(m,list) else m)
            self.f.face([q[-1] for q in rings[::-1]],m[0] if isinstance(m,list) else m)
        if not closed and full:
            self.f.face(rings[0][::-1],m[0] if isinstance(m,list) else m)
            self.f.face(rings[-1],m[-1] if isinstance(m,list) else m)

    def ring(self,r,w,m,z=.001,n=20,start=0.,end=tau):
        arc = [(cos(lerp(start,end,i/n)),sin(lerp(start,end,i/n))) for i in range(n+1)]
        outside = self.f.ids(self.at(r*x,r*y,z) for x,y in arc)
        inside = self.f.ids(self.at((r-w)*x,(r-w)*y,z) for x,y in arc)
        self.f.skin(outside,inside,m,False)

    def disc(self,r,m,z=.001,n=12):
        self.f.face(self.f.ids(self.at(r*cos(tau*i/n),r*sin(tau*i/n),z) for i in range(n)),m)


def hull(f, stations, m=GUN, clip=.28):
    """Octagonal keel from (z, half width, bottom, top) stations."""
    sections = []
    for z,w,a,b in stations:
        level = octagon(0,(a+b)*.5,w*2,b-a,min(w,b-a)*clip)
        sections.append([Vector((x,y,z)) for x,y in level])
    f.loft(sections,m)
    return sections


def panels(f, sections, unit, seed, accents=(), sidepanels=True):
    """Fold plates along the actual loft, leaving its dark joints exposed."""
    rng = Random(seed)
    for k,(a,b) in enumerate(zip(sections,sections[1:])):
        for j in range(8):
            if not sidepanels and j in (2,6): continue
            l = (j+1)%8
            corners = [a[j],a[l],b[l],b[j]]
            u,v = a[l]-a[j],b[j]-a[j]
            n = u.cross(v).normalized()
            count = max(1, min(5, round((a[l]-a[j]).length/(unit*5.)))) if j in (0,4) else 1
            def slab(s,t):
                return corners[0].lerp(corners[1],s).lerp(corners[3].lerp(corners[2],s),t)
            for i in range(count):
                lo,hi = (i+.018)/count,(i+.982)/count
                span = min((a[l]-a[j]).length,(b[l]-b[j]).length,v.length)
                height = min(.085*span,.087*unit)*rng.uniform(.83,1.3)
                g = .031
                coords = [slab(lo,.02),slab(hi-.09/count,.02),slab(hi,.09),slab(hi,.98),
                          slab(lo+.075/count,.98),slab(lo,.91)]
                cen = sum(coords,Vector())/len(coords)
                coating = PAINT if (k,j) in accents else (PLATE if rng.random()<.32 else SKIN)
                bottom = f.ids(q-n*height*.3 for q in coords)
                shoulder = f.ids(q+n*height*.68 for q in coords)
                top = f.ids(q.lerp(cen,g)+n*height for q in coords)
                f.face(bottom[::-1],GUN)
                f.skin(bottom,shoulder,GUN)
                f.skin(shoulder,top,EDGE if k%4==0 else coating)
                f.face(top,coating)


def vent(w,wid,length,count=6,metal=GUN,ink=DARK,deep=None):
    """Stepped bank of overlapping louvers with an inset sill."""
    d = deep if deep is not None else min(wid,length)*.09
    w.pad(0,0,wid,length,d,ink,d*.8,z=-.14*d)
    for i in range(count):
        v = (i-(count-1)*.5)*.84*length/count
        w.pad(0,v,wid*.81,.38*length/count,d*.55,metal,z=.83*d)
    for sign in SIDES:
        w.mark(sign*.458*wid,0,.026*wid,.85*length,EDGE,d*.88)


def grille(w,wid,length,n,rail,tiles,glow,deep=None):
    """Windows, docking markers or a recessed bank of running lights."""
    d = deep if deep is not None else min(wid,length)*.074
    if rail is not None: w.pad(0,0,wid,length,d,rail,c=d,z=-.25*d)
    stride = wid/n
    for i in range(n):
        lit = tiles if (i%7 in (1,5) or i%11==4) else glow
        w.mark((i-(n-1)*.5)*stride,0,.64*stride,length*.57,lit,d*.82)


def bars(w,wid,length,count,ink,lean=.4,z=.002):
    """Short hazard chevrons, clipped inside their own stripe."""
    d = wid/count
    for i in range(count):
        x = i*d-wid*.5
        w.patch([(x,-length*.5),(x+.54*d,-length*.5),
                 (x+(.54+lean)*d,length*.5),(x+lean*d,length*.5)],ink,z)
