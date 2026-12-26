"""Original Helion Vanguard fighter exteriors. All axes below are Godot-local metres.

Build with Blender 5.2 in background from the project root.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/combat_fleet.py

For quick studio iteration append -- --ships wasp --check-only --preview /absolute/dir
Each craft exports a single identity mesh at assets/models/combat/<id>.glb.
The weapon locations, engine centres, pilot datum and paint follow ShipDB.gd.
The measured original bounds below are fixed because PlayerShip derives two
collision shapes, camera distance and plume depth from the model's AABB.
All hulls are originally constructed. Run combat_pilot.py first to supply the
separate shared pressure suit and seat for validation and studio inspection.
"""
import argparse
import json
from functools import lru_cache
from math import cos, sin, pi, tau, radians, sqrt
from pathlib import Path
import random
import re
import struct
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a separate background job with --factory-startup.")
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/"assets"/"models"/"combat"
SPECS=(ROOT/"scripts"/"core"/"ShipDB.gd").read_text().split("const SHIPS :=",1)[1]
BOUNDS={
    # port, starboard, keel, fin, bow, stern
    "wasp":      (-3.871363,3.971994,-.924552,4.210979,-6.860068,8.787499),
    "hammer":    (-4.812310,4.812310,-1.4,2.527997,-8.5,10.437760),
    "raptor":    (-4.355381,4.255986,-1.105764,1.506549,-7.8,9.587724),
    "specter":   (-4.830308,4.830308,-.840592,1.513795,-8.8,8.682589),
    "paladin":   (-5.172154,5.073006,-1.526169,2.249022,-9.5,9.215477),
    "vanguard":  (-7.677117,7.677117,-.75,1.943964,-10.,8.64),
    "peregrine": (-6.693546,6.693546,-.75,2.344695,-10.8,8.64),
    "aegis":     (-7.694631,7.694631,-1.225,1.943964,-9.4,8.64),
}
cli=argparse.ArgumentParser(description=__doc__)
cli.add_argument("--ships",choices=tuple(BOUNDS),nargs="+",default=list(BOUNDS))
cli.add_argument("--check-only",action="store_true")
cli.add_argument("--quick",action="store_true")
cli.add_argument("--preview",type=Path)
cli.add_argument("--views",nargs="+",default=["bow","chase"])
args=cli.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
sc.unit_settings.system="METRIC"
sc.render.threads_mode="FIXED"
sc.render.threads=2
X,Y,Z=[Vector(a) for a in ((1,0,0),(0,1,0),(0,0,1))]
SIDES=(-1,1)


def blender(v):
    return Vector((v[0],-v[2],v[1]))


def game(v):
    return Vector((v[0],v[2],-v[1]))


def rgb(c):
    return tuple(i/12.92 if i<=.04045 else ((i+.055)/1.055)**2.4 for i in c)


def slot(name,c,metal=.25,rough=.37,light=0.,alpha=1.):
    m=bpy.data.materials.new(name)
    m.use_backface_culling=True
    p=m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value=(*c,1)
    p.inputs["Metallic"].default_value=metal
    p.inputs["Roughness"].default_value=rough
    p.inputs["Alpha"].default_value=alpha
    m.diffuse_color=(*c,alpha)
    if alpha<1:
        m.surface_render_method="BLENDED"
    if light:
        p.inputs["Emission Color"].default_value=(*c,1)
        p.inputs["Emission Strength"].default_value=light
    return m


PORCELAIN=slot("ceramic",(.718,.747,.755),.23,.331)
ASH=slot("ablative",(.273,.329,.367),.37,.46)
SLATE=slot("duralumin",(.093,.134,.179),.41,.462)
DARK=slot("oxide",(.022,.038,.057),.28,.393)
RUBBER=slot("gasket",(.005,.008,.014),.113,.634)
STEEL=slot("titanium",(.382,.448,.502),.79,.325)
IRON=slot("tungsten",(.091,.118,.141),.748,.392)
BRONZE=slot("thermal",(.49,.241,.077),.734,.318)
YELLOW=slot("safety",(.924,.332,.012),.219,.412)
SCARLET=slot("hazard",(.607,.036,.011),.244,.359)
GLASS=slot("canopy",(.014,.115,.194),.413,.117,alpha=.519)
SCOPE=slot("optics",(.011,.037,.089),.688,.113)
PORT=slot("nav_light_port",(.935,.031,.011),.21,.261,2.45)
STAR=slot("nav_light_starboard",(.021,.791,.341),.21,.261,2.38)
ICE=slot("nav_light_ice",(.149,.673,.926),.21,.261,1.78)
LIT={PORT,STAR,ICE,GLASS}


def nav(k):
    return STAR if k>0 else PORT


class Fighter:
    def __init__(self,key):
        self.key=key
        self.left,self.right,self.low,self.high,self.nose,self.tail=BOUNDS[key]
        body=SPECS.split('"'+key+'": {',1)[1].split('}',1)[0]
        self.serial=re.search(r'"label"\s*:\s*"([\w-]+)',body)[1]
        def triplets(name):
            field=re.search(r'"'+name+r'"\s*:\s*(\[[^\]]+\]|\w+\([^)]+\))',body)[1]
            return [Vector(tuple(map(float,s.split(",")))) for s in re.findall(r'\(([^)]+)\)',field)]
        self.guns=[triplets(key) for key in ("muzzles_a","muzzles_b")]
        self.gun_types=re.findall(r'"default_primary2?"\s*:\s*"(\w+)"',body)
        self.jets=triplets("thrusters")
        self.eye=triplets("eye")[0]
        self.paint=slot(key+"_hull",rgb(triplets("paint")[0]),.276,.391)
        self.plasma=slot(key+"_engine",rgb(triplets("glow")[0]),.194,.264,3.31)
        LIT.add(self.plasma)
        self.accent={"hammer":SCARLET,"specter":SLATE,"raptor":YELLOW}.get(key,PORCELAIN)
        self.rng=random.Random(8261+list(BOUNDS).index(key))
        self.verts=[]
        self.ids={}
        self.polys=[]
        self.mats=[]
        self.smooth=[]
        self.tones=[]
        self.hardpoints=[]
        self.nozzles=[]

    def span(self,k):
        return self.right if k>0 else -self.left

    def index(self,v):
        key=tuple(v)
        if key not in self.ids:
            self.ids[key]=len(self.verts)
            self.verts.append(Vector(v))
        return self.ids[key]

    def emit(self,pts,out,m,shaded=False,g=1):
        ids=list(dict.fromkeys(self.index(v) for v in pts))
        if len(ids)<3:
            return
        a=self.verts[ids[0]]
        n=Vector()
        for i in range(2,len(ids)):
            n+=(self.verts[ids[i-1]]-a).cross(self.verts[ids[i]]-a)
        if n.length_squared<1e-19:
            return
        if n.dot(out)<0:
            ids.reverse()
        self.polys.append(tuple(ids))
        self.mats.append(m)
        self.smooth.append(shaded)
        self.tones.append(g)

    def mesh(self,tree):
        me=bpy.data.meshes.new("CombatMk2"+self.key.title())
        me.from_pydata([blender(v) for v in self.verts],[],self.polys)
        assert not me.validate(verbose=True),self.key
        me.update()
        for m in dict.fromkeys(self.mats):
            me.materials.append(m)
        slots={m:i for i,m in enumerate(me.materials)}
        tint=me.color_attributes.new(name="Patina",type="BYTE_COLOR",domain="CORNER")
        me.color_attributes.active_color_index=0
        uv=me.uv_layers.new(name="Metal")
        ao={}
        for p,m,tone,shaded in zip(me.polygons,self.mats,self.tones,self.smooth):
            p.material_index=slots[m]
            p.use_smooth=shaded
            n=game(p.normal)
            axis=max(range(3),key=lambda j:abs(n[j]))
            occlude=m not in LIT and not args.check_only
            if occlude:
                centre=game(p.center)
                t=n.orthogonal().normalized()
                b=n.cross(t)
                samples=[(n+v*1.234).normalized() for v in (t,-t,b,-b)]
                angle=tuple(round(q*6) for q in n)
            for i in p.loop_indices:
                idx=me.loops[i].vertex_index
                v=self.verts[idx]
                uv.data[i].uv=v[(axis+1)%3],v[(axis+2)%3]
                gain=tone
                if occlude:
                    key=(idx,angle)
                    if key not in ao:
                        src=v.lerp(centre,.026)+n*.002
                        total=0.
                        for ray in samples:
                            d=tree.ray_cast(src,ray,.187)[3]
                            if d is not None:
                                total+=1-sqrt(d/.187)
                        ao[key]=1-.177*total
                    gain*=ao[key]
                tint.data[i].color=(gain,gain,gain,1.)
        self.obj=bpy.data.objects.new(me.name,me)
        sc.collection.objects.link(self.obj)


class Plane:
    def __init__(self,p,u=X,v=Y,n=Z):
        self.p,self.u,self.v,self.n=map(Vector,(p,u,v,n))

    def __call__(self,x,y,d=0):
        return self.p+self.u*x+self.v*y+self.n*d

    def cut(self,x=0,y=0,d=0):
        return Plane(self(x,y,d),self.u,self.v,self.n)


def bevel(pts,w):
    if not w:
        return pts
    p=list(map(Vector,pts))
    winding=1 if sum(q.x*r.y-q.y*r.x for q,r in zip(p,p[1:]+p[:1]))>0 else -1
    result=[]
    for i,pt in enumerate(p):
        a=(pt-p[i-1]).normalized()
        b=(p[(i+1)%len(p)]-pt).normalized()
        normal=Vector((-a.y-b.y,a.x+b.x))
        result.append(tuple(pt+normal*(winding*w/max(.14,1+a.dot(b)))))
    return result


def plate(s,pts,d,t,m,b=0,edge=None,closed=False):
    lip=[s(x,y,d-b) for x,y in pts]
    base=[s(x,y,d-t) for x,y in pts]
    cap=[s(x,y,d) for x,y in bevel(pts,b)]
    wind=1 if sum((lip[i-1]-lip[0]).cross(lip[i]-lip[0]).dot(s.n) for i in range(2,len(lip)))>0 else -1
    craft.emit(cap,s.n,m)
    if closed:
        craft.emit(base,-s.n,edge or m)
    for i,p in enumerate(lip):
        outward=(p-lip[i-1]).cross(s.n).normalized()*wind
        if t>b:
            craft.emit([p,lip[i-1],base[i-1],base[i]],outward,edge or m,g=.851)
        if b:
            craft.emit([p,lip[i-1],cap[i-1],cap[i]],s.n+outward,m)


def box(s,x,y,d,w,h,t,m,corner=0,b=0,edge=None,closed=False):
    a=w*.5
    c=h*.5
    cut=min(corner,a*.786,c*.786)
    shape=[(-a,-c),(a,-c),(a,c),(-a,c)]
    if cut:
        shape=[(-a+cut,-c),(a-cut,-c),(a,-c+cut),(a,c-cut),
               (a-cut,c),(-a+cut,c),(-a,c-cut),(-a,-c+cut)]
    plate(s,[(x+i,y+j) for i,j in shape],d,t,m,b,edge,closed)


def line(s,p,q,d,w,m):
    p,q=map(Vector,(p,q))
    a=(q-p).normalized()
    v=Vector((-a.y,a.x))*(w*.5)
    craft.emit([s(x,y,d) for x,y in (p+v,q+v,q-v,p-v)],s.n,m)


def pt(s,r,t,d):
    return s(r*cos(t),r*sin(t),d)


def disc(s,r,d,m,n=16):
    craft.emit([pt(s,r,i*tau/n,d) for i in range(n)],s.n,m)


def ring(s,r,d,w,m,n=24,t0=0,t1=tau):
    for i in range(n):
        a,b=[t0+(t1-t0)*j/n for j in (i,i+1)]
        craft.emit([pt(s,rad,t,d) for rad,t in [(r,a),(r,b),(r-w,b),(r-w,a)]],s.n,m)


def turn(s,profile,m,n=20,t0=0,t1=tau,closed=False,flat=False):
    """Radial profile traverses outside, lip, then bore. Use an arbitrary axis."""
    loops=[[pt(s,r,t0+(t1-t0)*(i%n if t1-t0==tau else i)/n,d)
            for i in range(n+1)] for r,d in profile]
    for j,(a,b) in enumerate(zip(loops,loops[1:])):
        r,z=profile[j]
        dr,dz=profile[j+1][0]-r,profile[j+1][1]-z
        for i in range(n):
            angle=t0+(t1-t0)*(i+.5)/n
            out=(pt(s,1,angle,0)-s.p).normalized()*dz-s.n*dr
            craft.emit([a[i],a[i+1],b[i+1],b[i]],out,m[j] if isinstance(m,list) else m,
                       not flat and abs(dz)>.0001)
    if closed:
        if t1-t0==tau:
            for i in (0,-1):
                craft.emit(loops[i][:-1],s.n*(1 if i else -1),m[i] if isinstance(m,list) else m)
        else:
            for i,j in ((0,1),(-1,-2)):
                craft.emit([a[i] for a in loops],loops[0][i]-loops[0][j],IRON)


def strut(a,b,r,m,n=8,r2=None):
    a,b=map(Vector,(a,b))
    axis=(b-a).normalized()
    u=axis.orthogonal().normalized()
    turn(Plane(a,u,axis.cross(u),axis),[(r,0),(r2 or r,(b-a).length)],m,n,closed=True)


def rivet(s,x,y,d,r=.017):
    q=s.cut(x,y)
    disc(q,r,d,RUBBER,7)
    disc(q,r*.57,d+.0016,STEEL,6)


def radiator(s,x,y,d,w,h,count=7):
    box(s,x,y,d,w,h,.043,IRON,.071,.011)
    box(s,x,y,d+.003,w-.046,h-.046,.011,RUBBER,.053)
    for i in range(count):
        q=y+(i-(count-1)*.5)*(h-.122)/count
        lip=h/count*.165
        craft.emit([s(x+w*a,q+lip*b,d+.004+c) for a,b,c in
                    [(-.44,-1,0),(.44,-1,0),(.44,1,.022),(-.44,1,.022)]],s.n,ASH)
        craft.emit([s(x+w*a,q+lip,d+c) for a,c in [(-.44,.001),(.44,.001),(.44,.026),(-.44,.026)]],
                   s.v,IRON)


FONT={
    "J":"24 44 41 30 10 01", "K":"04 00|44 02 40", "Q":"14 34 43 41 30 10 01 03 14|21 40",
    "6":"44 14 03 01 10 30 41 32 02", "8":"12 32 43 34 14 03 12 01 10 30 41 32", "Z":"04 44 00 40",
    "0":"14 34 43 41 30 10 01 03 14|03 41","1":"03 24 20|10 30",
    "2":"03 14 34 43 32 12 01 00 40","3":"04 34 43 32 12|32 41 30 00",
    "4":"30 34 01 41","5":"44 04 02 32 41 30 00","7":"04 44 12 10",
    "9":"00 30 41 43 34 14 03 12 42","-":"02 42",
    "A":"00 03 14 34 43 40|02 42","B":"00 04 34 43 32 02|32 41 30 00","C":"44 14 03 01 10 40","D":"00 04 34 43 41 30 00",
    "E":"44 04 00 40|02 32","F":"44 04 00|02 32","G":"44 14 03 01 10 40 42 22",
    "H":"00 04|44 40|02 42","I":"04 44|24 20|00 40","L":"04 00 40","M":"00 04 22 44 40",
    "N":"00 04 40 44","O":"14 34 43 41 30 10 01 03 14","P":"00 04 34 43 32 02",
    "R":"00 04 34 43 32 02|22 40","S":"44 14 03 12 32 41 30 00","T":"04 44|24 20",
    "U":"04 01 10 30 41 44","V":"04 02 20 42 44","W":"04 00 22 40 44",
    "X":"00 44|04 40","Y":"04 22 44|22 20"," ":""
}


class PrintSurface:
    """Map stencil coordinates to a curved airfoil or an inclined fin.
    Project in metres or in a normalized patch, keeping a single winding."""
    def __init__(self,map_point,normal):
        self.map_point,self.n=map_point,normal

    def __call__(self,x,y,d=.0):
        return self.map_point(x,y,d)

    def cut(self,x=0.,y=0.,d=0.):
        return PrintSurface(lambda a,b,c:self(a+x,b+y,c+d),self.n)


def glyphs(p,text,h,m,weight=.124):
    for i,c in enumerate(text):
        for part in FONT[c].split("|"):
            points=[Vector((h*((int(q[0])-2)*.164+(i-(len(text)-1)*.5)*.903),
                            h*.25*(int(q[1])-2))) for q in part.split()]
            for a,b in zip(points,points[1:]):
                ext=(b-a).normalized()*.04*h
                line(p,a-ext,b+ext,0,h*weight,m)


def stencil(s,text,x,y,d,h,m):
    # Text faces the reader on both sides. Match topside and belly markings.
    v=-s.v if s.v.z>.83 else s.v
    u=-s.u if s.u.cross(v).dot(s.n)<0 else s.u
    p=Plane(s(x,y,d),u,v,s.n)
    glyphs(p,text,h,m)


def insignia(s,x,y,d,h,m):
    p=s.cut(x,y,d)
    for j in SIDES:
        craft.emit([p(a*h*j,b*h) for a,b in
                    [(.024,.557),(.501,-.341),(.182,-.22),(.053,.169)]],s.n,m)
    craft.emit([p(a*h,b*h) for a,b in [(0,.154),(.073,-.123),(0,-.478),(-.073,-.123)]],s.n,m)


def chips(s,a,b,d,count,scale=.014):
    a,b=Vector(a),Vector(b)
    t=(b-a).normalized()
    n=Vector((-t.y,t.x))
    rng=craft.rng
    for _ in range(count):
        q=a.lerp(b,rng.random())+n*scale*rng.uniform(-1,1)
        stride=t*scale*rng.uniform(.31,2.4)
        width=n*scale*rng.uniform(.066,.341)
        craft.emit([s(x,y,d) for x,y in (q+stride,q-stride,q+width)],s.n,STEEL,g=rng.uniform(.51,.89))


def sample(table,t):
    for a,b in zip(table,table[1:]):
        if t<=b[0]+1e-6:
            u=max(0,min(1,(t-a[0])/(b[0]-a[0])))
            return tuple(l+(r-l)*u for l,r in zip(a[1:],b[1:]))
    return table[-1][1:]


def parts(a,b,cuts):
    keys=[a]+[q for q in cuts if a<q<b]+[b]
    return zip(keys,keys[1:])


def inlay(s,u0,u1,v0,v1,d,m,uc=(),vc=(),depth=0,edge=IRON,smooth=False):
    """Conformal panels on a sampled loft. Depth returns toward the interior."""
    for l,r in parts(u0,u1,uc):
        for a,b in parts(v0,v1,vc):
            pts=((l,a),(r,a),(r,b),(l,b))
            outer=[s(x,y,d) for x,y in pts]
            u,v=(l+r)*.5,(a+b)*.5
            out=s(u,v,1)-s(u,v)
            craft.emit(outer,out,m,smooth)
            if depth:
                centre=sum(outer,Vector())*.25
                for i,border in enumerate((a==v0,r==u1,b==v1,l==u0)):
                    if border:
                        j=(i+1)%4
                        p,q=outer[i],outer[j]
                        low=[s(*pts[h],d-depth) for h in (i,j)]
                        craft.emit([p,q,low[1],low[0]],(p+q)*.5-centre,edge,g=.79)


def gradients(table):
    """Shape-preserving cubic sections for the width and upper/lower lines.
    Horizontal extrema stay at the original design stations."""
    derivatives = []
    for i,point in enumerate(table):
        start,stop = table[max(0,i-1)],table[min(len(table)-1,i+1)]
        row = []
        for j in range(1,len(point)):
            if not i or i==len(table)-1:
                slope=(stop[j]-start[j])/(stop[0]-start[0])
            else:
                a=(point[j]-start[j])/(point[0]-start[0])
                b=(stop[j]-point[j])/(stop[0]-point[0])
                slope=0. if a*b<=0 else 2.*a*b/(a+b)
            row.append(slope)
        derivatives.append(row)
    @lru_cache(maxsize=4096)
    def at(x):
        for i,(l,r) in enumerate(zip(table,table[1:])):
            if x>r[0] and i<len(table)-2:
                continue
            delta=r[0]-l[0]
            t=min(1.,max(.0,(x-l[0])/delta))
            h=t*t*(3.-2.*t)
            return tuple(l[j]+h*(r[j]-l[j])+delta*t*(1.-t)*
                         ((1.-t)*derivatives[i][j-1]-t*derivatives[i+1][j-1])
                         for j in range(1,len(l)))
    return at


def tangent(s,q,a,d=0.):
    """Orthonormal contact frame on a curved cladding panel."""
    anchor=s(q,a,d)
    u=(s(q+.001,a,d)-s(q-.001,a,d)).normalized()
    v=(s(q,a+.001,d)-s(q,a-.001,d)).normalized()
    normal=u.cross(v).normalized()
    if normal.dot(s(q,a,d+1.)-anchor)<0:
        normal=-normal
    v=normal.cross(u).normalized()
    if v.y<0:
        u,v=-u,-v
    return Plane(anchor,u,v,normal)


def shell_surfaces(k):
    f=craft
    form=gradients(f.skin)
    fair=gradients(f.section)
    def at(q,t,d=0.):
        w,lo,hi=sample(f.skin,q) if f.stealth else form(q)
        x,y=sample(f.section,t) if f.stealth else fair(t)
        pos=Vector((k*x*w,(hi+lo)*.5+y*(hi-lo)*.5,q))
        if d:
            n=Vector((k*x*(hi-lo)*.5,y*w,0)).normalized()
            pos+=n*d
        return pos
    return at


def monocoque(table,accent,*,stealth=False,slab=False):
    """Continuous tensioned skin over shaped, role-specific pressure frames."""
    f=craft
    assert table[0][0]==f.nose
    f.body=table
    f.stealth=stealth
    f.slab=slab
    f.skin=list(table)
    blunt=f.key in ("hammer","paladin")
    lead=.141 if blunt else min(.323,table[0][1]*3.29)
    f.skin[0]=(f.nose+lead,*table[0][1:])
    # Chined ventral panels and a slimmer upper spine. The two heavy
    # structures use additional wall depth to carry gun and decoy loads.
    if stealth:
        f.section=[(0,.0,-1.),(1,.633,-.977),(2,.831,-.75),(3,.972,-.321),
                   (4,1.,-.019),(5,.981,.316),(6,.791,.753),
                   (7,.614,.914),(8,.277,.992),(9,.0,1.)]
    elif slab:
        f.section=[(0,.0,-1.),(1,.617,-.986),(2,.837,-.829),(3,.951,-.531),
                   (3.68,.993,-.263),(4,1.,-.033),(5,.982,.375),
                   (6,.91,.721),(7,.734,.919),(8,.461,.986),(9,.0,1.)]
    else:
        f.section=[(0,.0,-1.),(1,.471,-.956),(2,.737,-.731),(3,.918,-.416),
                   (3.71,.989,-.182),(4,1.,-.019),(4.5,.987,.206),
                   (5,.943,.382),(6,.792,.68),(7,.634,.854),
                   (8,.34,.971),(9,.0,1.)]
    cuts=[q[0] for q in f.skin]
    contour=[q[0] for q in f.section]
    if not stealth:
        stations=[v for a,b in zip(cuts,cuts[1:]) for v in (a,.663*a+.337*b,.337*a+.663*b)]
        stations.append(cuts[-1])
        sides=sorted(contour+[1.5,2.5,5.5,6.5,7.5,8.5])
    else:
        stations=cuts
        sides=contour
    f.stations,f.sides=stations,sides
    for k in SIDES:
        body=shell_surfaces(k)
        for z,normal in ((cuts[0],-Z),(cuts[-1],Z)):
            f.emit([body(z,t) for t in sides],normal,IRON)
        def clad(a,b,u,v,d,m,t=.018,smooth=not stealth,edge=IRON):
            if b-a>.001:
                inlay(body,a,b,u,v,d,m,stations,sides,t,edge,smooth)
        clad(cuts[0],cuts[-1],0,9,.0,RUBBER,.0)
        for i,(a,b) in enumerate(zip(cuts,cuts[1:])):
            l,r=a+.008,b-.008
            bow=b<=f.eye.z
            first=i==0
            skirt=DARK if stealth else (SLATE if i%3==2 else IRON)
            neck=accent if bow and not stealth else SLATE
            # An ablative keel, replaceable rim panels and continuous
            # longitudinal speed stripe. The blunt scout nose gets a darker
            # thermal break around its optical cartridge.
            clad(l,r,.024,1.086,.014,IRON if first else DARK)
            clad(l,r,1.146,2.009,.019,skirt)
            clad(l,r,2.068,3.126,.013,SLATE if bow else DARK)
            clad(l,r,3.182,3.889,.021,IRON if first else f.paint)
            clad(l,r,3.946,4.724,.013,DARK)
            clad(l,r,4.778,5.722,.022,SLATE if first else f.paint)
            clad(l,r,5.773,6.861,.021,f.paint if bow and not first else neck)
            clad(l,r,6.917,7.883,.018,neck if not first else SLATE)
            clad(l,r,7.941,8.971,.023,SLATE if first or bow else f.paint)
            if i>=1:
                clad(l+.021,r-.021,3.254,3.361,.027,SLATE if stealth else accent,.011)
                clad(l+.021,r-.021,4.127,4.192,.02,STEEL if not stealth else IRON,.01)
            if first:
                for t in (.71,.768):
                    q=.0+a+t*(b-a)
                    clad(q,q+.031,2.183,8.407,.033,STEEL if t>.74 else IRON,.012)
                continue
            if i in (2,4,7) and not stealth:
                # The optic lies inside a recessed service rail, leaving a
                # narrow matte bezel visible from the pursuit camera.
                l0=a+(b-a)*.181
                l1=a+(b-a)*.821
                clad(l0,l1,4.213,4.616,.029,IRON,.016)
                clad(l0+.032,l1-.032,4.239,4.593,.033,RUBBER,.013)
                clad(l0+.106,l1-.114,4.367,4.461,.038,ICE,.006)
                for q in (l0+.071,l1-.073):
                    clad(q-.011,q+.011,4.267,4.551,.037,STEEL,.008)
            if i in (1,3,6,8):
                # Folded metal static vents have actual depth and sloping vanes.
                width=min((r-l)*.488,.848)
                mid=l+(r-l)*(.523 if i!=3 else .376)
                u,v=mid-.5*width,mid+.5*width
                clad(u,v,5.016,5.617,.033,IRON,.017)
                clad(u+.021,v-.021,5.041,5.574,.036,RUBBER,.009)
                for j in range(6):
                    q=u+(.127+.144*j)*width
                    w=min(.043,width*.064)
                    clad(q-w*.3,q+w*.7,5.071,5.546,.047,SLATE,.014)
                    clad(q-w*.3,q,5.098,5.531,.052,STEEL,.008)
            if not stealth and i in (2,3,5,7):
                # Pairs of stamped catches appear at maintenance break lines.
                for j in range(2):
                    q=r-.057-j*.069
                    low=6.131 if j else 6.024
                    clad(q-.018,q+.016,low,6.611,.027,IRON,.014)
                    clad(q-.009,q+.008,low+.126,6.517,.032,STEEL,.012)
        for q in (cuts[2],cuts[4],cuts[-3]):
            for i in (-1,1):
                u=q+.069*i
                clad(u-.026,u+.026,2.269,3.069,.033,STEEL,.022)
        # Turned and sealed radar nose. Its angled sapphire annulus and
        # central lidar lens are fully enclosed within the old clearance box.
        if not blunt:
            z=cuts[0]
            w,lo,hi=f.skin[0][1:]
            def cap(q,t,d=.0):
                origin=Vector((.0,(hi+lo)*.333,f.nose))
                h=sample([(0.,.476),(.19,.686),(.527,.887),(.824,.977),(1.,1.)],q)[0]
                v=body(z,t,d)-origin
                v.x*=h
                v.y*=h
                v.z=.006+q*(lead-.006)
                return v+origin
            for a,b,m in ((0.,.19,STEEL),(.19,.527,IRON),(.527,.824,DARK),(.824,1.,SLATE)):
                inlay(cap,a,b,.0,9.,.007,m,(),sides,.0,IRON,True)
            f.emit([cap(.0,t,.007) for t in sides],-Z,DARK)
    if not blunt:
        _,w,lo,hi=f.skin[0]
        r=min(w,(hi-lo)*.5)
        s=Plane((.0,(hi+lo)*.333,f.nose),X,Y,-Z)
        turn(s,[(.486*r,-.021),(.432*r,-.003),(.357*r,.0),
                (.29*r,.0),(.234*r,-.003)], [SLATE,STEEL,DARK,BRONZE],16)
        disc(s,r*.242,-.0024,SCOPE,16)


def sensor_dome(s,r,*,tint=SCOPE):
    """Forward optical head with a recessed condenser behind a helical baffle."""
    turn(s,[(r*.92,-.42*r),(r,-.22*r),(r,.0),(.923*r,.073*r),
            (.769*r,.073*r),(.633*r,-.026*r),(.568*r,-.079*r)],
         [IRON,SLATE,STEEL,DARK,BRONZE,RUBBER],18)
    turn(s,[(.586*r,-.08*r),(.461*r,-.017*r),(.236*r,.018*r),(.1*r,.024*r)],
         tint,16)
    disc(s,r*.109,.024*r,RUBBER,12)
    ring(s,.451*r,.008*r,.047*r,SLATE,12)
    for i in range(6):
        a=tau*i/6
        q=s.cut(.848*r*cos(a),.848*r*sin(a))
        disc(q,r*.052,.079*r,STEEL,6)


def bow_fairings():
    """Armoured instrument bay faired into the nose. A hinged panel on the
    port side and a live optical sight to starboard flank a ceramic radome."""
    f=craft
    radius,front,back,angular,heavy=f.greenhouse
    narrow=f.key in ("wasp","raptor","specter")
    stealth=f.stealth
    blunt=f.key in ("hammer","paladin")
    stop=f.sight.z-front-.155
    start=f.nose+(.461 if narrow else .726)
    length=stop-start
    if length<.45:
        return
    for k in SIDES:
        side=shell_surfaces(k)
        def panel(q0,q1,u,v,d,m,t=.0):
            inlay(side,q0,q1,u,v,d,m,f.stations,f.sides,t,DARK,not stealth)
        # A visible strip of lower thermal tiles backs the two glazed bay doors.
        for j in range(3):
            a=start+length*(.077+.279*j)
            b=start+length*(.348+.279*j)
            panel(a,b,7.912,8.833,.036,IRON if j!=1 else DARK,.021)
            panel(a+.024,b-.025,8.009,8.706,.043,f.paint if j==1 else SLATE,.014)
            panel(a+.047,b-.053,8.492,8.602,.047,SLATE if j==1 else f.accent,.009)
        # Rising side flange. Segment widths follow the width of the scanned
        # pressure shell and the oval fairing of the pilot capsule.
        a=f.nose+(f.sight.z-f.nose)*(.293 if not blunt else .349)
        b=f.sight.z+back*.769
        run=b-a
        profile=[(.0,.012,.0),(.081,.036,.16),(.222,.059,.462),(.378,.078,.764),
                 (.627,.084,1.),(.78,.069,.943),(.92,.054,.472),(1.,.017,.02)]
        factor={"wasp":.121,"hammer":.09,"raptor":.104,"specter":.071,
                "paladin":.111,"vanguard":.246,"peregrine":.166,"aegis":.194}[f.key]
        def chine(q,t,d=.0):
            u=(q-a)/run
            w,r=sample(profile,u)
            x=sample([(.0,.0),(.121,.499),(.354,.888),(.574,1.),
                      (.827,.792),(1.,.0)],t)[0]
            a0=4.847+.341*sin(u*pi)
            a1=6.602+u*.739
            p=side(q,a0+(a1-a0)*t,w+x*factor*r+d)
            p.y-=.036*r*(1.-t)
            return p
        cuts=sorted({*f.stations,*[a+t*run for t,_,_ in profile]})
        section=[.121,.354,.574,.827]
        def sweep(u,v,l,h,d,m,t=.0):
            inlay(chine,a+u*run,a+v*run,l,h,d,m,cuts,section,t,IRON,not stealth)
        sweep(.0,1.,.0,1.,.0,DARK,.037)
        for i,(l,r) in enumerate(((.021,.213),(.218,.487),(.493,.768),(.773,.994))):
            sweep(l,r,.044,.249,.011,SLATE,.014)
            sweep(l,r,.273,.794,.018,f.paint if i in (0,2) else f.accent,.019)
            sweep(l,r,.826,.947,.013,IRON,.016)
            if i in (1,3):
                sweep(l+.019,r-.024,.623,.668,.021,f.paint,.009)
        if not stealth:
            for j in range(3):
                t=.55+j*.021
                sweep(t,t+.012,.38,.698,.021,IRON,.007)
        # Lift the access panel on a true tangent to the central fuselage.
        q=a+.682*run
        mark=tangent(chine,q,.48,.034)
        w=min(.81,.125*run)
        scale=min(.148,.211*w)
        box(mark,.0,.0,.016,w,scale,.122,IRON,.027,.009,DARK,True)
        box(mark,.0,.0,.019,.923*w,.794*scale,.029,SLATE,.017,.004)
        if k<0:
            stencil(mark,f.serial,.0,.0,.022,min(.092,.481*scale),
                    ASH if stealth else PORCELAIN)
            for x in (-1,1):
                rivet(mark,x*.416*w,.0,.022,.011)
        else:
            warning(mark,-.296*w,.002,.023,.541*scale,ASH if stealth else YELLOW)
            stencil(mark,"EJECT",.083*w,.003,.022,min(.066,.36*scale),PORCELAIN)
            line(mark,(-.119*w,-.24*scale),(.324*w,-.24*scale),.022,.008,SCARLET)
        # Recessed catches on the removable pressure-suit access panel.
        if not stealth:
            for t in (.296,.849):
                s=tangent(chine,a+t*run,.479,.032)
                length=min(.334,.099*run)
                hinge(s,length,.267*length,ink=SLATE)
                if t>.5:
                    line(s,(-.39*length,.123*length),(.374*length,.123*length),
                         .038*length,.019*length,SCARLET)
        if narrow and not stealth:
            # Compact thermal scans inside the leading cheek.
            q=start+.727*length
            mount=tangent(side,q,6.369,.037)
            box(mount,.0,.0,.014,.377,.119,.081,DARK,.036,.014,IRON,True)
            box(mount,.0,.0,.021,.291,.083,.013,STEEL,.021,.004)
            box(mount,.0,.0,.026,.267,.066,.01,RUBBER,.017,.003)
            line(mount,(-.107,.0),(.076,.0),.028,.017,SCOPE)
            line(mount,(.089,.0),(.099,.0),.028,.016,ICE)
    if blunt:
        return
    # Forward conformal sight. The two optical barrels look just over the
    # curvature of the nosecone. Recoil clearance remains underneath.
    skin=shell_surfaces(1)
    q=stop-.097*length
    slope=(skin(q+.02,9.).y-skin(q-.02,9.).y)/.04
    width=min(.547,sample(f.skin,q)[0]*.928)
    if narrow:
        width*=.767
    base=skin(q,9.,.024)
    deck=Plane(base,X,Z+Y*slope,Y)
    h=.231*width
    path=[(-.438*width,-.311*width),(.438*width,-.311*width),
          (.531*width,.176*width),(.271*width,.812*width),
          (-.271*width,.812*width),(-.531*width,.176*width)]
    plate(deck,path,h,.373*width,IRON,.039*width,DARK,True)
    plate(deck,bevel(path,.044*width),h+.011,.047,
          SLATE if stealth else f.paint,.011,IRON)
    for j in range(3):
        q=(.138+.127*j)*width
        line(deck,(-.247*width,q),(.247*width,q),h+.014,width*.049,IRON)
    face=Plane(deck(.0,-.309*width,.096*width),X,Y+Z*.181,-Z+Y*.181)
    box(face,.0,.0,.012,.762*width,.236*width,.052,DARK,.039*width,.006)
    for k in SIDES:
        sensor_dome(face.cut(k*width*.177,.0,.019),width*.093)
    line(face,(.0,-.029*width),(.0,.036*width),.014,width*.037,
         SLATE if stealth else ICE)


def greenhouse(radius,front,back,*,angular=False,heavy=False):
    """Reserve the existing per-hull VISOR datum before fitting the pressure well."""
    f = craft
    x,y,z = f.eye
    floor = max(sample(f.body,z+q)[2] for q in (-.137,.076,.298))
    f.pilot_height = max(y+.052,floor+.322)
    f.sight = Vector((0.,round(f.pilot_height+.016,3),round(z-.11,3)))
    f.greenhouse = radius,front-.11,back+.11,angular,heavy


def relief_cut():
    """Clip the superstructure to a real cockpit opening, including intersecting
    seam and armour fragments. The shared seat can now extend inside the fuselage."""
    f = craft
    p = f.sight
    planes = ((0,1,.436),(0,-1,.436),(2,-1,.784),(2,1,.605),(1,-1,.719))
    batch = list(zip(f.polys,f.mats,f.smooth,f.tones))
    f.polys,f.mats,f.smooth,f.tones = [],[],[],[]
    def sliced(points,axis,k,limit):
        outer,inner = [],[]
        for a,b in zip(points[-1:]+points,points):
            da = (a[axis]-p[axis])*k-limit
            db = (b[axis]-p[axis])*k-limit
            if (da>0)!=(db>0):
                mid = a.lerp(b,da/(da-db))
                mid[axis] = p[axis]+k*limit
                outer.append(mid)
                inner.append(mid)
            (outer if db>0 else inner).append(b)
        return outer,inner
    for polygon,m,smooth,gain in batch:
        points = [f.verts[i] for i in polygon]
        if any(all((v[axis]-p[axis])*k>=limit for v in points) for axis,k,limit in planes):
            f.polys.append(polygon)
            f.mats.append(m)
            f.smooth.append(smooth)
            f.tones.append(gain)
            continue
        normal = sum(((b-points[0]).cross(c-points[0]) for b,c in
                      zip(points[1:],points[2:])),Vector())
        for axis,k,limit in planes:
            outer,points = sliced(points,axis,k,limit)
            if len(outer)>=3:
                f.emit(outer,normal,m,smooth,gain)
            if len(points)<3:
                break


def pressure_well():
    """An inner ceramic tub with a folded rim. All measurements are from
    the shared fighter visor. Fixed dimensions keep switches within reach."""
    f = craft
    p = f.sight
    floor = Plane(p,X,Z,Y)
    box(floor,0.,-.091,-.701,.888,1.414,.027,DARK,.015,.006,IRON,True)
    box(floor,0.,-.089,-.693,.852,1.324,.012,RUBBER,.021,.004)
    for k in SIDES:
        s = Plane(p,X*k,Z,Y)
        wall = Plane(s(.436,0),Z*k,Y,-X*k)
        box(wall,-.091*k,-.537,.012,1.412,.416,.024,IRON,.016,.009,DARK,True)
        box(wall,-.091*k,-.526,.016,1.372,.366,.015,RUBBER,.016,.005)
        # Recessed guide rails on the interior clear the sides of the elbow pockets.
        for j in range(6):
            z=-.638+j*.209
            box(wall,k*z,-.392,.021,.176,.085,.014,SLATE,.014,.003)
            line(wall,(k*z-.063,-.391),(k*z+.062,-.391),.022,.013,IRON)
    for z,k in ((-.787,1),(.61,-1)):
        wall = Plane(p+Z*z,k*X,Y,k*Z)
        box(wall,.0,-.536,.008,.893,.412,.027,RUBBER,.014,.004,IRON,True)
        for j in range(4):
            box(wall,.0,-.61+.069*j,.014,.738,.056,.016,DARK,.01,.003)
    # Continuous arch threshold. The four returns are clear of the seat,
    # including the flight controls and the compact rear ejection cartridge.
    for k in SIDES:
        box(floor,k*.466,-.089,-.269,.095,1.432,.088,IRON,.016,.008,DARK,True)
        box(floor,k*.462,-.089,-.258,.071,1.37,.024,DARK,.013,.003)
        for j in range(8):
            z = -.664+j*.162
            line(floor,(k*.46,z),(k*.46,z+.095),-.255,.019,SLATE)
            if j in (0,3,7):
                rivet(floor,k*.457,z+.03,-.254,.0081)
        for z in (-.639,.466):
            box(floor,k*.468,z,-.237,.082,.182,.036,STEEL,.013,.004)
            box(floor,k*.466,z,-.232,.057,.127,.013,RUBBER,.01,.003)
            line(floor,(k*.461,z-.047),(k*.461,z+.047),-.231,.019,SCARLET)
    for z,k in ((-.822,1),(.65,-1)):
        box(floor,.0,z,-.279,.994,.096,.117,IRON,.026,.008,DARK,True)
        box(floor,.0,z,-.271,.841,.069,.021,DARK,.024,.004)
        for j in range(6):
            x=(j-2.5)*.117
            line(floor,(x-.03,z),(x+.03,z),-.269,.014,SLATE)


def flight_hood():
    """Raked windshield, floating upper hatch and service glazing over the
    pressure well. Profile widths vary with both the station and the house."""
    f = craft
    p = f.sight
    radius,front,back,angular,heavy = f.greenhouse
    stealth = f.key=="specter"
    r = max(.608,radius*1.182)
    crown = {"wasp":.253,"vanguard":.308,"hammer":.329,"raptor":.283,
             "specter":.248,"paladin":.313,"peregrine":.271,"aegis":.304}[f.key]
    bridge = f.key in ("vanguard","peregrine","aegis")
    depth = -.313 if bridge else -.294
    trim = SLATE if stealth else f.accent
    # Superelliptic cross-sections blend a long forward rake into a more vertical
    # canopy side wall. Sill knees carry load into the cheeks of the bow.
    fore = [(-front,.439,.163),(-.918*front,.634,.278),(-.756*front,.841,.509),
            (-.63*front,.91,.68),(-.491*front,.96,.81),(-.33*front,.984,.917),
            (-.16*front,.998,.983),(.0,1.,1.)]
    aft = [(.137*back,1.008,1.),(.254*back,1.01,.973),
           (.362*back,1.,.927),(.492*back,.979,.85),(.6*back,.941,.764),
           (.735*back,.869,.636),(.878*back,.759,.42),(back,.664,.236)]
    stations = fore+aft
    divisions = [v[0] for v in stations]
    def sill(q):
        return depth+.065*q/back if q>0 else depth+.037*q/front
    def shape(q,angle,d=0.):
        w,h = sample(stations,q)
        t = radians(angle)
        a,b = cos(t),sin(t)
        side = 1 if a>=0. else -1
        power = .739 if heavy else .827 if angular else .89
        x = (w*r+d)*side*abs(a)**power
        y = sill(q)+((crown-sill(q))*h+d)*max(0.,b)**power
        return p+Vector((x,y,q))
    angles = ([0.,8.,19.,37.,54.,69.,90.,111.,126.,143.,161.,172.,180.]
              if angular else [7.5*i for i in range(25)])
    def pane(a,b,u,v,d,m,t=.0,edge=IRON):
        inlay(shape,a,b,u,v,d,m,divisions,angles,t,edge,not angular)
    pane(-front,back,.0,180.,.0,GLASS)
    # A narrow thermal lip at the leading edge and upper stiffener over
    # the main instrument arch. The pilot has an uninterrupted sight cone.
    crossbars = [(-front+.072,.143,.0),(-.37,.071,-.194),
                 (.634,.119,.133),(back-.079,.156,.0)]
    for j,(z,width,sweep) in enumerate(crossbars):
        def rail(u,a,d=0.):
            t = abs(cos(radians(a)))
            q = z+sweep*t**1.45+u*width
            return shape(q,a,d)
        def band(a,b,d,m,thick=.0):
            inlay(rail,a,b,.0,180.,d,m,(),angles,thick,RUBBER,not angular)
        band(-.5,.5,.006,RUBBER,.017)
        band(-.404,.404,.027,SLATE if j in (0,3) else IRON,.029)
        band(-.341,.341,.036,f.paint if j in (0,3) else DARK,.021)
        band(-.31,-.223,.038,IRON if stealth else STEEL,.004)
        band(.194,.313,.039,STEEL if j==2 else SLATE,.006)
        for k in SIDES:
            for a in ((21,44,74) if j in (1,2) else (26,68)):
                angle = a if k>0 else 180-a
                pin = rail(.0,angle,.036)
                n = (rail(.0,angle,.14)-pin).normalized()
                strut(pin-n*.006,pin+n*.004,min(.011,width*.133),STEEL,7)
                strut(pin+n*.003,pin+n*.005,min(.006,width*.069),RUBBER,6)
    for z,out in ((-front,-Z),(back,Z)):
        f.emit([shape(z,a) for a in angles],out,IRON)
    # Shallow opaque ramps mask the avionics bay in front of the dash and
    # the parachute tunnel behind the headrest. The upper glass stays visible.
    def cover(a,b,base_y):
        cuts = sorted({a,b,*[v for v in divisions if a<v<b]})
        for q,u in zip(cuts,cuts[1:]):
            w1,w2 = sample(stations,q)[0],sample(stations,u)[0]
            y1,y2 = sill(q)+base_y,sill(u)+base_y
            f.emit([p+Vector((r*w*k,y,z)) for k,y,z,w in
                    ((-1,y1,q,w1),(1,y1,q,w1),(1,y2,u,w2),(-1,y2,u,w2))],Y,DARK)
            for k in SIDES:
                v1,v2 = p+Vector((r*w1*k,y1,q)),p+Vector((r*w2*k,y2,u))
                f.emit([v1,v2,v2-Y*.174,v1-Y*.174],k*X,IRON)
    cover(-front,-.775,.021)
    cover(.599,back,.026)
    # Backplane on the rear deck. A pair of hinge pistons meets the hatch.
    local = Plane(p,X,Z,Y)
    room = back-.78
    box(local,0.,.733+.424*room,-.207,.706,.874*room,.216,DARK,.103,.023,IRON,True)
    box(local,0.,.723+.416*room,-.199,.566,.747*room,.028,SLATE,.072,.012)
    radiator(local,0.,.712+.431*room,-.188,.493,.654*room,7)
    for k in SIDES:
        side = Plane(p,k*X,Z,Y)
        strut(side(.237,.672,-.228),side(.317,back*.913,-.188),.036,RUBBER,10)
        strut(side(.259,.766,-.217),side(.295,back*.776,-.197),.038,STEEL,10)
    l = front-.919
    if l>.22:
        box(local,.0,-.856-l*.43,-.267,.522,.781*l,.136,RUBBER,.071,.019,IRON,True)
        box(local,.0,-.862-l*.43,-.263,.421,.737*l,.023,SLATE,.046,.006)
        for j in range(5):
            q=-.863-l*(.167+j*.131)
            line(local,(-.165,q),(.165,q),-.261,.027,IRON)
    # The rail is flanged in three nested layers. Dark silicone separates
    # glass from the structural frame and permits thermal expansion.
    for k in SIDES:
        def edge(a,b,u,v,d,m,t=.0,edge=IRON):
            if k<0:
                u,v=180.-v,180.-u
            pane(a,b,u,v,d,m,t,edge)
        edge(-front,back,.0,9.3,.019,RUBBER,.043,DARK)
        edge(-front,back,.0,7.8,.046,IRON,.041,DARK)
        edge(-front+.021,back-.032,1.2,6.,.058,f.paint,.029)
        edge(-front+.031,back-.041,6.1,7.4,.051,STEEL,.013)
        edge(-front+.061,back-.082,1.16,2.4,.064,DARK,.009)
        # Side window returns and a reinforced header on heavy assault craft.
        edge(.651,back-.151,8.7,12.,.022,SLATE,.031)
        if heavy:
            edge(-.787,.721,11.3,14.4,.031,DARK,.041)
            edge(-.749,.677,12.3,13.3,.038,STEEL,.011)
        for j in range(7):
            a = -.816+.25*j
            if a<back:
                edge(a,a+.065,2.6,4.7,.065,SLATE if j%3 else trim,.011)
        # Sill wings taper fore and aft into the outer skin. Their inner
        # edge terminates outside the combat pilot's shoulder envelope.
        def flank(q,t,d=0.):
            w = sample(stations,q)[0]*r
            skin_w,_,skin_h = sample(f.body,p.z+q)
            outboard = max(w+.084,min(w+.249,skin_w*.899))
            h = skin_h-p.y-.021
            frac = max(0.,1.-abs(q/(back if q>0 else front))**3)
            outboard = w+.061+(outboard-w-.061)*frac
            lx = min(.43,w*.89) if q<-.79 or q>.61 else .421
            profile = [(0.,lx,sill(q)+.004),(.228,w-.003,sill(q)+.021),
                       (.314,w+.041,sill(q)+.013),(.501,w+.074,sill(q)-.016),
                       (.779,(w+.081)*.33+outboard*.67,.51*sill(q)+.49*h-.026),
                       (1.,outboard,min(sill(q)-.076,h-.071))]
            x,y = sample(profile,t)
            return p+Vector((k*(x+d*.363),y+d,q))
        rimcuts = sorted(divisions+[-.79,.61])
        edges = [.228,.314,.501,.779]
        def rail(a,b,u,v,d,m,t=.0):
            inlay(flank,a,b,u,v,d,m,rimcuts,edges,t,DARK)
        rail(-front,back,.0,1.,.0,IRON,.077)
        for a,b in zip(rimcuts,rimcuts[1:]):
            if b-a<.053:
                continue
            rail(a+.009,b-.009,.357,.948,.016,f.paint if a<.55 else SLATE,.021)
            rail(a+.014,b-.014,.481,.543,.02,trim,.005)
        # Positive grip ejection catches. Angular panels on the aft shoulder.
        for j,q in enumerate((-.492,.446)):
            pos = flank(q,.537,.022)
            latch = Plane(pos,Z*k,Y*.729-X*(k*.686),X*(k*.729)+Y*.686)
            box(latch,.0,.0,.034,.243,.11,.061,DARK,.027,.009,IRON,True)
            box(latch,.0,.0,.041,.203,.074,.013,STEEL,.018,.004)
            box(latch,.0,.0,.046,.151,.049,.011,RUBBER,.012,.003)
            line(latch,(-.054,0),(.054,0),.048,.019,SCARLET if not j else YELLOW)
            for b in (-1,1):
                rivet(latch,b*.087,.0,.042,.009)
        # Twin dry-nitrogen lines reside under the sill at each side.
        for i in (0,1):
            x = k*(.463+.022*i)
            strut(p+Vector((x,-.334,-.811)),p+Vector((x,-.323,.594)),
                  .009 if i else .012,STEEL if i else RUBBER,7)


def access_lock(s,r,*,ring_m=STEEL,service=False):
    """Flush quarter-turn lock with a counterbore and an index mark."""
    n=14 if service else 9
    turn(s,[(r*.985,-.012),(r,.003),(r*.877,.011),(r*.666,.011),
            (r*.593,.007)], [IRON,ring_m,ring_m,RUBBER],n)
    disc(s,r*.639,.007,RUBBER,n)
    disc(s,r*.488,.009,SLATE,n)
    line(s,(-.27*r,-.214*r),(.27*r,.214*r),.011,.141*r,STEEL)
    if service:
        ring(s,r*.861,.0115,.102*r,SCARLET,4,.37,1.411)
        for t in (0.,2.094,4.188):
            q=s.cut(r*.754*cos(t),r*.754*sin(t))
            disc(q,r*.091,.012,RUBBER,7)


def warning(s,x,y,d,w,paint=YELLOW):
    v=[(x-.48*w,y-.39*w),(x+.48*w,y-.39*w),(x,y+.421*w)]
    for i in range(3):
        line(s,v[i],v[i-1],d,.079*w,paint)
    line(s,(x,y-.071*w),(x,y+.161*w),d,.087*w,paint)
    line(s,(x,y-.201*w),(x,y-.139*w),d,.09*w,paint)


def wing(k,stations,*,skin=None,edge=None,lite=False,stealth=False,marker=True):
    """Lofted aerofoil with a rolled slat, titanium torsion box, articulated
    elevon, actuator fairings, recessed inspection ports and navigation lenses."""
    f=craft
    base=skin or f.paint
    trim=edge or f.accent
    if not lite:
        stations=[*stations[:-1],(stations[-1][0]-.002,*stations[-1][1:])]
    stops=[row[0] for row in stations]
    first,last=stops[0],stops[-1]
    span=last-first
    mids=[(0.,.069),(.011,.331),(.036,.556),(.081,.749),(.149,.91),
          (.256,.991),(.333,1.),(.489,.992),(.584,.926),(.704,.799),
          (.756,.717),(.873,.534),(.946,.298),(.981,.137),(1.,.061)]
    if stealth:
        mids=[(.0,.049),(.076,.575),(.197,.945),(.349,1.),
              (.658,.837),(.778,.619),(.963,.137),(1.,.039)]
    vs=[v[0] for v in mids]
    def side(j):
        def surface(x,t,d=0.):
            a,b,y,r=sample(stations,x)
            # Cambered main spar. The final quarter chord is a separate control
            # surface gently washed out at its tip, visible from the pursuit view.
            camber=.142*r*sin(pi*t)
            if t>.741 and not lite:
                amount={"wasp":.022,"peregrine":-.023,"specter":.0,"hammer":.021,
                        "raptor":.013,"paladin":.018,"aegis":.016}.get(f.key,.023)
                camber+=(x-first)/span*amount*(t-.741)*4.
            return Vector((x*k,y+camber+j*(r*sample(mids,t)[0]+d),a+(b-a)*t))
        return surface
    top=side(1)
    low=side(-1)
    # A true slot separates each elevon from the stationary pressure skin.
    zones=((.0,.719),(.738,1.)) if not lite else ((.0,1.),)
    for s in (top,low):
        def panel(a,b,u,v,d,m,t=.018,smooth=False,edge=DARK):
            if b-a>.001:
                inlay(s,a,b,u,v,d,m,stops,vs,t,edge,smooth)
        for a,b in zones:
            panel(first,last,a,b,.0,RUBBER,.0,not stealth)
        for i,(l,r) in enumerate(zip(stops,stops[1:])):
            segment = r-l
            a,b=l+.011,r-.011
            # Close joins over the rounded leading spar. Narrow exposed
            # titanium remains along the highest wear band.
            panel(a,b,.001,.076,.008,IRON if stealth else SLATE,.011,not stealth)
            panel(a,b,.022,.031,.011,SLATE if stealth else STEEL,.006)
            panel(a,b,.082,.182,.014,trim,.019,not stealth)
            panel(a,b,.188,.201,.011,IRON,.016)
            panel(a,b,.209,.548,.016,base,.021,not stealth)
            panel(a,b,.556,.654,.013,base if i%2 else (DARK if stealth else ASH))
            panel(a,b,.666,.706,.009,SLATE,.012)
            panel(a,b,.744,.785,.012,IRON,.014)
            panel(a,b,.792,.945,.014,SLATE if i%2 else DARK,.018,not stealth)
            panel(a,b,.953,.994,.009,IRON,.012)
            if lite:
                panel(a,b,.707,.739,.011,IRON,.013)
                panel(a+.071,b-.071,.828,.86,.021,trim,.011)
                continue
            if s==low:
                panel(a+.074,b-.074,.406,.541,.026,SLATE,.014,True)
                for j in range(4):
                    x=l+(.212+.17*j)*segment
                    panel(x-.013,x+.013,.431,.514,.033,IRON,.009)
            # Split bands taper with the span. Flat orange overspray on a dark
            # flap is deliberately quieter than the bright primary leading edge.
            for j in range(3 if not stealth else 1):
                u=.818+j*.043
                panel(a+.056,b-.064,u,u+.012,.018,trim if j==0 else IRON,.006)
            # Return the trailing edge behind each actual hinge knuckle.
            for j in (0,1):
                x=l+segment*(.221 if j==0 else .801)
                w=min(.081,segment*.094)
                panel(x-w,x+w,.588,.715,.036,IRON,.043,True)
                panel(x-w*.641,x+w*.641,.594,.699,.043,base,.031)
                panel(x-w*.933,x+w*.933,.739,.887,.036,IRON,.034)
                panel(x-w*.571,x+w*.571,.761,.855,.043,SLATE,.015)
                panel(x-w*.259,x+w*.259,.626,.655,.047,RUBBER,.007)
                if s==top:
                    xx=[x+w*t for t in (-.68,.68)]
                    v1,v2=[(top(v,.726)+low(v,.726))*.5 for v in xx]
                    radius=.673*sample(stations,x)[3]
                    strut(v1,v2,radius,STEEL,8)
                    strut(v1.lerp(v2,.354),v1.lerp(v2,.703),radius*1.12,IRON,9)
            # Inspection strip. Service ports avoid the large identification
            # fields, and are canted with the top and lower spar.
            for x in (a+.051,b-.051):
                for t in (.266,.527,.683):
                    if x>=last-.09:
                        continue
                    d=.021 if t<.53 else .016
                    q=Plane(s(x,t,d),X,-Z,Y if s==top else -Y)
                    rivet(q,0.,0.,.002,min(.014,segment*.016))
        stripe={"vanguard":.827,"peregrine":.671,"aegis":.656,
                "wasp":.67,"raptor":.662,"paladin":.379,
                "specter":.731}.get(f.key,.512)
        for u,w in ((stripe,.052),(stripe+.069,.013)):
            a=first+u*span
            panel(a,a+w*span,.213,.548,.02,trim,.009)
            panel(a,a+w*span,.562,.637,.018,trim,.009)
        # Wingtip laminate and recessed directional source, shielded on stealth.
        panel(last-.13,last-.032,.218,.647,.028,IRON,.033)
        panel(last-.113,last-.049,.244,.608,.034,RUBBER,.013)
        if not stealth:
            panel(last-.099,last-.061,.277,.448,.038,nav(k),.011)
            panel(last-.099,last-.061,.479,.568,.037,PORCELAIN,.011)
    for a,b in zip(stops,stops[1:]):
        for left,right in zones:
            for t,out in ((left,-Z),(right,Z)):
                f.emit([top(a,t),top(b,t),low(b,t),low(a,t)],out,IRON if t in (0.,1.) else DARK)
    for x,out in ((first,-k*X),(last,k*X)):
        for left,right in zones:
            for t,u in parts(left,right,vs):
                f.emit([top(x,t),top(x,u),low(x,u),low(x,t)],out,SLATE)
    # Sidewall diodes and the protected fairing on the tip of a full wing.
    if not lite:
        a,b,y,thick=sample(stations,last)
        q=Plane((k*last,y,(a+b)*.5),-Z*k,Y,k*X)
        for h in (-.18,.0,.20):
            pos=(b-a)*h
            disc(q.cut(pos,.0),thick*.444,.001,IRON,10)
            disc(q.cut(pos,.0),thick*.339,.002,nav(k) if not stealth and h==0 else SCOPE,9)
        for i in range(3):
            x=last-(.122+i*.161)
            v=(low(x,.988)+top(x,.988))*.5
            out=Vector((.037*k,.012,.16+.049*i))
            strut(v,v+out,.012,IRON,6,.007)
            strut(v+out*.09,v+out*.324,.015,SLATE,6)
    if lite:
        return
    # Registration lives on exposed skin, beyond each type's external stores.
    # The spanwise artwork follows the sweep, camber and taper of the surface.
    x,width={
        "wasp":(2.093,.956),"hammer":(3.887,.791),"raptor":(3.704,.542),
        "specter":(3.185,.843),"paladin":(3.278,.727),"vanguard":(5.81,1.303),
        "peregrine":(5.709,1.076),"aegis":(7.119,.752),
    }[f.key]
    a,b,y,r=sample(stations,x)
    depth=min(.298,width/(b-a)*.96)
    loc=.417 if f.key=="aegis" else .384
    if f.key=="aegis":
        depth=.099
    if marker:
        ink=ASH if stealth else (DARK if base==PORCELAIN or f.key=="wasp" else PORCELAIN)
        mark=PrintSurface(lambda u,v,d:top(x+u*k*width,loc-v*depth,.022+d),Y)
        serial=f.serial.split("-")[1].zfill(2)
        if k>0:
            glyphs(mark.cut(0.,.062),serial,.525,ink,.193)
            line(mark,(-.454,-.337),(.465,-.337),.0,.078,ink)
        else:
            insignia(mark,0.,-.032,.0,.894,ink)
        # Riveted witness strip behind the slat's aft seam.
        front=PrintSurface(lambda u,v,d:top(x+u*k*width,.168-v*.09,.019+d),Y)
        for i in range(5):
            u=(i-2)*.204
            line(front,(u,-.026),(u,.107),0,.017,IRON)
    # Fuel-cell service cluster near the outer spar. The signs follow the
    # local camber, so they remain in contact with swept and anhedral wings.
    a,b=stations[-2:]
    x=a[0]+(b[0]-a[0])*(.892 if f.key=="aegis" else .773)
    lead,tail,y,r=sample(stations,x)
    w=min((tail-lead)*.078,(b[0]-a[0])*.073,.148)
    slope=((b[3]+b[4])-(a[3]+a[4]))/(b[0]-a[0])
    s=Plane(top(x,.413,.023),X+Y*slope*k,-Z,Y)
    access_lock(s,w,ring_m=SLATE if stealth else STEEL,service=True)
    warning(s,-k*w*1.59,.0,.001,w*.706,SLATE if stealth else DARK)
    # A row of protected transfer ports sits just ahead of the elevon slot.
    if f.key!="paladin":
        x=a[0]+(b[0]-a[0])*.502
        lead,tail,y,r=sample(stations,x)
        q=Plane(top(x,.594,.024),X+Y*slope*k,-Z,Y)
        size=min((b[0]-a[0])*.112,(tail-lead)*.042,.16)
        box(q,0,0,.012,2.4*size,1.03*size,.033,IRON,.029,.008)
        for j in SIDES:
            rivet(q,j*.856*size,0,.016,size*.161)
        line(q,(-.474*size,0),(.476*size,0),.014,.199*size,RUBBER)
        line(q,(-.321*size,0),(.223*size,0),.015,.082*size,STEEL)


def fin(k,x,y,z,tip,base,rake,cap,cant,accent=None):
    """Canted roll vane with a swept torque box, relief slot and moving rudder."""
    f=craft
    stealth=f.key=="specter"
    up=Vector((cant*k,tip-y,0)).normalized()
    normal=Vector((k*up.y,-k*up.x,0))
    h=(tip-y-.037*abs(normal.y))/up.y
    p=Vector((x*k,y,z))
    trim=accent or f.accent
    root=min(.178,base*.058)
    # Retain exact fin height at the crest of the aerofoil.
    plan=[(.0,-.108,base+.029,root),(.104,rake*.061,base-.034,root*.857),
          (.28,rake*.263,base+(rake+cap-base)*.286,root*.671),
          (.671,rake*.669,base+(rake+cap-base)*.697,root*.468),
          (.871,rake*.862,rake+cap+.016,.053),
          (.971,rake*.968,rake+cap-.057,.041),
          (1.,rake+.099,rake+cap-.172,.037)]
    chord=[(.0,.13),(.057,.533),(.13,.774),(.297,1.),
           (.599,.931),(.706,.784),(.762,.714),(.917,.417),(1.,.154)]
    ts=[a[0] for a in plan]
    us=[a[0] for a in chord]
    def side(j):
        def at(t,u,d=0.):
            a,b,r=sample(plan,t)
            pos=p+up*(h*t)+Z*(a+(b-a)*u)
            return pos+normal*(j*(r*sample(chord,u)[0]+d))
        return at
    left,right=side(-1),side(1)
    shells=[(.0,.718),(.743,1.)]
    for j in SIDES:
        s=side(j)
        def panel(a,b,u,v,d,m,t=.0):
            inlay(s,a,b,u,v,d,m,ts,us,t,IRON,not stealth)
        for u,v in shells:
            panel(.0,1.,u,v,.0,DARK)
        for a,b in ((.034,.23),(.245,.682),(.696,.909),(.922,.964)):
            panel(a,b,.012,.104,.007,IRON if stealth else STEEL,.012)
            panel(a,b,.117,.218,.011,trim,.014)
            panel(a,b,.229,.689,.011,f.paint,.016)
            panel(a,b,.767,.939,.01,SLATE,.012)
            panel(a,b,.95,.986,.006,IRON,.009)
        # Split speed band and staggered balance tabs.
        for a,b in ((.729,.792),(.822,.847)):
            panel(a,b,.24,.68,.016,trim,.009)
            panel(a,b,.791,.904,.014,trim,.006)
        for t in (.174,.5,.801):
            panel(t-.019,t+.019,.594,.711,.024,IRON,.031)
            panel(t-.014,t+.014,.749,.88,.018,STEEL,.023)
        # A removable contrasting registration field is inset into each rudder.
        # Distort the artwork along the real taper so no triangle buries itself
        # under the rounded edge as the tail sweeps outboard.
        normal_out=normal*j
        ink=ASH if stealth else PORCELAIN
        if j>0:
            panel(.259,.674,.239,.657,.017,DARK if not stealth else f.paint,.009)
            panel(.254,.267,.243,.432,.019,trim,.006)
            mark=PrintSurface(lambda x,y,d:s(.485+y*.352,.441-x*.358*k,.025+d),normal_out)
            insignia(mark,0.,.021,.0,.911,ink)
            line(mark,(-.367,-.472),(.368,-.472),.004,.047,trim)
            for x in (-.457,.464):
                line(mark,(x,.261),(x,.39),.002,.039,STEEL)
            # Structural inspection number on the rolled leading edge.
            q=PrintSurface(lambda x,y,d:s(.134+y*.139,.397-x*.309*k,.017+d),normal_out)
            glyphs(q,f.serial.split("-")[1].zfill(2),.649,ink,.163)
        else:
            q=PrintSurface(lambda x,y,d:s(.459+y*.343,.42+x*.396*k,.019+d),normal_out)
            glyphs(q,f.serial.split("-")[1].zfill(2),.541,
                   DARK if f.key in ("vanguard","wasp") else ink,.201)
            line(q,(-.438,-.359),(.443,-.359),.002,.056,trim)
        for t in (.366,.573,.833):
            a=s(t,.169,.018)
            plane=Plane(a,Z,up,normal_out)
            rivet(plane,0.,0.,0.,min(.021,.013*h))
    for u,v in shells:
        for i,j in parts(u,v,us):
            f.emit([left(1.,i),right(1.,i),right(1.,j),left(1.,j)],up,IRON)
            f.emit([left(.0,i),right(.0,i),right(.0,j),left(.0,j)],-up,DARK)
        for a,b in zip(ts,ts[1:]):
            for x0,direction in ((u,-Z),(v,Z)):
                f.emit([left(a,x0),right(a,x0),right(b,x0),left(b,x0)],direction,IRON)
    for t in (.174,.5,.801):
        points=[(left(i,.732)+right(i,.732))*.5 for i in (t-.029,t+.029)]
        strut(*points,.037,STEEL,8)
    # Torque shaft, clevises, and a visible linear actuator pair at the root.
    a=p+Z*.129
    b=p+Z*(base-.066)
    strut(a,b,.139,DARK,12,.092)
    strut(a.lerp(b,.046),a.lerp(b,.41),.148,SLATE,12,.128)
    for i in range(3):
        q=a.lerp(b,.19+i*.286)
        strut(q,q+Z*.083,.148-.012*i,STEEL,12)
        strut(q+Z*.033,q+Z*.048,.151-.012*i,IRON,12)
    start=p+normal*.105+Z*(base*.767)
    end=right(.275,.781,.019)
    strut(start,end,.031,STEEL,8)
    strut(start,start.lerp(end,.476),.048,IRON,10)
    strut(start.lerp(end,.382),start.lerp(end,.427),.052,DARK,10)
    q=p+up*(h-.078)+Z*(rake+cap*.489)
    strut(q-Z*.162,q+Z*.161,.039,IRON if stealth else nav(k),8)


def hinge(s,length,height,ink=STEEL):
    """Flush double-ended quick-release for a removable equipment module."""
    w=height
    box(s,0,0,.137*w,length,w,.378*w,DARK,.229*w,.081*w,IRON)
    line(s,(-.432*length,0),(.432*length,0),.141*w,.621*w,RUBBER)
    for k in SIDES:
        box(s,k*.296*length,0,.282*w,.206*length,.737*w,.186*w,ink,0.,.07*w,IRON)
        rivet(s,k*.296*length,.0,.299*w,.151*w)
    a=s(-length*.237,0,w*.21)
    b=s(length*.237,0,w*.21)
    strut(a,b,w*.121,STEEL,8)
    strut(a.lerp(b,.25),a.lerp(b,.753),w*.159,IRON,8)
    line(s,(-.072*length,.353*w),(.072*length,.353*w),.164*w,.082*w,ink)


def landing_bays():
    """Conformal gear doors stowed against reinforced ventral frames."""
    f=craft
    # Position the bay lips in the clear between the keel and the wing root.
    centres={"wasp":-.034,"hammer":.139,"raptor":.669,"specter":.139,
             "paladin":2.029,"vanguard":.219,"peregrine":.621,"aegis":.272}
    lengths={"wasp":1.791,"hammer":3.712,"raptor":2.693,"specter":2.333,
             "paladin":3.721,"vanguard":3.604,"peregrine":3.066,"aegis":3.857}
    middle=centres[f.key]
    length=lengths[f.key]
    for k in SIDES:
        body=shell_surfaces(k)
        def panel(a,b,u,v,d,m,t):
            inlay(body,middle+a*length,middle+b*length,u,v,d,m,
                  f.stations,f.sides,t,DARK,True)
        panel(-.521,.509,1.108,2.638,.034,IRON,.046)
        panel(-.503,.494,1.157,2.561,.038,RUBBER,.012)
        for l,r in ((-.496,-.266),(-.257,.316),(.323,.478)):
            panel(l,r,1.196,2.113,.047,SLATE,.014)
            panel(l,r,2.174,2.518,.045,f.paint,.013)
            panel(l+.017,r-.019,1.243,1.371,.053,IRON,.008)
        for i in (-.08,-.021):
            panel(i,i+.027,1.439,1.915,.053,IRON,.009)
        for q in (-.391,.198,.407):
            s=tangent(body,middle+length*q,2.343,.046)
            hinge(s,min(.246,.125*length),min(.103,.051*length),SLATE if f.stealth else STEEL)
        s=tangent(body,middle-.181*length,1.692,.051)
        access_lock(s,min(.076,.03*length),ring_m=SLATE if f.stealth else STEEL,service=True)
        for q in (-.341,.364):
            s=tangent(body,middle+length*q,1.641,.051)
            for x in (-.052,.052):
                rivet(s,x,0.,.003,.018)
        # A hook in the protected recess and a tie-down ring on each side.
        s=tangent(body,middle-.061*length,2.317,.051)
        box(s,0,0,.006,.326,.112,.031,IRON,.027,.009)
        for j in SIDES:
            box(s,j*.103,0,.053,.066,.087,.063,SLATE,.016,.009,STEEL)
        strut(s(-.123,0,.046),s(.123,0,.046),.014,
              STEEL if f.stealth else BRONZE,8)
        line(s,(-.131,-.046),(.134,-.046),.008,.009,SLATE if f.stealth else YELLOW)


def antenna(base,h,chord,rake,drift,*,blade=False,tip=False):
    """Airfoil dielectric fairing and a flexible static whip on one base."""
    f=craft
    p=Vector(base)
    advance=Vector((drift,h,rake))
    across=(X*h-Y*drift).normalized()
    mount=Plane(p,X,Z,Y)
    box(mount,0,.233*chord,.04,.32,chord*1.241,.147,IRON,.084,.024,DARK,True)
    box(mount,0,.217*chord,.067,.224,chord*1.063,.079,SLATE,.052,.016)
    for k in SIDES:
        for j in SIDES:
            rivet(mount,k*.124,chord*(.233+j*.356),.042,.016)
        # The fairing is a swept folded foil, capped by a ceramic radome.
        a=Plane(p,Z,advance,across*k)
        cap=.926 if blade else .581
        points=[(-.182*chord,.0),(-.198*chord,.083),(-.087*chord,cap*.91),
                (-.021*chord,cap),((.184 if blade else .101)*chord,cap),
                (.269*chord,cap*.594),(.66*chord,.0)]
        plate(a,points,.048,.052,SLATE if f.stealth else f.paint,.019,IRON)
        line(a,(.001,.181),(.001,cap*.904),.052,chord*.057,ASH if f.stealth else PORCELAIN)
        line(a,(.117*chord,.132),(.293*chord,.132),.052,.031,IRON)
    if blade:
        a=p+advance*.926
        strut(a-Z*.031,a+Z*(.184*chord),.031,SCOPE,10)
    else:
        a=p+advance*.456
        b=p+advance
        strut(a,b,.021,IRON,8,.009)
        strut(a,a.lerp(b,.396),.031,STEEL,10,.024)
        strut(a.lerp(b,.099),a.lerp(b,.21),.034,RUBBER,10)
        strut(a.lerp(b,.926),b,.016,ICE if tip else SCOPE,8)


def comms():
    """Different receiver plans distinguish each outline from behind."""
    f=craft
    if f.key=="wasp":
        return  # Both tall telemetry poles are structural on the light dart.
    if f.key=="vanguard":
        antenna((0.,.814,5.668),.842,.568,.661,-.123,tip=True)
        antenna((.23,.869,4.994),.446,.393,.301,.086,blade=True)
    elif f.key=="peregrine":
        antenna((0.,.827,5.646),1.142,.603,1.177,.019,tip=True)
    elif f.key=="hammer":
        antenna((-.377,1.901,5.006),.53,.439,.258,-.027,tip=True)
        antenna((.377,1.901,5.003),.406,.439,.227,.027,blade=True)
    elif f.key=="paladin":
        antenna((0.,1.362,5.326),.736,.624,.671,.0,blade=True)
        antenna((-.533,1.47,4.182),.565,.437,.456,-.109)
    else:
        for k in SIDES:
            if f.key=="aegis":
                antenna((k*.433,.921,4.784),.773,.591,.619,k*.204,tip=k<0)
            elif f.key=="raptor":
                antenna((k*.318,.871,3.376),.493,.442,.512,-k*.143,blade=True)
            elif f.key=="specter":
                antenna((k*.356,.634,4.584),.278,.789,.781,k*.407,blade=True)


def muzzle(p,length,r,*,bulky=False,kind="pulse"):
    """Build the barrel and jacket coaxially with the local gameplay muzzle.
    Closed recessed bore depths double as an export verification reference."""
    f=craft
    depth=max(.008,f.nose-p.z)
    pivot=p+Z*depth
    s=Plane(pivot,X,Y,-Z)
    n=20 if bulky else 16
    charge=kind in ("pulse","ion","phase","plasma")
    heavy=kind in ("flak","heavycannon","repeater")
    shell=DARK if f.key=="specter" else f.paint
    # Breech, open induction gap, thermal sleeve, blast ring and blackened bore.
    profile=[(r*1.351,-length),(r*1.416,-length*.941),(r*1.403,-length*.617),
             (r*1.316,-length*.581),(r*1.261,-length*.522),(r*.966,-length*.485),
             (r*.883,-.446*length),(r*.88,-.177*length),
             (r*1.076,-.155*length),(r*1.074,-.036),(r*1.008,-.009),
             (r*.92,-.0012),(r*.682,-.0012),(r*.598,-.119*r),(r*.552,-.516*r),(r*.547,-.173)]
    turn(s,profile,[IRON,SLATE,STEEL,IRON,STEEL,DARK,IRON,STEEL,DARK,STEEL,
                    IRON,SLATE,STEEL,BRONZE if charge else IRON,RUBBER],n)
    disc(s,r*.566,-.171,SCOPE if charge else RUBBER,n)
    ring(s,r*.494,-.17,r*.088,BRONZE if charge else STEEL,n)
    # Fluted fins and a flush, unpainted band on the recoil collar.
    for j in range(5 if charge else 3):
        q=-length*(.439-j*.051)
        turn(s,[(r*.876,q),(r*1.069,q+.061*r),(r*1.069,q+.311*r),(r*.872,q+.401*r)],
             [IRON,BRONZE if charge and j%2==0 else STEEL,DARK],12)
    turn(s,[(1.161*r,-.561*length),(1.344*r,-.544*length),
            (1.344*r,-.519*length),(1.18*r,-.509*length)],
         [DARK,BRONZE if charge else SLATE,IRON],n)
    for j in range(4):
        t=tau*j/4
        # Removable split shells with longitudinal joints at 45 degrees.
        turn(s,[(r*1.378,-.966*length),(r*1.497,-.917*length),
                (r*1.49,-.692*length),(r*1.372,-.641*length)],
             [IRON,shell if j%2==0 else SLATE,IRON],4,t-.696,t+.696,True)
        # Recessed fore vents. Hot metallic insulation is visible through a
        # narrow reveal at each side of the muzzle's shroud.
        k=4 if heavy else 3
        t+=pi/4
        if not charge:
            turn(s,[(r*1.041,-.131*length),(r*1.167,-.121*length),
                    (r*1.167,-.053*length),(r*1.043,-.043*length)],
                 [STEEL,SLATE,STEEL],2,t-.47,t+.47,True,True)
        else:
            turn(s,[(r*1.03,-.148*length),(r*1.14,-.132*length),
                    (r*1.121,-.039*length),(r*1.047,-.029*length)],
                 [IRON,ASH if j%2 else STEEL,IRON],3,t-.584,t+.584,True)
        for i in range(k):
            a=-(.115-i*.058/(k-1))*length
            rad=1.177*r if not charge else (1.146-i*.005)*r
            turn(s,[(rad,a),(rad,a+.109*r)],RUBBER,2,t-.256,t+.256)
        if charge:
            turn(s,[(r*1.077,-.119*length),(r*1.077,-.049*length)],
                 BRONZE if kind=="pulse" else ICE,1,t+.723,t+.851)
        q=s.cut(.828*r*cos(t),.828*r*sin(t))
        disc(q,.077*r,-.0001,RUBBER,6)
    # Two real return rails sit clear of the coils. Machined slots on the
    # clevis faces identify the active feed. Keep the nose pair separated.
    for k in SIDES:
        facing=k*X
        q=Plane(pivot+r*1.051*facing,Z,Y,facing)
        rail=1.247 if heavy else 1.132
        a=pivot+r*rail*facing+Z*length*.147
        b=pivot+r*rail*facing+Z*length*.552
        v=b-a
        strut(a,b,.137*r,STEEL,7)
        strut(a+v*.591,b,.186*r,IRON,8)
        strut(a+v*.633,a+v*.754,.204*r,BRONZE,8)
        for j in (.16,.484):
            box(q,j*length,0,.391*r,.894*r,.678*r,.626*r,
                DARK if j>.16 else SLATE,.112*r,.066*r,IRON)
            rivet(q,j*length,.0,.396*r,.157*r)
        # A braced return beam is distinctive on Peregrine and the two gunships.
        if heavy or kind=="railgun":
            plate(q,[(.051*length,.362*r),(.151*length,.552*r),(.526*length,.558*r),
                     (.597*length,.424*r),(.584*length,.204*r),(.147*length,.194*r),
                     (.079*length,.083*r)],.342*r,.573*r,SLATE,.059*r,IRON,True)
            line(q,(.181*length,.385*r),(.43*length,.386*r),.348*r,.113*r,STEEL)
        if charge:
            box(q,.753*length,0,.49*r,.138*length,.996*r,.126*r,DARK,.015,.007)
            for i in range(3):
                x=(.715+i*.032)*length
                line(q,(x,-.286*r),(x+.16*r,.286*r),.498*r,.145*r,BRONZE)
    # Blend the forward gun breech into a positive return on the keel. The
    # fairing takes the reaction load on the centre pair of the longer fuselages.
    if p in f.guns[0] and f.key in ("vanguard","peregrine","aegis","hammer","paladin"):
        k=-1 if p.x<0 else 1
        x=abs(p.x)
        a=p.z+length*.791
        b=p.z+length
        width=min(.397,1.69*x,r*4.389)
        nacelle(k,[(a,x,p.y+.032,r*2.589,r*2.499),
                   (a+.105,x,p.y+.039,width*.831,r*3.189),
                   (b,x,p.y+.071,width,r*3.429),
                   (b+.421,x,p.y+.151,width*.824,r*3.17),
                   (b+.714,x,p.y+.207,width*.511,r*1.954)],
                [IRON,shell,SLATE,IRON],IRON)
        bay=Plane((k*(x+.48*width),p.y+.012,b-.193),Z,Y,X*k)
        box(bay,0.,0.,.019,.386,.117,.099,DARK,.044,.008,IRON)
        for j in SIDES:
            rivet(bay,.131*j,.0,.021,.023)
        line(bay,(-.067,.0),(.074,.0),.023,.032,ASH)
    f.hardpoints.append((p,r,depth))


def compressor(s,r,n):
    """Cold-section cutaway. Scalloped fixed stators overlap a recessed hub."""
    f=craft
    # Roll the lip between the titanium boot and the carbon-fibre throat.
    turn(s,[(r*.989,-.534*r),(r*.864,-.073*r),(r*.836,-.024*r),
            (r*.806,.003),(r*.781,.011),(r*.739,.011),(r*.708,.002),
            (r*.667,-.043*r),(r*.614,-.34*r),(r*.586,-.511*r)],
         [ASH,STEEL,STEEL,STEEL,IRON,STEEL,IRON,DARK,RUBBER],n)
    ring(s,.772*r,.012,.017*r,BRONZE,n)
    disc(s,.592*r,-.509*r,RUBBER,n)
    ring(s,.563*r,-.491*r,.041*r,IRON,n)
    for i in range(15):
        t=i*tau/15
        # Blades have a twisted, swept foil and a polished leading edge.
        a,b,c,d,e,g=[pt(s,r*u,t+v,r*w) for u,v,w in
                     ((.136,.0,-.294),(.418,.009,-.344),(.621,.163,-.317),
                      (.623,.414,-.439),(.419,.319,-.464),(.134,.481,-.323))]
        f.emit([a,b,e,g],s.n,IRON,True)
        f.emit([b,c,d,e],s.n,SLATE,True)
        q=a.lerp(g,.17)
        h=b.lerp(e,.091)
        f.emit([a,b,h+s.n*.002,q+s.n*.002],s.n,ASH)
        f.emit([b,c,c.lerp(d,.086)+s.n*.002,h+s.n*.002],s.n,STEEL)
    turn(s,[(.184*r,-.413*r),(.195*r,-.352*r),(.194*r,-.241*r),(.149*r,-.211*r),
            (.117*r,-.124*r),(.079*r,-.084*r),(.051*r,-.072*r)],
         [IRON,STEEL,IRON,STEEL,ASH,DARK],20)
    disc(s,.051*r,-.072*r,IRON,20)
    disc(s,.031*r,-.071*r,RUBBER,7)
    for i in range(8):
        t=tau*i/8
        ring(s,.814*r,.012,.038*r,DARK,2,t-.041,t+.041)
        turn(s,[(1.104*r,-1.207*r),(1.061*r,-.727*r)],[IRON if i%2 else STEEL],
             4,t+.032,t+.751)
        normal=s.u*cos(t)+s.v*sin(t)
        plane=Plane(pt(s,1.051*r,t,-.94*r),s.v*cos(t)-s.u*sin(t),s.n,normal)
        box(plane,0.,0.,.042*r,.131*r,.573*r,.082*r,DARK,.019,.01)
        line(plane,(0,-.182*r),(0,.171*r),.045*r,.052*r,STEEL)


def combustion_grid(s,r,n):
    """Submerged field grid behind the emission point. Each cell has a dark
    throat, an illuminated floor and a shared steel partition with its peers."""
    f=craft
    disc(s,.669*r,-.551,DARK,n)
    ring(s,.635*r,-.545,.151*r,f.plasma,n)
    turn(s,[(.505*r,-.555),(.471*r,-.494),(.449*r,-.461),
            (.411*r,-.447),(.348*r,-.447),(.322*r,-.468)],
         [IRON,BRONZE,STEEL,IRON,STEEL],n)
    disc(s,.323*r,-.468,IRON,n)
    # Nineteen canted axial passages fit beneath the inner radiused shoulder.
    step=.103*r
    for i in range(-2,3):
        for j in range(-2,3):
            if abs(i+j)>2:
                continue
            q=s.cut((i+.5*j)*step,j*.8660254*step)
            turn(q,[(.574*step,-.466),(.47*step,-.46),(.421*step,-.465)],DARK,
                 6,pi/6,tau+pi/6,flat=True)
            f.emit([pt(q,.43*step,pi/6+a*tau/6,-.464) for a in range(6)],s.n,f.plasma)
    for i in range(12):
        t=i*tau/12
        # Anodes span the outer plasma channel. Leave the hot core visible.
        f.emit([pt(s,x*r,t+angle,d) for x,angle,d in
                ((.47,-.064,-.49),(.643,.013,-.491),(.636,.094,-.498),(.481,.034,-.51))],
               s.n,IRON)
        ring(s,.412*r,-.445,.029*r,BRONZE,3,t+.029,t+.347)


def bell(s,r,paint,compact):
    """Convergent inner nozzle, rolled lip, ribbed cooling jacket and radial
    clevis actuators. The outer bell remains centred on the live plume axis."""
    f=craft
    n=48 if compact else 64
    count=8 if compact else 12
    # Exposed load ring forward of the vanes. The two steps deliberately differ
    # in finish and thickness to make the separation legible in the chase view.
    turn(s,[(r*1.091,-r*2.293),(r*1.148,-r*1.91),(r*1.103,-r*1.799),
            (r*1.037,-r*1.727),(r*1.013,-r*1.084),(r*.974,-r*.192)],
         [SLATE,STEEL,DARK,IRON,DARK],n//2)
    for j in range(3):
        z=-r*(1.847-j*.127)
        turn(s,[(r*1.037,z),(r*1.194,z+.037*r),(r*1.194,z+.091*r),(r*1.026,z+.114*r)],
             [IRON,BRONZE if j==1 else STEEL,IRON],n//2)
    turn(s,[(1.057*r,-1.331*r),(1.023*r,-.416*r),(.993*r,-.146*r),
            (.959*r,-.056*r),(.928*r,-.019*r),(.893*r,0),
            (.88*r,0),(.864*r,0),(.828*r,-.011*r),(.805*r,-.044*r),
            (.794*r,-.087*r),(.745*r,-.25),(.71*r,-.401),(.621*r,-.547)],
         [DARK,IRON,SLATE,STEEL,IRON,STEEL,BRONZE,STEEL,SLATE,IRON,DARK,IRON,RUBBER],n)
    # A secondary throat recessed behind two expansion shoulders.
    turn(s,[(.799*r,-.115),(.773*r,-.089),(.73*r,-.089),(.688*r,-.141),
            (.677*r,-.239),(.658*r,-.344),(.629*r,-.505)],
         [STEEL,DARK,IRON,RUBBER,DARK,IRON],n)
    ring(s,.783*r,-.087,.049*r,f.plasma,n)
    for i in range(count):
        arc=tau/count
        t=arc*(i+.5)
        u=t-arc*.5
        a,b=u+.029,u+arc-.029
        # Individual titanium vector vanes: tapered shoulders, machined lip,
        # cobalt-black thermal pads. All lip points stop short of the rolled rim.
        turn(s,[(1.035*r,-1.426*r),(1.126*r,-1.307*r),(1.145*r,-1.188*r),
                (1.092*r,-.529*r),(1.051*r,-.263*r),(.992*r,-.104*r),(.955*r,-.09*r)],
             [STEEL,IRON,SLATE if i%2 else DARK,IRON,STEEL,IRON],4,a,b,True)
        turn(s,[(1.142*r,-1.185*r),(1.156*r,-1.121*r),(1.118*r,-.596*r),
                (1.091*r,-.513*r)],[IRON,BRONZE if i%4==0 else IRON,DARK],
             3,a+.049,b-.049,True)
        # Three narrow annular thermal fins keep the iris visually separate
        # from the linkages around its perimeter.
        for j in range(3):
            z=-1.047+.132*j
            rad=1.169-.012*j
            turn(s,[(rad*r,z*r),(rad*r,(z+.036)*r),((rad-.033)*r,(z+.051)*r)],
                 [STEEL if j==0 else SLATE,IRON],3,a+.041,b-.041)
        # The polished piston slides in a bronze cylinder between two clevises.
        # Pistons sit in the gaps between neighbouring vanes.
        angle=u
        normal=s.u*cos(angle)+s.v*sin(angle)
        tangent=s.v*cos(angle)-s.u*sin(angle)
        front=pt(s,1.151*r,angle,-1.448*r)
        rear=pt(s,1.079*r,angle,-.302*r)
        v=rear-front
        strut(front,rear,.029*r,STEEL,7)
        strut(front+v*.046,front+v*.571,.047*r,BRONZE,7,.041*r)
        strut(front+v*.467,front+v*.554,.055*r,STEEL,8)
        strut(front+v*.061,front+v*.133,.057*r,SLATE,8)
        for j,p in enumerate((front,rear)):
            axis=Plane(p,tangent,s.n,normal)
            box(axis,0,0,.041*r,.136*r,.158*r,.129*r,IRON,.016,.009,SLATE)
            disc(axis,.039*r,.043*r,STEEL,8)
            disc(axis,.018*r,.045*r,RUBBER,6)
        # Compression clamps and throat liner visible from directly aft.
        ring(s,.805*r,-.084,.089*r,IRON,2,u-.035,u+.035)
        ring(s,.772*r,-.081,.029*r,STEEL,1,u-.015,u+.015)
        turn(s,[(.659*r,-.353),(.65*r,-.297),(.675*r,-.198)],
             [BRONZE if i%3==0 else SLATE,IRON],3,u+.039,u+arc-.039)
    combustion_grid(s,r,n//2)
    for i in range(4):
        t=(i+.5)*tau/4
        turn(s,[(1.071*r,-2.445*r),(1.153*r,-2.258*r),(1.144*r,-1.917*r)],
             [IRON,paint],5,t-.318,t+.318,True)
        for j in range(3):
            u=t-.269+j*.091
            turn(s,[(1.161*r,-2.209*r),(1.153*r,-1.964*r)],YELLOW,1,u,u+.047)


def turbine(p,fore,r,*,shell=None,heavy=False):
    """Coaxial vector jet. Port depth follows the gameplay plume calculation."""
    f=craft
    x,y=p.x,p.y
    k=-1 if x<0 else 1
    nozzle=Plane((x,y,f.tail),X*k,Y,Z)
    inlet=Plane((x,y,fore),X*k,Y,-Z)
    axis=Plane((x,y,0),X*k,Y,Z)
    n=32 if heavy else 24
    paint=shell or f.paint
    paired=f.key in ("hammer","paladin")
    f.nozzles.append((Vector((x,y,f.tail-.4)),r*.72))
    compact=paired or (f.key=="aegis" and abs(x)<3.)
    bell(nozzle,r,paint,compact)
    z1=f.tail-2.216*r
    z0=fore+1.735*r
    assert z1>z0+.461
    turn(axis,[(r*.744,fore),(r*1.011,fore+.559*r),(r*1.169,z0),
               (r*1.174,z1),(r*1.132,z1+.171*r)],
         [IRON,paint,DARK,STEEL],n)
    compressor(inlet,r,40 if compact else 48)
    shell_r=r*(1.189 if paired else 1.211)
    for i,(u,v,m) in enumerate(((0,.119,IRON),(.134,.516,paint),(.534,.729,SLATE),(.746,.936,paint),(.95,1,ASH))):
        a,b=z0+(z1-z0)*u,z0+(z1-z0)*v
        turn(axis,[(r*1.142,a),(shell_r,a+.035*r),(shell_r,b-.035*r),(r*1.141,b)],
             [STEEL,m,IRON],n)
    for t in (.631,2.51,-.63):
        normal=X*(k*cos(t))+Y*sin(t)
        s=Plane(Vector((x,y,(z0+z1)*.5))+normal*r*1.178,Z,Y*cos(t)-X*k*sin(t),normal)
        w=z1-z0
        box(s,0,0,.098*r,w*.741,.449*r,.156*r,DARK,.078,.024,IRON,True)
        box(s,.037*w,0,.129*r,.539*w,.307*r,.05*r,paint,.041,.013)
        line(s,(-.31*w,0),(-.272*w,0),.105*r,.16*r,craft.accent)
        for j in range(3):
            u=(.139+j*.056)*w
            line(s,(u,-.118*r),(u+.05*r,.118*r),.139*r,.073*r,IRON)
        if w>5. and t>.0:
            # Starboard and port engraving use matching outward-facing frames.
            q=s.cut(-.111*w,.0,.137*r)
            box(q,.0,.0,.007,1.489,.298*r,.023,SLATE,.023,.005)
            stencil(q,f.key.upper(),.0,.0,.009,.161*r,PORCELAIN)
            for i in SIDES:
                rivet(q,i*.68,.0,.01,.021)
            for j in range(3):
                hinge(s.cut((-.27+.294*j)*w,.0,.132*r),.224,.096)
    up=-1 if paired and y<0 else 1
    heat=Plane((x,y+up*r*1.164,(z0+z1)*.5),X*k,Z,Y*up)
    if w<5.:
        box(heat,0,0,.118*r,.945*r,.918*w,.247*r,paint,.107,.041,DARK,True)
        radiator(heat,0,0,.135*r,.726*r,.621*w,8)
        return
    # Bridge the long front nacelle between inlet and tail. A stepped
    # titanium sill replaces the one-piece maintenance cover.
    top=Plane((x,y+up*r*1.164,z0),X*k,Z,Y*up)
    box(top,0,.491*w,.091*r,.938*r,.911*w,.237*r,DARK,.163,.029,IRON,True)
    for i,(l,h) in enumerate(((.048,.218),(.224,.551),(.558,.736),(.743,.936))):
        q=top.cut(0,w*(l+h)*.5)
        height=w*(h-l)
        box(q,0,0,.137*r,.903*r,height,.112*r,paint if i!=1 else IRON,.121,.023)
        if i==1:
            radiator(q,0,0,.149*r,.717*r,height*.878,14)
            for j in SIDES:
                x1=j*.393*r
                line(q,(x1,-.401*height),(x1,.406*height),.144*r,.014,STEEL)
        elif i==0:
            lock=q.cut(0,-height*.142,.139*r)
            access_lock(lock,.256*r,ring_m=STEEL,service=True)
            line(q,(-.29*r,.182*height),(.287*r,.182*height),.141*r,.077,PORCELAIN)
            for j in SIDES:
                hinge(q.cut(.0,j*.366*height,.143*r),.24,.104)
        elif i==2:
            box(q,0,.0,.174*r,.701*r,height*.863,.084*r,SLATE,.073,.017)
            for j in range(6):
                d=(j-2.5)*.117*height
                line(q,(-.218*r,d-.013),(.218*r,d+.013),.179*r,.056,DARK)
        else:
            for j in SIDES:
                hinge(q.cut(.0,j*.311*height,.143*r),.222,.123)
            plate(q,[(-.227*r,-.152*height),(.231*r,-.152*height),
                     (.214*r,.084*height),(0,.149*height),(-.234*r,.084*height)],
                  .146*r,.019,IRON,.004)
            insignia(q,0,.0,.153*r,.341*r,PORCELAIN)
        for j in SIDES:
            for sign in SIDES:
                rivet(q,j*.293*r,sign*.402*height,.143*r,.016)
    # Segmented shock straps and datum stripes on the outer face of the inlet.
    for i in range(4):
        t=i*tau/4
        turn(axis,[(r*1.187,z0-.075),(r*1.232,z0+.051),(r*1.232,z0+.397),
                   (r*1.191,z0+.462)],[IRON,paint if i in (0,3) else SLATE,IRON],
             8,t+.021,t+1.549,True)
        for a,b,m in ((.176,.192,IRON),(.244,.331,PORCELAIN)):
            turn(axis,[(r*1.236,z0+a),(r*1.236,z0+b)],m,8,t+.031,t+1.537)
    for angle in (.221,.859,-.395):
        out=X*(k*cos(angle))+Y*sin(angle)
        normal=Y*cos(angle)-X*k*sin(angle)
        q=Plane(axis.p+Z*(z0+.77)+out*1.204*r,Z,normal,out)
        hinge(q,.338,.133,ASH)
    # The upper and lower ports route coolant across the wing-root seam.
    for angle in (.293,-.304):
        out=X*(k*cos(angle))+Y*sin(angle)
        normal=Y*cos(angle)-X*k*sin(angle)
        q=Plane(axis.p+Z*(z1-1.583)+out*1.2*r,Z,normal,out)
        box(q,.0,.0,.021,.973,.148,.094,SLATE,.044,.013,IRON)
        for sign in SIDES:
            a=q(-.411,sign*.034,.016)
            b=q(.41,sign*.034,.016)
            strut(a,b,.014,BRONZE if sign<0 else STEEL,7)
        for x1 in (-.417,.003,.417):
            box(q,x1,0,.048,.077,.143,.044,IRON,.013,.008)
            rivet(q,x1,.0,.049,.016)


def saddle(a,b,y,w,accent=PORCELAIN,*,flush=False):
    """Contoured dorsal airbrake and a central heat-exchanger trough."""
    f=craft
    l=b-a
    h=.098 if flush else .225
    deck=Plane((0,y,0),X,Z,Y)
    section=[(.0,.279,.447),(.064,.387,.752),(.156,.482,1.),
             (.289,.529,1.029),(.537,.541,1.),(.74,.508,.937),
             (.862,.442,.752),(.936,.346,.463),(1.,.181,.277)]
    rails=[(.0,.349),(.31,.344),(.493,.553),(.56,.928),
           (.691,1.),(.838,.754),(.932,.324),(1.,-.407)]
    plan=gradients(section)
    fair=gradients(rails)
    ts=[q[0] for q in section]
    us=[q[0] for q in rails]
    for k in SIDES:
        def form(t,u,d=.0):
            span,gain=plan(t)
            loft=fair(u)[0]
            z=a+t*l
            low=.0 if t<.836 else (t-.836)*.536
            return deck(k*w*u*span,z,h*gain*loft+d-low)
        def panel(t0,t1,u0,u1,d,m,thick=.0):
            inlay(form,t0,t1,u0,u1,d,m,ts,us,thick,IRON,not flush)
        panel(.0,1.,.002,1.,.0,DARK,.199)
        panel(.017,.954,.036,.294,.009,SLATE,.014)
        for j,(start,stop) in enumerate(((.009,.193),(.197,.466),(.471,.727),(.732,.966))):
            panel(start,stop,.413,.952,.014,IRON,.024)
            panel(start+.002,stop-.002,.517,.906,.026,f.paint if j!=2 else accent,.033)
            panel(start+.009,stop-.009,.719,.764,.03,
                  f.paint if j==2 else (DARK if j in (0,3) else accent),.011)
            if j in (1,2):
                panel(start+.023,stop-.027,.439,.496,.022,STEEL,.014)
        for i in range(3):
            t=.623+.027*i
            panel(t,t+.014,.548,.68,.033,IRON,.011)
        for t in (.19,.461,.721):
            panel(t-.006,t,.572,.842,.039,STEEL,.011)
        # Recessed heat-spreader jumpers linking each shoulder to the spine.
        for j in range(2):
            u=.369+j*.032
            v=[form(t,u,.021) for t in (.198,.264,.436,.581,.76)]
            for p,q in zip(v,v[1:]):
                strut(p,q,.012,IRON if j else BRONZE,6)
    box(deck,0.,a+.44*l,.464*h,.412*w,.506*l,.131,IRON,.071,.016,DARK,True)
    box(deck,0.,a+.43*l,.501*h,.366*w,.458*l,.044,RUBBER,.048,.009)
    # The cooling blades are angled toward the plume. Apertures between
    # the blades expose the copper contact rails below.
    for k in SIDES:
        line(deck,(k*.118*w,a+.217*l),(k*.118*w,a+.637*l),.518*h,.027,BRONZE)
    for i in range(13):
        t=.254+.028*i
        c=a+t*l
        q=Plane((0.,y+.539*h,c),X,Z+Y*.336,Y-Z*.336)
        width=(.301+.026*sin(pi*i/12.))*w
        box(q,.0,.0,.021,width,.021*l,.047,SLATE,.013,.004,DARK,True)
        line(q,(-.448*width,.006*l),(.448*width,.006*l),.022,.008,STEEL)
    # Curved maintenance hatch with its own registration, egress chevrons
    # and a pair of replaceable pyrobolts.
    q=Plane((.0,y+.391*h,a+.763*l),X,Z-Y*.071,Y)
    width=min(.74,.467*w)
    height=min(1.,.181*l)
    box(q,.0,.0,.044,width,height,.16,DARK,.113,.019,IRON,True)
    box(q,.0,.0,.051,.886*width,.823*height,.029,SLATE,.087,.011)
    stencil(q,f.serial,.0,.014*height,.055,min(.143,width*.653/len(f.serial)),accent)
    for k in SIDES:
        x=k*.247*width
        access_lock(q.cut(x,.236*height,.056),width*.059)
        line(q,(x-.082*width,-.248*height),(x+.063*width,-.248*height),.056,.023,accent)
    if not flush:
        badge=Plane((0.,y+h*.436,a+.121*l),X,-Z,Y)
        box(badge,.0,.0,.024,.293*w,.113*l,.117,IRON,.069,.021,DARK,True)
        insignia(badge,.0,.0,.027,min(.224*w,.083*l),accent)
    chips(q,(-.269*width,.319*height),(.326*width,.319*height),.055,11,.011)


def keel(q,w,l,*,sensor=True):
    """Replaceable heat shield and belly sensor puck at the original low point."""
    f=craft
    lo=sample(f.body,q)[1]
    s=Plane((0,f.low,q),X,Z,-Y)
    box(s,0,0,-.045,w,l,max(.224,lo-f.low+.148),IRON,.207,.039,DARK,True)
    box(s,0,0,-.017,w*.84,l*.873,.07,SLATE,.176,.022)
    frame=s.cut(0,-l*.181)
    r=min(.365,w*.31)
    if sensor:
        disc(frame,r,-.011,DARK,24)
        ring(frame,r,-.006,.082*r,STEEL,24)
        ring(frame,r*.752,-.003,.143*r,BRONZE,24)
        disc(frame,.539*r,-.0012,SCOPE,20)
        disc(frame.cut(.157*r,-.089*r),.144*r,0,ICE,12)
    else:
        box(frame,0,0,-.001,w*.583,l*.309,.032,IRON,.096,.011)
        stencil(frame,craft.serial,0,0,0,min(.154,w*.459/len(craft.serial)),ASH)
    for i in range(5):
        d=(.072+i*.057)*l
        line(s,(-.278*w,d),(.278*w,d),-.008,l*.031,DARK)
    for k in SIDES:
        for i in SIDES:
            rivet(s,k*w*.329,i*l*.346,-.011)


def ventral_pod(p,length,w,accent=PORCELAIN):
    """Spar-mounted field coil and hydraulic isolation of the outer guns."""
    f=craft
    x,y,z=p
    k=-1 if x<0 else 1
    def station(u,dy,width,height):
        return z+length*u,abs(x),y+w*dy,w*width,w*height
    nacelle(k,[station(.307,.0,.657,.593),station(.336,.0,.793,.806),
               station(.414,.013,.997,1.003),station(.467,.052,1.034,1.178),
               station(.56,.052,1.034,1.178),station(.817,.052,1.034,1.178),
               station(.918,.077,.913,.971),station(.987,.084,.701,.681)],
            [STEEL,DARK,SLATE,f.paint,SLATE,f.paint,IRON],IRON)
    top=Plane(p,k*X,Z,Y)
    plate(top,[(-.337*w,.465*length),(-.176*w,.432*length),(.143*w,.432*length),
               (.332*w,.47*length),(.31*w,.862*length),(.156*w,.89*length),
               (-.171*w,.89*length),(-.329*w,.864*length)],
          w*.697,w*.176,f.paint,.029,IRON,True)
    line(top,(0,.48*length),(0,.826*length),.703*w,w*.136,accent)
    side=Plane((x+k*.517*w,y+.052*w,z),-Z*k,Y,k*X)
    # A thin externally replaceable recoil cartridge. Anchor both ends and
    # run a pair of steel return lines to the armoured field-coil end.
    q=side.cut(-k*.626*length)
    box(q,.0,.0,.086*w,.347*length,.585*w,.159*w,DARK,.056,.019,IRON)
    cartridge=q.cut(-k*.056*length)
    box(cartridge,.0,.0,.127*w,.211*length,.441*w,.13*w,IRON,.04,.019)
    box(cartridge,.0,.0,.141*w,.169*length,.347*w,.076*w,f.paint,.031,.011)
    stencil(cartridge,"B1" if k<0 else "B2",0,0,.148*w,.223*w,
            PORCELAIN if f.key!="wasp" else DARK)
    port=side.cut(-k*.508*length)
    access_lock(port.cut(0,0,.089*w),.189*w,ring_m=STEEL,service=True)
    for i in SIDES:
        rivet(cartridge,i*.089*length,.0,.14*w,.043*w)
        a=side(-k*.782*length,i*.213*w,.033*w)
        b=side(-k*.898*length,i*.177*w,-.037*w)
        strut(a,b,.052*w,STEEL,8)
        strut(a,a.lerp(b,.318),.079*w,IRON,8)
        strut(a.lerp(b,.682),a.lerp(b,.941),.066*w,BRONZE,8)
        box(side,-k*.891*length,i*.177*w,.058*w,.223*w,.231*w,.24*w,SLATE,.018,.009)
        rivet(side,-k*.891*length,i*.177*w,.061*w,.048*w)
    # Quick-release lugs touch the wing on the upper side and travel with
    # the complete coil assembly on the lower side.
    low=Plane(p,X*k,Z,-Y)
    for u in (.494,.765):
        box(low,0,u*length,.618*w,w*.668,w*.803,.227*w,DARK,.039,.019,IRON)
        box(low,0,u*length,.657*w,w*.521,w*.697,.084*w,SLATE,.037,.014)
        for j in SIDES:
            rivet(low,0,u*length+j*.166*w,.666*w,.091*w)
    line(low,(0,.563*length),(0,.691*length),.559*w,.133*w,IRON)


def rack(k,x,y,z,n,r,spacing,length,*,armoured=False):
    """External lance rack with removable rails and individual live stores."""
    f=craft
    w=(n-1)*spacing+2.449*r
    p=Plane((k*x,y,z),k*X,Z,Y)
    box(p,0,.061,.284,w*.419,.711*length,.345,SLATE,.082,.031,DARK,True)
    box(p,0,0,.042,w,length*.839,.123,IRON,.122,.034,DARK,True)
    if armoured:
        for j in SIDES:
            box(p,j*w*.5,0,.132,.093,length*.913,.326,f.paint,.039,.018,IRON,True)
            stripe=Plane(p(j*w*.529,0,-.037),Z,Y,X*k*j)
            line(stripe,(-.281*length,0),(.281*length,0),.018,.061,f.accent)
            for u in (-.359,.321):
                q=stripe.cut(u*length,.019,.019)
                hinge(q,.276,.127)
    for j in range(n):
        pos=p((j-(n-1)*.5)*spacing,0,-r*.916)
        s=Plane(pos,X*k,Y,-Z)
        turn(s,[(r*.748,-length*.49),(r*.906,-length*.47),(r,-length*.389),
                (r,length*.32),(r*.961,length*.411),(r*.902,length*.459),
                (r*.519,length*.528),(r*.222,length*.553),(r*.147,length*.561)],
             [IRON,BRONZE,DARK,ASH,PORCELAIN,PORCELAIN,ASH,SCOPE],16)
        disc(s,r*.152,length*.561,SCOPE,12)
        disc(s.cut(-r*.021,.032*r),r*.053,length*.561+.001,STEEL,8)
        turn(s,[(r*.848,length*.455),(r*.934,length*.447),
                (r*.936,length*.462),(r*.881,length*.464)],
             [IRON,SLATE,STEEL],16)
        for u in (-.277,.172):
            q=u*length
            turn(s,[(r*.93,q),(r*1.074,q+.111*r),(r*1.074,q+.522*r),(r*.946,q+.68*r)],
                 [IRON,STEEL,SLATE],12)
        for start,width,m in ((.238,.012,IRON),(.262,.021,YELLOW),(.288,.013,PORCELAIN)):
            turn(s,[(r*1.006,length*start),(r*1.006,length*(start+width))],m,16)
        bell=Plane(pos+Z*(.487*length),X*k,Y,Z)
        turn(bell,[(.742*r,-.056),(.763*r,.014),(.677*r,.021),
                   (.56*r,.021),(.413*r,-.051)],[SLATE,STEEL,IRON,DARK],14)
        disc(bell,.421*r,-.049,RUBBER,14)
        ring(bell,.337*r,-.046,.056*r,BRONZE,14)
        blade=Plane(pos,Z,-Y,X*k)
        plate(blade,[(.224*length,.932*r),(.393*length,1.581*r),(.453*length,1.533*r),
                     (.431*length,.689*r),(.253*length,.791*r)],
              .056*r,.112*r,SLATE,.032*r,IRON,True)
        # Captive guide shoes and two landing fasteners, visible from below.
        q=Plane(pos-Y*.994*r,X*k,Z,-Y)
        box(q,0,.053*length,.033*r,.526*r,.403*length,.146*r,SLATE,.043,.009)
        for u in (-.097,.205):
            rivet(q,0,u*length,.037*r,.097*r)
        line(q,(0,-.051*length),(0,.164*length),.038*r,.087*r,STEEL)


def gun_pair(i,l,r,*,bulky=False):
    for p in craft.guns[i]:
        muzzle(p,l,r,bulky=bulky,kind=craft.gun_types[i])


def bevel_loop(w,h,cut):
    a,b=w*.5,h*.5
    c=min(w,h)*cut
    return [(-a+c,-b),(a-c,-b),(a,-b+c),(a,b-c),
            (a-c,b),(-a+c,b),(-a,b-c),(-a,-b+c)]


def intake(s,w,h,d,lip,*,count=4,iris=False):
    """A venturi with an inset baffle and submerged blades, viewed along s.n."""
    f=craft
    loops=[]
    for r,z in ((.97,-d),(1.,-.071*d),(.936,.0),(.807,.0),(.731,-.11*d),(.657,-.781*d)):
        loops.append([s(x,y,z) for x,y in bevel_loop(w*r,h*r,.183)])
    inks=[IRON,STEEL,lip,DARK,RUBBER]
    for i,(l,r) in enumerate(zip(loops,loops[1:])):
        for j in range(8):
            v=(l[j]+l[j-1])*.5-s.p
            v-=s.n*v.dot(s.n)
            out=v.normalized()
            direction=(out,.72*out+s.n,s.n,s.n-.72*out,-out)[i]
            f.emit([l[j-1],l[j],r[j],r[j-1]],direction,inks[i])
    f.emit(loops[-1],s.n,RUBBER)
    if iris:
        sensor_dome(s.cut(.0,.0,-.469*d),min(w,h)*.288)
    else:
        for i in range(count):
            y=(i-.5*(count-1))*.619*h/count
            a=.319*w
            v=.097*h/count
            f.emit([s(-a,y-v,-.618*d),s(a,y-v,-.618*d),s(a,y+v,-.259*d),
                    s(-a,y+v,-.259*d)],s.n-s.v,SLATE)
            f.emit([s(-a,y+v,-.259*d),s(a,y+v,-.259*d),
                    s(a,y+v+.01,-.262*d),s(-a,y+v+.01,-.262*d)],s.n,STEEL)
        for k in SIDES:
            box(s,k*.193*w,.0,-.219*d,.019,.636*h,.249*d,IRON,.004,.002)
    for k in SIDES:
        for j in SIDES:
            rivet(s,k*.341*w,j*.401*h,.001,min(.012,.029*h,.024*w))


def nacelle(k,sections,inks,trim=IRON):
    """A tapered swept cheek, spar or recoil housing. Stations are
    z, absolute outboard offset, height of the keel line, width and depth."""
    f=craft
    rings=[]
    for z,x,y,w,h in sections:
        ring=[Vector((k*(x+dx),y+dy,z)) for dx,dy in bevel_loop(w,h,.211)]
        rings.append(ring)
    f.emit(rings[0],-Z,trim)
    f.emit(rings[-1],Z,trim)
    for i,(a,b) in enumerate(zip(rings,rings[1:])):
        ink=inks[i] if isinstance(inks,list) else inks
        width=sections[i][3]
        length=sections[i+1][0]-sections[i][0]
        for j in range(8):
            n=(a[j]-a[j-1]).cross(Z)*k
            n.normalize()
            pts=[a[j-1],a[j],b[j],b[j-1]]
            material=ink if j in (3,5) else (trim if j in (2,4,6) else DARK)
            f.emit(pts,n,material,False,.915 if j in (2,4,6) else 1.)
            if j in (3,4,5) and length>.527 and width>.183:
                u,v=min(.17,.019/(a[j]-a[j-1]).length),min(.071,.018/length)
                shell=[]
                for x,y in ((u,v),(1.-u,v),(1.-u,1.-v),(u,1.-v)):
                    shell.append(a[j-1].lerp(a[j],x).lerp(b[j-1].lerp(b[j],x),y)+n*.009)
                f.emit(shell,n,material)
                for q in range(4):
                    f.emit([shell[q-1],shell[q],shell[q]-n*.01,shell[q-1]-n*.01],
                           shell[q]-shell[(q+2)%4],IRON,g=.689)
    return rings


def wasp_dorsal(k):
    """Tall swept instrument foil around the long telemetry probe."""
    f=craft
    up=Y+X*(k*.081)
    n=(X*k-Y*.081).normalized()
    p=Vector((k*.566,1.206,4.922))
    path=[(-.411,.0),(.169,.519),(.588,.898),(.749,1.122),(1.58,2.093),
          (2.152,2.732),(2.369,2.811),(2.521,2.812),(2.497,2.617),
          (2.02,1.691),(1.781,.938),(1.618,.487),(1.447,.0)]
    for j in SIDES:
        s=Plane(p,Z,up,n*j)
        plate(s,path,.044,.044,IRON,.012,DARK)
        plate(s,[(.692,.964),(1.671,2.082),(2.144,2.576),(2.331,2.611),
                 (1.838,1.501),(1.61,.822),(1.299,.668)],.061,.026,DARK,.011,IRON)
        plate(s,[(.767,.996),(1.626,1.981),(1.989,2.376),
                 (1.742,1.578),(1.573,.986),(1.21,.738)],
              .068,.023,f.paint,.009,SLATE)
        line(s,(1.018,1.086),(1.791,2.032),.071,.041,PORCELAIN)
        plate(s,[(1.969,1.857),(2.374,2.612),(2.33,2.763),
                 (2.188,2.686),(1.832,2.181)],.057,.029,STEEL,.008,IRON)
        for i in range(4):
            q=1.978+.081*i
            line(s,(q-.082,2.157+.124*i),(q+.066,2.104+.124*i),.063,.043,
                 f.paint if i%2 else IRON)
        if j==1:
            for z,y in ((1.317,.861),(1.683,1.225),(1.857,1.741)):
                rivet(s,z,y,.067,.017)
    # A swept inlet exits into the narrow belly of the single drive.
    nacelle(k,[(-.266,.778,.034,.427,.368),(.189,.844,.046,.563,.426),
                (.967,.879,.032,.627,.518),(1.913,.941,.041,.65,.574),
                (2.582,1.001,.053,.541,.629),(3.029,.926,.051,.417,.661)],
             [SLATE,f.paint,DARK,f.paint,IRON],IRON)
    intake(Plane((k*.778,.034,-.434),X*k,Y,-Z),.444,.354,.177,DARK,count=3)
    ledge=Plane((k*.829,.252,.656),X*k,Z+Y*.047,Y)
    plate(ledge,[(-.143,-.487),(.173,-.354),(.211,.918),(.141,1.367),
                 (-.161,1.118)],.063,.094,SLATE,.021,DARK,True)
    radiator(ledge,.011,.63,.079,.227,.774,6)


def wasp():
    f=craft
    monocoque([(f.nose,.052,-.057,.05),(-5.628,.154,-.118,.128),
               (-4.825,.321,-.2,.25),(-3.381,.493,-.309,.364),(-2.51,.629,-.371,.457),
               (-1.051,.778,-.439,.568),(.431,.861,-.489,.677),(2.261,.867,-.441,.667),
               (3.429,.791,-.399,.624),(5.281,.643,-.342,.578),(6.08,.556,-.278,.456)],PORCELAIN)
    greenhouse(.433,1.431,1.318)
    saddle(-.591,4.031,.643,.795)
    keel(.141,.824,2.573)
    gun_pair(0,1.917,.081)
    gun_pair(1,2.277,.091)
    turbine(f.jets[0],3.121,.649,heavy=True)
    for k in SIDES:
        # Short canards and a pitched-up, clipped delta keep the dart profile.
        wing(k,[(.412,-3.53,-2.36,-.047,.096),(1.128,-3.121,-2.141,-.083,.076),
                (1.987,-2.691,-2.228,-.157,.041)],skin=PORCELAIN,edge=f.paint,lite=True)
        wing(k,[(.491,1.102,4.989,-.144,.173),(1.417,1.941,5.122,-.082,.141),
                (2.816,3.668,5.414,.024,.094),(f.span(k),4.691,5.664,.149,.061)])
        p=Vector((k*3.1,-.45,1.2))
        ventral_pod(p,4.331,.323)
        anchor=Plane((k*3.1,-.227,4.645),k*X,Z,Y)
        box(anchor,0,0,.399,.249,1.451,.628,IRON,.088,.025,DARK,True)
        box(anchor,0,0,.432,.191,1.378,.091,craft.paint,.067,.028)
        line(anchor,(0,-.386),(0,.445),.438,.061,PORCELAIN)
        # Pellicle radiators sit either side of the main hot section.
        p=Plane((.807*k,.021,3.662),k*X,Z,Y)
        plate(p,[(-.33,-2.697),(.211,-1.546),(.436,.832),(.113,2.483),(-.389,2.097)],
              .412,.702,SLATE,.078,DARK,True)
        radiator(p,.041,-.174,.449,.429,1.83,10)
        strut(p(.086,.467,.388),p(.05,2.489,.513),.127,IRON,10,.106)
        fin(k,.821,.292,3.688,1.979,2.381,1.652,.705,-.326)
        # Two long, faired telemetry poles preserve the SF-3's deep vertical
        # collision envelope while leaving the trailing centreline unobstructed.
        a=Vector((k*.594,1.461,5.296))
        b=Vector((k*.778,f.high-.041,7.355))
        strut(a,b,.061,IRON,8,.014)
        strut(a,a.lerp(b,.311),.077,craft.paint,8,.052)
        t=Plane(b,X,Z,Y)
        turn(t,[(.024,-.073),(.023,.018),(.016,.041)],nav(k),8,closed=True)
        wasp_dorsal(k)


def hammer_battery(k):
    """Staggered magnesium recoil rails around each over-and-under gun pair."""
    f=craft
    # Armoured cheek. The broad crimson web continues over the cartridge
    # shoulder and terminates under the external replaceable belt cassette.
    nacelle(k,[(-4.174,2.403,-.054,.729,1.016),
               (-4.037,2.407,-.041,.913,1.264),(-3.672,2.422,-.023,1.031,1.412),
               (-3.453,2.44,-.018,1.116,1.486),(-3.074,2.458,-.009,1.152,1.563),
               (-2.742,2.473,0,1.17,1.609),(-2.307,2.491,.0,1.231,1.646),
               (-.381,2.491,.0,1.231,1.646),(1.857,2.491,.0,1.231,1.646),
               (3.751,2.491,.0,1.231,1.646),(4.087,2.411,-.021,1.178,1.48),
               (5.616,2.387,-.047,.973,1.437),(6.13,2.238,-.043,.834,1.197),
               (6.59,2.133,.008,.519,.833)],
            [STEEL,SLATE,PORCELAIN,SCARLET,IRON,ASH,f.paint,SLATE,
             f.paint,IRON,f.paint,SCARLET,DARK],IRON)
    nose=Plane((k*2.4,-.05,-4.136),X*k,Y,-Z)
    for i in SIDES:
        q=nose.cut(0,.2*i)
        # Both gun barrels pass through two independent bearing collars.
        for z,r in ((.043,.197),(1.046,.186)):
            turn(q,[(r*.94,z-.141),(r,z-.111),(r,z+.029),(r*.929,z+.057),
                    (r*.831,z+.057),(r*.776,z+.016)],
                 [DARK,SLATE,STEEL,IRON,BRONZE],20)
            for theta in (0.,pi):
                ring(q,.917*r,z+.059,.063*r,STEEL,2,theta-.34,theta+.34)
        for j in SIDES:
            # Lateral dampers and their pinned front clamps. The paired
            # arrangement leaves both barrels clear along their full length.
            a=nose(j*.243,.349*i,-.028)
            b=nose(j*.176,.263*i,1.118)
            mid=a.lerp(b,.501)
            strut(a,b,.032,STEEL,8)
            strut(a,mid,.057,IRON,10,.048)
            strut(a.lerp(b,.379),a.lerp(b,.487),.056,BRONZE,10)
            box(nose,j*.184,.263*i,1.124,.142,.159,.149,SLATE,.043,.019,IRON)
            rivet(nose,j*.184,.263*i,1.127,.034)
        box(nose,i*.219,.0,1.091,.082,.496,.166,IRON,.028,.011,SLATE,True)
        box(nose,i*.262,.0,.064,.186,.971,.126,DARK,.056,.028,SLATE)
        for j in SIDES:
            rivet(nose,i*.299,j*.138,.071,.036)
    cover=Plane((k*3.114,.002,0),-Z*k,Y,X*k)
    # A serial plate, induction intake and a physically raised ammunition belt.
    s=cover.cut(k*1.548)
    box(s,0,0,.057,1.433,.981,.157,SLATE,.137,.04,IRON,True)
    box(s,0,0,.086,1.301,.687,.063,f.paint,.111,.023)
    stencil(s,"HAMMER",.0,.049,.09,.203,PORCELAIN)
    line(s,(-.493,-.152),(.466,-.152),.093,.072,SCARLET)
    for j in SIDES:
        hinge(s.cut(0,j*.411,.058),.34,.097)
        for i in SIDES:
            rivet(s,j*.554,i*.233,.09,.026)
    intake(cover.cut(k*.119,.0,.189),1.136,.986,.191,ASH,count=6)
    for i in range(3):
        q=cover.cut(-k*(.972+i*.937))
        shape=[(-.421,-.447),(-.32,-.601),(.291,-.595),(.427,-.357),
               (.419,.367),(.246,.533),(-.279,.551),(-.426,.338)]
        plate(q,shape,.092,.218,DARK,.052,IRON,True)
        plate(q,bevel(shape,.048),.129,.068,SLATE if i==1 else f.paint,.04,IRON)
        plate(q,[(-.237,-.297),(.128,-.297),(.233,.214),(-.136,.214)],
              .139,.021,SCARLET,.006)
        line(q,(-.138,-.264),(-.039,.212),.142,.044,IRON)
        number=q.cut(.0,.347,.139)
        stencil(number,"0"+str(i+1),.0,.0,0.,.094,PORCELAIN)
        for j in SIDES:
            rivet(q,j*.253,-.414,.134,.023)
    # Raised access rails and the lift eyes of the two supply hoppers.
    top=Plane((2.491*k,.823,0),X*k,Z,Y)
    for z in (-1.68,.291,2.591):
        q=top.cut(0,z)
        box(q,0,0,.062,.77,1.193,.144,SLATE,.113,.034,DARK,True)
        radiator(q,0,0,.089,.549,.941)
        for j in SIDES:
            hinge(q.cut(.0,j*.492,.059),.31,.119)
    for j in SIDES:
        a=top(.403*j,-2.253,-.019)
        b=top(.403*j,3.337,-.019)
        strut(a,b,.041,STEEL,8)
        for t in (0.,.229,.521,.792,1.):
            p=a.lerp(b,t)
            box(Plane(p,X,Z,Y),0,0,.049,.148,.194,.126,IRON,.034,.014)
    end=Plane((k*2.137,.006,6.59),k*X,Y,Z)
    intake(end.cut(.0,.0,.167),.498,.711,.172,SLATE,count=4)
    for j in SIDES:
        a=Vector((2.151*k,.121+j*.363,6.023))
        b=Vector((1.443*k,.236+j*.463,7.503))
        strut(a,b,.126,IRON,10,.083)
        strut(a.lerp(b,.144),a.lerp(b,.369),.137,SLATE,10)
    # High, canted cartridge guides replace the long line of identical hatches.
    nacelle(k,[(-3.174,1.179,.783,.456,.317),
               (-2.381,1.258,.991,.677,.484),(-1.722,1.314,1.137,.699,.512),
               (-1.421,1.334,1.163,.773,.528),(1.552,1.334,1.163,.773,.528),
               (2.326,1.291,1.144,.693,.457),(3.791,1.198,.991,.662,.429),
               (4.693,1.127,.904,.477,.316)],
            [SLATE,ASH,SCARLET,f.paint,SLATE,ASH,IRON],IRON)
    sleeve=Plane((1.334*k,1.427,0),X*k,Z,Y)
    for side in SIDES:
        a=sleeve(side*.124,-1.34,.023)
        b=sleeve(side*.124,1.443,.023)
        strut(a,b,.069,DARK,12)
        strut(a.lerp(b,.086),a.lerp(b,.833),.072,STEEL,12)
        for t in (.027,.446,.769):
            strut(a.lerp(b,t),a.lerp(b,t+.047),.081,SLATE,12)
    for z in (-1.264,.122,1.28):
        box(sleeve,0,z,.103,.513,.201,.166,IRON,.062,.019)
        line(sleeve,(-.169,z),(.169,z),.106,.054,SCARLET)


def hammer():
    f=craft
    monocoque([(f.nose,.461,-.346,.365),(-7.186,.929,-.557,.521),
               (-6.042,1.311,-.721,.701),(-5.512,1.538,-.818,.849),
               (-3.446,1.92,-.98,1.09),(-1.512,2.108,-1.,1.227),(.819,2.182,-1.,1.271),
               (3.111,2.113,-.991,1.216),(5.477,1.947,-.967,1.113),
               (7.992,1.652,-.898,.897),(8.775,1.478,-.794,.706)],ASH,slab=True)
    greenhouse(.706,1.476,1.918,heavy=True)
    saddle(-3.013,7.777,1.227,1.873,SCARLET)
    keel(.141,1.94,5.971)
    gun_pair(0,2.18,.096)
    gun_pair(1,3.782,.116,bulky=True)
    for p in f.jets:
        turbine(p,6.261,.373,heavy=True)
    roof=Plane((0,1.408,4.378),X,Z,Y)
    box(roof,0,0,.418,1.439,2.524,.46,DARK,.219,.091,SLATE,True)
    box(roof,0,0,.509,1.278,2.207,.211,f.paint,.111,.064)
    radiator(roof,0,-.345,.537,.957,1.199)
    for k in SIDES:
        wing(k,[(2.29,2.809,6.223,.03,.212),(3.36,3.163,6.347,.081,.186),
                (f.span(k),4.541,6.224,.156,.118)],edge=SCARLET)
        hammer_battery(k)
        fin(k,1.066,.817,5.11,f.high,2.509,.918,1.096,.164,SCARLET)
    jaw=Plane((0,-.911,-5.474),X,Z,-Y)
    box(jaw,0,0,.231,1.083,1.942,.511,IRON,.202,.098,DARK,True)
    box(jaw,0,0,.279,.863,1.613,.122,f.paint,.173,.031)
    stencil(jaw,"SG-9",0,0,.281,.157,PORCELAIN)


def raptor_cheek(k):
    """Split strike-craft intakes with sharp upper fences and raked spill doors."""
    f=craft
    # Forward lip and separate louvred trunk. The cheek is undercut just
    # behind the intake and opens out over the leading edge of the main wing.
    nacelle(k,[(-3.651,1.278,.065,.673,.557),(-3.283,1.281,.066,.709,.636),
               (-2.961,1.304,.063,.758,.714),(-1.871,1.381,.077,.826,.76),
               (-.381,1.461,.079,.875,.802),(.722,1.496,.104,.898,.854),
               (2.711,1.452,.129,.847,.761),(3.433,1.46,.096,.756,.672),
               (4.288,1.316,.099,.694,.634),(5.317,1.18,.117,.514,.571),
               (6.147,1.102,.128,.321,.32)],
            [IRON,PORCELAIN,f.paint,DARK,f.paint,SLATE,f.paint,IRON,SLATE,DARK],IRON)
    lip=Plane((k*1.277,.071,-3.999),X*k,Y,-Z)
    intake(lip,.697,.589,.377,SLATE,count=5)
    upper=Plane((0,.0,0),k*X,Z,Y)
    plate(upper,[(.603,-4.964),(.982,-4.311),(1.603,-3.844),(1.621,-3.74),
                 (1.208,-3.381),(.827,-3.699)],.376,.223,f.paint,.029,IRON,True)
    line(upper,(.922,-4.246),(1.346,-3.857),.38,.074,YELLOW)
    # The upper knife edge is the external spar behind the intake louvres.
    for j in SIDES:
        stations=[(-3.961,1.276,.327),(-2.992,1.318,.399),
                  (.247,1.477,.484),(1.889,1.459,.509),(3.544,1.392,.437)]
        points=[Vector((k*(x+.224*j),y,z)) for z,x,y in stations]
        for a,b in zip(points,points[1:]):
            strut(a,b,.037,SLATE,7)
            strut(a.lerp(b,.151),a.lerp(b,.709),.04,STEEL if j==1 else IRON,7)
    ext=Plane((k*1.786,.073,-1.966),Z+k*X*.067,Y,(k*X-Z*.067).normalized())
    box(ext,0,0,.097,2.553,.463,.187,DARK,.164,.037,IRON,True)
    box(ext,0,0,.114,2.374,.332,.081,SLATE,.091,.022)
    for i in range(10):
        x=-.941+i*.19
        box(ext,x,0,.122,.151,.239,.027,IRON,.029,.009)
        # Recessed die-cut blade with a rolled edge at the vane's trailing face.
        f.emit([ext(x-.072,-.089,.125),ext(x-.023,-.1,.128),
                ext(x+.064,.109,.149),ext(x+.006,.107,.144)],ext.n,
               YELLOW if i<2 else ASH)
    for x in (-1.107,1.107):
        rivet(ext,x,.0,.118,.023)
    spine=Plane((1.474*k,.502,1.139),X*k,Z,Y)
    box(spine,0,0,.067,.466,3.669,.199,f.paint,.133,.036,IRON,True)
    radiator(spine,.0,-.17,.085,.36,1.72,10)
    for i in range(3):
        q=1.061+.143*i
        line(spine,(-.129,q),(.134,q+.034),.072,.066,YELLOW)
    access_lock(spine.cut(0,-1.361,.07),.132,service=True)
    # A contrasting winding from the front compressor to the attachment pad.
    rail=Plane((k*.996,.54,.138),k*X,Z,Y)
    for j in SIDES:
        box(rail,0,j*1.013,.167,.323,1.832,.276,SLATE,.104,.046,IRON,True)
        box(rail,0,j*1.013,.191,.227,1.604,.099,f.paint,.043,.017)
        for u in (-.556,.535):
            hinge(rail.cut(0,j*1.013+u,.19),.161,.076)
    # The external sensor datum and its dielectric leading-edge window.
    for j in SIDES:
        p=Vector((k*(1.332+j*.116),.202,-3.967))
        q=Vector((k*(1.287+j*.107),.29,-3.133))
        strut(p,q,.021,IRON,7)


def raptor():
    f=craft
    monocoque([(f.nose,.084,-.057,.07),(-6.811,.223,-.182,.203),
               (-5.679,.416,-.296,.284),(-4.301,.739,-.348,.389),
               (-3.287,1.079,-.461,.501),(-2.039,1.251,-.513,.57),
               (-.619,1.447,-.58,.698),(1.867,1.431,-.649,.706),
               (3.794,1.298,-.596,.674),(5.173,1.168,-.544,.61),
               (6.721,.941,-.422,.522),(7.511,.873,-.278,.441)],SLATE)
    greenhouse(.499,1.484,1.612,angular=True)
    gun_pair(0,2.053,.091)
    gun_pair(1,1.862,.069)
    saddle(-1.183,5.369,.694,1.216)
    keel(.23,1.083,4.87)
    for p in f.jets:
        turbine(p,5.011,.436,heavy=True)
    for k in SIDES:
        wing(k,[(.934,-1.042,5.591,-.093,.204),(1.854,.285,5.736,-.037,.156),
                (3.071,2.163,5.817,.063,.149),(f.span(k),4.114,5.932,.186,.081)],
             edge=PORCELAIN)
        rack(k,2.867,-.18,3.241,3,.166,.386,3.979)
        s=Plane((k*2.888,.208,3.594),X*k+Y*.037,Z,Y)
        plate(s,[(-.513,-1.863),(.418,-.994),(.461,1.737),(-.519,1.861)],
              .091,.211,SLATE,.044,DARK,True)
        box(s,0,.378,.111,.708,2.347,.116,f.paint,.111,.022)
        radiator(s,0,.699,.139,.56,1.22)
        stencil(s,f.serial,0,-.339,.119,.122,PORCELAIN)
        raptor_cheek(k)
        # Shackle clamps on each missile rail.
        for j in SIDES:
            hinge(s.cut(.198*j,-.891,.105),.237,.107)
        face=Plane((k*3.35,.143,3.983),Z,Y,X*k)
        box(face,.0,.0,.037,1.806,.216,.147,IRON,.092,.023,SLATE)
        stencil(face,"RAPTOR",.0,.0,.039,.159,PORCELAIN)
        for j in SIDES:
            rivet(face,.702*j,0.,.042,.022)
        fin(k,1.314,.305,3.601,f.high,3.344,1.906,1.307,-.702,PORCELAIN)
        p=Vector((k*1.187,.125,4.721))
        strut(p,p+Z*2.892,.142,SLATE,10,.081)
        strut(p+Z*2.439,p+Z*2.817,.104,STEEL,10,.089)
        for q in (-.734,1.73,3.81):
            box(Plane((k*.798,-.515,q),X*k,Z,-Y),0,0,.139,.391,1.648,.207,IRON,.096,.033,DARK,True)


def slotted_jet(p):
    """Specter's deep thermal louvre. Violet field edges remain behind the lips."""
    f=craft
    k=1 if p.x>0 else -1
    s=Plane((p.x,p.y,f.tail),k*X,Y,Z)
    f.nozzles.append((s(0,0,-.4),.178))
    outline=[(-.459,-.201),(-.343,-.283),(.349,-.283),(.499,-.142),
             (.49,.124),(.262,.283),(-.337,.283),(-.466,.191)]
    def sleeve(stations,inks):
        for i,((r,a),(t,b)) in enumerate(zip(stations,stations[1:])):
            for j in range(len(outline)):
                x,y=outline[j-1]
                u,v=outline[j]
                n=Vector((k*(x+u),y+v,0)).normalized()*(b-a)+Z*(r-t)
                f.emit([s(x*r,y*r,a),s(u*r,v*r,a),s(u*t,v*t,b),s(x*t,y*t,b)],n,inks[i])
    sleeve([(1.173,-3.371),(1.159,-1.477),(1.143,-.826),
            (1,-.078),(.965,0),(.911,0),(.872,-.091),(.736,-.504)],
           [IRON,DARK,SLATE,STEEL,IRON,DARK,RUBBER])
    sleeve([(.86,-.157),(.832,-.134),(.811,-.136),(.764,-.274),(.73,-.437)],
           [STEEL,IRON,SLATE,IRON])
    sleeve([(.813,-.238),(.804,-.224),(.787,-.224),(.742,-.361),(.694,-.461)],
           [IRON,f.plasma,SLATE,DARK])
    box(s,0,0,-.473,.749,.423,.271,RUBBER,.089,.031,IRON,True)
    # Three layers of cooling vanes run across the exhaust. Cleaved trailing
    # edges hide the bright core at a grazing angle and expose it directly aft.
    for i in SIDES:
        above=Plane(s(0,i*.257),k*X,Z,i*Y)
        plate(above,[(-.324,-1.581),(.513,-1.311),(.399,-.313),(.131,-.027),
                     (-.034,-.174),(-.191,-.067),(-.418,-.319)],
              .083,.087,IRON,.018,DARK,True)
        for j in range(7):
            x=(j-3)*.108
            front=-.201-(.091 if j%2 else .0)
            span=.049 if j else .045
            a=x-span
            b=x+span
            plate(above,[(a,-1.253),(b,-1.162),(b*.949,front-.071),
                         (x*.931,front+.011),(a*.956,front-.093)],
                  .112,.049,SLATE if j%2==0 else f.paint,.011,IRON)
            line(above,(x-.021,-1.082),(x*.943-.021,front-.143),.113,.016,IRON)
            line(above,(x+.011,-.743),(x*.943+.011,front-.143),.113,.009,STEEL)
            rivet(above,x,-1.129,.116,.017)
        box(s,0,i*.102,-.461,.61,.077,.034,f.plasma,.017,.007)
        for j in range(6):
            x=(j-2.5)*.084
            line(s,(x-.031,i*.156),(x+.029,i*.156),-.452,.018,BRONZE)
        # A long concealed piston anchors each corner of the trailing plate.
        for j in SIDES:
            a=above(j*.402,-1.307,.073)
            b=above(j*.339,-.264,.038)
            strut(a,b,.037,IRON,8)
            strut(a.lerp(b,.497),a.lerp(b,.929),.04,STEEL,8)
            strut(a.lerp(b,.313),a.lerp(b,.467),.051,SLATE,8)
    for j in range(13):
        x=(j-6)*.048
        box(s,x,0,-.419,.013,.304,.065,SLATE,.003,.003)
        f.emit([s(x-.005,-.137,-.418),s(x+.001,-.137,-.418),
                s(x+.006,.133,-.418),s(x-.001,.133,-.418)],Z,STEEL)
    # The optical grille under the open centre slit sits inside the permitted
    # beam origin. All of these fittings are behind the fuselage plume datum.
    for j in range(10):
        x=(j-4.5)*.059
        line(s,(x-.016,-.016),(x+.012,.018),-.448,.023,f.plasma)
    for j in SIDES:
        flank=Plane(s(j*.509,0),Z,Y,X*k*j)
        box(flank,-1.562,.0,.061,1.96,.307,.136,IRON,.133,.029,DARK,True)
        for i in range(4):
            q=-.933-.34*i
            line(flank,(q,-.091),(q-.142,.091),.066,.118,SLATE)
        for z in (-2.333,-.812):
            rivet(flank,z,0,.068,.035)
    dorsal=Plane(s(0,.319),k*X,Z,Y)
    box(dorsal,0,-2.337,.079,.883,1.83,.172,f.paint,.193,.038,IRON,True)
    radiator(dorsal,0,-2.291,.096,.584,1.181,9)
    for j in SIDES:
        hinge(dorsal.cut(0,-2.289+j*.676,.082),.317,.133,ASH)


def shadow_chine(k):
    """Flush stealth intake with a crescent upper canopy and toothed seals."""
    f=craft
    # A raked NACA-like throat and the leading wing surface wrap the vent.
    lip=Plane((1.461*k,.227,-1.156),
              Vector((k,.0,.387)).normalized(),Vector((-.093*k,.971,.239)).normalized(),
              Vector((.375*k,.242,-.935)).normalized())
    intake(lip,.651,.248,.356,IRON,count=4)
    q=Plane((0.,.0,0.),X*k,Z,Y)
    # Four folds cut into the perimeter. The face is fully triangulated with
    # outward normals to keep reflections clean when the craft rolls.
    hull=[(.946,-2.173,.292),(1.455,-1.369,.361),(1.88,-.467,.323),
          (2.209,.896,.318),(2.479,1.841,.304),(2.532,3.763,.267),
          (2.216,5.477,.229),(1.696,6.569,.197),(1.327,6.088,.359),
          (1.134,4.27,.493),(1.046,1.646,.513),(.988,-.311,.439)]
    centre=q(1.69,2.214,.453)
    supports=[q(*v) for v in hull]
    backs=[q(x,z,-.052) for x,z,_ in hull]
    for i,a in enumerate(supports):
        b=supports[i-1]
        f.emit([a,b,centre],Y,DARK)
        normal=(a+b)*.5-centre
        normal.y=0.
        f.emit([a,b,backs[i-1],backs[i]],normal,IRON)
        s=centre.lerp(a,.968)+Y*.011
        t=centre.lerp(b,.968)+Y*.011
        u=centre.lerp(a,.126)+Y*.011
        v=centre.lerp(b,.126)+Y*.011
        face=SLATE if i in (0,4,7) else f.paint
        f.emit([s,t,v,u],Y,face)
        if i in (2,3,5,7,9):
            c=.129
            a1=s.lerp(u,c)+Y*.004
            b1=t.lerp(v,c)+Y*.004
            f.emit([a1,b1,b1.lerp(v,.051),a1.lerp(u,.051)],Y,DARK)
    f.emit(backs,-Y,IRON)
    # Triangular inlet fairings deflect light into the dark baffles.
    top=Plane((1.466*k,.343,-.924),X*k,Z,Y)
    plate(top,[(-.397,-.644),(.19,-.169),(.422,.746),(-.196,.332)],
          .052,.147,f.paint,.021,DARK,True)
    line(top,(-.29,-.484),(.127,-.137),.056,.023,SLATE)
    # Laser-cut thermal panels and conformal antennae on the sloping aft shoulder.
    deck=Plane((k*1.917,.391,4.578),X*k-Y*.148,Z-Y*.052,Y)
    plate(deck,[(-.319,-1.179),(.327,-.417),(.406,.34),
                (.266,1.041),(-.087,1.39),(-.414,.819)],
          .033,.136,f.paint,.026,IRON,True)
    radiator(deck,.0,.193,.051,.572,1.059,10)
    for i in range(3):
        q=-.477-.12*i
        line(deck,(-.194,q),(.034,q+.124),.039,.061,SLATE)


def specter():
    f=craft
    monocoque([(f.nose,.054,-.051,.051),(-7.539,.213,-.113,.119),
               (-6.013,.522,-.205,.213),(-4.612,.837,-.294,.317),
               (-3.374,1.083,-.359,.381),(-2.01,1.218,-.393,.455),
               (-.722,1.293,-.468,.593),(1.511,1.416,-.501,.648),
               (3.371,1.404,-.496,.616),(5.403,1.337,-.455,.531),
               (6.817,1.154,-.292,.433),(7.492,.978,-.241,.346)],DARK,stealth=True)
    greenhouse(.428,2.052,1.463,angular=True)
    gun_pair(0,2.071,.074)
    gun_pair(1,2.394,.079)
    saddle(-1.016,6.828,.568,1.223,SLATE,flush=True)
    keel(.139,1.384,5.752,sensor=False)
    for p in f.jets:
        slotted_jet(p)
    for k in SIDES:
        # Parallel creases blend the broad diamond into two shallow chines.
        wing(k,[(.931,-3.629,6.857,-.086,.243),(1.993,-.221,7.194,-.068,.217),
                (2.675,1.438,6.266,-.058,.159),(3.886,2.924,5.537,.031,.103),
                (f.span(k),4.073,4.941,.091,.054)],edge=SLATE,stealth=True)
        s=Plane((0,-.117,0),X*k,Z,Y)
        plate(s,[(.336,-6.134),(.769,-5.171),(1.892,-.22),(1.648,1.591),
                 (1.162,-.18),(.664,-3.814)],.178,.269,SLATE,.039,IRON,True)
        line(s,(.803,-4.819),(1.735,-.766),.183,.044,DARK)
        shadow_chine(k)
        fin(k,1.714,.344,3.734,f.high,2.812,1.854,1.064,.99,SLATE)
        weapon=Plane((2.61*k,-.106,0),X*k,Z,Y)
        plate(weapon,[(-.122,1.218),(.097,1.445),(.281,2.013),(.339,3.917),
                      (-.114,4.45),(-.256,2.191)],.146,.318,DARK,.039,SLATE,True)
        for j in range(5):
            q=2.363+j*.174
            line(weapon,(-.124,q),(.174,q+.082),.152,.055,SLATE)
        h=Plane((k*1.511,-.214,0),X*k,Z,-Y)
        bay=[(-.461,.538),(-.146,.936),(.394,1.97),(.413,4.274),
             (.216,4.683),(.013,4.513),(-.406,4.851)]
        plate(h,bay,.151,.323,DARK,.047,IRON,True)
        plate(h,bevel(bay,.061),.166,.061,f.paint,.022,IRON)
        line(h,(-.258,1.374),(.143,2.431),.174,.022,SLATE)


def paladin_carriage(k):
    """The flak carriage rides just inboard of the radiator pod. Twin
    counter-strokes absorb the load through a visibly braced upper sleeve."""
    f=craft
    centre=f.span(k)-.631
    pod=Plane((k*centre,-.145,0),X*k,Y,Z)
    turn(pod,[(.396,-.906),(.433,-.883),(.546,-.756),(.597,-.572),
              (.609,-.321),(.574,-.061),(.563,3.966),(.586,4.271),
              (.582,4.991),(.541,5.344),(.467,5.937),(.444,6.178),
              (.406,6.332),(.339,6.389)],
         [STEEL,ASH,PORCELAIN,DARK,STEEL,IRON,STEEL,f.paint,IRON,DARK,SLATE,STEEL,DARK],
         40,closed=True)
    # Segmented ceramic petals leave access to the heat exchanger. Gaps along
    # the longitudinal rails were selected to keep the independent side tags.
    for i in range(8):
        t=i*tau/8
        turn(pod,[(.564,.031),(.597,.218),(.603,.368),(.603,3.817),
                  (.597,4.033),(.574,4.181)],
             [IRON,ASH,f.paint if i not in (2,5) else SLATE,IRON,STEEL],
             5,t+.023,t+.763,True)
        turn(pod,[(.553,5.187),(.487,5.968),(.454,6.103)],
             [f.paint if i%2==0 else SLATE,IRON],5,t+.039,t+.746,True)
        turn(pod,[(.5474,5.327),(.5361,5.439)],PORCELAIN,5,t+.079,t+.695)
        t+=.392
        if i not in (3,4):
            q=Plane(pt(pod,.573,t,0),Z,Y*cos(t)-X*k*sin(t),X*k*cos(t)+Y*sin(t))
            for z in (.419,3.806):
                box(q,z,0,.043,.382,.161,.064,IRON,.029,.012)
                for j in SIDES:
                    rivet(q,z+j*.106,0,.044,.023)
    for z in (-.295,.016,3.991,4.563,4.834):
        turn(pod,[(.575,z),(.631,z+.031),(.631,z+.124),(.58,z+.16)],
             [IRON,PORCELAIN if z>=4.5 else STEEL,IRON],40)
    front=Plane(pod(0.,0.,-.908),X*k,Y,-Z)
    turn(front,[(.407,-.041),(.407,.0),(.378,.034),(.301,.034),(.289,.017)],
         [DARK,STEEL,IRON,DARK],32)
    disc(front,.291,.017,SLATE,32)
    for i in range(10):
        t=i*tau/10
        q=front.cut(.342*cos(t),.342*sin(t),.036)
        rivet(q,.0,.0,.0,.023)
    # Pressure inlet in the unused half of the eccentric gun mounting.
    intake(front.cut(.167,.0,.168),.217,.387,.154,STEEL,count=5)
    tip=Plane(pod(0,.553,0),X*k,Z,Y)
    box(tip,0,2.193,.128,.537,4.946,.224,IRON,.167,.051,DARK,True)
    box(tip,0,2.391,.158,.487,4.347,.088,f.paint,.143,.024)
    radiator(tip,0,1.761,.179,.415,1.971,11)
    stencil(tip,"11",0,3.476,.162,.204,PORCELAIN)
    for z in (.473,3.022,3.846):
        hinge(tip.cut(0,z,.156),.27,.101)
    # The aft optic is recessed inside two nested dust seals.
    cap=pod.cut(0,0,6.389)
    turn(cap,[(.349,-.034),(.34,.012),(.31,.041),(.261,.041),
              (.231,.023),(.221,.007)],[STEEL,BRONZE,IRON,DARK,RUBBER],32)
    disc(cap,.233,.011,SCOPE,32)
    ring(cap,.195,.017,.024,nav(k),32)
    turn(cap,[(.169,.012),(.158,.033),(.122,.061),(.097,.066)],
         [IRON,STEEL,SLATE],24)
    disc(cap,.099,.066,SCOPE,24)
    disc(cap,.061,.067,ICE,20)
    for i in range(8):
        t=i*tau/8
        rivet(cap,.284*cos(t),.284*sin(t),.042,.022)
    # Machined recoil collar and an offset, open three-point truss.
    axis=Plane((k*4.05,-.15,0),X*k,Y,Z)
    turn(axis,[(.209,-2.083),(.248,-2.044),(.264,-1.901),(.267,-1.69),
               (.237,-1.53),(.244,-.781),(.304,-.314),(.312,.619)],
         [STEEL,IRON,SLATE,STEEL,DARK,f.paint,SLATE],24)
    for i in range(3):
        q=-1.372+i*.187
        turn(axis,[(.228,q),(.266,q+.021),(.266,q+.103),(.226,q+.151)],
             [STEEL,BRONZE if i==1 else SLATE,IRON],20)
    for j in SIDES:
        a=axis(.164,.16*j,-1.892)
        b=pod(.068,.328*j,.013)
        strut(a,b,.059,STEEL,10)
        strut(a.lerp(b,.186),a.lerp(b,.686),.083,IRON,12)
        strut(a.lerp(b,.471),a.lerp(b,.543),.086,BRONZE,12)
        strut(a.lerp(b,.596),b,.096,SLATE,12)
        pivot=Plane(a,Z,j*Y,k*X)
        box(pivot,0.,0.,.071,.223,.181,.099,DARK,.041,.013)
        rivet(pivot,.0,.0,.074,.043)
        shoe=Plane((k*4.157,-.15+.289*j,0),X*k,Z,j*Y)
        plate(shoe,[(-.214,-1.771),(-.019,-1.643),(.47,-.522),(.419,.406),
                    (-.127,.928),(-.216,-.44)],.049,.139,SLATE,.021,IRON,True)
        line(shoe,(-.116,-1.417),(.191,-.413),.054,.043,STEEL)
    # A scuffed passage for thermal maintenance down the angled shoulder.
    nacelle(k,[(-1.931,1.292,.902,.562,.519),(-1.427,1.366,1.126,.751,.653),
               (-.811,1.389,1.169,.821,.716),(.137,1.389,1.169,.821,.716),
               (2.568,1.389,1.169,.821,.716),(3.488,1.376,1.098,.784,.644),
               (4.412,1.324,.994,.633,.522),(4.937,1.232,.936,.531,.404)],
            [IRON,SLATE,PORCELAIN,f.paint,IRON,SLATE,DARK],IRON)
    saddle=Plane((1.389*k,1.527,0),X*k,Z,Y)
    box(saddle,0,1.042,.031,.467,2.726,.134,IRON,.096,.027,DARK,True)
    radiator(saddle,0,1.022,.056,.391,2.071,13)
    for z in (-.413,2.394):
        hinge(saddle.cut(0,z,.028),.293,.127)
    intake(Plane((k*1.292,.918,-2.131),X*k,Y,-Z),.477,.403,.223,SLATE,count=4)


def paladin():
    f=craft
    monocoque([(f.nose,.419,-.263,.283),(-8.963,.654,-.331,.407),
               (-7.239,1.121,-.609,.651),(-6.451,1.295,-.733,.751),
               (-4.414,1.617,-.909,.781),(-3.147,1.764,-.977,.811),
               (-2.03,1.911,-1.021,1.076),(-.645,1.994,-1.093,1.221),
               (1.784,2.021,-1.069,1.286),(4.993,1.879,-.964,1.154),
               (6.547,1.658,-.828,.886),(7.991,1.408,-.702,.721)],PORCELAIN,slab=True)
    greenhouse(.553,1.814,1.369,angular=True,heavy=True)
    gun_pair(0,2.351,.103,bulky=True)
    gun_pair(1,3.947,.139,bulky=True)
    saddle(-1.197,6.066,1.289,1.847)
    keel(.414,1.117,5.983)
    s=Plane((0,.681,0),X,Z,Y)
    plate(s,[(-.792,-7.748),(.792,-7.748),(1.121,-5.709),
             (.624,-4.783),(-.624,-4.783),(-1.121,-5.709)],
          .118,.437,IRON,.055,DARK,True)
    box(s,0,-6.194,.164,1.426,1.918,.113,f.paint,.199,.04)
    for j in range(3):
        q=-6.813+j*.163
        line(s,(-.518,q),(.518,q),.173,.063,PORCELAIN)
    stencil(s,"SA-11",0,-5.829,.168,.192,DARK)
    for p in f.jets:
        turbine(p,5.422,.348,heavy=True)
    for k in SIDES:
        wing(k,[(1.619,-.182,5.88,-.138,.254),(2.87,.759,5.734,-.057,.219),
                (4.233,1.443,5.53,.014,.196)],edge=PORCELAIN)
        rack(k,1.063,-1.048,.479,3,.153,.368,4.184,armoured=True)
        paladin_carriage(k)
        fin(k,1.289,.857,4.851,f.high,2.973,1.188,1.421,.103)


def series_mount(k,ship,main,w):
    """Laminated wing root with external service access and a blended chine."""
    f=craft
    fast=ship=="peregrine"
    heavy=ship=="aegis"
    centre=(main+w*.814)*.5
    span=main-w*.679
    # Slightly rising pressure duct drawn from the leading spar. Each hull
    # achieves a different span with the same central heat exchanger.
    if not heavy:
        outer=main-.44
        nacelle(k,[(-4.247 if fast else -4.648,w*.728,.253,.218,.193),
                   (-3.877,w*.958,.264,.344,.287),
                   (-3.314,centre-.129,.294,.512,.329),
                   (-2.638,centre,.328,span*.547,.418),
                   (-1.953,centre,.358,span*.704,.451),
                   (-1.271,outer,.341,span*.708,.334)],
                [SLATE,PORCELAIN,f.paint,SLATE,f.paint],IRON)
        a=Vector((k*(w*.877),.413,-4.017))
        b=Vector((k*(centre-.039),.49,-3.117))
        c=Vector((k*(centre+.07),.521,-2.337))
        for p,q in ((a,b),(b,c)):
            strut(p,q,.023,IRON,8)
            strut(p.lerp(q,.137),p.lerp(q,.827),.027,STEEL,8)
    nacelle(k,[(-2.024,centre,.271,span*.646,.363),
               (-1.643,centre,.305,span*.911,.462),
               (-.482,centre,.299,span*1.011,.516),
               (3.669,centre,.291,span,.526),
               (4.414,centre,.257,span*.913,.488),
               (5.616,centre,.161,span*.582,.334)],
            [IRON,SLATE,PORCELAIN,SLATE,f.paint],DARK)
    q=Plane((k*centre,.546,0),k*X,Z,Y)
    box(q,.0,1.507,.029,span*.501,5.794,.127,IRON,.129,.027,DARK,True)
    radiator(q,0,1.48,.054,min(.574,span*.414),2.271,12)
    for i,t in enumerate((3.452,-.604)):
        cover=q.cut(0,t)
        box(cover,0,0,.074,span*.437,1.472,.093,f.paint,.129,.028)
        if i==0:
            box(cover,0,0,.086,span*.329,1.137,.052,PORCELAIN,.071,.011)
            access_lock(cover.cut(0,-.17,.089),min(.141,.119*span),service=True)
            line(cover,(-.108*span,.283),(.112*span,.283),.091,.119,SLATE)
        else:
            for j in range(3):
                z=-.299+j*.174
                line(cover,(-.124*span,z-.037),(.122*span,z+.038),.078,.076,
                     PORCELAIN if not j else DARK)
        for j in SIDES:
            hinge(cover.cut(.0,j*.568,.073),.28,.101)
            for sign in SIDES:
                rivet(cover,j*.14*span,sign*.453,.089 if i==0 else .077,.018)
    # Aft clamp fairing bridges the nacelle and flare along the engine bay.
    a=Vector((k*centre,.327,4.478))
    b=Vector((k*(main-.228),.431,5.992))
    strut(a,b,.136,IRON,10,.093)
    for u in (.16,.686):
        strut(a.lerp(b,u),a.lerp(b,u+.089),.146-.035*u,STEEL,10)


def interceptor_pylon(k,offset,z0,z1,deck):
    """A low swept cannon pylon and a true turned lug at each side."""
    f=craft
    length=z1-z0
    q=Plane((offset*k,deck,z0),X*k,Z,Y)
    nacelle(k,[(z0-.21,offset,deck-.127,.378,.199),
               (z0,offset,deck-.153,.503,.382),
               (z0+.236,offset,deck-.157,.656,.468),
               (z1-.744,offset,deck-.137,.651,.432),
               (z1-.266,offset,deck-.164,.538,.379),
               (z1+.183,offset,deck-.136,.374,.221)],
            [IRON,DARK,SLATE,DARK,f.paint],IRON)
    box(q,0,.479*length,.112,.468,.843*length,.082,
        f.paint,.136,.021,IRON,True)
    radiator(q,0,.524*length,.134,.367,.429*length,11)
    for u in (.161,.821):
        box(q,0,u*length,.14,.338,.541,.052,SLATE,.072,.013)
        hinge(q.cut(0,u*length,.136),.269,.107,ASH)
    for x in (-.127,.127):
        for u in (.246,.759):
            rivet(q,x,u*length,.118,.023)
    for j in SIDES:
        side=Plane(q(j*.314,.0,-.121),Z,Y,X*k*j)
        for u in (.232,.643):
            cover=side.cut(u*length,0)
            box(cover,0,0,.019,.443,.169,.049,IRON,.071,.014,DARK)
            access_lock(cover.cut(-.103,.0,.021),.071)
            line(cover,(-.001,-.034),(.133,.033),.022,.031,STEEL)
    # A shielded line runs up under the aft spar.
    for j in SIDES:
        a=q(.184*j,length*.872,-.009)
        b=q(.127*j,length*1.027,-.036)
        strut(a,b,.029,IRON,8,.014)
        strut(a.lerp(b,.199),a.lerp(b,.474),.032,STEEL,8)


def aegis_shoulder(k):
    """The escort carries a paired targeting array and a deep ram-air fairing
    between each pair of turbines. Track lenses look over the missile noses."""
    f=craft
    # Deep swept centre vane supporting the dual engine nacelles.
    nacelle(k,[(-2.868,3.126,.083,.786,.424),(-2.564,3.126,.108,.869,.449),
               (-2.016,3.126,.139,1.103,.517),(-1.662,3.126,.149,1.139,.548),
               (-.381,3.126,.137,1.207,.573),(1.942,3.126,.137,1.207,.573),
               (3.191,3.126,.137,1.207,.573),(3.861,3.126,.108,1.041,.539),
               (4.886,3.126,.081,.731,.441),(5.539,3.126,-.039,.591,.301)],
            [IRON,SLATE,f.paint,SLATE,PORCELAIN,f.paint,IRON,SLATE,IRON],IRON)
    intake(Plane((k*3.126,.084,-3.201),k*X,Y,-Z),.813,.442,.361,ASH,count=4)
    q=Plane((k*3.126,.424,0),k*X,Z,Y)
    box(q,.0,.73,.027,.852,4.646,.146,DARK,.163,.028,SLATE,True)
    radiator(q,0,.957,.059,.671,2.638,12)
    for d in (-.936,2.672):
        plate(q,[(-.243,d-.293),(.241,d-.293),(.314,d+.179),
                 (.0,d+.31),(-.303,d+.173)],.056,.063,f.paint,.019,IRON)
        insignia(q,0,d,.06,.354,PORCELAIN)
    for j in SIDES:
        a=q(j*.411,-1.712,-.061)
        b=q(j*.411,3.352,-.071)
        strut(a,b,.055,IRON,8)
        strut(a.lerp(b,.093),a.lerp(b,.766),.059,STEEL,8)
        for t in (.139,.518,.697,.854):
            strut(a.lerp(b,t),a.lerp(b,t+.038),.072,SLATE,8)
    # Wing-edge targeting cameras are mounted just above the seeker rail.
    nacelle(k,[(-1.053,6.158,-.188,.788,.341),(-.746,6.187,-.149,.996,.408),
               (-.04,6.192,-.12,1.122,.497),(.449,6.193,-.119,1.193,.523),
               (3.199,6.193,-.119,1.193,.523),(3.671,6.193,-.127,1.121,.458),
               (4.667,6.193,-.167,.978,.332),(5.336,6.193,-.18,.717,.216)],
            [STEEL,DARK,PORCELAIN,f.paint,SLATE,f.paint,IRON],IRON)
    face=Plane((k*6.158,-.188,-1.074),k*X,Y,-Z)
    box(face,0,0,.016,.817,.332,.091,DARK,.119,.021,IRON,True)
    box(face,0,0,.026,.713,.221,.041,IRON,.096,.019)
    for j in SIDES:
        sensor_dome(face.cut(j*.212,.0,.027),.093)
        line(face,(j*.032,-.041),(j*.066,.041),.029,.021,ICE)
    q=Plane((k*6.193,.139,0),X*k,Z,Y)
    box(q,0,1.641,.029,.827,3.124,.113,SLATE,.146,.024,IRON,True)
    radiator(q,0,1.387,.052,.649,1.908,10)
    stencil(q,f.serial,0,2.711,.033,.146,PORCELAIN)
    for z in (.237,3.048):
        hinge(q.cut(.0,z,.029),.436,.154)
    for z in (.676,1.849,2.687):
        for j in SIDES:
            rivet(q,j*.361,z,.037,.023)
    # Broad edge panels frame the outer registration without covering it.
    for z in (.946,3.963,5.117):
        q=Plane((k*7.151,-.071,z),X*k,Z,Y)
        plate(q,[(-.237,-.618),(.141,-.436),(.207,.431),(.116,.549),
                 (-.161,.443),(-.209,.271)],.088,.169,SLATE,.029,IRON,True)
        line(q,(-.062,-.344),(-.013,.337),.092,.133,f.paint)
        for i in SIDES:
            rivet(q,.06,i*.283,.094,.021)


def peregrine_sonde(k):
    """Outboard tracking boom on the leading canard of the long-range SF-12."""
    f=craft
    # Flush shoulder cap with marginal sensors and a visible rudder hinge.
    nacelle(k,[(-5.736,3.104,-.209,.096,.088),
               (-5.553,3.11,-.214,.163,.151),
               (-5.293,3.123,-.216,.223,.181),
               (-4.904,3.153,-.211,.288,.207),
               (-4.051,3.16,-.211,.296,.206),
               (-3.743,3.151,-.217,.224,.164),
               (-3.378,3.15,-.219,.133,.138)],
            [STEEL,DARK,PORCELAIN,f.paint,SLATE,IRON],IRON)
    boom=Plane((k*3.104,-.209,-5.7),X*k,Y,-Z)
    turn(boom,[(.067,-.084),(.079,-.031),(.071,.061),(.042,.129),
               (.037,.366),(.021,.422),(.011,.628)],
         [IRON,STEEL,IRON,SLATE,STEEL,DARK],14,closed=True)
    turn(boom,[(.041,.183),(.042,.224)],YELLOW,12)
    s=Plane((3.155*k,-.106,-4.531),X*k,Z,Y)
    box(s,0,0,.017,.163,1.014,.054,DARK,.076,.013)
    box(s,0,0,.026,.112,.874,.039,IRON,.033,.007)
    for i in range(4):
        u=(i-1.5)*.167
        line(s,(0.,u-.039),(0.,u+.039),.028,.051,ICE if i==0 else PORCELAIN)
    # Canard pitch axis with a collar anchored in a tapered fuselage fairing.
    q=Plane((k*.777,-.096,-4.739),X*k,Z,Y)
    plate(q,[(-.237,-1.496),(.114,-1.213),(.488,-.643),
             (.384,.672),(.251,1.022),(-.123,1.277)],
          .134,.359,SLATE,.046,IRON,True)
    plate(q,[(-.061,-1.169),(.219,-.717),(.333,-.413),
             (.279,.471),(.02,.763)],.162,.059,f.paint,.02,IRON)
    for i in range(3):
        q0=-.222+i*.216
        line(q,(.047,q0),(.209,q0+.058),.166,.066,PORCELAIN)
    a=q(.127,.757,-.013)
    b=q(.996,.827,.0)
    strut(a,b,.094,IRON,12,.052)
    strut(a.lerp(b,.221),a.lerp(b,.631),.099,SLATE,12,.071)
    strut(a.lerp(b,.478),a.lerp(b,.555),.089,STEEL,12)
    # Two short raked tooth plates distinguish the heel of this extended wing.
    for x,z in ((3.228,4.248),(3.683,4.927)):
        q=Plane((k*x,.0,z),X*k,Z,Y)
        plate(q,[(-.176,-.812),(.122,-.429),(.171,.577),
                 (.056,.716),(-.164,.454)],.098,.193,SLATE,.019,IRON,True)
        line(q,(-.073,-.438),(.036,.349),.102,.095,f.paint)
        access_lock(q.cut(.011,.431,.099),.072)


def sentinel(key):
    """Three later airframes share ceramic panel stock and headrest dimensions.
    The wings, pylons and engine mounts are cut individually to each design."""
    f=craft
    fast=key=="peregrine"
    heavy=key=="aegis"
    w=1.682 if heavy else 1.029 if fast else 1.294
    lo=-.729 if heavy else -.571
    monocoque([(f.nose,.103,-.113,.092),(-8.512,.343,-.178,.209),
               (-7.101,.512,-.24,.281),(-5.696,w*.649,-.349,.443),
               (-4.541,w*.817,-.461,.541),(-3.064,w*.937,lo*.907,.621),
               (-1.401,w,lo,.747),(.681,w*1.078,lo,.794),
               (3.557,w*1.067,lo,.739),(5.313,w*.988,lo*.899,.617),
               (6.619,w*.863,lo*.836,.496),(7.751,w*.768,lo*.704,.334)],PORCELAIN,slab=heavy)
    greenhouse(.593 if heavy else .476,2.528,1.968,angular=True,heavy=heavy)
    gun_pair(0,2.553,.086)
    gun_pair(1,3.994 if fast else 3.739,.118,bulky=True)
    saddle(-1.081,6.369,.751,w*.967)
    keel(.811,w*.863,5.096)
    for p in f.jets:
        turbine(p,-3.491 if heavy else -3.251,.576 if heavy else .574,heavy=True)
    for k in SIDES:
        main=2.05 if heavy else 1.8 if fast else 2.3
        gun=next(p for p in f.guns[1] if p.x*k>0)
        if fast:
            wing(k,[(.817,-3.368,4.827,-.042,.157),(2.612,-.783,5.611,-.096,.136),
                    (4.997,2.426,6.851,-.16,.101),(f.span(k),4.877,7.608,-.214,.086)],
                 skin=PORCELAIN,edge=f.paint)
            wing(k,[(.53,-6.103,-3.547,-.091,.084),(1.752,-5.754,-3.43,-.148,.069),
                    (3.635,-4.973,-3.463,-.235,.066)],edge=PORCELAIN,lite=True)
            ventral_pod(gun,7.598,.434)
            fin(k,1.822,.503,3.69,f.high,3.849,2.546,1.239,1.147)
            peregrine_sonde(k)
            interceptor_pylon(k,4.782,1.971,5.786,-.059)
        elif heavy:
            wing(k,[(1.225,-2.956,6.61,-.109,.222),(3.471,-2.153,6.494,-.172,.216),
                    (6.383,-.907,6.209,-.218,.182),(f.span(k),-.346,6.083,-.246,.143)],
                 skin=PORCELAIN,edge=f.paint)
            ventral_pod(gun,7.717,.48)
            rack(k,6.193,-.496,.456,2,.225,.491,4.191,armoured=True)
            fin(k,4.242,.569,3.458,f.high,4.026,2.219,1.336,.711)
            aegis_shoulder(k)
        else:
            wing(k,[(.982,-3.097,4.384,-.049,.196),(2.998,-1.785,4.931,-.123,.164),
                    (5.066,.019,5.86,-.166,.149),(f.span(k),2.579,5.618,-.203,.107)],
                 skin=PORCELAIN,edge=f.paint)
            # Articulated rear blade and a narrow ceramic anti-tip fence.
            q=Plane((0,.062,0),k*X,Z,Y)
            plate(q,[(.994,4.136),(4.821,4.917),(5.057,5.876),
                     (4.167,7.472),(1.766,6.719)],.114,.339,SLATE,.053,DARK,True)
            plate(q,[(2.872,5.297),(4.736,5.471),(4.111,7.181),(2.786,6.799)],
                  .149,.092,f.paint,.028,IRON)
            line(q,(3.011,6.53),(4.178,6.792),.157,.143,PORCELAIN)
            radiator(q,3.54,5.982,.176,.833,.888)
            ventral_pod(gun,6.721,.441)
            fin(k,2.312,.571,3.581,f.high,3.854,2.077,1.451,.685)
            interceptor_pylon(k,4.405,-.653,3.988,.091)
        series_mount(k,key,main,w)


def trim_jet(k,x,y,z):
    """Cold-gas attitude jet, independent of the primary drive and its plume."""
    s=Plane((k*x,y,z),k*X,Y,Z)
    turn(s,[(.136,-1.286),(.186,-1.119),(.198,-.589),(.164,-.519),
            (.162,-.341),(.181,-.289),(.153,-.049),(.136,0),(.103,0),(.094,-.108)],
         [DARK,craft.paint,STEEL,IRON,BRONZE,SLATE,STEEL,IRON,DARK],14)
    disc(s,.096,-.106,RUBBER,14)
    ring(s,.084,-.088,.016,ICE,14)
    for i in range(3):
        q=-.576+i*.086
        turn(s,[(.152,q),(.186,q+.019),(.186,q+.051),(.159,q+.061)],[IRON,STEEL,SLATE],12)


def gun_deck():
    """Recognisable loadout-specific fittings. Preserve open fields of paint."""
    f=craft
    for k in SIDES:
        if f.key=="wasp":
            trim_jet(k,.851,.054,6.593)
            cheek=Plane((k*1.135,.002,3.988),-Z*k,Y,k*X)
            box(cheek,0,0,.048,1.562,.391,.174,SLATE,.089,.027,IRON,True)
            box(cheek,0,0,.074,1.321,.257,.081,DARK,.071,.016)
            stencil(cheek,"WASP",0,0,.077,.154,PORCELAIN)
            for j in range(3):
                q=.529+j*.22
                line(Plane((k*3.1,.207,4.187),X*k,Z,Y),(-.048,q),(.048,q+.015),0,.047,DARK)
        elif f.key=="hammer":
            s=Plane((k*2.445,.824,-.051),X*k,Z,Y)
            for j in range(2):
                q=-.721+j*2.447
                box(s,0,q,.041,.684,.431,.071,IRON,.067,.017)
                for t in range(3):
                    x=-.176+t*.179
                    line(s,(x,q-.129),(x+.043,q+.129),.047,.048,SCARLET)
            p=Plane((k*1.671,.859,-4.241),X*k,Z,Y)
            plate(p,[(-.411,-1.283),(-.041,-.797),(.246,.219),(.134,1.892),(-.336,1.543)],
                  .121,.423,f.paint,.044,SLATE,True)
            line(p,(-.234,-.787),(.036,.122),.129,.085,SCARLET)
            for j in range(4):
                z=.472+j*.163
                line(p,(-.219,z),(.066,z+.081),.13,.061,STEEL)
            # Replaceable chaff modules on top of the aft lift body.
            q=Plane((k*2.418,.734,4.438),X*k,Z,Y)
            box(q,0,0,.073,.841,2.053,.14,IRON,.161,.048,DARK,True)
            for j in range(5):
                z=-.737+j*.361
                box(q,0,z,.114,.603,.296,.091,SLATE,.057,.024)
                for a in range(3):
                    line(q,(-.199+a*.138,z-.071),(-.143+a*.138,z+.071),.118,.064,DARK)
            line(q,(-.333,-.781),(-.333,.836),.081,.039,SCARLET)
        elif f.key=="raptor":
            cap=Plane((k*1.103,.369,5.462),X*k,Z,Y)
            box(cap,0,0,.074,.569,1.114,.204,DARK,.114,.043,IRON,True)
            box(cap,0,0,.109,.388,.831,.101,SLATE,.073,.019)
            for i in range(3):
                z=-.253+i*.231
                stripe=YELLOW if i==0 else PORCELAIN
                line(cap,(-.129,z),(.119,z+.051),.116,.061,stripe)
        elif f.key=="specter":
            p=Plane((k*1.747,.399,1.926),X*k,Z,Y)
            path=[(-.144,-1.614),(.136,-.869),(.221,.928),(.011,1.527),(-.251,.967)]
            plate(p,path,.014,.036,DARK,.011,IRON)
            plate(p,bevel(path,.048),.018,.021,f.paint,.007,IRON)
            for i in range(5):
                d=-.513+i*.246
                line(p,(-.069,d),(.031,d+.139),.02,.024,SLATE)
            q=Plane((k*.945,.399,-1.771),X*k,Z,Y)
            plate(q,[(-.214,-.951),(.021,-.389),(.136,1.372),(-.221,.852)],
                  .106,.291,f.paint,.043,IRON,True)
            line(q,(-.121,-.367),(.003,.781),.109,.037,SLATE)
        elif f.key=="paladin":
            x=f.span(k)-.631
            # Split recoil-buffer cover on the long pod side.
            s=Plane((k*(x+.548),-.141,0),-Z*k,Y,X*k)
            box(s,-k*2.052,0,.062,3.053,.453,.093,DARK,.103,.034,IRON,True)
            box(s,-k*2.052,0,.076,2.671,.279,.057,f.paint,.081,.013)
            stencil(s,"PALADIN",-k*2.052,0,.079,.166,PORCELAIN)
            for j in SIDES:
                rivet(s,-k*2.052+j*1.203,0,.081,.029)
            bed=Plane((k*1.095,.769,-5.17),X*k,Z,Y)
            plate(bed,[(-.292,-1.493),(.017,-1.142),(.417,1.337),(-.169,1.013)],
                  .12,.388,DARK,.044,SLATE,True)
            line(bed,(-.153,-.839),(.144,.872),.132,.099,PORCELAIN)
            for j in range(4):
                q=1.014+j*.458
                x=.927*k
                rib=Plane((x,1.326,q),X,Z,Y)
                box(rib,0,0,.146,.107,.316,.172,STEEL,.044,.023,SLATE)
        else:
            # Series III thermal vanes and an asymmetric weapon identifier.
            main=2.05 if f.key=="aegis" else 1.8 if f.key=="peregrine" else 2.3
            q=Plane((k*main,.869 if f.key=="aegis" else .815,.931),k*X,Z,Y)
            for j in range(3):
                z=-1.312+j*.206
                box(q,0,z,.047,.439,.132,.096,f.paint,.057,.023,IRON,True)
                line(q,(-.139,z),(.139,z),.052,.051,PORCELAIN)
            fin_side=Plane((k*main,.815,4.717),X*k,Z,Y)
            box(fin_side,0,0,.084,.526,.986,.286,SLATE,.073,.037,IRON,True)
            for i in range(3):
                d=-.251+i*.227
                line(fin_side,(-.144,d),(.163,d+.044),.092,.078,f.paint)


def trim_ends():
    """Forward radar head and aft removable avionics plug."""
    f=craft
    heavy=f.key in ("paladin","hammer")
    if heavy:
        s=Plane((0,0,f.nose+.141),X,Y,-Z)
        box(s,0,0,.063,.787,.509,.097,DARK,.103,.031,IRON,True)
        box(s,0,0,.101,.708,.422,.073,f.paint,.087,.022)
        box(s,0,0,.123,.617,.171,.037,RUBBER,.064,.013)
        for k in SIDES:
            q=s.cut(k*.194,0)
            disc(q,.069,.126,STEEL,14)
            disc(q,.053,.13,SCOPE,14)
            disc(q,.021,.132,ICE,10)
            for i in SIDES:
                rivet(s,k*.288,i*.123,.104,.023)
        box(s,0,0,.141,.129,.19,.082,IRON,.042,.016)
        line(s,(0,-.061),(0,.061),.14,.043,PORCELAIN)
    if f.key in ("wasp","raptor","specter"):
        return
    z,r,b,t=f.body[-1]
    y=(b+t)*.5
    h=(t-b)*.704
    w=min(r*1.41,1.121 if heavy else 1.616)
    end=Plane((0,y,z))
    box(end,0,0,.067,w,h,.173,SLATE,h*.198,.044,IRON,True)
    box(end,0,0,.086,w*.907,h*.853,.074,DARK,h*.129,.018)
    box(end,0,0,.097,w*.564,h*.579,.054,IRON,h*.102,.019)
    box(end,0,0,.107,w*.512,h*.432,.036,f.paint,h*.076,.013)
    stencil(end,f.serial,0,0,.109,min(h*.261,.424*w/len(f.serial)),PORCELAIN)
    for k in SIDES:
        q=end.cut(k*w*.354,0)
        box(q,0,0,.119,.149*w,h*.566,.118,RUBBER,.039,.022,IRON)
        disc(q,.056*w,.122,STEEL,16)
        disc(q,.042*w,.127,SCOPE,16)
        disc(q,.018*w,.132,ICE,12)
        for j in SIDES:
            line(q,(-.031*w,j*h*.212),(.033*w,j*h*.212),.123,.041,BRONZE)
            rivet(end,k*.263*w,j*.327*h,.091,.022)
        for i in range(3):
            x=k*(.067+i*.076)*w
            line(end,(x,-.354*h),(x+k*.017,-.281*h),.097,.033,YELLOW)
    # Serrated magnetic-service plate follows the slope of the dorsal facet.
    z0,_,_,t0=f.body[-2]
    dz=z-z0
    slope=(t-t0)/dz
    above=Plane((0,t,z),X,Z+Y*slope,Y)
    plate(above,[(-.527*w,-.88*dz),(.527*w,-.88*dz),(.416*w,-.071),
                 (.304*w,.041),(-.304*w,.041),(-.416*w,-.071)],
          .107,.168,SLATE,.047,DARK,True)
    box(above,0,-.411*dz,.129,w*.583,dz*.543,.098,DARK,.099,.022)
    for i in range(5):
        d=-dz*(.227+i*.092)
        line(above,(-w*.226,d),(w*.226,d),.133,.033,STEEL)
    for k in SIDES:
        line(above,(k*w*.422,-dz*.774),(k*w*.351,-dz*.126),.117,.053,craft.accent)
        chips(above,(k*w*.431,-dz*.631),(k*w*.371,-dz*.149),.119,12)
    if heavy:
        s=Plane((0,y,z+.064),X,Y,Z)
        for k in SIDES:
            for j in SIDES:
                p=s(k*w*.396,j*.29)
                q=Vector((.831*k,p.y+.069*j,z+.616))
                strut(p,q,.061,IRON,8)
                strut(p.lerp(q,.21),p.lerp(q,.755),.073,STEEL,8)


def load_crew():
    """Import the production pilot once. Do not copy it into any hull GLB."""
    path = OUT/"combat_pilot.glb"
    if not path.is_file():
        raise FileNotFoundError("Run blender_src/combat_pilot.py before the hull build.")
    bpy.ops.import_scene.gltf(filepath=str(path),merge_vertices=False)
    crew = bpy.data.objects["CombatPilot"]
    data = crew.data
    data.calc_loop_triangles()
    points = [game(v.co) for v in data.vertices]
    faces = [tuple(t.vertices) for t in data.loop_triangles]
    return crew,points,faces


def validate():
    f=craft
    errors=[]
    # Welded seam guards, independently indexed sockets and exact gameplay bounds.
    limits=[fn(p[axis] for p in f.verts) for axis in range(3) for fn in (min,max)]
    for i,(v,target) in enumerate(zip(limits,BOUNDS[f.key])):
        if abs(v-target)>.0001:
            p=next(p for p in f.verts if p[i//2]==v)
            errors.append(("bounds",i,round(v,5),target,tuple(round(q,4) for q in p)))
    faces=[poly for poly,m in zip(f.polys,f.mats) if m!=GLASS]
    hull=BVHTree.FromPolygons(f.verts,faces)
    glass=BVHTree.FromPolygons(f.verts,[poly for poly,m in zip(f.polys,f.mats) if m==GLASS])
    assert len(f.nozzles)==len(f.jets)
    assert len(f.hardpoints)==sum(len(a) for a in f.guns)
    for p,r,d in f.hardpoints:
        for v in (Vector(),X*r*.37,-X*r*.37,Y*r*.37,-Y*r*.37):
            impact=hull.ray_cast(p+v,-Z,27)[0]
            if impact is not None:
                errors.append(("blocked muzzle",p,impact))
                break
        bore=hull.ray_cast(p,Z,.35)[0]
        if bore is None or abs(bore.z-p.z-d-.171)>.003:
            errors.append(("bore",p,bore))
    for p,r in f.nozzles:
        for v in (Vector(),X*r*.629,-X*r*.629,Y*r*.629,-Y*r*.629):
            impact=hull.ray_cast(p+v,Z,6)[0]
            if impact is not None:
                errors.append(("plume blocked",p,impact))
                break
        if hull.ray_cast(p,-Z,.171)[0] is None:
            errors.append(("missing nozzle",p))
    pilot_obj,coordinates,faces = assembly
    pilot_obj.location = blender(f.sight)
    crew = BVHTree.FromPolygons([p+f.sight for p in coordinates],faces,all_triangles=True)
    outer = BVHTree.FromPolygons(f.verts,f.polys)
    contact = crew.overlap(outer)
    if contact:
        poly=f.polys[contact[0][1]]
        errors.append(("crew clearance",len(contact),
                       [tuple(round(q,3) for q in f.verts[i]-f.sight) for i in poly[:3]]))
    print("VISOR",f.key,*[round(x,6) for x in f.sight],flush=True)
    for a in range(-16,17,4):
        for b in range(-2,17,3):
            u,v=radians(a),radians(b)
            ray=Vector((sin(u)*cos(v),sin(v),-cos(u)*cos(v)))
            eye=f.sight
            if hull.ray_cast(eye,ray,12)[0] is not None or not glass.ray_cast(eye,ray,12)[0]:
                if not any(q[0]=="sight" for q in errors):
                    errors.append(("sight",a,b,hull.ray_cast(eye,ray,12)[0]))
    print("FIT",f.key," / ",len(f.hardpoints),"muzzles,",len(f.nozzles),
          "engines,",[round(x,4) for x in limits],errors or "OK",flush=True)
    if errors and not args.check_only:
        raise AssertionError((f.key,errors))
    return hull,len(errors)


def export():
    f=craft
    me=f.obj.data
    me.calc_loop_triangles()
    count=len(me.loop_triangles)
    print("MESH",f.key,count,"triangles",len(me.materials),"surfaces",flush=True)
    if args.check_only:
        return
    OUT.mkdir(exist_ok=True,parents=True)
    path=OUT/(f.key+".glb")
    bpy.ops.object.select_all(action="DESELECT")
    f.obj.select_set(True)
    bpy.context.view_layer.objects.active=f.obj
    bpy.ops.export_scene.gltf(
        filepath=str(path),export_format="GLB",export_vertex_color="ACTIVE",
        export_texcoords=True,export_yup=True,export_normals=True,export_cameras=False,
        export_lights=False,export_animations=False,use_selection=True,export_apply=True)
    blob=path.read_bytes()
    size=struct.unpack_from("<I",blob,12)[0]
    asset=json.loads(blob[20:20+size])
    assert len(asset["meshes"])==len(asset["nodes"])==1
    assert not any(key in asset for key in ("images","cameras","animations","skins"))
    assert not any(key in asset["nodes"][0] for key in ("translation","rotation","scale","matrix"))
    draws=asset["meshes"][0]["primitives"]
    assert all({"COLOR_0","TEXCOORD_0","NORMAL"}.issubset(p["attributes"]) for p in draws)
    assert sum(asset["accessors"][p["indices"]]["count"]//3 for p in draws)==count
    names={m["name"] for m in asset["materials"]}
    assert {f.key+"_hull",f.key+"_engine","canopy"}<=names
    print("GLB",path.name,len(blob),"bytes, thruster z",round(f.tail-.4,6),
          "clear radius",round(f.nozzles[0][1],4),flush=True)


def studio():
    sc.render.engine="CYCLES"
    sc.cycles.device="CPU"
    sc.cycles.samples=2 if args.quick else 5
    sc.cycles.max_bounces=4
    sc.cycles.use_denoising=True
    sc.cycles.denoising_use_gpu=False
    sc.render.resolution_x=966 if args.quick else 1376
    sc.render.resolution_y=664 if args.quick else 928
    sc.render.resolution_percentage=100
    sc.render.image_settings.file_format="PNG"
    sc.view_settings.view_transform="AgX"
    sc.view_settings.look="AgX - Medium High Contrast"
    sc.world=bpy.data.worlds.new("Hangar")
    sc.world.node_tree.nodes["Background"].inputs[0].default_value=(.021,.034,.057,1)
    for loc,power,color,size in [((-6,15,-9),5150,(1,.916,.813),9),
                                 ((8,11,13),5820,(.72,.87,1),7),
                                 ((16,3,-4),2850,(1,.946,.836),8),
                                 ((-13,-5,9),2200,(.522,.728,1),9),
                                 ((0,-3,-12),1080,(.57,.79,1),6)]:
        lamp=bpy.data.lights.new("Softbox","AREA")
        lamp.energy=power
        lamp.color=color
        lamp.shape="DISK"
        lamp.size=size
        obj=bpy.data.objects.new(lamp.name,lamp)
        sc.collection.objects.link(obj)
        obj.location=blender(loc)
        obj.rotation_euler=(-obj.location).to_track_quat("-Z","Y").to_euler()
    data=bpy.data.cameras.new("Inspection")
    cam=bpy.data.objects.new(data.name,data)
    sc.collection.objects.link(cam)
    sc.camera=cam
    args.preview.mkdir(exist_ok=True,parents=True)


def preview():
    f=craft
    z0=(f.nose+f.tail)*.5
    length=f.tail-f.nose
    pivot=Vector((0,.27,z0))
    scale=length/18.
    angles={"bow":((17,12,-21),46),
            "chase":((-13,8,24),48),
            "underside":((9,-18,-21),46),
            "plan":((0,35,.01),43),
            "side":((27,3,6),44),
            "stern":((0,2,23),37),
            "pilot":((2.039,1.71,-2.14),55)}
    cam=sc.camera
    for view in args.views:
        offset,focal=angles[view]
        centre=Vector((0,f.pilot_height,f.eye.z)) if view=='pilot' else pivot
        cam.location=blender(centre+Vector(offset)*(1 if view=='pilot' else scale))
        cam.rotation_euler=(blender(centre)-cam.location).to_track_quat("-Z","Y").to_euler()
        cam.data.lens=focal
        sc.render.filepath=str(args.preview.resolve()/("combat-"+f.key+"-"+view+".png"))
        bpy.ops.render.render(write_still=True)


def main():
    global craft,assembly
    assembly=load_crew()
    if args.preview:
        studio()
    builders={"wasp":wasp,"hammer":hammer,"raptor":raptor,"specter":specter,"paladin":paladin}
    errors=0
    for key in dict.fromkeys(args.ships):
        craft=Fighter(key)
        if key in builders:
            builders[key]()
        else:
            sentinel(key)
        trim_ends()
        gun_deck()
        landing_bays()
        comms()
        bow_fairings()
        relief_cut()
        pressure_well()
        flight_hood()
        tree,bad=validate()
        errors+=bad
        craft.mesh(tree)
        export()
        if args.preview:
            preview()
        mesh=craft.obj.data
        bpy.data.objects.remove(craft.obj,do_unlink=True)
        bpy.data.meshes.remove(mesh)
    if errors:
        raise AssertionError(f"{errors} unresolved combat envelope checks")


if __name__=="__main__":
    main()
