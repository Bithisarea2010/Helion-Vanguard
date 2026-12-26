"""Tycho seated Pathfinder for the survey exterior. All dimensions in metres.

From the game root with Blender 5.2:
  blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/survey_pilot.py
  Append -- --preview /absolute/dir for the isolated and installed canopy stills.

Place SurveyPilot at ship identity, as a sibling of the survey model. Display
only with a seated pilot in exterior view. The flight deck retains its own view
and hides this complete pod. The original Pathfinder rig supplies genuine joint
geometry, posed before baking a single static mesh. All controls, chair, floor
rails, coaming and restraint structure originate here. No armature, animations,
light, canopy, cabin or ship are included in the exported GLB.
"""
import argparse
import json
from math import cos,sin,tau,radians
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory

import bpy
from mathutils import Matrix,Vector
from mathutils.bvhtree import BVHTree

if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a separate background job with --factory-startup.")

ROOT = Path(__file__).resolve().parents[1]
ASSET = ROOT/"assets"/"models"/"explore"
OUT = ASSET/"survey_pilot.glb"
HULLS = ("wasp","hammer","raptor","specter","paladin","peregrine","aegis")
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--preview",type=Path)
parser.add_argument("--views",nargs="+",default=["seat","gloves","canopy","bow"])
parser.add_argument("--vanguard",type=Path,default=ASSET/"vanguard_survey.glb")
parser.add_argument("--check-only",action="store_true")
parser.add_argument("--reimport",action="store_true")
parser.add_argument("--quick",action="store_true")
parser.add_argument("--fit-only",action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
EYE = Vector((0,.485,-3.80))
X,Y,Z = [Vector(v) for v in ((1,0,0),(0,1,0),(0,0,1))]
SIDES = ((-1,"Left"),(1,"Right"))


def bl(v):
    return Vector((v[0],-v[2],v[1]))


def game(v):
    return Vector((v[0],v[2],-v[1]))


def pretty(v):
    return tuple(round(f,5) for f in v)


def local(obj,p):
    return game(obj.matrix_world @ bl(p))


def grasp(crew,side,k):
    """Wrap the actual gloved phalanges around a 31.4 mm hand controller."""
    for i,(tag,length) in enumerate(zip(("Index","Middle","Ring","Little"),(.084,.092,.087,.071))):
        obj = crew[side+tag]
        original = obj.matrix_local.copy()
        pivot = game(obj.location)
        flex = .031+.0038*i
        for v in obj.data.vertices:
            p = game(v.co)
            # Invert the relaxed centreline and align each cross-section with
            # its new tendon angle. Preserve fingertip padding and knuckle caps.
            t = max(0.,min(1.021,-p.y/length))
            for _ in range(3):
                t = max(0.,min(1.021,-p.y/length+.101*t*t*t))
            wall = k*p.x+flex*t**1.85
            bend = .178+.053*i+(.038*i+2.274)*t
            a = min(1.,t/.38)
            radius = .0283+.0142*(1.-a*a*(3.-2.*a))+wall
            wrapped = Vector((k*(-.044+radius*cos(bend)),-.075-radius*sin(bend),
                              pivot.z+p.z))
            natural = game(original@v.co)
            u = min(1.,t/.297)
            v.co = original.inverted()@bl(natural.lerp(wrapped,u*u*(3.-2.*u)))
        obj.data.update()


def pilot():
    bpy.ops.import_scene.gltf(filepath=str(ASSET/"pathfinder_suit.glb"),merge_vertices=True)
    crew = dict((obj.name,obj) for obj in bpy.context.scene.objects)
    def turn(part,x=0.,y=0.,z=0.):
        obj = crew[part]
        obj.rotation_mode = "QUATERNION"
        obj.rotation_quaternion = (Matrix.Rotation(radians(y),3,"Z") @
                                   Matrix.Rotation(radians(x),3,"X") @
                                   Matrix.Rotation(radians(z),3,(0,-1,0))).to_quaternion()
    turn("Torso",8)
    turn("Neck",-10,-3)
    for k,side in SIDES:
        turn(side+"Leg",79,-k*4,k*2.)
        turn(side+"Knee",-61.)
        turn(side+"Ankle",-11.)
        turn(side+"Arm",29,k*5,k*4)
        turn(side+"Elbow",52,k*5)
        turn(side+"Wrist",1,-k*5)
        for i,key in enumerate(("Index","Middle","Ring","Little")):
            turn(side+key,0.,0.,-k*(32.+i*2.7))
        turn(side+"Thumb",6.,k*14,-k*13.)
    bpy.context.view_layer.update()
    offset = EYE-local(crew["Neck"],(0,.157,-.059))
    crew["Pathfinder"].location += bl(offset)
    bpy.context.view_layer.update()
    assert (local(crew["Neck"],(0,.157,-.059))-EYE).length<.000005
    for name in ("Neck","Torso","Pelvis","LeftElbow","LeftWrist","LeftAnkle","LeftKnee"):
        obj = crew[name]
        pts = [game(obj.matrix_world@v.co) for v in obj.data.vertices]
        print("CREW",name,pretty(local(obj,(0,0,0))),"extent",
              *[pretty(fn(p[i] for p in pts) for i in range(3)) for fn in (min,max)],flush=True)
    for k,side in SIDES:
        print("PALM",side,pretty(local(crew[side+"Wrist"],(-k*.044,-.075,0))))
    for k,side in SIDES:
        grasp(crew,side,k)
    # Preserve the visor and its seals. Simplify the mostly enclosed boots and
    # limbs more than the gloves, chest and helmet, retaining material borders.
    for obj in crew.values():
        if obj.type!="MESH":
            continue
        n = obj.name
        if n=="Neck":
            continue
        ratio = (.56 if n.endswith(("Knee","Leg","Ankle")) else
                 .82 if n.endswith(("Elbow","Arm")) else .86)
        mod = obj.modifiers.new("Fitted shell","DECIMATE")
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.context.view_layer.update()
    m = crew["Neck"].data
    print("LAYERS",[(a.name,a.data_type,a.domain) for a in m.color_attributes],
          [a.name for a in m.uv_layers],flush=True)
    return crew


if args.fit_only:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    pilot()
    raise SystemExit(0)


def tint(name,metal,rough,light=0.):
    m = bpy.data.materials.new("Tycho | "+name)
    m.use_backface_culling = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    vc = m.node_tree.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Color"
    m.node_tree.links.new(vc.outputs["Color"],p.inputs["Base Color"])
    if light:
        m.node_tree.links.new(vc.outputs["Color"],p.inputs["Emission Color"])
        p.inputs["Emission Strength"].default_value = light
    return m


def finishes():
    global jet,basalt,grip,pad,powder,metal,stone,silver,dark,white,ivory
    global gold,amber,scarlet,ice,light,readout,honey
    shell = tint("frame",.386,.321)
    weave = tint("restraint",.041,.712)
    screen = tint("filter",.117,.18)
    lamp = tint("instrument",.055,.248,1.81)
    jet = shell,(.008,.014,.025)
    basalt = shell,(.042,.061,.092)
    grip = weave,(.012,.024,.035)
    pad = weave,(.08,.111,.134)
    powder = shell,(.131,.181,.22)
    metal = shell,(.228,.264,.316)
    stone = weave,(.216,.249,.265)
    silver = shell,(.441,.507,.53)
    dark = screen,(.003,.014,.026)
    white = shell,(.721,.746,.748)
    ivory = weave,(.601,.559,.468)
    gold = shell,(.612,.297,.073)
    amber = shell,(.969,.293,.036)
    scarlet = shell,(.743,.062,.015)
    ice = lamp,(.026,.653,.892)
    light = lamp,(.96,.901,.644)
    readout = lamp,(.009,.178,.277)
    honey = lamp,(1.,.276,.03)


class Panel:
    def __init__(self,pos,rx=0.,ry=0.,rz=0.):
        self.p = Vector(pos)
        self.r = (Matrix.Rotation(radians(ry),3,"Y") @
                  Matrix.Rotation(radians(rx),3,"X") @
                  Matrix.Rotation(radians(rz),3,"Z"))
        self.u,self.v,self.n = self.r@X,self.r@Y,self.r@Z

    def __call__(self,x=0.,y=0.,z=0.):
        return self.p+self.u*x+self.v*y+self.n*z


class Pod:
    def __init__(self):
        self.p = []
        self.faces = []
        self.paint = []
        self.smooth = []
        self.indices = {}

    def index(self,v):
        key = tuple(v)
        if key not in self.indices:
            self.indices[key] = len(self.p)
            self.p.append(Vector(v))
        return self.indices[key]

    def face(self,points,n,m,g=1.,smooth=False):
        a,b,c = points[:3]
        if (b-a).cross(c-a).dot(n)<0:
            points = points[::-1]
        self.faces.append([self.index(v) for v in points])
        self.paint.append((m[0],tuple(v*g for v in m[1])))
        self.smooth.append(smooth)

    def mesh(self):
        me = bpy.data.meshes.new("SurveyPilot")
        me.from_pydata([bl(p) for p in self.p],[],self.faces)
        assert not me.validate(verbose=True)
        me.update()
        mats = list(dict.fromkeys(m for m,c in self.paint))
        for m in mats:
            me.materials.append(m)
        me.uv_layers.new(name="UVMap")
        vc = me.color_attributes.new(name="Color",type="BYTE_COLOR",domain="CORNER")
        uv = me.uv_layers[0]
        for poly,(m,c),curved in zip(me.polygons,self.paint,self.smooth):
            poly.material_index = mats.index(m)
            poly.use_smooth = curved
            n = game(poly.normal)
            axis = max(range(3),key=lambda j:abs(n[j]))
            for i in poly.loop_indices:
                p = self.p[me.loops[i].vertex_index]
                uv.data[i].uv = p[(axis+1)%3],p[(axis+2)%3]
                vc.data[i].color = (*c,1.)
        o = bpy.data.objects.new(me.name,me)
        bpy.context.scene.collection.objects.link(o)
        return o


def padbox(s,x,y,d,w,h,depth,m,c=.009,b=.003,edge=None):
    """Chamfered box with its visible face at depth d along the outward normal."""
    c = min(c,min(w,h)*.438)
    b = min(b,c*.84,depth*.448)
    def ring(inset,z):
        a,v = w*.5-inset,h*.5-inset
        r = c-inset*.414
        return [s(x+u,y+t,z) for u,t in ((-a+r,-v),(a-r,-v),(a,-v+r),(a,v-r),
                                         (a-r,v),(-a+r,v),(-a,v-r),(-a,-v+r))]
    cap = ring(b,d)
    rim = ring(0,d-b)
    base = ring(0,d-depth)
    pod.face(cap,s.n,m)
    pod.face(base,-s.n,edge or m,.811)
    for i in range(8):
        n = (rim[i]-rim[i-1]).cross(s.n).normalized()
        pod.face([rim[i-1],base[i-1],base[i],rim[i]],n,edge or m,.847)
        if b:
            pod.face([cap[i-1],rim[i-1],rim[i],cap[i]],s.n+n,m,.957)


def patch(s,x,y,z,w,h,m):
    pod.face([s(x+u*w*.5,y+v*h*.5,z) for u,v in ((-1,-1),(1,-1),(1,1),(-1,1))],s.n,m)


def rod(a,b,r,m,n=10,end=None):
    a,b = Vector(a),Vector(b)
    d = (b-a).normalized()
    u = d.orthogonal().normalized()
    v = d.cross(u)
    rings = []
    for p,radius in ((a,r),(b,end or r)):
        rings.append([p+radius*(u*cos(tau*j/n)+v*sin(tau*j/n)) for j in range(n)])
    A,B = rings
    pod.face(A,-d,m,.74)
    pod.face(B,d,m)
    for i in range(n):
        pod.face([A[i-1],B[i-1],B[i],A[i]],A[i]+A[i-1]-a*2,m,.927,True)


def cable(points,r,m,n=8):
    for a,b in zip(points,points[1:]):
        rod(a,b,r,m,n)


def stud(s,x,y,d,r=.004):
    rod(s(x,y,d-.001),s(x,y,d+.0016),r,metal,7)
    patch(s,x,y,d+.00174,1.35*r,.312*r,jet)


def footprints(crew):
    floor = Panel((0,-1.025,-4.099),rx=-90)
    padbox(floor,0.,0.,.042,1.538,1.776,.042,basalt,.167,.017,jet)
    padbox(floor,0.,0.,.049,1.452,1.681,.019,grip,.149,.007,metal)
    padbox(floor,0.,-.319,.194,.568,.613,.148,powder,.071,.016,jet)
    padbox(floor,0.,-.319,.214,.526,.58,.033,jet,.062,.011)
    rod(floor(0,-.319,.2),floor(0,-.319,.538),.181,metal,16)
    rod(floor(0,-.319,.272),floor(0,-.319,.461),.195,jet,16)
    rod(floor(0,-.319,.446),floor(0,-.319,.466),.197,amber,16)
    padbox(floor,0.,-.319,.623,.581,.493,.137,basalt,.061,.013,metal)
    padbox(floor,0.,-.218,.686,.52,.623,.066,jet,.063,.017)
    padbox(floor,0.,-.218,.732,.486,.598,.069,pad,.065,.022,grip)
    for k,side in SIDES:
        padbox(floor,k*.623,0.,.071,.153,1.427,.024,jet,.021,.005)
        padbox(floor,k*.623,0.,.078,.092,1.398,.012,metal,.018,.004)
        padbox(floor,k*.623,0.,.082,.041,1.379,.012,basalt,.009,.002)
        for i in range(8):
            stud(floor,k*.623,-.632+.181*i,.084,.013)
        for i in range(4):
            patch(floor,k*.392,-.499+.069*i,.051,.127,.039,amber if i<2 else powder)
        foot = crew[side+"Ankle"]
        pivot = local(foot,(0,-.107,-.048))
        step = Panel(pivot,rx=-83,ry=-4*k)
        padbox(step,0.,0.,-.001,.223,.384,.050,basalt,.038,.013,metal)
        padbox(step,0.,0.,.003,.192,.362,.014,grip,.026,.004)
        for j in range(8):
            patch(step,0.,.044*j-.152,.0032,.178,.007,jet)
        for h in (-1,1):
            rod(pivot+X*(h*.077)-Y*.04,pivot+X*(h*.091)-Y*.227+Z*.083,.018,metal)
        padbox(floor,k*.187,.269,.085,.293,.458,.046,basalt,.028,.011)


def chair():
    # The shoulders lock into a reinforced frame around the PLSS. The pillow
    # sits higher and projects further forward to meet the occipital shell.
    back = Panel((0,.128,-3.436),rx=-7,ry=180)
    padbox(back,0.,0.,.019,.892,1.079,.145,basalt,.112,.025,jet)
    padbox(back,0.,0.,.044,.806,1.039,.042,powder,.085,.011,metal)
    padbox(back,0.,.018,.066,.622,.927,.038,grip,.073,.013)
    padbox(back,0.,.421,.086,.491,.255,.077,metal,.064,.012)
    padbox(back,0.,.423,.219,.411,.209,.143,jet,.046,.017)
    padbox(back,0.,.417,.237,.364,.194,.042,pad,.047,.015)
    for k,_ in SIDES:
        padbox(back,k*.369,.008,.136,.104,.827,.12,jet,.036,.009,metal)
        padbox(back,k*.379,.015,.151,.078,.584,.049,grip,.026,.008)
        padbox(back,k*.322,.32,.161,.132,.197,.16,metal,.032,.011,basalt)
        padbox(back,k*.317,.327,.258,.128,.16,.111,jet,.031,.009)
        padbox(back,k*.317,.334,.272,.103,.119,.024,powder,.022,.005)
        patch(back,k*.317,.377,.2726,.068,.011,amber)
        for i in range(3):
            patch(back,k*.317,.301+.017*i,.2726,.06,.008,jet)
        for j in (-1,1):
            stud(back,k*.347,.326+j*.046,.273,.005)
        padbox(back,k*.216,.421,.196,.059,.241,.179,powder,.02,.009,jet)
        padbox(back,k*.218,.423,.244,.056,.199,.08,grip,.023,.009)
        padbox(back,k*.216,.457,.252,.029,.094,.012,amber,.007,.003)
        patch(back,k*.216,.478,.2524,.02,.039,light)
        rod(back(k*.414,-.374,.041),back(k*.414,.238,.042),.028,metal)
        for i in range(5):
            rod(back(k*.414,-.292+i*.127,.041),back(k*.414,-.274+i*.127,.041),.032,jet)
        # Flexible coolant jumpers around the side bolsters.
        cable([back(k*.241,.255,.071),back(k*.276,.211,.165),
               back(k*.281,.133,.206),back(k*.314,.036,.149),
               back(k*.351,-.071,.157),back(k*.385,-.171,.157)],.013,grip)
        side = Panel((k*.402,-.181,-3.823),ry=90*k)
        padbox(side,0.,0.,.037,.725,.248,.111,jet,.059,.014)
        padbox(side,0.,0.,.043,.613,.194,.03,powder,.035,.01,metal)
        padbox(side,0.,.015,.057,.571,.091,.022,basalt,.026,.007)
        for j in range(5):
            patch(side,-.218+.048*j,.015,.0576,.021,.06,grip)
        patch(side,.171,.014,.0576,.141,.02,amber)
        for h in (-1,1):
            stud(side,h*.267,-.064,.044,.008)
    # Louvered heat shield and reserve bottle couplers behind the seat.
    rear = Panel((0,.09,-3.214),rx=7)
    padbox(rear,0.,0.,0.,.601,.872,.113,basalt,.087,.016)
    padbox(rear,0.,.066,.017,.527,.661,.031,powder,.047,.012)
    padbox(rear,0.,.121,.029,.411,.393,.021,jet,.031,.007)
    for j in range(9):
        patch(rear,0.,-.011+j*.034,.03,.353,.017,metal if j%2 else basalt)
    for k,_ in SIDES:
        rod(rear(k*.331,-.29,-.024),rear(k*.331,.253,-.024),.057,white,16)
        for y in (-.212,.179):
            rod(rear(k*.331,y,-.024),rear(k*.331,y+.033,-.024),.06,jet,16)
        rod(rear(k*.331,.253,-.024),rear(k*.331,.291,-.024),.046,metal,12,.028)
        rod(rear(k*.331,.291,-.024),rear(k*.331,.32,-.024),.023,gold)
        rod(rear(k*.331,.32,-.024),rear(k*.331,.344,-.024),.028,scarlet)


def sidesticks(crew):
    for k,side in SIDES:
        wrist = crew[side+"Wrist"]
        # The grip axis runs through the opposition arc of each independent
        # finger. The stem and guard are anchored clear of the bent knees.
        p = local(wrist,(-k*.044,-.075,0))
        up = (local(wrist,(-k*.044,-.075,-.084))-p).normalized()
        rod(p-up*.073,p+up*.061,.0157,grip,14)
        rod(p-up*.076,p-up*.059,.022,jet,12)
        rod(p+up*.056,p+up*.08,.023,powder,12)
        rod(p+up*.08,p+up*.084,.019,jet,12)
        rod(p+up*.084,p+up*.09,.009,scarlet if k>0 else amber)
        rod(p+up*.058,p+up*.061,.0234,gold,12)
        rod(p+up*.0765,p+up*.079,.0235,jet,12)
        rod(p-up*.068,p-up*.065,.0224,amber,12)
        cable([p+up*.067,p+up*.064-Z*.023,p+up*.043-Z*.03],.0057,jet)
        rod(p+up*.051-Z*.029,p+up*.039-Z*.03,.0058,scarlet)
        end = p-up*.064
        anchor = Vector((.405*k,-.098,-4.29))
        cable([end,end-Y*.035,anchor],.014,metal)
        rod(anchor-X*.026,anchor+X*.026,.042,jet,12)
        rod(anchor-X*.011,anchor+X*.011,.044,gold,12)
        rod(anchor,Vector((k*.421,-.135,-4.575)),.034,jet,12)
        for j in range(3):
            a = anchor.lerp(Vector((k*.421,-.135,-4.575)),.29+.082*j)
            rod(a,a-Z*.011,.037,metal)
        # A soft elbow rest and support spar rising off the acceleration seat.
        arm = Panel((k*.32,-.091,-3.937),rx=-90)
        padbox(arm,0.,0.,.006,.17,.317,.082,jet,.033,.011)
        padbox(arm,0.,0.,.017,.143,.291,.037,grip,.035,.012)
        padbox(arm,0.,0.,.021,.096,.268,.012,pad,.023,.004)


def readouts(s,width=.304):
    padbox(s,0.,0.,0.,width,.217,.061,jet,.018,.006,metal)
    padbox(s,0.,0.,.007,width-.039,.185,.021,powder,.011,.003)
    padbox(s,0.,0.,.014,width-.061,.159,.012,dark,.007,.002)
    patch(s,0.,.069,.0143,width-.082,.006,ice)
    for j in range(5):
        h = (.058,.027,.049,.043,.039)[j]
        x = -.094+.017*j
        patch(s,x,-.003,.0143,.009,.087,readout)
        patch(s,x,-.047+h*.5,.0147,.005,h,honey if j==3 else ice)
    for i in range(8):
        patch(s,.042,.044-.012*i,.0147,.117 if i%2 else .081,.003,readout if i%3 else light)
    for k,_ in SIDES:
        for i in range(5):
            padbox(s,k*(width*.5-.014),-.076+.036*i,.011,.016,.018,.014,grip,.003,.001)
            patch(s,k*(width*.5-.014),-.076+.036*i,.0113,.009,.004,white if i>0 else honey)
        stud(s,k*width*.334,-.099,.002,.003)


def coaming():
    # Three-panel glare shield. View from the pilot to the horizon passes above
    # the rim. A lower tablet projects back toward the two hand controllers.
    ledge = Panel((0.,-.044,-4.688),rx=-14)
    padbox(ledge,0.,0.,.008,1.35,.429,.229,jet,.071,.016,basalt)
    padbox(ledge,0.,.01,.036,1.243,.334,.071,powder,.054,.012,basalt)
    padbox(ledge,0.,.009,.053,1.121,.285,.032,basalt,.038,.009,jet)
    padbox(ledge,0.,.184,.102,1.132,.073,.244,jet,.023,.009,grip)
    patch(ledge,0.,.172,.103,.588,.004,readout)
    readouts(Panel(ledge(0.,.02,.124),rx=-14),.346)
    for k,_ in SIDES:
        display = Panel(ledge(k*.355,.022,.141),rx=-14,ry=-k*16)
        readouts(display)
        arm = Panel((k*.591,-.061,-4.104),rx=-71,ry=-k*12)
        padbox(arm,0.,0.,0.,.238,.773,.188,basalt,.052,.016,jet)
        padbox(arm,0.,0.,.016,.205,.696,.047,powder,.036,.009)
        padbox(arm,0.,.113,.031,.151,.348,.036,jet,.024,.009)
        for j in range(6):
            for i in range(3):
                x = (i-1)*.044
                y = .211-.041*j
                padbox(arm,x,y,.042,.037,.031,.021,metal if j!=3 else amber,.006,.003)
                patch(arm,x,y+.002,.043,.017,.006,ice if (i+j)%4==0 else jet)
        padbox(arm,0.,-.187,.031,.134,.192,.019,basalt,.015,.004)
        padbox(arm,0.,-.167,.039,.037,.154,.015,jet,.012,.003)
        padbox(arm,0.,-.112,.061,.099,.063,.041,amber,.012,.004)
        patch(arm,0.,-.117,.0614,.071,.008,jet)
        rod(arm(0,.271,-.081),Vector((k*.558,-.184,-4.729)),.064,jet)
        rod(arm(0.,-.089,-.09),Vector((k*.619,-.952,-4.003)),.056,metal)
        rod((k*.516,-.186,-4.718),(k*.565,-.923,-4.327),.043,powder)
        # Wedge-shaped outer coaming, layered warning strips, pitot louvers.
        shield = Panel((k*.531,-.015,-4.915),rx=9,ry=180-k*12)
        padbox(shield,0.,0.,0.,.393,.336,.182,basalt,.061,.014,jet)
        padbox(shield,0.,.02,.018,.308,.213,.042,powder,.039,.011)
        padbox(shield,0.,.02,.033,.261,.119,.022,jet,.014,.003)
        for i in range(6):
            patch(shield,-.094+i*.038,.021,.0337,.018,.087,metal)
        patch(shield,0.,-.113,.002,.165,.014,amber)
        for h in (-1,1):
            stud(shield,.131*h,-.102,.003,.006)
    forward = Panel((0.,-.011,-4.946),rx=9,ry=180)
    padbox(forward,0.,0.,.003,.749,.384,.176,basalt,.061,.014)
    padbox(forward,0.,.038,.017,.661,.204,.043,jet,.041,.011)
    padbox(forward,0.,.038,.024,.581,.146,.039,powder,.028,.007)
    patch(forward,0.,.038,.0245,.468,.011,readout)
    patch(forward,0.,.038,.025,.146,.011,ice)
    for k,_ in SIDES:
        patch(forward,k*.263,.038,.025,.016,.072,amber)


def patina(s,x,y,d,w,seed):
    # Bright breaks in rubbed black paint and the tiny dark chips behind them.
    for i in range(13):
        t = sin((i+seed)*41.1)*.477
        q = cos(17.31*i+seed)
        h = .0011+.0017*abs(q)
        a,b = x+t*w,y+q*.004
        patch(s,a,b,d+.00019,.009+abs(q)*.015,h,metal if i%4 else silver)
        if i%3==0:
            patch(s,a+.005,b-.002,d+.00031,.014,h*.56,jet)


def structure():
    # The forward tray sits beyond Tycho's pressure sill. A raised instrument
    # bridge spans the sill without occupying the walking cabin or the sightline.
    nose = Panel((0.,-.162,-6.152),rx=-90)
    padbox(nose,0.,0.,0.,3.124,1.574,.426,basalt,.253,.031,jet)
    padbox(nose,0.,0.,.019,3.027,1.503,.032,powder,.244,.011)
    padbox(nose,0.,0.,.042,2.962,1.454,.031,jet,.223,.009)
    padbox(nose,0.,.052,.073,.758,1.162,.041,basalt,.131,.013,metal)
    padbox(nose,0.,.09,.089,.602,.925,.029,powder,.077,.009)
    padbox(nose,0.,.091,.103,.477,.817,.021,jet,.061,.008)
    for i in range(14):
        padbox(nose,0.,-.237+i*.05,.118,.414,.027,.019,metal if i%5 else basalt,.006,.003)
    patina(nose,0.,.533,.09,.38,93)
    # Forward sighting shelf and shielded data buses either side of the centre.
    bridge = Panel((0.,.003,-5.195),rx=-90)
    padbox(bridge,0.,0.,.049,2.987,.792,.109,jet,.122,.021,basalt)
    padbox(bridge,0.,.013,.071,2.861,.719,.049,basalt,.104,.016,metal)
    padbox(bridge,0.,.031,.083,1.01,.528,.028,powder,.092,.008)
    padbox(bridge,0.,.011,.092,.907,.401,.018,jet,.075,.007)
    for j in range(7):
        patch(bridge,0.,-.107+.038*j,.093,.712,.018,basalt)
    # Rear arch traces the window post above and to either side of the pilot.
    for k,_ in SIDES:
        f = Panel((k*1.099,-.117,-4.317),rx=-90)
        padbox(f,0.,0.,0.,.938,1.552,.797,basalt,.082,.022,jet)
        padbox(f,0.,.01,.023,.896,1.509,.041,powder,.064,.011,metal)
        padbox(f,.015*k,0.,.041,.794,1.451,.03,jet,.059,.009)
        padbox(f,.316*k,0.,.117,.142,1.487,.091,basalt,.031,.011,metal)
        padbox(f,.312*k,0.,.129,.085,1.362,.023,grip,.021,.009)
        patch(f,.312*k,.058,.1297,.022,1.024,readout)
        for j in range(6):
            patch(f,.312*k,-.421+.171*j,.13,.013,.121,ice if j%3 else light)
        patina(f,.082*k,-.664,.043,.517,k*14)
        # Recessed fire-control, scanner and communications instrument racks.
        shelf = Panel((k*1.061,-.008,-4.222),rx=-88,ry=-4*k,rz=13*k)
        padbox(shelf,0.,0.,.049,.517,1.259,.192,jet,.073,.016)
        padbox(shelf,0.,0.,.062,.479,1.197,.033,powder,.054,.009)
        padbox(shelf,0.,.041,.074,.406,1.047,.022,basalt,.034,.007)
        readouts(Panel(shelf(0,.35,.129),rx=-73,rz=7*k),.358)
        padbox(shelf,0.,.008,.091,.337,.386,.033,jet,.025,.006)
        for i in range(4):
            for j in range(4):
                x,y = -.116+.076*i,-.107+.069*j
                padbox(shelf,x,y,.109,.066,.059,.026,metal if j!=2 else powder,.008,.003)
                patch(shelf,x,y-.009,.1096,.038,.009,grip)
                patch(shelf,x,y+.012,.1096,.049,.008,honey if i==3 and j==0 else
                      (ice if i==2 or j==3 else white))
        padbox(shelf,0.,-.317,.09,.356,.226,.041,grip,.023,.011)
        for i in range(3):
            x = -.116+.116*i
            rod(shelf(x,-.317,.086),shelf(x,-.317,.121),.039,metal,12)
            rod(shelf(x,-.317,.119),shelf(x,-.317,.133),.034,jet,12)
            patch(shelf,x,-.303,.1335,.008,.031,amber if i!=1 else ice)
        for j in range(6):
            stud(shelf,k*.218,-.394+j*.165,.065,.008)
        patina(shelf,0.,-.533,.063,.366,k*35)
        # Brushed rails carry into the throat of the nose electronics bay.
        padbox(nose,k*.878,-.021,.067,.856,1.161,.041,basalt,.103,.014)
        padbox(nose,k*.878,-.017,.087,.764,1.097,.031,powder,.087,.01)
        padbox(nose,k*.878,-.061,.099,.636,.866,.023,jet,.066,.009)
        for j in range(6):
            z = -.406+j*.137
            padbox(nose,k*.878,z,.121,.542,.113,.033,basalt,.016,.006)
            patch(nose,k*.817,z,.1216,.287,.008,metal)
            patch(nose,k*1.073,z,.1216,.041,.018,honey if j==2 else readout)
        patina(nose,k*.862,.46,.088,.481,k*73)
        padbox(nose,k*1.382,-.037,.101,.121,1.032,.073,powder,.027,.009)
        patch(nose,k*1.382,-.034,.102,.017,.876,amber)
        for h in (-1,1):
            stud(nose,k*1.382,h*.411,.104,.013)
        for x in (.427,1.316):
            cable([(k*x,-.061,-6.717),(k*x,-.039,-5.864),(k*x,.081,-5.427),
                   (k*x,.085,-5.021)],.022,metal)
        # Glare wedges over the pressure bulkhead and twin instrument rails.
        padbox(bridge,k*.948,0.,.108,.742,.561,.044,jet,.073,.013)
        padbox(bridge,k*.948,0.,.121,.657,.47,.022,powder,.043,.009)
        padbox(bridge,k*.948,.025,.142,.573,.329,.038,basalt,.039,.008)
        for i in range(10):
            patch(bridge,k*(.741+i*.047),.03,.1426,.023,.221,jet)
        patch(bridge,k*.954,-.192,.1214,.338,.013,amber)
        patina(bridge,k*.947,.203,.122,.371,44*k)
        # Two structural ribs at the window post. The clear central opening
        # can be seen over the raised helmet from a rear-quarter orbit.
        rib = [(k*1.436,.012,-3.734),(k*1.431,.574,-3.653),
               (k*1.218,.987,-3.624),(k*.862,1.243,-3.622),
               (k*.526,1.298,-3.622),(-k*.004,1.298,-3.622)]
        cable(rib,.064,basalt,10)
        cable([(x,y,z-.067) for x,y,z in rib],.022,metal)
        cable([(x,y-.026,z-.062) for x,y,z in rib[2:]],.011,readout)
        for i in range(1,len(rib)-1):
            p = Vector(rib[i])
            rod(p+Z*.064,p-Z*.071,.081,jet,10)
            rod(p-Z*.069,p-Z*.082,.063,powder,10)
            rod(p-Z*.081,p-Z*.092,.029,metal,10)
        # Padded sills and insulated inner shrouds around the acceleration chair.
        p = Panel((k*.715,-.438,-4.181),ry=k*90)
        padbox(p,0.,0.,.041,1.231,.627,.112,basalt,.103,.018)
        padbox(p,0.,0.,.054,1.101,.475,.034,powder,.07,.009)
        for j in range(5):
            patch(p,-.387+.188*j,0.,.0543,.157,.296,jet)
        patina(p,.01,.198,.0545,.89,k*63)
        # Insulated feed-throughs left and right of the removable seat.
        bulk = Panel((1.019*k,.387,-3.607),ry=180)
        padbox(bulk,0.,0.,.042,.992,1.586,.109,basalt,.117,.018,jet)
        padbox(bulk,0.,.093,.055,.896,1.286,.035,powder,.107,.008)
        padbox(bulk,0.,.093,.069,.826,1.218,.031,jet,.083,.012)
        for j in range(3):
            y = -.249+.372*j
            padbox(bulk,0.,y,.085,.741,.333,.028,basalt,.054,.009)
            padbox(bulk,k*.018,y,.094,.653,.26,.022,grip,.037,.006)
            patch(bulk,k*.289,y,.095,.017,.19,metal if j!=2 else amber)
            for i in range(4):
                patch(bulk,-k*.194,y-.071+.046*i,.096,.139,.013,jet)
            for h in (-1,1):
                stud(bulk,.322*h,y-.108,.086,.009)
        padbox(bulk,k*.428,.092,.121,.073,1.078,.119,jet,.021,.011)
        patch(bulk,k*.428,.096,.122,.018,.718,readout)
        for j in range(4):
            patch(bulk,k*.428,-.193+j*.196,.123,.012,.097,ice)
        side = Panel((1.421*k,.166,-4.384),rx=-89,rz=k*2)
        padbox(side,0.,0.,0.,.503,1.627,.116,jet,.083,.018)
        padbox(side,0.,0.,.013,.456,1.491,.028,basalt,.06,.008)
        padbox(side,0.,0.,.031,.368,1.401,.028,metal,.046,.008)
        padbox(side,0.,0.,.044,.327,1.334,.026,grip,.041,.008)
        for j in range(7):
            h = -.539+j*.178
            patch(side,0.,h,.045,.247,.121,basalt)
            patch(side,k*.079,h,.046,.017,.087,amber if j==2 else powder)
        patina(side,0.,.612,.0448,.27,k*44)
        rod(side(-k*.23,0.,-.118),side(-k*.23,0.,-.214),.061,metal)
    top = Panel((0.,1.001,-3.601),ry=180)
    padbox(top,0.,0.,.049,2.447,.571,.116,basalt,.137,.025,jet)
    padbox(top,0.,.043,.061,1.421,.328,.031,powder,.068,.011)
    padbox(top,0.,.043,.081,1.251,.239,.038,jet,.039,.013)
    patch(top,0.,.041,.082,.859,.017,readout)
    for k,_ in SIDES:
        patch(top,.49*k,.044,.083,.062,.091,amber)
        for j in range(4):
            patch(top,k*(.074+.094*j),.045,.084,.067,.013,ice)
    wall = Panel((0.,-.503,-4.773),rx=-7,ry=180)
    padbox(wall,0.,0.,.064,1.41,.917,.164,jet,.094,.014)
    padbox(wall,0.,-.096,.083,1.293,.634,.048,powder,.076,.013)
    padbox(wall,0.,-.096,.102,1.187,.563,.052,basalt,.054,.011)
    patina(wall,0.,.165,.103,.814,74)


def inspect(path):
    raw = path.read_bytes()
    size = struct.unpack_from("<I",raw,12)[0]
    doc = json.loads(raw[20:20+size])
    assert len(doc["meshes"])==len(doc["nodes"])==1
    assert not any(key in doc["nodes"][0] for key in ("rotation","translation","scale","matrix"))
    assert not any(key in doc for key in ("animations","lights","cameras","skins"))
    draws = doc["meshes"][0]["primitives"]
    assert all({"COLOR_0","POSITION","NORMAL"}<=p["attributes"].keys() for p in draws)
    count = sum(doc["accessors"][p["indices"]]["count"]//3 for p in draws)
    print("GLB",path.name,len(raw),"bytes",count,"triangles",len(draws),"surfaces",flush=True)
    print("MATERIAL",[(m["name"],m["pbrMetallicRoughness"].get("metallicFactor",1.)) for m in doc["materials"]])
    return count


def bake(path):
    global pod
    bpy.ops.wm.read_factory_settings(use_empty=True)
    crew = pilot()
    finishes()
    pod = Pod()
    footprints(crew)
    chair()
    sidesticks(crew)
    coaming()
    structure()
    active = pod.mesh()
    bpy.ops.object.select_all(action="DESELECT")
    for obj in [active,*crew.values()]:
        if obj.type=="MESH":
            obj.select_set(True)
    bpy.context.view_layer.objects.active = active
    bpy.ops.object.join()
    assert not active.data.validate(verbose=True)
    bpy.ops.object.select_all(action="DESELECT")
    active.select_set(True)
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",
                              export_vertex_color="ACTIVE",export_texcoords=True,
                              export_normals=True,export_yup=True,use_selection=True,
                              export_cameras=False,export_lights=False,export_animations=False)


def triangles(objects,glass=False):
    points,faces = [],[]
    for obj in objects:
        if obj.type!="MESH":
            continue
        me = obj.data
        start = len(points)
        points.extend(game(obj.matrix_world@v.co) for v in me.vertices)
        me.calc_loop_triangles()
        mask = ["canopy" in m.name for m in me.materials]
        faces.extend(tuple(start+i for i in t.vertices) for t in me.loop_triangles
                     if mask[t.material_index]==glass)
    return points,faces


def tree(objects,glass=False):
    pts,faces = triangles(objects,glass)
    return BVHTree.FromPolygons(pts,faces,all_triangles=True)


def import_file(p):
    old = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(p),merge_vertices=False)
    bpy.context.view_layer.update()
    return [o for o in bpy.data.objects if o not in old]


def remove(objects):
    for obj in objects:
        data = obj.data if obj.type=="MESH" else None
        bpy.data.objects.remove(obj,do_unlink=True)
        if data and not data.users:
            bpy.data.meshes.remove(data)


def checks(path):
    count = inspect(path)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    crew = import_file(path)
    assert len(crew)==1 and crew[0].name=="SurveyPilot"
    me = crew[0].data
    assert not me.validate(verbose=True)
    pts,faces = triangles(crew)
    assert len(faces)==count and len(me.color_attributes)==1
    print("REIMPORT",pretty(min(p[j] for p in pts) for j in range(3)),
          pretty(max(p[j] for p in pts) for j in range(3)),len(me.uv_layers),"UV",flush=True)
    occupied = BVHTree.FromPolygons(pts,faces,all_triangles=True)
    sky = EYE+Vector((.004,.008,-.122))
    def fit(label,parts,glass):
        hull = tree(parts)
        cross = hull.overlap(occupied)
        if cross:
            _,idx = cross[0]
            print("COLLISION",label,len(cross),pretty(pts[faces[idx][0]]),flush=True)
            raise AssertionError("Pilot clips "+label)
        if glass is None:
            print("CLEAR",label,flush=True)
            return
        assert not glass.overlap(occupied)
        rays = 0
        for yaw in range(-18,19,6):
            for pitch in range(-6,25,5):
                a,b = radians(yaw),radians(pitch)
                v = Vector((sin(a)*cos(b),sin(b),-cos(a)*cos(b)))
                impact = occupied.ray_cast(sky,v,9)[0]
                assert impact is None, ("coaming in visor",impact)
                assert hull.ray_cast(sky,v,9)[0] is None
                assert glass.ray_cast(sky,v,9)[0] is not None
                rays += 1
        print("CLEAR",label,rays,"visor paths through glazing",flush=True)
    room = import_file(ASSET/"tycho_cabin.glb")
    fit("Tycho cabin",room,None)
    remove(room)
    cell = import_file(ASSET/"survey_cell.glb")
    shared = tree(cell,True)
    for name in HULLS:
        variant = import_file(ASSET/(name+"_survey.glb"))
        fit(name,cell+variant,shared)
        remove(variant)
    remove(cell)
    sf7 = import_file(args.vanguard)
    fit("vanguard",sf7,tree(sf7,True))
    return crew,sf7


def preview(crew,sf7):
    sc=bpy.context.scene
    sc.render.engine="CYCLES"
    sc.render.threads_mode="FIXED"
    sc.render.threads=2
    sc.cycles.device="CPU"
    sc.cycles.samples=3 if args.quick else 7
    sc.cycles.max_bounces=4
    sc.cycles.use_denoising=True
    sc.cycles.denoising_use_gpu=False
    sc.render.resolution_x=968 if args.quick else 1360
    sc.render.resolution_y=664 if args.quick else 932
    sc.render.resolution_percentage=100
    sc.render.image_settings.file_format="PNG"
    sc.view_settings.view_transform="AgX"
    sc.view_settings.look="AgX - Medium High Contrast"
    sc.world=bpy.data.worlds.new("Tycho studio")
    sc.world.node_tree.nodes["Background"].inputs[0].default_value=(.032,.049,.077,1)
    target=bl((0.,.217,-3.96))
    for pos,power,color,size in [((1.37,1.22,-5.27),81,(1.,.884,.714),1.6),
                                 ((-.637,1.44,-3.12),83,(.54,.844,1.),.832),
                                 ((-1.11,.041,-4.73),46,(.702,.829,1.),1.1),
                                 ((-.33,-.073,-4.34),2,(.12,.789,1.),.46),
                                 ((-.3,5.,-6.64),410,(.621,.822,1.),4.)]:
        lamp=bpy.data.lights.new("Softbox","AREA")
        lamp.energy=power
        lamp.color=color
        lamp.shape="DISK"
        lamp.size=size
        obj=bpy.data.objects.new(lamp.name,lamp)
        sc.collection.objects.link(obj)
        obj.location=bl(pos)
        obj.rotation_euler=(target-obj.location).to_track_quat("-Z","Y").to_euler()
    data=bpy.data.cameras.new("Survey eye")
    data.clip_start=.008
    cam=bpy.data.objects.new(data.name,data)
    sc.collection.objects.link(cam)
    sc.camera=cam
    args.preview.mkdir(exist_ok=True,parents=True)
    # A local material override on the imported ship in the disposable studio
    # simulates a low-opacity canopy. No glazing is saved in this asset.
    for obj in sf7:
        for m in obj.data.materials:
            if "canopy" in m.name:
                p=m.node_tree.nodes.get("Principled BSDF")
                assert p
                for l in list(p.inputs["Alpha"].links):
                    m.node_tree.links.remove(l)
                p.inputs["Alpha"].default_value=.215
                p.inputs["Metallic"].default_value=.196
    views={
        "seat": ((1.196,.721,-5.678),(0,.197,-3.908),44),
        "gloves": ((.49,.356,-4.59),(.087,.012,-4.169),41),
        "canopy": ((2.551,1.93,-6.384),(0.,.204,-3.907),69),
        "bow": ((4.8,4.118,-10.217),(0.,.06,-4.91),40),
        "whole": ((3.66,2.819,-7.082),(0.,.113,-4.694),35),
        "profile": ((1.736,.386,-3.887),(0.,.318,-3.842),49),
        "portrait": ((.566,.741,-4.89),(0.,.429,-3.787),66)}
    for view in args.views:
        for obj in sf7:
            obj.hide_render = view not in ("canopy","bow")
        pos,centre,lens=views[view]
        cam.location=bl(pos)
        cam.rotation_euler=(bl(centre)-cam.location).to_track_quat("-Z","Y").to_euler()
        cam.data.lens=lens
        sc.render.filepath=str(args.preview.resolve()/("pilot-"+view+".png"))
        bpy.ops.render.render(write_still=True)


if __name__=="__main__":
    with TemporaryDirectory(prefix="pilot-") as directory:
        target = Path(directory)/OUT.name if args.check_only and not args.reimport else OUT
        if not args.reimport:
            bake(target)
        crew,sf7 = checks(target)
        if args.preview:
            preview(crew,sf7)
