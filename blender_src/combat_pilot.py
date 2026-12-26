"""Shared Pathfinder crew cell for Helion Vanguard combat flyables.

Rebuild after pathfinder_suit.glb from the project root.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/combat_pilot.py
The single mesh's origin sits at the outer visor sightline. Apply no rotation
or scale. Translate to each combat hull's VISOR coordinate in metres. The
instrument panel is below the forward sight cone. The seat fits within the
opening cut into the monocoque by combat_fleet.py.
"""
import argparse
import importlib.util
import json
from math import cos, sin, tau, radians
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree


if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a standalone Blender background job with --factory-startup.")
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/combat/combat_pilot.glb"
SUIT = ROOT / "assets/models/explore/pathfinder_suit.glb"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check-only",action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])

# Share our own metric panel and glove construction tools with Tycho.
spec = importlib.util.spec_from_file_location("tycho",Path(__file__).with_name("survey_pilot.py"))
tycho = importlib.util.module_from_spec(spec)
saved = sys.argv
sys.dont_write_bytecode = True
try:
    sys.argv = saved[:saved.index("--")] if "--" in saved else saved
    spec.loader.exec_module(tycho)
finally:
    sys.argv = saved
bl,game,local,pretty = tycho.bl,tycho.game,tycho.local,tycho.pretty
Panel,rod,cable,box,strip,stud = tycho.Panel,tycho.rod,tycho.cable,tycho.padbox,tycho.patch,tycho.stud
SIDES = tycho.SIDES
X,Y,Z = tycho.X,tycho.Y,tycho.Z

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.threads_mode = "FIXED"
sc.render.threads = 2
sc.unit_settings.system = "METRIC"
tycho.pod = tycho.Pod()


def pressure_suit():
    """Compact flight configuration. The seat carries oxygen and telemetry."""
    bpy.ops.import_scene.gltf(filepath=str(SUIT),merge_vertices=True)
    crew = {o.name:o for o in sc.objects}
    def turn(name,x,y=0,z=0):
        obj = crew[name]
        obj.rotation_mode = "QUATERNION"
        obj.rotation_quaternion = (Matrix.Rotation(radians(y),3,"Z") @
                                   Matrix.Rotation(radians(x),3,"X") @
                                   Matrix.Rotation(radians(z),3,(0,-1,0))).to_quaternion()
    turn("Torso",8.)
    turn("Neck",-10.)
    for k,side in SIDES:
        turn(side+"Arm",29.,k*5.,k*1.35)
        turn(side+"Elbow",52.,k*5.)
        turn(side+"Wrist",1.,-k*5.)
        for i,key in enumerate(("Index","Middle","Ring","Little")):
            turn(side+key,.0,.0,-k*(32.+i*2.7))
        turn(side+"Thumb",6.,k*14,-k*13.)
    bpy.context.view_layer.update()
    offset = -local(crew["Neck"],(0.,.157,-.184))
    crew["Pathfinder"].location += bl(offset)
    bpy.context.view_layer.update()
    for k,side in SIDES:
        tycho.grasp(crew,side,k)
    torso = crew["Torso"]
    bm = bmesh.new()
    bm.from_mesh(torso.data)
    # The EVA bottle, pack and antenna undock from the rear of the harness.
    bmesh.ops.delete(bm,geom=[f for f in bm.faces if game(f.calc_center_median()).z>.131],
                     context="FACES")
    bm.to_mesh(torso.data)
    bm.free()
    torso.data.update()
    selected = []
    for name,obj in crew.items():
        if obj.type!="MESH" or name.endswith(("Leg","Knee","Ankle")) or name=="Pelvis":
            continue
        selected.append(obj)
        ratio = (.57 if name=="Neck" else .346 if name=="Torso" else
                 .422 if name.endswith(("Arm","Elbow","Wrist")) else .361)
        mod = obj.modifiers.new("Flight cut","DECIMATE")
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.context.view_layer.update()
    for obj in selected:
        points = [game(obj.matrix_world@v.co) for v in obj.data.vertices]
        print("PART",obj.name,pretty(min(p[j] for p in points) for j in range(3)),
              pretty(max(p[j] for p in points) for j in range(3)))
    # These are genuine embedded suit textures. Reduce them to the angular
    # size of an external pilot seen through the windscreen, retaining the
    # embroidered insignia and the low-frequency break-up of the fabrics.
    for image in tuple(bpy.data.images):
        if image.name.startswith("Pathfinder_"):
            image.scale(256,256)
            image.name = "Flight_"+image.name
            image.pack()
    return crew,selected


def palette():
    global jet,basalt,rubber,weave,iron,steel,latch,ochre,oxide,glass,ice,warm,ivory
    structure = tycho.tint("flight frame",.361,.392)
    structure.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.085,.114,.154,1.)
    panel = tycho.tint("flight alloy",.672,.318)
    textile = tycho.tint("flight padding",.013,.716)
    scopes = tycho.tint("flight instruments",.288,.199)
    telltale = tycho.tint("flight lamps",.09,.216)
    t = telltale.node_tree.nodes["Principled BSDF"]
    t.inputs["Emission Color"].default_value = (.068,.572,.964,1.)
    t.inputs["Emission Strength"].default_value = 1.7
    jet = structure,(.006,.012,.022)
    basalt = structure,(.035,.051,.073)
    rubber = textile,(.009,.013,.021)
    weave = textile,(.077,.095,.113)
    iron = panel,(.11,.141,.163)
    steel = panel,(.426,.478,.518)
    latch = panel,(.76,.352,.043)
    ochre = panel,(.91,.191,.012)
    oxide = panel,(.369,.034,.012)
    ivory = panel,(.669,.693,.628)
    glass = scopes,(.004,.018,.029)
    ice = telltale,(.048,.449,.743)
    warm = panel,(1.,.419,.106)
    tycho.jet = jet
    tycho.metal = steel


def chair():
    # A raked crash seat with sprung side bolsters, a shaped headrest,
    # split upper restraints and twin exposure-curtain pull tabs.
    back = Panel((0.,-.258,.413),rx=-7.,ry=180)
    box(back,.0,.0,.011,.707,.739,.072,basalt,.093,.017,jet)
    box(back,.0,.027,.039,.672,.684,.049,iron,.072,.012,basalt)
    box(back,.0,.031,.064,.559,.626,.04,rubber,.069,.009,jet)
    box(back,.0,.193,.092,.427,.373,.068,weave,.056,.011,rubber)
    box(back,.0,.282,.122,.371,.181,.041,rubber,.033,.01,basalt)
    box(back,.0,.279,.126,.305,.154,.027,weave,.031,.006)
    for k,_ in SIDES:
        box(back,k*.316,-.052,.071,.061,.578,.058,jet,.019,.007,iron)
        box(back,k*.316,-.09,.079,.044,.367,.019,rubber,.013,.004)
        box(back,k*.231,.192,.154,.079,.254,.123,basalt,.029,.008,iron)
        box(back,k*.231,.226,.183,.068,.159,.053,rubber,.021,.006)
        box(back,k*.231,.257,.197,.052,.076,.027,iron,.013,.003)
        box(back,k*.231,.257,.204,.043,.063,.021,ochre,.009,.002)
        strip(back,k*.231,.264,.2044,.036,.009,jet)
        strip(back,k*.231,.243,.2044,.036,.009,jet)
        for j in (-1,1):
            stud(back,k*.232,.224+j*.081,.186,.004)
        # Recessed cartridges and pair of purge lines above each shoulder.
        cartridge = Panel(back(k*.302,.18,.044),rx=-8.,ry=180-k*12)
        box(cartridge,.0,.0,.025,.089,.222,.056,jet,.023,.007)
        box(cartridge,.0,.004,.037,.081,.191,.02,iron,.015,.003)
        box(cartridge,.0,.017,.041,.067,.145,.013,basalt,.012,.002)
        for i in range(5):
            strip(cartridge,.0,-.015+i*.018,.0416,.043,.008,jet)
        strip(cartridge,.0,-.039,.0421,.027,.009,ice)
        for t in (-1,1):
            cable([back(k*.317+t*.013,.137,.092),back(k*.324+t*.013,.098,.131),
                   back(k*.351+t*.011,.071,.163),back(k*.344+t*.011,-.019,.206)],
                  .009 if t==1 else .0067,rubber if t==1 else latch,7)
        rod(back(k*.329,-.348,.072),back(k*.329,.005,.073),.017,steel)
        for i in range(4):
            y = -.29+i*.073
            rod(back(k*.329,y,.072),back(k*.329,y+.019,.072),.021,basalt)
    rear = Panel((.0,-.197,.478),rx=7)
    box(rear,.0,.0,.021,.562,.539,.095,basalt,.073,.013)
    box(rear,.0,.034,.027,.493,.422,.023,iron,.051,.009)
    box(rear,.0,.064,.034,.429,.296,.019,jet,.044,.007)
    for i in range(9):
        box(rear,.0,-.044+i*.028,.049,.366,.017,.022,iron,.007,.002)
    for k,_ in SIDES:
        rod(rear(.174*k,.212,.048),rear(.174*k,-.106,.048),.011,rubber,7)


def sidesticks(crew):
    for k,side in SIDES:
        wrist = crew[side+"Wrist"]
        p = local(wrist,(-k*.044,-.075,0))
        up = (local(wrist,(-k*.044,-.075,-.084))-p).normalized()
        rod(p-up*.073,p+up*.061,.0157,rubber,14)
        rod(p-up*.076,p-up*.059,.022,jet,12)
        rod(p+up*.056,p+up*.08,.023,iron,12)
        rod(p+up*.08,p+up*.084,.019,jet,12)
        rod(p+up*.084,p+up*.09,.009,oxide if k>0 else ochre)
        rod(p+up*.058,p+up*.061,.0234,latch,12)
        rod(p+up*.0765,p+up*.079,.0235,jet,12)
        cable([p+up*.067,p+up*.064-Z*.023,p+up*.043-Z*.03],.0057,jet)
        rod(p+up*.051-Z*.029,p+up*.039-Z*.03,.0058,oxide)
        end = p-up*.064
        anchor = Vector((.291*k,-.583,-.296))
        cable([end,end-Y*.035,anchor],.014,steel)
        rod(anchor-X*.026,anchor+X*.026,.042,jet,12)
        rod(anchor-X*.011,anchor+X*.011,.044,latch,12)
        arm = Panel((k*.318,-.624,.013),rx=-90)
        box(arm,0.,0.,.006,.156,.696,.062,jet,.034,.01)
        box(arm,0.,-.102,.015,.136,.413,.023,rubber,.035,.008)
        box(arm,0.,-.094,.021,.096,.346,.012,weave,.021,.004)
        box(arm,0.,.268,.038,.128,.148,.055,iron,.019,.004)
        strip(arm,0.,.285,.0386,.092,.032,jet)


def dashboard():
    # A deep matte glare shield with three independent multifunction displays.
    board = Panel((0.,-.307,-.457),rx=-16.)
    box(board,.0,.0,.0,.701,.312,.192,jet,.041,.016,basalt)
    box(board,.0,.0,.011,.686,.291,.037,iron,.039,.006)
    box(board,.0,.004,.022,.658,.267,.023,rubber,.021,.005)
    box(board,.0,.164,.071,.731,.041,.259,basalt,.019,.007,jet)
    strip(board,.0,.158,.0715,.487,.004,ice)
    for i in (-1,0,1):
        x = i*.21
        box(board,x,.02,.036,.201,.192,.032,basalt,.011,.003)
        box(board,x,.024,.041,.169,.153,.017,jet,.008,.002)
        box(board,x,.024,.044,.154,.139,.009,glass,.007,.002)
        for k in (-1,1):
            for j in range(5):
                strip(board,x+k*.087,-.04+j*.028,.037,.009,.014,steel if j!=2 else latch)
            stud(board,x+k*.091,.105,.036,.0027)
            stud(board,x+k*.091,-.064,.036,.0027)
        if i==0:
            rod(board(x,.024,.044),board(x,.024,.046),.057,iron,18)
            rod(board(x,.024,.046),board(x,.024,.047),.052,glass,18)
            strip(board,x,.024,.0474,.094,.003,ice)
            for k in (-1,1):
                for j in range(3):
                    strip(board,x,.024+k*(.013+.011*j),.0473,.028+j*.009,.0023,steel)
        else:
            for j in range(7):
                h = .016+.044*abs(sin(j*.868+i))
                strip(board,x-.053+j*.017,-.027+h*.5,.0446,.008,h,ice if (i+j)%3 else latch)
                strip(board,x-.053+j*.017,.067,.0445,.009,.015,steel)
        for j in range(4):
            q = x-.064+.043*j
            box(board,q,-.095,.043,.033,.019,.027,iron,.003,.001)
            strip(board,q,-.095,.0434,.014,.006,ochre if j==1 else ivory)
    brow = Panel((0.,-.265,-.659),rx=11.,ry=180.)
    box(brow,.0,.0,.017,.693,.229,.118,jet,.041,.01,basalt)
    box(brow,.0,.0,.034,.627,.191,.034,iron,.029,.006,jet)
    box(brow,.0,-.013,.044,.591,.138,.029,basalt,.022,.004)
    for k in (-1,1):
        x = .248*k
        for j in range(4):
            strip(brow,x,-.054+j*.023,.0445,.053,.011,jet)
        for j in (-1,1):
            stud(brow,k*.28,j*.073,.034,.005)
        cable([brow(.136*k,.031,.047),brow(.167*k,.073,.064),
               brow(.279*k,.082,.054),brow(.307*k,.041,.019)],.006,rubber,7)
    box(brow,.0,.0,.053,.381,.097,.016,jet,.017,.003)
    for i in range(12):
        strip(brow,-.143+i*.026,.0,.0534,.014,.06,iron)
    combiner = Panel((0.,-.134,-.509),rx=-84)
    box(combiner,.0,.0,.024,.222,.153,.059,iron,.026,.008,jet)
    box(combiner,.0,.0,.03,.184,.128,.021,jet,.018,.004)
    box(combiner,.0,.0,.033,.163,.098,.013,glass,.013,.003)
    strip(combiner,.0,.0,.034,.117,.006,ice)
    for k in (-1,1):
        stud(combiner,k*.098,.029,.024,.0034)
        rail = Panel((k*.369,-.466,-.106),rx=-90)
        box(rail,.0,.0,.0,.076,.674,.184,jet,.022,.006,basalt)
        box(rail,.0,.034,.006,.064,.522,.012,iron,.014,.003)
        box(rail,.0,.056,.011,.054,.369,.013,rubber,.008,.002)
        for j in range(8):
            box(rail,.0,-.081+.039*j,.018,.036,.027,.014,basalt if j%3 else latch,.004,.001)
            strip(rail,.0,-.081+.039*j,.0185,.019,.006,ice if j in (1,3,7) else ivory)
        box(rail,.0,-.178,.023,.059,.069,.021,oxide,.009,.002)
        strip(rail,.0,-.177,.0234,.039,.009,ivory)


def build(path):
    crew,selected = pressure_suit()
    palette()
    chair()
    sidesticks(crew)
    dashboard()
    target = tycho.pod.mesh()
    target.name = target.data.name = "CombatPilot"
    bpy.ops.object.select_all(action="DESELECT")
    for obj in [target,*selected]:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    assert not target.data.validate(verbose=True)
    bpy.ops.object.select_all(action="DESELECT")
    target.select_set(True)
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",
                              export_vertex_color="ACTIVE",export_texcoords=True,
                              export_normals=True,export_yup=True,use_selection=True,
                              export_cameras=False,export_lights=False,export_animations=False)


def verify(path):
    raw = path.read_bytes()
    size = struct.unpack_from("<I",raw,12)[0]
    doc = json.loads(raw[20:20+size])
    assert len(doc["meshes"])==len(doc["nodes"])==1
    assert not any(key in doc["nodes"][0] for key in ("rotation","translation","scale","matrix"))
    draws = doc["meshes"][0]["primitives"]
    assert all({"COLOR_0","POSITION","NORMAL"}<=p["attributes"].keys() for p in draws)
    count = sum(doc["accessors"][p["indices"]]["count"]//3 for p in draws)
    print("GLB",path.name,len(raw),"bytes",count,"triangles",len(draws),"surfaces",flush=True)
    print("MAPS",[(im["name"],doc["bufferViews"][im["bufferView"]]["byteLength"]) for im in doc["images"]])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path),merge_vertices=False)
    bpy.context.view_layer.update()
    plane = bpy.context.scene.objects["CombatPilot"]
    mesh = plane.data
    assert not mesh.validate(verbose=True)
    mesh.calc_loop_triangles()
    assert len(mesh.loop_triangles)==count and len(mesh.color_attributes)==1
    points = [game(v.co) for v in mesh.vertices]
    low = tuple(min(p[i] for p in points) for i in range(3))
    high = tuple(max(p[i] for p in points) for i in range(3))
    print("REIMPORT",pretty(low),pretty(high),len(mesh.uv_layers),"UV",flush=True)
    assert low[0]>-.423 and high[0]<.423 and low[1]>-.74 and high[1]<.195
    assert low[2]>-.76 and high[2]<.57
    tree = BVHTree.FromPolygons(points,[tuple(t.vertices) for t in mesh.loop_triangles],all_triangles=True)
    for yaw in range(-16,17,4):
        for pitch in range(-2,17,3):
            u,v=radians(yaw),radians(pitch)
            ray=Vector((sin(u)*cos(v),sin(v),-cos(u)*cos(v)))
            assert tree.ray_cast(Vector(),ray,2.)[0] is None
    print("CLEAR",63,"pilot sight rays",flush=True)


if __name__=="__main__":
    with TemporaryDirectory(prefix="combatpilot-") as directory:
        path = Path(directory)/OUT.name if args.check_only else OUT
        build(path)
        verify(path)
