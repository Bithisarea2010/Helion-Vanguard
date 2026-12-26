"""Original combat silhouettes and mechanical detail for Helion Vanguard.

Run from the Godot project root with Blender 5.2.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/battle_foundry.py

For a review before export, append -- --ships kraken razor --review /absolute/path --check
The 1.3 node transforms and mesh bounds in battle_contracts.json are intentional.
Collision boxes, shield centers, turret sockets and destructible systems all
depend on those values. An invalid export cannot replace the production file.
All geometry is drawn in Godot-local metres with -Z forward and +Y dorsal.
"""
from argparse import ArgumentParser
import itertools
import json
from math import cos, sin, sqrt
from pathlib import Path
import struct
import sys
import tempfile
import time

import bpy
from mathutils import Matrix, Vector, Quaternion
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a separate background job with --factory-startup")
sys.path.insert(0,str(HERE))
sys.dont_write_bytecode = True
from battle_forms import Form, X, Y, Z, DARK, GUN, SKIN, PLATE, EDGE, MARK, LAMP, JET, SHIELD, CORE
from battle_components import subsystem
from battle_raiders import raider
from battle_capitals import capital

OUT = HERE.parent/"assets"/"models"
CONTRACTS = json.loads((HERE/"battle_contracts.json").read_text())
KEYS = {k.split("_",1)[1]: k for k in CONTRACTS}
B = Matrix(((1,0,0,0),(0,0,-1,0),(0,1,0,0),(0,0,0,1)))
parser = ArgumentParser(description=__doc__)
parser.add_argument("--ships", nargs="+", choices=list(KEYS), default=list(KEYS))
parser.add_argument("--review", type=Path)
parser.add_argument("--views", nargs="+", default=["bow","aft"], choices=["bow","aft","flank","plan","keel"])
parser.add_argument("--check", action="store_true")
parser.add_argument("--quick", action="store_true")
parser.add_argument("--reference", action="store_true")
parser.add_argument("--width",type=int,default=880)
opt = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
if opt.reference and not (opt.review and opt.check):
    raise ValueError("Reference viewing requires --review and --check")
if opt.quick and not opt.check:
    raise ValueError("Fast previews are available only in check mode")


def material(name,c,metal,rough,e=0.,alpha=1.):
    m = bpy.data.materials.new(name)
    m.use_backface_culling = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*c,1.)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    p.inputs["Alpha"].default_value = alpha
    m.diffuse_color = (*c,alpha)
    if alpha<1.:
        m.surface_render_method = "BLENDED"
    if e:
        p.inputs["Emission Color"].default_value = (*c,1.)
        p.inputs["Emission Strength"].default_value = e
    return m


def palette(navy):
    # Linear colours. Team-aware jet emission is bound by the game. The
    # warning lamps keep their physical lens colours even on an allied AI.
    prefix = "anv" if navy else "vex"
    teal, ember = (.10,.63,1.),(1.,.165,.028)
    hull = (.42,.495,.565) if navy else (.162,.176,.204)
    paint = (.036,.172,.403) if navy else (.574,.047,.021)
    return [
        material("carbon",(.012,.017,.024),.19,.57),
        material("titanium",(.069,.085,.109),.61,.39),
        material(prefix+"_hull",hull,.3,.43),
        material(prefix+"_armour",(.679,.694,.655) if navy else (.258,.279,.29),.37,.38),
        material("machined_alloy",(.372,.399,.431),.65,.31),
        material(prefix+"_ceramic",paint,.18,.38),
        material("flight_marks",(.99,.382,.046) if navy else (.852,.769,.6),.14,.49),
        material("port_lamp",(.87,.675,.314) if navy else (.94,.071,.016),.16,.27,2.1),
        material(prefix+"_engine",teal if navy else ember,.15,.22,3.2),
        material("obsidian_canopy",(.097,.034,.019),.27,.23,alpha=.48),
        material("shield_dome",(.094,.578,1.),.14,.28,2.1),
        material("core_glow",(1.,.207,.065),.14,.24,2.65)
    ]


def placed(spec):
    t = Vector(spec.get("translation",(0.,0.,0.)))
    q = spec.get("rotation",(0.,0.,0.,1.))
    r = Quaternion((q[3],q[0],q[1],q[2])).normalized()
    s = Vector(spec.get("scale",(1.,1.,1.)))
    return Matrix.LocRotScale(t,r,s)


def transformed_bounds(spec,t):
    pts = [t@Vector(p) for p in itertools.product(*zip(spec["min"],spec["max"]))]
    return tuple(Vector(op(p[i] for p in pts) for i in range(3)) for op in (min,max))


def map_skin(mesh,f):
    """Metres per UV unit, following the form of each physical face.

    Derive the frame before the local transform so the grain remains at the
    same scale on non-uniformly scaled command bridges and missile racks.
    """
    values = []
    for face in f.faces:
        origin = f.vertices[face[0]]
        n = Vector()
        a = f.vertices[face[1]]-origin
        for i in face[2:]:
            b = f.vertices[i]-origin
            n += a.cross(b)
            a = b
        n.normalize()
        grain = X if abs(n.z)>.86 else -Z
        v = n.cross(grain).normalized()
        u = v.cross(n)
        for i in face:
            point = f.vertices[i]
            values.extend((point.dot(u),1.-point.dot(v)))
    layer = mesh.uv_layers.new(name="Metres")
    layer.uv.foreach_set("vector",values)


def trim_slots(f,name):
    """Share finishes across small assemblies to bound per-hull surface count."""
    if name.startswith("SUB_"):
        slots = {EDGE:SKIN,DARK:GUN,MARK:SKIN}
        if "engine" in name:
            slots = {SKIN:GUN}
        elif "shield" in name:
            slots[JET] = SHIELD
        elif "reactor" in name:
            slots[JET] = CORE
    elif name.startswith("Enemy"):
        slots = {PLATE:EDGE}
        if "Widow" in name:
            slots.update({MARK:EDGE,LAMP:JET})
    else:
        return
    f.tags = [slots.get(i,i) for i in f.tags]


def section(vertices,dist,above):
    """Clip the face against one end of a keep-out cylinder."""
    result = []
    a = vertices[-1]
    for b in vertices:
        if (a.y<dist)!=(b.y<dist):
            result.append(a.lerp(b,(dist-a.y)/(b.y-a.y)))
        if (b.y>=dist)==above:
            result.append(b)
        a = b
    return result


def distance_to_axis(points):
    """Minimum squared distance to +Y after projection of a convex triangle."""
    clockwise = counter = False
    dist = float("inf")
    a = points[-1]
    for b in points:
        u,v = b.x-a.x,b.z-a.z
        cross = a.x*b.z-a.z*b.x
        clockwise |= cross<0.
        counter |= cross>0.
        t = min(1.,max(0.,-(a.x*u+a.z*v)/max(1e-14,u*u+v*v)))
        dist = min(dist,(a.x+u*t)**2+(a.z+v*t)**2)
        a = b
    return 0. if clockwise!=counter else dist


def clear_guns(f,name,mounts):
    """Conservative swept envelopes of the real turret.glb.

    TurretBarrels rotates around a trunnion at 1.80 m. The outermost corner
    lies within 3.29 m. Sweep that radius through all yaw angles and the full
    pitch interval, reserving extra space around the muzzles and the cradle.
    A smaller cylinder reserves the fixed stand all the way down to the deck.
    """
    if not mounts:return
    lo,hi = f.bounds()
    for mount in mounts:
        sign = 1. if mount.y>0. else -1.
        if any(mount[i]<lo[i]-5.5 or mount[i]>hi[i]+5.5 for i in range(3)):continue
        point = [(v-mount)*Vector((1,sign,1)) for v in f.vertices]
        # Include entire triangles spanning a socket, even if all vertices miss.
        for face in f.faces:
            a = point[face[0]]
            for j in range(2,len(face)):
                b,c = point[face[j-1]],point[face[j]]
                if (max(a.y,b.y,c.y)<.055 or min(a.y,b.y,c.y)>5.188 or
                    min(a.x,b.x,c.x)>3.4 or max(a.x,b.x,c.x)<-3.4 or
                    min(a.z,b.z,c.z)>3.4 or max(a.z,b.z,c.z)<-3.4):continue
                for begin,end,r in ((.055,1.21,1.535),(1.19,5.188,3.363)):
                    pts = section([a,b,c],begin,True)
                    if not pts:continue
                    pts = section(pts,end,False)
                    if pts and distance_to_axis(pts)<r*r:
                        raise ValueError(f"{name} obstructs turret at {mount} from {begin} m, triangle {a},{b},{c}")


def draw(key, mats):
    spec = CONTRACTS[KEYS[key]]
    mounts = [Vector(s["translation"]) for name,s in spec.items() if name.startswith("MOUNT")]
    for name,s in spec.items():
        t = placed(s)
        mesh = None
        if "min" in s:
            lo,hi = transformed_bounds(s,t)
            f = Form(lo,hi,seed=sum(map(ord,name)))
            if name.startswith("SUB_"):
                subsystem(f,name,key)
            elif KEYS[key].startswith("enemy"):
                raider(f,key)
            else:
                capital(f,key,mounts)
            clear_guns(f,name,mounts)
            if not f.inside(.0012):
                raise ValueError(f"{name} escaped envelope {f.bounds()} expected {lo}, {hi}")
            m = B@t.inverted()
            mesh = bpy.data.meshes.new(name)
            mesh.from_pydata([m@p for p in f.vertices],[],f.faces)
            trim_slots(f,name)
            map_skin(mesh,f)
            lookup = {}
            for tag in sorted(set(f.tags)):
                lookup[tag] = len(mesh.materials)
                mesh.materials.append(mats[tag])
            mesh.polygons.foreach_set("material_index",[lookup[tag] for tag in f.tags])
            if mesh.validate(clean_customdata=False):
                raise ValueError(f"{name} contains invalid faces")
            mesh.update(calc_edges=True)
        obj = bpy.data.objects.new(name,mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.matrix_world = B@t@B.inverted()
    bpy.context.view_layer.update()


def coat(objects, longest, samples):
    """Cosine-weighted contact occlusion across neighboring removable parts."""
    verts,faces,ids = [],[],[]
    for obj in objects:
        if obj.type!="MESH": continue
        me = obj.data
        start = len(verts)
        verts.extend(obj.matrix_world@v.co for v in me.vertices)
        # The canopy transmits light to the seat. It must not occlude the pilot.
        faces.extend(tuple(start+i for i in face.vertices) for face in me.polygons
                     if me.materials[face.material_index].name!="obsidian_canopy")
        ids.append((start,obj))
    ray = max(.08,.034*longest)
    tree = BVHTree.FromPolygons(verts,faces)
    basis = []
    for k in range(samples):
        z = sqrt((k+.5)/samples)
        r = sqrt(1.-z*z)
        basis.append((cos(k*2.39996323)*r,sin(k*2.39996323)*r,z))
    for start,obj in ids:
        me = obj.data
        # A separate value per loop preserves sharp armour corners. A rounded
        # average normal on a flat deck otherwise leaks its rim shadow across it.
        colors = me.color_attributes.new(name="Contact",type="BYTE_COLOR",domain="CORNER")
        normal_matrix = obj.matrix_world.to_3x3().inverted().transposed()
        values = []
        for face in me.polygons:
            n = (normal_matrix@face.normal).normalized()
            u = n.cross(Z if abs(n.z)<.87 else X).normalized()
            b = n.cross(u)
            rays = [u*x+b*y+n*z for x,y,z in basis]
            center = obj.matrix_world@face.center
            for index in face.vertices:
                p = verts[start+index].lerp(center,.016)+n*(ray*.001)
                occlusion = 0.
                for direction in rays:
                    hit = tree.ray_cast(p,direction,ray)[3]
                    if hit is not None:
                        occlusion += 1.-.81*hit/ray
                light = max(.25,1.-.72*occlusion/max(1,samples))
                values.extend((light,light,light,1.))
        colors.data.foreach_set("color",values)
        me.color_attributes.active_color_index = 0
        me.color_attributes.render_color_index = 0


def scene_order(dst,key):
    """Blender sorts roots by name. Restore gameplay order for indexed targets."""
    blob = dst.read_bytes()
    size = struct.unpack_from("<I",blob,12)[0]
    js = json.loads(blob[20:20+size])
    ids = {node["name"]:i for i,node in enumerate(js["nodes"])}
    js["scenes"][0]["nodes"] = [ids[name] for name in CONTRACTS[KEYS[key]]]
    data = json.dumps(js,separators=(",",":")).encode()
    pad = (-len(data))%4
    chunk = data+b" "*pad
    body = blob[16:20]+chunk+blob[20+size:]
    dst.write_bytes(blob[:8]+struct.pack("<II",16+len(body),len(chunk))+body)


def validate(dst,key):
    blob = dst.read_bytes()
    js = json.loads(blob[20:20+struct.unpack_from("<I",blob,12)[0]])
    expected = CONTRACTS[KEYS[key]]
    assert len(js["scenes"][0]["nodes"])==len(js["nodes"])==len(expected)
    assert [js["nodes"][i]["name"] for i in js["scenes"][0]["nodes"]]==list(expected)
    assert not any(k in js for k in ("images","animations","skins","cameras"))
    seen = set()
    total = draws = 0
    worst = 0.
    for obj in js["nodes"]:
        name = obj["name"]
        assert name in expected and name not in seen and "matrix" not in obj
        seen.add(name)
        s = expected[name]
        diff = placed(s)-placed(obj)
        worst = max(worst,max(abs(v) for row in diff for v in row))
        assert ("mesh" in obj)==("min" in s)
        if "mesh" not in obj: continue
        prims = js["meshes"][obj["mesh"]]["primitives"]
        draws += len(prims)
        assert all({"TEXCOORD_0","COLOR_0","POSITION","NORMAL"}.issubset(p["attributes"]) for p in prims)
        bounds = [js["accessors"][p["attributes"]["POSITION"]] for p in prims]
        for a,op in (("min",min),("max",max)):
            for j in range(3):
                actual = op(q[a][j] for q in bounds)
                worst = max(worst,abs(s[a][j]-actual)*s.get("scale",[1,1,1])[j])
        total += sum(js["accessors"][p["indices"]]["count"]//3 for p in prims)
    print(f"[FIT] {key} {len(seen)} roots {total} tris {draws} surfaces max drift {worst:.7f} m {len(blob)} bytes",flush=True)
    assert worst<.002, (key,worst)
    assert draws<=50 and total<=(16000 if KEYS[key].startswith('enemy') else 86000)


def export(path,key):
    bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",
            export_vertex_color="ACTIVE",export_texcoords=True,export_yup=True,
            export_normals=True,export_cameras=False,export_lights=False,
            export_animations=False,use_selection=False,export_apply=True)
    scene_order(path,key)
    validate(path,key)


def preview(key):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 2
    sc.cycles.device = "CPU"
    sc.cycles.samples = 3
    sc.cycles.max_bounces = 2
    sc.cycles.use_denoising = True
    sc.render.resolution_percentage = 100
    sc.render.resolution_x = opt.width
    sc.render.resolution_y = round(.696*opt.width)
    sc.render.image_settings.file_format = "JPEG"
    sc.render.image_settings.quality = 96
    sc.world = bpy.data.worlds.new("Review")
    sc.world.color = (.026,.038,.071)
    points = [o.matrix_world@v.co for o in sc.objects if o.type=="MESH" for v in o.data.vertices]
    def sun(v,col,e):
        lamp = bpy.data.lights.new("Softbox","SUN")
        lamp.energy = e
        lamp.angle = .095
        lamp.color = col
        ob = bpy.data.objects.new("Softbox",lamp)
        sc.collection.objects.link(ob)
        ob.rotation_euler = (-Vector(v)).to_track_quat("-Z","Y").to_euler()
    sun((.6,1.,1.4),(1.,.89,.74),4.6)
    sun((-1.,-.8,.6),(.6,.81,1.),2.7)
    sun((1.,-.4,-.23),(.4,.55,.98),.97)
    ob = bpy.data.objects.new("Studio",bpy.data.cameras.new("Studio"))
    sc.collection.objects.link(ob)
    sc.camera = ob
    ob.data.type = "ORTHO"
    ob.data.clip_end = 20000.
    directions = {"bow":(.78,.93,.471),"aft":(-.74,-.98,.411),
                  "flank":(1.,-.19,.28),"plan":(0.,-.001,1.),"keel":(-.81,.9,-.64)}
    for view in opt.views:
        axis = Vector(directions[view]).normalized()
        rotation = (-axis).to_track_quat("-Z","Y")
        space = rotation.to_matrix()
        pts = [space.transposed()@p for p in points]
        lo,hi = tuple(Vector(op(v[i] for v in pts) for i in range(3)) for op in (min,max))
        ob.rotation_euler = rotation.to_euler()
        ob.location = space@((lo+hi)*.5)+axis*max(10.,(hi-lo).length*2.)
        ob.data.ortho_scale = max(hi.x-lo.x,(hi.y-lo.y)/.696)*1.12
        opt.review.mkdir(parents=True,exist_ok=True)
        sc.render.filepath = str(opt.review/(key+"-"+view+".jpg"))
        bpy.ops.render.render(write_still=True)


def build(key,folder):
    start = time.monotonic()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "METRIC"
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 2
    if opt.reference:
        bpy.ops.import_scene.gltf(filepath=str(OUT/(KEYS[key]+".glb")))
    else:
        draw(key,palette(key in ("leviathan","carrier","talon")))
        tris = 0
        longest = .0
        for o in sc.objects:
            if o.type=="MESH":
                o.data.calc_loop_triangles()
                tris += len(o.data.loop_triangles)
                longest = max(longest,*o.dimensions)
        sockets = sum(name.startswith("MOUNT") for name in CONTRACTS[KEYS[key]])
        print(f"[MODEL] {key} {tris} triangles over {longest:.1f} m, {sockets} sockets cleared",flush=True)
        if not opt.quick:
            coat(list(sc.objects),longest,12)
        if not opt.check:
            export(folder/(KEYS[key]+".glb"),key)
    if opt.review:
        preview(key)
    print(f"[DONE] {key} {time.monotonic()-start:.2f} s",flush=True)


with tempfile.TemporaryDirectory(dir=HERE,prefix=".fleet_") as tmp:
    folder = Path(tmp)
    for s in opt.ships:
        build(s,folder)
    if not opt.check:
        for path in folder.glob("*.glb"):
            path.replace(OUT/path.name)
