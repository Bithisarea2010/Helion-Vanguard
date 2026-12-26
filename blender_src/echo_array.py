"""Parametric ECHO-7 hydrophone and pressure housing aboard the Linnet expedition.

blender --background --factory-startup --threads 2 --python-exit-code 1 --python blender_src/echo_array.py
Godot frame: metres, +Y up, service access at +Z. This script uses the
shared shipyard geometry kernel. It does not import scenes from disk.
"""
from pathlib import Path
from math import cos, sin, pi, tau
import json
import struct
import sys
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0,str(Path(__file__).parent))
from orbital_hangar import (
    ROOT, sc, batches, X, Y, Z, section, plane, box, fill, rect, stripe, strip_frame,
    fastener, vents, letters, badge, rod, handle, ring, disc, lathe, scuffs,
    ambient_bake, CARBON, STEEL, WHITE, SLATE, BLUE, ALLOY, AMBER, BLACK, ICE,
    RED, LAMP, LENS, WARM, CLOUD, material, LIT
)

YELLOW = material("float_enamel",(.86,.417,.047),.16,.33)
PATINA = material("oxide",(.032,.169,.147),.42,.51)
SOUND = material("status_emerald",(.07,.58,.52),.14,.36,((.09,1.,.61),3.7))
LIT.add(SOUND)
out = ROOT / "assets/models/explore/reef/echo_array.glb"


def pod():
    s = plane((0,0,0),X,-Z,Y)
    with section("PressureHousing"):
        lathe(s,[(.29,.17),(.61,.24),(.64,.31),(.64,.395),(.565,.425),
                 (.453,.56),(.428,.64),(.428,1.27),(.51,1.315),(.51,1.44),(.38,1.51),
                 (.242,1.576),(.21,1.78),(.187,1.8)],
              [CARBON,ALLOY,SLATE,STEEL,AMBER,SLATE,BLUE,ALLOY,CARBON,YELLOW,ALLOY,WHITE,STEEL],48,close=True)
        for k in range(3):
            y=.347+.974*k if k<2 else 1.418
            r=.653 if k==0 else .525
            lathe(s,[(r-.012,y-.016),(r,y-.012),(r,y+.012),(r-.012,y+.017)],
                  [STEEL,ICE if k==2 else ALLOY,STEEL],48)
        for i in range(12):
            ang=tau*i/12
            a,b=(ang+.006,ang+pi/6-.006)
            lathe(s,[(.417,.623),(.468,.651),(.477,.664),(.477,1.209),(.463,1.242),(.412,1.266)],
                  [SLATE,STEEL,YELLOW if i%3 else WHITE,YELLOW,ALLOY],6,a,b,close=True)
            side=plane((0,0,0),X*cos(ang)-Z*sin(ang),Y,Z*cos(ang)+X*sin(ang))
            rod(side(0,.587,.49),side(0,1.269,.49),.028,STEEL,8)
            for y in (.63,1.234):
                box(side,0,y,.529,.081,.1,.111,SLATE,.012,.008,ALLOY)
                fastener(side,0,y,.53,.019)
            n=(ang+pi/12)
            q=plane((0,0,0),X*cos(n)-Z*sin(n),Y,Z*cos(n)+X*sin(n))
            if i%3==0:
                box(q,0,.931,.498,.215,.47,.045,SLATE,.034,.01,STEEL)
                for j in range(6):
                    k=.74+.074*j
                    box(q,0,k,.509,.175,.057,.032,CARBON,.014,.004)
                    for h in range(4):
                        stripe(q,(-.071+h*.037,k-.009),(-.057+h*.037,k+.009),.511,.008,ICE if j>1 else RED)
            elif i%3==1:
                handle(q(-.079,.99,.47),q(.079,.99,.47),Z*cos(n)+X*sin(n),.074,.015,CARBON)
                badge(q,0,.82,.479,.106,BLUE)
                stripe(q,(-.096,1.115),(.096,1.115),.479,.026,WHITE)
            else:
                vents(q,0,.948,.487,.201,.27,5)
                for j in (0,1):
                    scuffs(q,(-.087,.736+.387*j),(.087,.738+.387*j),.48,5,.008)
        for side in (-1,1):
            # Service jacks, plugs and protective caps.
            orient=plane((0,0,0),X*side,Y,Z*side)
            box(orient,0,.93,.611,.728,.491,.224,WHITE,.062,.015,SLATE,True)
            box(orient,0,.93,.624,.665,.427,.037,BLUE,.041,.009,ALLOY)
            strip_frame(orient,rect(0,.93,.628,.39,.032),.627,.004,ALLOY)
            letters(orient,"ECHO-7",0,1.038,.631,.093,WHITE)
            letters(orient,"HYDROPHONE",0,.942,.631,.040,ICE)
            for x in (-.287,.287):
                for y in (.762,1.095):
                    fastener(orient,x,y,.628,.015)
            for j in range(3):
                face=plane(orient((j-1)*.164,.832,.619),X*side,Y,Z*side)
                lathe(face,[(.065,0),(.068,.021),(.06,.029),(.043,.029),(.041,.045)],
                      [CARBON,ALLOY,STEEL,BLACK],16,close=True)
                ring(face,0,0,.046,.039,.006,[AMBER,SOUND,LAMP][j],16)
                for k in range(5):
                    disc(face,.02*cos(k*tau/5),.02*sin(k*tau/5),.047,.0045,STEEL,8)
        for i in range(3):
            a=tau*(i+.5)/3
            r=X*cos(a)-Z*sin(a)
            normal=Z*cos(a)+X*sin(a)
            face=plane((0,0,0),r,Y,normal)
            foot=face(0,.076,1.34)
            f=plane(foot,X,-Z,Y)
            lathe(f,[(.08,-.451),(.095,-.236),(.213,-.104),(.235,-.075),(.227,-.042),(.18,0.),(.08,.02)],
                  [CARBON,STEEL,CARBON,SLATE,ALLOY,STEEL],18,close=True)
            for side in (-1,1):
                u=face(side*.149,.396,.489)
                v=foot+r*.061*side
                rod(u,v,.053,ALLOY,10,.047)
                rod(u.lerp(v,.21),u.lerp(v,.56),.062,YELLOW)
                rod(u.lerp(v,.58),u.lerp(v,.63),.056,BLACK)
                rod(u,face(.155*side,.613,.408),.041,SLATE)
            rod(foot,face(0,.256,.58),.035,STEEL)
            rod(foot-r*.126,foot+r*.126,.072,CARBON,12)
            stem=face(0,1.37,.831)
            rod(foot,stem,.024,ALLOY)
            rod(stem,face(0,1.34,.476),.022,ALLOY)
            rod(foot,foot+Y*.23,.056,PATINA,12)
            for j in range(7):
                t=j/6.
                a=face(0,.267+1.063*t,1.234-.41*t+.07*sin(3.14*t))
                b=face(0,.267+1.063*(t+.14),1.234-.41*(t+.14)+.07*sin(3.14*(t+.14)))
                rod(a,b,.0125,BLACK,7)
            rod(stem-Y*.182,stem+Y*.027,.049,SLATE,12)
            rod(stem+Y*.025,stem+Y*.146,.035,SOUND,12)
            rod(stem+Y*.144,stem+Y*.168,.043,STEEL,12)


def receptor():
    s=plane((0,0,0),X,-Z,Y)
    with section("Transducer"):
        lathe(s,[(.204,0),(.256,.025),(.256,.097),(.187,.136),(.172,.154),(.172,.51),
                 (.116,.62),(.083,.638),(.055,.638),(.051,.674)],
              [ALLOY,BLUE,STEEL,SLATE,CARBON,WHITE,STEEL,ALLOY,ICE],32,close=True)
        for k in range(3):
            y=.177+.113*k
            r=.196
            lathe(s,[(.171,y),(.201,y+.012),(.201,y+.028),(.177,y+.04)],
                  [STEEL,SOUND,ALLOY],24)
        for i in range(6):
            a=tau*i/6
            r=X*cos(a)-Z*sin(a)
            n=Z*cos(a)+X*sin(a)
            s1=plane((0,0,0),r,Y,n)
            stem=s1(0,.34,.705)
            rod(s1(0,.067,.193),stem-Y*.083,.018,ALLOY)
            rod(s1(0,.572,.141),stem+Y*.083,.013,STEEL)
            cell=plane(stem,X,-Z,Y)
            lathe(cell,[(.065,-.208),(.095,-.175),(.095,-.094),(.079,-.082),
                        (.079,.077),(.096,.082),(.096,.167),(.063,.192)],
                  [SLATE,WHITE,STEEL,PATINA,ALLOY,AMBER,SLATE],18,close=True)
            for j in range(5):
                h=-.071+j*.032
                lathe(cell,[(.079,h),(.084,h+.003),(.084,h+.016),(.079,h+.02)],CARBON,18)
            for sign in (-1,1):
                rod(stem+Y*.192*sign,stem+Y*.241*sign,.03,ICE,12)
            handle(stem+r*.082-Y*.119,stem+r*.082+Y*.119,r,.092,.012,YELLOW)


def save():
    for batch in batches:
        obj=batch.mesh()
        assert not obj.data.validate(verbose=True),batch.name
        tree=BVHTree.FromPolygons(batch.v,batch.f)
        keep=batches[:]
        batches[:]=[batch]
        ambient_bake(tree)
        batches[:]=keep
    sc.name="ECHO-7 Linnet Cove"
    bpy.ops.export_scene.gltf(
        filepath=str(out), export_format="GLB", export_vertex_color="ACTIVE",
        export_texcoords=True, export_yup=True, export_normals=True, export_cameras=False,
        export_lights=False, export_animations=False, export_apply=True)
    data=out.read_bytes()
    size=struct.unpack_from("<I",data,12)[0]
    doc=json.loads(data[20:20+size])
    groups=[pr for m in doc["meshes"] for pr in m["primitives"]]
    triangles=sum(doc["accessors"][p["indices"]]["count"]//3 for p in groups)
    assert len(doc["meshes"])==len(batches)
    assert all("COLOR_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in groups)
    print("Echo",len(data),"bytes",triangles,"triangles",len(groups),"surfaces")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(out))
    parts=[o for o in bpy.data.objects if o.type=="MESH"]
    assert {o.name for o in parts} == {b.name for b in batches}
    for obj in parts:
        assert not obj.data.validate(verbose=True),obj.name
    print("Echo round trip OK",len(parts),"parts",sum(len(o.data.polygons) for o in parts),"triangles")


if __name__=="__main__":
    pod()
    receptor()
    save()
