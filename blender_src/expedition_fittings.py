"""Mechanical equipment shared by the SF-7 and Tycho expedition modules.

Run in a separate Blender process from the project root.
    blender -b --factory-startup -t 2 --python-exit-code 1 --python blender_src/expedition_fittings.py

Dimensions are metres in the same frame used by vanguard_survey.py. The door
leaves telescope in pairs, the walkway nests under the threshold, the strut
folds about the hull attachment and the meteorology head slews on its hub.
Each moving mesh is exported in its own local frame with an explicit pivot.
"""
import json
import struct
import sys
from pathlib import Path
from math import sin, cos, pi, tau
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).parent))
from vanguard_survey import (
    ROOT, sc, batches, X, Y, Z, section, plane, radial_frame, box, fill,
    rect, stripe, strip_frame, fastener, vents, letters, badge, rod, handle,
    ring, disc, lathe, scuffs, ambient_bake, xyz, GLYPH, CARBON, STEEL, WHITE,
    SLATE, BLUE, ALLOY, AMBER, BLACK, ICE, RED, LAMP, LENS, WARM, CLOUD
)

GLYPH.update({"3": "04 34 43 32 12|32 41 30 00", "B": "00 04 34 43 32 02|32 41 30 00",
              "M": "00 04 22 44 40", "K": "00 04|44 12 40", "X": "00 44|04 40",
              "W": "04 00 22 40 44", "Q": "14 34 43 41 30 10 01 03 14|21 40"})
target = ROOT / "assets/models/explore"


def leaf(k, leading):
    """Pressure dogs, compression rails and escape handles on both sides."""
    with section(("Port" if k < 0 else "Starboard") + ("Seal" if leading else "Slider")):
        s = plane((0, 0, 0))
        box(s, 0, 0, .023, .595, 2.45, .046, CARBON, .021, .009, base=True)
        for side in (-1, 1):
            s = plane((0, 0, 0), X*side, Y, Z*side)
            toward = k*side
            box(s, 0, 0, .038, .56, 2.395, .016, SLATE, .073, .006, ALLOY)
            strip_frame(s, rect(0, 0, .519, 2.33, .082), .039, .01, STEEL)
            box(s, 0, .045, .045, .487, 1.97, .010, BLUE, .103, .004)
            if leading:
                for y, h in [(.679, .642), (.13, .396), (-.562, .923)]:
                    box(s, 0, y, .056, .438, h, .012, WHITE if y > .3 else SLATE, .07, .006, ALLOY)
                    for x in (-.166, .166):
                        for t in (-1, 1):
                            fastener(s, x, y+t*(h*.5-.064), .057, .013)
                stripe(s, (-.193*toward, .547), (.193*toward, .547), .057, .051, AMBER)
                badge(s, 0, .806, .058, .22, BLUE)
                letters(s, "AIRLOCK", 0, .644, .058, .044, BLUE)
                box(s, 0, .16, .063, .282, .142, .008, CARBON, .024, .003)
                for i in range(3):
                    box(s, .085*(i-1), .16, .067, .055, .061, .005, ICE, .008, .002)
                box(s, 0, -.525, .062, .27, .495, .008, CARBON, .058, .004)
                for t in (-1, 1):
                    box(s, 0, -.525+t*.144, .07, .136, .068, .011, ALLOY, .011, .004)
                handle(s(0, -.675, .069), s(0, -.375, .069), Z*side, .042, .0155, AMBER)
                letters(s, "PULL", 0, -.263, .064, .034, WHITE)
                for i in range(3):
                    x = (i-1)*.063
                    stripe(s, (x-.012, -.889), (x+.012, -.815), .058, .025, AMBER)
                box(s, -.276*toward, 0, .059, .027, 2.263, .039, ALLOY, .009, .004)
                for i in range(5):
                    box(s, -.269*toward, (i-2)*.444, .061, .043, .199, .025, STEEL, .014, .003)
            else:
                for sign in (-1, 1):
                    box(s, 0, sign*.61, .052, .412, .692, .012, WHITE, .063, .004, SLATE)
                    for i in range(3):
                        x = (i-1)*.087
                        stripe(s, (x-.039*toward, sign*.487), (x+.039*toward, sign*.665),
                               .054, .05, AMBER if i == 2 else SLATE)
                    for x in (-.137, .137):
                        fastener(s, x, sign*.892, .054, .014)
                box(s, 0, .002, .05, .372, .261, .014, CARBON, .052, .005)
                letters(s, "07", 0, .02, .052, .136, WHITE)
                stripe(s, (-.102, -.076), (.102, -.076), .053, .009, ICE)
            for y in (-1.09, 1.09):
                for i in range(6):
                    x = (i-2.5)*.064
                    stripe(s, (x-.017, y-.024), (x+.017, y+.024), .04, .023, AMBER)


def walkway():
    """2.18 m wide, 7.65 m walk, 25 tread lanes. One rigid telescoping insert."""
    with section("AccessRamp"):
        s = plane((0, 0, 0), X, Z, Y)
        box(s, 0, 3.825, -.036, 2.18, 7.65, .141, CARBON, .074, .019, base=True)
        box(s, 0, 3.825, -.013, 1.79, 7.61, .034, ALLOY, .058, .01)
        for k in (-1, 1):
            box(s, k, 3.825, .042, .172, 7.62, .106, STEEL, .051, .012, SLATE)
            box(s, k, 3.825, .049, .128, 7.48, .011, BLUE, .032, .005)
            stripe(s, (k*.832, .072), (k*.832, 7.59), -.010, .025, AMBER)
            stripe(s, (k*.885, .072), (k*.885, 7.59), -.010, .019, WHITE)
            for i in range(11):
                y = .4+i*.682
                box(s, k, y, .055, .086, .536, .012, CARBON, .02, .004)
                box(s, k, y, .057, .038, .434, .004, ICE if i%3 else LAMP, .016, .001)
                for z in (-.3, .3):
                    fastener(s, k, y+z, .05, .021)
            for edge in (.38, 7.287):
                for i in range(7):
                    y = edge+(i-3)*.080
                    stripe(s, (k*.853, y-.034), (k*.911, y+.002), -.008, .043, BLACK)
        for i in range(25):
            y = .187+i*.303
            box(s, 0, y, -.003, 1.563, .29, .017, SLATE, .029, .008, STEEL)
            for t in (-1, 1):
                fastener(s, .712*t, y, -.002, .018)
                for j in range(3):
                    z = y + (j-1)*.08
                    box(s, .356*t, z, .006, .522, .034, .012, CARBON, .01, .004)
                    stripe(s, (.116*t, z-.009), (.596*t, z-.009), .007, .004, ALLOY)
                if i%6 == 2:
                    stripe(s, (0, y-.026), (.083*t, y+.053), .001, .026, WHITE)
            if i%4 == 0:
                scuffs(s, (-.654, y-.124), (.654, y-.124), .0005, 6, .008)
        for z in (.08, 7.57):
            for i in range(16):
                x = (i-7.5)*.098
                stripe(s, (x-.014, z-.036), (x+.014, z+.036), .008, .044, AMBER)
        for k in (-1, 1):
            # Flush rolled-edge rails and weather boots. Keep the centre clear.
            for i in range(5):
                z = i*1.48+.85
                a = s(k*1.066, z-.654, .021)
                b = s(k*1.066, z+.654, .021)
                handle(a, b, Y, .136, .022, STEEL)
                rod(a.lerp(b, .14)+Y*.136, a.lerp(b, .86)+Y*.136, .026, AMBER, 8)
            rod(s(k*.774, .126, -.141), s(k*.774, 7.44, -.141), .059, ALLOY)
            rod(s(k*.774, .116, -.141), s(k*.774, 3.722, -.141), .074, STEEL)


def oleo(k):
    """Double wishbone and sprung foot with a hinge at the hull bearing."""
    with section("BogiePort" if k < 0 else "BogieStarboard"):
        a = Vector((0, 0, 0))
        b = Vector((k*.42, -1.45, .38))
        leg = radial_frame(a, b)
        length = b.length
        lathe(leg, [(.186, 0), (.186, .55), (.204, .59), (.204, .735), (.173, .76),
                    (.151, .76), (.151, .79), (.121, .79), (.121, length-.12),
                    (.18, length-.08), (.18, length-.021), (.141, length)],
              [ALLOY, STEEL, WHITE, STEEL, ALLOY, AMBER, CARBON, STEEL, SLATE, SLATE, ALLOY], 20, close=True)
        for i in range(7):
            y = .172+i*.059
            lathe(leg, [(.186, y), (.199, y+.007), (.199, y+.035), (.186, y+.045)], CARBON, 16)
        for t in (-1, 1):
            side = X*t
            foot = b + side*.181
            rod(foot, a.lerp(b, .52) + side*.31 - Z*.24, .047, SLATE)
            rod(a.lerp(b, .52) + side*.31 - Z*.24, a.lerp(b, .21) + side*.164, .051, ALLOY)
            rod(a.lerp(b, .52) + side*.26 - Z*.24, a.lerp(b, .52) + side*.34 - Z*.24, .084, AMBER)
        for t in (-1, 1):
            start = Vector((t*.424, .15, .562))
            joint = start.lerp(b, .401)
            rod(start, joint, .067, SLATE)
            rod(joint, joint.lerp(b, .30), .073, WHITE)
            rod(joint.lerp(b, .30), b, .041, STEEL)
        rod(b-X*.308, b+X*.308, .151, STEEL, 16)
        for t in (-1, 1):
            radial = radial_frame(b+X*t*.305, X*t)
            disc(radial, 0, 0, .007, .126, CARBON, 16)
            ring(radial, 0, 0, .009, .10, .016, AMBER, 20)
            disc(radial, 0, 0, .011, .062, STEEL, 8)
        f = plane(b, X, Z, Y)
        box(f, 0, 0, -.109, .824, 1.258, .12, CARBON, .18, .017, base=True)
        box(f, 0, 0, -.075, .797, 1.222, .043, STEEL, .167, .019, ALLOY)
        box(f, 0, 0, -.046, .730, 1.094, .046, SLATE, .14, .012)
        for t in (-1, 1):
            for i in range(4):
                z = .289*t+i*.065*t
                stripe(f, (-.221, z), (.221, z), -.043, .032, AMBER if i==1 else ALLOY)
            for side in (-1, 1):
                fastener(f, .267*side, .377*t, -.039, .031)
            for i in range(5):
                rod(f(t*.29, .25*(i-2), -.213), f(t*.32, .25*(i-2), -.189), .058, CARBON, 8)


def relay():
    with section("RelayBase"):
        spindle = plane((0, 0, 0), X, Z, Y)
        lathe(spindle, [(.259, -.22), (.258, .326), (.366, .47), (.366, .543),
                         (.272, .591), (.272, .99), (.304, 1.04), (.304, 1.13),
                         (.209, 1.203), (.125, 1.203), (.125, 1.58), (.184, 1.627),
                         (.184, 1.698), (.141, 1.717)],
              [CARBON, ALLOY, STEEL, SLATE, BLUE, SLATE, AMBER, WHITE,
               ALLOY, STEEL, CARBON, SLATE, STEEL], 24, close=True)
        for i in range(4):
            angle = i*pi/2
            n = X*sin(angle)+Z*cos(angle)
            r = X*cos(angle)-Z*sin(angle)
            s = plane((0, 0, 0), r, Y, n)
            box(s, 0, .794, .294, .346, .425, .103, WHITE, .052, .012, SLATE, True)
            if i%2 == 0:
                box(s, 0, .829, .31, .281, .203, .019, CARBON, .024, .007, STEEL)
                for j in range(4):
                    stripe(s, (-.112, .775+j*.034), (.112-(j%3)*.047, .775+j*.034), .314,
                           .012, ICE if j != 3 else LAMP)
                letters(s, "RELAY", 0, .678, .296, .042, BLUE)
            else:
                vents(s, 0, .793, .308, .25, .261, 5)
            for x in (-.123, .123):
                fastener(s, x, .96, .297, .011)
            a, b = s(0, .499, .317), s(0, .038, .778)
            rod(a-r*.059, b-r*.059, .034, ALLOY)
            rod(a+r*.059, b+r*.059, .034, ALLOY)
            rod(a, b, .047, AMBER)
            rod(b+Y*.037, b-Y*.188, .092, STEEL, 8, .076)
            rod(b-r*.103, b+r*.103, .052, CARBON)
            rod(b+Y*.011, s(0, .196, .178), .019, STEEL)
            rod(s(.099, 1.186, .151), s(.099, 1.533, .151), .024, SLATE)
        for i in range(5):
            y = 1.268+.049*i
            lathe(spindle, [(.126, y), (.14, y+.005), (.14, y+.023), (.127, y+.028)], CARBON, 16)
        lathe(spindle, [(.188, 1.646), (.188, 1.683)], ICE, 24)
        for k in (-1, 1):
            a = Vector((k*.33, 1.093, -.018))
            rod(a, a+Y*.89, .012, ALLOY)
            rod(a, a+Y*.164, .027, STEEL)
            rod(a+Y*.886, a+Y*.924, .015, LAMP)
    with section("RelayOptic"):
        s = plane((0, .151, 0))
        box(s, 0, 0, .138, .423, .233, .276, WHITE, .055, .021, SLATE, True)
        for k in (-1, 1):
            f = plane((k*.092, .136, .137))
            lathe(f, [(.077, 0), (.077, .048), (.068, .059), (.058, .059), (.055, .027)],
                  [CARBON, STEEL, ALLOY, CARBON], 24)
            disc(f, 0, 0, .03, .057, LENS, 24)
            ring(f, 0, 0, .032, .043, .008, ICE, 24)
            disc(f, 0, 0, .036, .015, ICE, 16)
        top = plane((0, .263, 0), X, Z, Y)
        lathe(top, [(.081, 0), (.081, .016), (.065, .016), (.065, .103),
                    (.054, .125), (.044, .126)], [SLATE, STEEL, LAMP, LAMP, STEEL], 16, close=True)


def save(name):
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    for batch in batches:
        batch.mesh().select_set(True)
        # Bake only self-occlusion, leaving articulation free of ghost shadows.
        tree = BVHTree.FromPolygons(batch.v, batch.f)
        others = batches[:]
        batches[:] = [batch]
        ambient_bake(tree)
        batches[:] = others
    bpy.context.view_layer.objects.active = batches[0].obj
    out = target / (name+".glb")
    bpy.ops.export_scene.gltf(
        filepath=str(out), export_format="GLB", export_vertex_color="ACTIVE",
        export_texcoords=True, export_yup=True, export_normals=True, export_cameras=False,
        export_lights=False, export_animations=False, use_selection=True, export_apply=True)
    data = out.read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    asset = json.loads(data[20:20+length])
    draws = [p for mesh in asset["meshes"] for p in mesh["primitives"]]
    triangles = sum(asset["accessors"][p["indices"]]["count"]//3 for p in draws)
    print("Exported", name, len(data), "bytes,", triangles, "triangles,", len(draws), "surfaces")
    assert len(asset["meshes"]) == len(batches)
    assert all("COLOR_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in draws)
    batches.clear()


for side in (-1, 1):
    leaf(side, True)
    leaf(side, False)
walkway()
save("pressure_lock")
for side in (-1, 1):
    oleo(side)
save("landing_gear")
relay()
save("survey_relay")
