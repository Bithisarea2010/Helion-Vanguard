"""Relay 07. Reconstruct the navigable ring and its two moving subassemblies.

blender --background --factory-startup --threads 2 --python-exit-code 1 \
    --python blender_src/relay_foundry.py

Original geometry, in metres in the game frame. The main passage follows -Z.
Nothing is downloaded. The rig shares the survey ship's material palette.
"""
import json
from pathlib import Path
import struct
import sys
from random import Random
from math import sin, cos, pi, tau
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0,str(Path(__file__).parent))
from orbital_hangar import GLYPH, PANEL, NEON, PORCELAIN
from vanguard_survey import (
    ROOT, sc, batches, X, Y, Z, section, plane, radial_frame, box, fill,
    rect, stripe, strip_frame, fastener, vents, letters, badge, rod, handle,
    ring, disc, lathe, ambient_bake, CARBON, STEEL, WHITE, SLATE, BLUE,
    ALLOY, AMBER, BLACK, ICE, RED, LAMP, LENS, WARM, CLOUD, material, LIT,
    PORT, STBD, face, plate
)

GLYPH.update({"K":"00 04|44 02|12 40","J":"04 44|34 31 20 10 01"})
OUT = ROOT / "assets/models/helion_relay.glb"
BLEND = ROOT / "blender_src/blends/helion_relay.blend"
ORIGIN = Vector((0.,0.,0.))
rng = Random(700919)
PHOSPHOR = material("relay_phosphor", (.06,.55,.73), .22, .21, ((.057,.51,.92),1.85))
COBALT = material("aluminium_nitride", (.025,.049,.097), .54,.25)
PANEL_GLASS = material("silicon_tile", (.018,.04,.121), .44,.306)
LIT.add(PHOSPHOR)


def local(a, side=1):
    # Local +y follows the outward radius. Local x runs along the tangent.
    return plane(ORIGIN,Vector((sin(a),-cos(a),0))*side,Vector((cos(a),sin(a),0)),Z*side)


def panel(s, r1, r2, start, end, depth, width, m, count=4):
    pts = []
    # The outer and inner radii use the exact same angular lattice.
    for r, indices in [(r1,range(count,-1,-1)), (r2,range(count+1))]:
        for i in indices:
            a = start+(end-start)*i/count
            pts.append((r*cos(a),r*sin(a)))
    plate(s,pts,depth,width,m,min(.16,width*.34),ALLOY,False,gain=rng.uniform(.78,1.))


def stator():
    with section("RelayFrame"):
        deck = plane(ORIGIN)
        lathe(deck,[(110.,-8.),(111.2,-6.8),(111.2,6.8),(110.,8.),
                    (96.2,8.),(94.6,6.),(94.6,-6.),(96.2,-8.),(110.,-8.)],
              [STEEL,CARBON,STEEL,BLUE,ALLOY,SLATE,ALLOY,BLUE],192,curved=False)
        for side in (-1,1):
            s = plane(ORIGIN,X*side,Y,Z*side)
            for radius,width,m in [(110.1,.42,WARM),(97.33,.44,STEEL),(95.96,.29,WHITE)]:
                ring(s,0,0,8.08,radius,width,m,192)
            for i in range(24):
                a = tau*i/24
                h = pi/24-.0041
                q = local(a,side)
                ss = a if side==1 else pi-a
                panel(s,97.86,109.8,ss-h,ss+h,9.44,1.56,SLATE if i%6 else AMBER)
                # Cartridge panels stand proud of the two bus bars.
                for k in (-1,1):
                    panel(s,98.4,109.14,ss+.072*k-.049,ss+.072*k+.049,
                          10.,.68,WHITE if i%6 else CLOUD,3)
                    for mark in range(4):
                        x = k*(7.95+.75*mark)
                        stripe(q,(x,106.98),(x-.51*k,108.28),10.05,.34,AMBER if mark else CARBON)
                    if i%6!=0:
                        vents(q,k*7.28,103.12,10.06,5.51,4.92,5,CARBON,ALLOY)
                        for off in (-1,1):
                            disc(q,k*7.28+off*3.51,100.16,10.07,.27,STEEL,8)
                            disc(q,k*7.28+off*3.51,100.16,10.08,.121,BLACK,6)
                if i%6==0:
                    box(q,0,103.2,10.7,22.,6.78,1.,BLUE,.48,.21,ALLOY)
                    letters(q,"HELION  07",0,103.2,10.78,2.38,WHITE,.6,.136)
                    stripe(q,(-9.8,100.7),(9.8,100.7),10.8,.22,ICE)
                    for k in (-1,1): box(q,k*9.48,103.2,10.89,.57,4.15,.42,AMBER,.2)
                else:
                    box(q,0,103.21,10.79,4.,10.4,1.61,BLUE,.8,.192,STEEL)
                    for k in (-1,1):
                        rod(q(.96*k,99.,10.72),q(.96*k,106.,10.72),.41,WARM,8)
                        box(q,k*.98,107.39,11.38,1.66,2.,1.15,STEEL,.33,.13)
                    box(q,0.,102.33,11.62,3.8,1.38,1.12,ALLOY,.19)
                    fill(q,rect(0,102.33,3.,.46),11.67,ICE if i%2 else LAMP)
                # Gaps reveal a dark structural rib, hazard tape and status flags.
                seam = local(a+pi/24,side)
                box(seam,0.,103.15,10.3,1.87,14.4,2.71,STEEL,.48,.18,SLATE)
                for r in (99.08,103.1,107.19):
                    box(seam,0.,r,10.67,1.81,2.39,.42,BLACK,.19)
                    stripe(seam,(-.63,r-.05),(.63,r-.05),10.72,.46,AMBER)
        # Recessed launch rails and exposed separators along the bore.
        for i in range(48):
            a = tau*i/48
            x = Vector((sin(a),-cos(a),0.))
            y = Vector((cos(a),sin(a),0.))
            q = plane(ORIGIN,x,-Z,-y)
            box(q,0,0,-94.09,11.55,9.8,.74,BLUE,.6,.24,SLATE)
            for k in (-1,1):
                stripe(q,(k*4.86,-4.24),(k*4.86,4.24),-94.02,.16,ICE)
                stripe(q,(0.,-.91),(k*3.,1.51),-94.01,.67,WHITE)
            for k in (-1,1):
                # Heat exchangers. Three thin staggered radiators per housing.
                rad = local(a+.034*k)
                box(rad,0,113.58,7.88,2.69,5.97,15.76,SLATE,.39,.2,STEEL,True)
                for d in (-4.,0.,4.):
                    box(rad,0,116.,d+.32,2.05,3.94,.64,ALLOY,.3,base=True)


def rotor():
    with section("PhaseRotor"):
        # A separate race under the stator. Both inner rings rotate about
        # the Z axis. The aperture remains clear at every encoder position.
        s = plane(ORIGIN)
        lathe(s,[(93.62,-8.13),(93.62,8.13),(92.77,9.21),
                 (91.11,9.21),(90.26,7.32),(90.26,-7.32),
                 (91.11,-9.21),(92.77,-9.21),(93.62,-8.13)],
              [CARBON,ALLOY,WHITE,STEEL,BLUE,STEEL,WHITE,ALLOY],192,curved=False)
        for side in (-1,1):
            s = plane(ORIGIN,X*side,Y,Z*side)
            for i in range(36):
                a = tau*i/36
                end = a+tau/36.
                ring(s,0,0,9.28,92.78,1.56,LAMP if i%9==0 else PHOSPHOR,8,a+.015,end-.015)
                ring(s,0,0,9.33,93.31,.24,ALLOY,8,a+.007,end-.007)
                for off in (-1,1):
                    mid = a+.011+off*.003
                    ring(s,0,0,9.38,92.69,1.24,BLACK,2,mid-.0012,mid+.0012)
        for k in (-1,1):
            for i in range(36):
                a = tau*i/36
                lathe(s,[(90.17,4.1*k+1.),(90.17,4.1*k-1.)],PHOSPHOR,6,a+.015,a+tau/36.-.015)
        for i in range(36):
            a = tau*i/36.
            axis = Vector((cos(a),sin(a),0))
            q = plane(ORIGIN,Vector((sin(a),-cos(a),0)),-Z,-axis)
            for k in range(5):
                x = (k-2)*2.5
                stripe(q,(x-.83,-1.7),(x+.54,1.7),-89.99,.64,ALLOY if k!=2 else ICE)


def beacon_arm(a,index):
    # Four bridges are attached to reinforced hardpoints. The light is an
    # actual recessed lens surrounded by a sunshade and two staggered bezels.
    q = local(a)
    for k in (-1,1):
        for d in (-1,1):
            rod(q(k*5.5,109.,d*3.4),q(k*3.,151.,d*3.4),.84,STEEL,8)
            for i in range(5):
                y = 110.+i*7.
                f = 1. if i%2 else -1.
                rod(q(k*4.49,y,d*3.21*f),q(k*4.49,y+7.,-d*3.21*f),.39,ALLOY,6)
            rod(q(2.21*k,110.,3.72*d),q(2.21*k,144.,3.72*d),.52,WARM,8)
    for y in [115.1,128.,142.28]:
        box(q,0,y,5.91,12.6,2.38,11.82,AMBER,.61,.36,ALLOY,True)
    box(q,0.,131.,2.46,5.1,34.45,4.92,BLUE,1.08,.46,STEEL,True)
    for side in (-1,1):
        s = local(a,side)
        for i in range(6):
            fill(s,rect(0,116.3+i*4.38,2.55,3.83,.21),2.52,SLATE)
        box(s,0,151.,7.2,17.1,15.78,7.23,WHITE,4.4,.74,CARBON)
        box(s,0,151.,7.38,14.4,14.4,.28,AMBER,4.2,.12,STEEL)
        head = radial_frame(s(0,151.,7.32),Z*side)
        lathe(head,[(6.63,0),(6.37,1.18),(5.84,1.68),(5.,1.68),(4.18,.245)],
              [ALLOY,BLUE,STEEL,CARBON],24)
        disc(head,0,0,.26,4.24,LENS,26)
        ring(head,0,0,.47,4.,1.05,PHOSPHOR,26)
        disc(head,0,0,.38,2.48,NEON,24)
        for i in range(8):
            b = i*tau/8
            f = Vector((cos(b),sin(b)))
            disc(head,5.52*f.x,5.52*f.y,1.74,.23,BLACK,6)
        for offset in (-1,1):
            for i in range(3):
                fill(s,rect(offset*7.61,149.+1.78*i,1.,1.37),7.28,
                     (PORT if index%2 else STBD) if i==0 else BLUE)
            box(s,offset*3.96,120.45,5.44,2.24,10.43,1.84,WHITE,.76,.31)
            stripe(s,(offset*3.96,116.9),(offset*3.96,123.51),5.51,.59,BLUE)


def habitat():
    s = plane(ORIGIN)
    # Pressure hull and its attachment neck. The outer wing assemblies
    # match the existing 57 x 32 m radiator collision panels at z = -7.
    box(s,0,-115.,5.42,19.5,12.,13.4,SLATE,1.88,1.06,STEEL,True)
    box(s,0,-131.,8.26,57.,25.45,27.23,PORCELAIN,4.42,1.52,CARBON,True)
    box(s,0,-133.7,10.,60.1,13.4,4.,BLUE,3.17,.54,ALLOY,True)
    box(s,0,-124.9,10.84,49.,5.81,3.78,SLATE,1.51,.43,STEEL,True)
    for j in range(27):
        x = (j-13)*1.67
        for y in (-124.12,-125.92):
            fill(s,rect(x,y,1.36,1.37,.22),10.95,BLACK)
            fill(s,rect(x,y,1.01,1.04,.10),11.03,
                 rng.choice([ICE,NEON,WARM,BLUE,LAMP,BLACK]))
    for side in (-1,1):
        for j in range(3):
            x = side*(15.6+4.82*j)
            box(s,x,-133.64,10.98,4.36,9.37,1.33,CLOUD,.66,.217)
            vents(s,x,-133.64,11.03,3.35,7.4,9)
        rod(s(side*21.,-129.,-7.),s(side*102.,-129.,-7.),2.39,STEEL,10)
        for x in (31.,42.,53.,64.,75.,86.,97.):
            rod(s(side*x,-129.,-7.),s(side*(x+3.),-129.,-7.),2.94,WARM,8)
        for dx in (-8.,8.):
            rod(s(side*19.,-138.,-7.+dx),s(side*52.,-129.,-7.),.56,ALLOY,8)
        box(s,side*83.,-142.,-5.67,56.92,31.9,2.65,STEEL,.35,.29,ALLOY,True)
        for direction in (-1,1):
            q = plane((side*83.,-142.,-7.),X*direction,Y,Z*direction)
            for j in range(7):
                x = (j-3)*7.94
                for m in (-1,1):
                    box(q,x,7.68*m,1.43,7.37,14.81,.14,BLACK,.33)
                    for k in range(12):
                        y = m*(.996+1.195*k)
                        fill(q,rect(x,y,7.05,1.087,.17),1.497,PANEL_GLASS,
                             rng.uniform(.47,.96))
                    for f in (-1,1):
                        stripe(q,(x+f*1.74,1.*m),(x+f*1.74,14.46*m),1.536,.087,WARM)
                box(q,x,-.01,1.77,7.74,.477,.44,ALLOY,.12)
                if j%2==0: fill(q,rect(x,0,1.84,.36),1.82,LAMP)
        # High-gain dishes above the outer ends of the yoke.
        antenna = s(side*44.,-124.,-6.)
        rod(antenna-Y*5,antenna+Y*2.7,.64,STEEL,10)
        rod(antenna+Y*2.,antenna+Y*4.,1.39,AMBER,10)
        boresight = Vector((.21*side,.17,1.)).normalized()
        bowl = radial_frame(antenna+Y*4.,boresight)
        lathe(bowl,[(.41,-1.31),(3.,-.6),(5.2,.51),(6.7,1.84),
                    (6.65,2.14),(5.16,.83),(3.,-.21),(.34,-.67)],
              [CARBON,ALLOY,SLATE,AMBER,CLOUD,WHITE,PORCELAIN],24)
        for i in range(3):
            rod(bowl(cos(i*tau/3)*6.5,sin(i*tau/3)*6.5,2.),bowl(0.,0.,5.88),.104,STEEL,6)
        rod(bowl(0,0,4.35),bowl(0,0,6.17),.52,LAMP,10)
    badge(s,-9.,-133.81,10.28,5.77,AMBER)
    letters(s,"RELAY",3.17,-132.75,10.46,3.83,WHITE,.71,.139)
    letters(s,"MERIDIAN",3.17,-136.88,10.52,1.415,CLOUD,.69,.137)
    for i in range(17):
        fill(s,rect((i-8)*2.34,-141.92,1.32,.56),8.43,AMBER if i%2 else SLATE)


def export():
    sc.name = "Meridian Relay 07"
    vertices, faces = [],[]
    for b in batches:
        start = len(vertices)
        vertices.extend(b.v)
        faces.extend(tuple(start+i for i in q) for q in b.f)
        b.mesh()
    tree = BVHTree.FromPolygons(vertices,faces)
    # Through the bore, 720 rays at multiple radii. Then confirm that every
    # metre of the collision band meets a real piece of armored structure.
    for i in range(180):
        x,y = cos(tau*i/180),sin(tau*i/180)
        for radius in (0.,43.,77.,89.4):
            assert not tree.ray_cast((x*radius,y*radius,24.),-Z,55.)[0],(i,radius)
        assert tree.ray_cast((x*102.,y*102.,24.),-Z,55.)[0] is not None, i
    print("Bore and stator validated with 900 axial rays.")
    ambient_bake(tree)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                area.spaces.active.region_3d.view_distance = 352.
                area.spaces.active.clip_end = 2000.
    bpy.ops.export_scene.gltf(
        filepath=str(OUT),export_format="GLB",export_vertex_color="ACTIVE",
        export_texcoords=True,export_yup=True,export_normals=True,export_cameras=False,
        export_lights=False,export_animations=False,export_apply=True)
    raw = OUT.read_bytes()
    doc = json.loads(raw[20:20+struct.unpack_from("<I",raw,12)[0]])
    groups = [pr for m in doc["meshes"] for pr in m["primitives"]]
    triangles = sum(doc["accessors"][p["indices"]]["count"]//3 for p in groups)
    assert len(doc["meshes"])==len(batches)
    assert all("COLOR_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in groups)
    assert triangles<220000 and len(groups)<64
    print("Relay",len(raw),"bytes",triangles,"triangles",len(groups),"surfaces")
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND),compress=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(OUT))
    parts = [o for o in bpy.data.objects if o.type=="MESH"]
    assert {ob.name for ob in parts} == {b.name for b in batches}
    for obj in parts: assert not obj.data.validate(verbose=True),obj.name
    print("Relay round trip OK",len(parts),"parts",sum(len(o.data.polygons) for o in parts),"triangles")


if __name__=="__main__":
    stator()
    rotor()
    with section("RelayOperations"):
        for i in range(4): beacon_arm(pi*.25+i*pi*.5,i)
        habitat()
    export()
