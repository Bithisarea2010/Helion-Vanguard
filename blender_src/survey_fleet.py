"""Helion Vanguard • modular expedition fleet.

Generate the shared pressure hull and seven survey kits from the project root.
    blender -b --factory-startup --threads 2 --python-exit-code 1 --python blender_src/survey_fleet.py
To render a selected ship, append -- --ships wasp --preview /absolute/dir
Use --kits-only to preserve an existing cell. Use --check-only --quick for
iterations. --source accepts the exact path to a
separate checkout's vanguard_survey.py for isolated workshop builds.

Instantiate survey_cell.glb and the chosen <id>_survey.glb as siblings under a
single identity transform. Apply the SF-7 authored material profile to the parent
for the player's hull paint and drive glow. The cockpit, ramp, pressure leaves
and four bogies are shared Godot components. None are duplicated here.

All dimensions are metres in +X starboard, +Y up, +Z aft space. The cockpit eye
is (0, .485, -3.8). Front struts attach at (±1.45, -1.621, -2.7), aft struts at
(±2, -1.621, 3.1). Ramp keep-out is a full 2.26 m strip behind the pressure sill.
"""
import argparse
from functools import partial
import importlib.util
import json
from math import cos, sin, tau, radians, sqrt
from pathlib import Path
import struct
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

if not bpy.app.background or "--factory-startup" not in sys.argv:
    raise RuntimeError("Run as a separate background job with --factory-startup.")

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "models" / "explore"
DEFAULT_SOURCE = Path(__file__).resolve().with_name("vanguard_survey.py")
PALETTES = {
    # Paint and engine colours are authored in display sRGB to match ShipDB.
    "wasp":      ("SF-3",  (.85,.55,.15),(.4,.8,1)),
    "hammer":    ("SG-9",  (.35,.4,.45),(1,.45,.15)),
    "raptor":    ("SM-5",  (.20,.5,.55),(.6,.4,1)),
    "specter":   ("SR-2",  (.16,.17,.20),(.55,.30,1)),
    "paladin":   ("SA-11", (.52,.5,.3),(1,.55,.14)),
    "peregrine": ("SF-12", (.08,.22,.34),(.18,.73,1)),
    "aegis":     ("SA-14", (.62,.13,.045),(.35,.75,1)),
}

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("--source",type=Path,default=DEFAULT_SOURCE)
cli.add_argument("--ships",choices=tuple(PALETTES),nargs="+",default=list(PALETTES))
cli.add_argument("--check-only",action="store_true")
output=cli.add_mutually_exclusive_group()
output.add_argument("--cell-only",action="store_true",help="Rebuild the common crew cell alone.")
output.add_argument("--kits-only",action="store_true",help="Keep a pre-built cell on disk.")
cli.add_argument("--quick",action="store_true")
cli.add_argument("--preview",type=Path)
cli.add_argument("--views",nargs="+",default=["bow","chase","stern"])
args = cli.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])


def load_workshop():
    # The authoring library initializes an empty factory file and provides the
    # proven shell generator, gear mounts, hard-surface tools, and AO baker.
    # Its standalone CLI receives no export paths when used as a library.
    path=args.source.resolve()
    if path.name!="vanguard_survey.py" or not path.is_file():
        raise FileNotFoundError("Required SF-7 project source: "+str(path))
    spec=importlib.util.spec_from_file_location("sf7_workshop",path)
    workshop=importlib.util.module_from_spec(spec)
    argv=sys.argv
    old_bytecode=sys.dont_write_bytecode
    try:
        sys.dont_write_bytecode=True
        sys.argv=argv[:argv.index("--")] if "--" in argv else argv[:]
        spec.loader.exec_module(workshop)
    finally:
        sys.argv=argv
        sys.dont_write_bytecode=old_bytecode
    return workshop


sf=load_workshop()
sc=sf.sc
X,Y,Z=sf.X,sf.Y,sf.Z
SIDES=(-1,1)
section,plane,face,fill,rect,plate,box=sf.section,sf.plane,sf.face,sf.fill,sf.rect,sf.plate,sf.box
rod,lathe,disc,ring,handle=sf.rod,sf.lathe,sf.disc,sf.ring,sf.handle
frame,stripe,fastener=sf.strip_frame,sf.stripe,sf.fastener
# Return the exposed edges of every cooling blade on the removable kits.
# Leave the workshop defaults used by pressure_cell untouched.
vents=partial(sf.vents,closed=True)
stroke,badge,scuffs,material=sf.letters,sf.badge,sf.scuffs,sf.material
WHITE,CLOUD,PEARL,SLATE,BLUE=sf.WHITE,sf.CLOUD,sf.PEARL,sf.SLATE,sf.BLUE
CARBON,BLACK,STEEL,ALLOY,WARM=sf.CARBON,sf.BLACK,sf.STEEL,sf.ALLOY,sf.WARM
BRASS,AMBER,RED,LENS,GLASS=sf.BRASS,sf.AMBER,sf.RED,sf.LENS,sf.GLASS
ICE,LAMP,PORT,STBD=sf.ICE,sf.LAMP,sf.PORT,sf.STBD
sf.GLYPH.update({
    "3":"04 34 43 32 12|32 41 30 00","4":"40 44 01 41","5":"44 04 02 32 41 30 00",
    "6":"44 14 03 01 10 30 41 32 02","8":"12 03 14 34 43 32 12 01 10 30 41 32",
    "9":"00 30 41 43 34 14 03 12 42","B":"00 04 34 43 32 02|32 41 30 00",
    "J":"04 44 41 30 00","K":"00 04|44 12 40","M":"00 04 22 44 40",
    "Q":"14 34 43 41 30 10 01 03 14|21 40","W":"04 00 22 40 44","X":"00 44|04 40",
    "Z":"04 44 00 40","/":"00 44",".":"20 21"
})
CELL=sf.GOLD
HULL=CORE=RING=None
COLOR=NAME=NUMBER=None
ENGINES=[]


def linear(rgb):
    return tuple(c/12.92 if c<=.04045 else ((c+.055)/1.055)**2.4 for c in rgb)



def letters(s,word,x,y,d,height,m,width=.67,weight=.115):
    """Keep mirrored port and starboard maintenance decals right-reading."""
    p=s(x,y)
    right=s(x+1,y)-p
    up=s(x,y+1)-p
    out=s(x,y,1)-p
    # Prefer the same forward alignment for all dorsal badges.
    if out.y>.81 and up.z>.8:
        up=-up
    if right.cross(up).dot(out)<0:
        right=-right
    stroke(plane(p,right,up,out),word,0,0,d,height,m,width,weight)


def lift(s,x,z,r,accent):
    """Recessed ground-effect thruster. Installed in the underside of heavy lift modules."""
    f=plane(s(x,z),X,Z,-Y)
    box(f,0,0,.039,2.711*r,2.59*r,.129,SLATE,.39*r,.032,ALLOY,True)
    lathe(f,[(1.097*r,.027),(1.091*r,.086),(.998*r,.15),(.883*r,.156),
             (.77*r,.151),(.69*r,.058)],[CARBON,ALLOY,STEEL,accent,WARM],20)
    disc(f,0,0,.046,.74*r,BLACK,20)
    ring(f,0,0,.052,r*.565,r*.046,STEEL,20)
    for i in range(8):
        t=i*tau/8
        stripe(f,(r*.19*cos(t),r*.19*sin(t)),(.513*r*cos(t+.28),.513*r*sin(t+.28)),.058,.039,ALLOY)
    disc(f,0,0,.062,.214*r,STEEL,12)
    disc(f,0,0,.064,.152*r,CARBON,12)
    for j in SIDES:
        for i in SIDES:
            fastener(f,i*r*.989,j*r*.941,.043,.039)


def cull_internal_seams(batch):
    # Before combining the mirror halves remove matching internal faces on
    # their weld plane. Catch any unexpected repeated exterior panel early.
    seen={}
    skip=set()
    for i,f in enumerate(batch.f):
        key=tuple(sorted(f))
        if key in seen:
            assert all(abs(batch.v[j].x)<.00001 for j in f),(i,seen[key],[batch.v[j] for j in f])
            skip.update((i,seen[key]))
        else:
            seen[key]=i
    for attr in ("f","paint","tone","smooth"):
        setattr(batch,attr,[v for i,v in enumerate(getattr(batch,attr)) if i not in skip])


def pressure_cell():
    """Only the fixed chassis. No vessel designation or drive-specific parts."""
    def common_labels(surface,word,*a,**kw):
        return letters(surface,{"SURVEY 07":"SURVEY","SF-7":"SCAN"}.get(word,word),*a,**kw)
    old_lift=sf.pad_thruster
    sf.letters=common_labels
    sf.pad_thruster=lambda k,z: None
    try:
        with section("Survey pressure cell"):
            for k in SIDES:
                sf.press_shell(k)
                sf.cockpit_surround(k)
                sf.pressure_lock(k)
            sf.tail_bulkhead()
            sf.ventral_array()
            # Close the first loft station independently of the SF-7 crown.
            nose=plane((0,-.489,-10.88),X,Y,-Z)
            box(nose,0,0,.033,.357,.141,.129,ALLOY,.046,.014,STEEL,True)
            box(nose,0,0,.037,.302,.093,.027,BLACK,.035,.01)
            for x in (-.078,.078):
                disc(nose,x,0,.039,.037,LENS,12)
                disc(nose,x,0,.043,.018,ICE,12)
    finally:
        sf.letters=stroke
        sf.pad_thruster=old_lift
    batch=sf.batches[-1]
    # Ship livery is resolved by HullMaterial's _hull slot in the game.
    # The shared source has neutral defaults for inspecting it on its own.
    cull_internal_seams(batch)
    coating={WHITE:CELL,CLOUD:SLATE,BLUE:CARBON,CELL:PEARL}
    batch.paint=[coating.get(m,m) for m in batch.paint]
    p=CELL.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value=(.357,.428,.482,1)
    CELL.diffuse_color=(.357,.428,.482,1)
    return batch


def nav(k):
    return STBD if k>0 else PORT


def span(k,stations,accent=PEARL,*,small=False,skin=None,stealth=False,marks=True):
    """Loft a tapered lifting surface through (x, leading z, trailing z, y, half-depth)."""
    skin=skin or HULL
    rows=[a[0] for a in stations]
    first,last=rows[0],rows[-1]
    thickness=[(0,.15),(.055,.71),(.19,1),(.72,1),(.97,.37),(1,.19)]
    def wing(j):
        def surface(x,t,h=0):
            nose,tail,y,r=sf.tabulate(x,stations)
            return Vector((k*x,y+j*(r*sf.tabulate(t,thickness)[0]+h),nose+(tail-nose)*t))
        return surface
    stops=[row[0] for row in thickness]
    top=wing(1)
    bottom=wing(-1)
    # A continuous substructure prevents holes in hinge and panel reveals.
    for s in (top,bottom):
        sf.sheet(s,first,last,0,1,0,CARBON,rows,stops,smooth=False)
        def panel(a,b,u,v,m,h=.016,edge=SLATE):
            sf.sheet(s,a,b,u,v,h,m,rows,stops,h+.005,edge,smooth=False)
        for i,(l,r) in enumerate(zip(rows,rows[1:])):
            a,b=l+.012,r-.012
            panel(a,b,.006,.054,ALLOY if stealth else STEEL)
            panel(a,b,.062,.157,accent if i!=0 or small else skin)
            panel(a,b,.166,.187,ALLOY if stealth else CARBON,.012)
            panel(a,b,.195,.698,skin if i<len(rows)-2 or not small else accent)
            panel(a,b,.708,.743,ALLOY,.012)
            panel(a,b,.756,.947,ALLOY if i%2==0 else CARBON,.021)
            panel(a,b,.952,.986,CARBON if stealth else SLATE,.013)
            panel(a+.014,b-.014,.88,.901,SLATE if stealth else accent,.026)
            for j in range(3):
                x=l+(.71+.057*j)*(r-l)
                panel(x-.012,x+.012,.791,.86,accent,.027)
                panel(x-.023,x+.024,.92,.941,STEEL,.024)
            if s==top:
                # A slim riveted actuator fairing straddles each flap hinge.
                x=l+.21*(r-l)
                w=min(.081,(r-l)*.11)
                panel(x-w,x+w,.549,.802,ALLOY,.036)
                panel(x-w*.48,x+w*.48,.583,.768,accent,.043)
                for q in (a+.051,b-.051):
                    for t in (.26,.674):
                        if b-a>.24:
                            disc(s,q,t,.019,.016,ALLOY,6)
        extent=last-first
        for frac,weight in ((.84,.023),(.89,.008)):
            x=first+frac*extent
            panel(x,x+weight*extent,.199,.694,accent,.022)
        panel(last-.102,last-.022,.20,.669,CARBON,.026)
        if not stealth:
            panel(last-.074,last-.048,.249,.492,nav(k),.032)
    for x,direction in ((first,-k*X),(last,k*X)):
        for t,u in zip(stops,stops[1:]):
            face([top(x,t),top(x,u),bottom(x,u),bottom(x,t)],ALLOY,direction)
    for a,b in zip(rows,rows[1:]):
        for t,out in ((0,-Z),(1,Z)):
            face([top(a,t),top(b,t),bottom(b,t),bottom(a,t)],ALLOY,out)
    if small or not marks:
        return
    # Stencils use a local orthographic basis on the broadest clean panel.
    a,b=max(zip(stations[1:],stations[2:]),key=lambda v:v[1][0]-v[0][0])
    x=a[0]+(.73 if NAME=="WASP" else .50)*(b[0]-a[0])
    p=top(x,.456,.025)
    slope=((b[3]+b[4])-(a[3]+a[4]))/(b[0]-a[0])
    mark=plane(p,X+Y*(k*slope),-Z,Y)
    h=min(.34,.119*(a[2]+b[2]-a[1]-b[1]),(.42 if NAME=='WASP' else .61)*(b[0]-a[0])/len(NUMBER))
    if k>0:
        letters(mark,NUMBER,0,0,0,h,CARBON if NAME=='WASP' else accent,.64,.129)
        for side in (-1,1):
            stripe(mark,(side*h*.46*len(NUMBER),-h*.82),(side*h*.46*len(NUMBER),-h*.68),0,h*.19,accent)
    else:
        badge(mark,0,0,0,1.96*h,CARBON if NAME=='WASP' else accent)
    for q in (.14,.892):
        x=a[0]+(b[0]-a[0])*q
        panel_surf=plane(top(x,.5,.019),X+Y*(k*slope),-Z,Y)
        frame(panel_surf,rect(0,0,.148,.29,.03),0,.012,ALLOY)
        stripe(panel_surf,(-.043,0),(.043,0),.002,.021,accent)
    for row in stations[1:-1]:
        a=top(row[0],.204,.02)
        b=top(row[0],.69,.02)
        for q in (.19,.42,.71):
            rod(a.lerp(b,q),a.lerp(b,q+.046),.014,STEEL,6)


def rudder(k,x,y,z,chord,rake,height,top,tilt,accent=PEARL,*,stealth=False):
    """All-moving stabilizer. The quarter chord sweeps aft independently of cant."""
    up=Vector((k*tilt,height,0)).normalized()
    h=sqrt(tilt*tilt+height*height)
    outward=Vector((k*height,-tilt,0)).normalized()
    centre=Vector((k*x,y,z))
    for j in SIDES:
        s=plane(centre,Z,up,j*outward)
        path=[(0,0),(chord,0),(rake+top,h*.919),(rake+top-.081,h),
              (rake+.117,h),(rake,h-.074),(.152,.091)]
        plate(s,path,.081,.081,CARBON,.028,ALLOY)
        def interp(t,a):
            return rake*t+(chord*(1-t)+top*t)*a,h*t
        def tile(l,r,a,b,m,d=.105):
            outline=[interp(t,q) for t,q in ((l,a),(l,b),(r,b),(r,a))]
            plate(s,outline,d,.059,m,.012,ALLOY,True)
        tile(.058,.946,.039,.159,accent)
        tile(.058,.19,.167,.766,SLATE)
        tile(.197,.945,.167,.766,HULL)
        tile(.058,.556,.777,.949,ALLOY)
        tile(.574,.926,.777,.939,SLATE if not stealth else HULL)
        tile(.950,.982,.187,.873,accent)
        tile(.754,.804,.213,.75,accent,.115)
        tile(.704,.721,.213,.75,accent,.115)
        for l in (.094,.398,.639,.835):
            stripe(s,interp(l,.777),interp(l,.907),.114,.049,STEEL)
        if j>0:
            c=interp(.465,.474)
            decal=plane(s(*c,.109),Z*k,up,outward)
            badge(decal,0,0,0,min(h*.305,chord*.199),accent)
            number=NUMBER.split("-")[-1]
            letters(decal,number,-.006,-h*.189,.001,h*.079,accent)
            scuffs(s,interp(.32,.08),interp(.825,.08),.109,12,.023)
    p=centre+up*h+Z*(rake+top*.596)
    rod(p-Z*(top*.24),p+Z*(top*.183),.091,CARBON,10)
    if not stealth:
        rod(p-Z*(top*.165),p+Z*(top*.151),.094,nav(k),10)


def boom(k,x,y,a,b,r=.21,*,needle=0,paint=None,optic=True):
    """Telescoping survey boom with insulated head and an aft trim thruster."""
    assert b>a+4*r
    color=paint or HULL
    s=plane((k*x,y,0),k*X,Y,Z)
    lathe(s,[(r*.51,a),(r*.87,a+.69*r),(r,a+2*r),(r,b-1.6*r),
             (r*.83,b-.5*r),(r*.761,b),(r*.62,b),(r*.61,b-.38*r)],
          [STEEL,color,CARBON,color,ALLOY,STEEL,BLACK],16)
    disc(s,0,0,b-.375*r,r*.619,BLACK)
    ring(s,0,0,b-.326*r,r*.509,.113*r,RING,16)
    for d,w,m in ((a+1.79*r,.13*r,SLATE),(b-1.8*r,.13*r,WARM),(a+2.31*r,.24*r,STEEL)):
        lathe(s,[(r*.928,d),(r*1.03,d+.07*r),(r*1.03,d+w),(r,d+w+.03*r)],[ALLOY,m,SLATE],16)
    for i in range(4):
        t=i*tau/4+.077
        lathe(s,[(r*.98,a+2.679*r),(r*1.036,a+2.84*r),(r*1.036,b-2.497*r),(r*.988,b-2.25*r)],
              [STEEL,color if i in (0,1) else ALLOY,SLATE],4,t,t+1.445,close=True)
    t=plane((k*x,y,a),k*X,Y,-Z)
    disc(t,0,0,.003,.521*r,LENS,16)
    ring(t,0,0,.011,.451*r,.075*r,ICE if optic else WARM,16)
    if needle:
        rod(t(0,0,-.041*r),t(0,0,needle*.41),.322*r,STEEL,12,.24*r)
        lathe(t,[(.461*r,-.036*r),(.484*r,.011*r),(.365*r,.133*r),(.294*r,.123*r)],
              [CARBON,ALLOY,STEEL],16)
        rod(t(0,0,needle*.38),t(0,0,needle*.863),.22*r,ALLOY,10,.126*r)
        rod(t(0,0,needle*.857),t(0,0,needle),.131*r,WARM,10,.088*r)
    exterior=plane((k*x,y,(a+b)*.5),Z,Y,X*k)
    box(exterior,0,0,1.077*r,.314*(b-a),.54*r,r*.2,SLATE,.047,.014,base=True)
    box(exterior,0,0,1.125*r,.218*(b-a),.22*r,r*.14,nav(k) if optic else WARM,.008,.004)


def nozzle_hardware(k,x,y,a,b,r,compact):
    """Metered low-pressure inlet, variable throat and a service return.

    The centre and terminal plane are those of axial_drive. All bright
    diffuser surfaces are recessed within the pre-existing outlet.
    """
    sectors,paint,metal,skew,clock={
        "WASP":(9,HULL,STEEL,.289,.144),
        "HAMMER":(6,RED,ALLOY,.041,.262),
        "RAPTOR":(7,HULL,WARM,.273,.179),
        "PALADIN":(8,PEARL,WARM,.103,.015),
        "PEREGRINE":(11,PEARL,STEEL,.332,.081),
        "AEGIS":(8,HULL,STEEL,.188,.181),
    }[NAME]
    inlet=plane((k*x,y,a),X*k,Y,-Z)
    exit_ring=plane((k*x,y,b),X*k,Y,Z)
    n=sectors*4
    def race(s,p,m,count=n,start=0,end=tau):
        lathe(s,[(u*r,v*r) for u,v in p],m,count,start,end,close=end-start<tau-.0001)
        if end-start<tau-.0001:
            # Close the slide against its mating face, including the edge
            # visible between two blades at a grazing chase-camera angle.
            lathe(s,[(p[-1][0]*r,p[-1][1]*r),(p[0][0]*r,p[0][1]*r)],
                  CARBON,count,start,end,curved=False)
    # Two narrow joints around the accessible front barrel. Faceted
    # ferrules and metal shoulders break up the reflection on the lip.
    for d,rad,finish in [(-1.59,1.025,SLATE),(-1.106,1.029,metal),(-.524,.973,ALLOY)]:
        race(inlet,[(rad-.039,d-.051),(rad,d-.037),(rad,d+.031),(rad-.047,d+.058)],
             [ALLOY,finish,STEEL])
    race(inlet,[(.66,-.317),(.628,-.163),(.597,-.139),(.582,-.169),(.575,-.416)],
         [ALLOY,STEEL,CARBON,SLATE])
    race(inlet,[(.239,-.382),(.251,-.328),(.221,-.296),(.169,-.297),(.128,-.329)],
         [CARBON,ALLOY,metal,CARBON])
    gap=tau/sectors
    for j in range(sectors):
        t=gap*j+clock
        u=t+.046
        v=t+gap-.043
        race(inlet,[(.876,-.311),(.928,-.262),(.921,-.193),(.814,-.043),
                    (.773,-.013),(.741,-.026)],
             [ALLOY,CARBON,paint if j%3 else metal,STEEL,ALLOY],4,u,v)
        # Interleaved protection bars follow the twist of the fan.
        if not compact or j%2==0:
            anchor=sf.corner(inlet,(0,0),.208*r,t+skew,-.316*r)
            joint=sf.corner(inlet,(0,0),.434*r,t+skew*.64,-.247*r)
            tip=sf.corner(inlet,(0,0),.609*r,t,-.225*r)
            rod(anchor,joint,.021*r,ALLOY,6,.016*r)
            rod(joint,tip,.016*r,STEEL,6,.023*r)
        # Every other shoe has a second wear strip. Keep the centre jet
        # and the full circumference of its existing glow visible aft.
        race(exit_ring,[(.922,-.608),(.957,-.557),(.966,-.462),
                        (.93,-.271),(.912,-.183),(.873,-.138)],
             [CARBON,ALLOY,metal if j%2 else paint,SLATE,STEEL],3,u,v)
        if j%2==0:
            race(exit_ring,[(.943,-.487),(.972,-.412),(.925,-.256),(.897,-.231)],
                 [ALLOY,STEEL,CARBON],2,u+.045,u+gap*.373)
        race(exit_ring,[(.375,-.719),(.391,-.553),(.369,-.466),
                        (.317,-.422),(.3,-.456)],
             [CARBON,ALLOY,STEEL,BLACK],3,u,v)
    race(exit_ring,[(.77,-.251),(.736,-.117),(.701,-.137),(.684,-.235),(.664,-.319)],
         [ALLOY,STEEL,metal,CARBON])
    race(exit_ring,[(.224,-.39),(.238,-.339),(.206,-.297),
                    (.171,-.282),(.146,-.301),(.144,-.379)],
         [CARBON,ALLOY,STEEL,RING,ALLOY])
    # External return in a pair of articulated anti-chafe saddles. Angle
    # depends on whether another nacelle occupies the upper half-space.
    angle={"WASP":.261,"HAMMER":.337,"RAPTOR":.291,
           "PALADIN":.316,"PEREGRINE":.27,"AEGIS":.242}[NAME]
    normal=k*X*cos(angle)+Y*sin(angle)
    point=Vector((k*x,y,0.))
    z0=a+2.01*r
    z1=b-2.313*r
    for z,stop in ((.035,.314),(.681,.955)):
        start=point+normal*1.081*r+Z*(z0+(z1-z0)*z)
        end=point+normal*1.081*r+Z*(z0+(z1-z0)*stop)
        rod(start,end,.034*r,metal,8)
        for t in (0.,.903):
            p=start.lerp(end,t)
            rod(p,p+normal*-.147*r,.048*r,ALLOY,8,.079*r)
            rod(p-Z*r*.034,p+Z*r*.062,.052*r,STEEL,8)
        rod(start.lerp(end,.41),start.lerp(end,.502),.039*r,paint,8)


def axial_drive(k,x,y,a,b,r,accent=PEARL,*,compact=False,paint=None):
    """Metered intake, ceramic cowling, expansion joint and tiled field nozzle."""
    color=paint or HULL
    ENGINES.append((round(k*x,3),y,b,round(.72*r,3)))
    assert b-a>r*5.5
    nozzle_hardware(k,x,y,a,b,r,compact)
    n=24 if compact else 32
    z0=a+2.01*r
    z1=b-2.313*r
    casing=plane((k*x,y,0),k*X,Y,Z)
    front=plane((k*x,y,a),k*X,Y,-Z)
    rear=plane((k*x,y,b),k*X,Y,Z)
    def scaled(frame,p,m,count=n,*a,**kw):
        lathe(frame,[(d*r,z*r) for d,z in p],m,count,*a,**kw)
    # Bell mouth with isolated diffuser vanes and an optical centrebody.
    scaled(front,[(.998,-2.14),(.996,-1.47),(.943,-.529),(.814,-.064),
                  (.748,.0),(.677,0),(.638,-.046),(.592,-.367),(.58,-.804)],
           [SLATE,CARBON,color,STEEL,accent,ALLOY,BLACK,CARBON])
    disc(front,0,0,-.8*r,.586*r,BLACK,n)
    for i in range(n//2):
        t=i*tau/(n//2)
        pts=[sf.corner(front,(0,0),rad*r,t+angle,depth*r) for rad,angle,depth in
              [(.236,.13,-.617),(.532,.005,-.458),(.577,.165,-.465),(.281,.27,-.711)]]
        # The compressor blades twist. Split both skins along the same
        # diagonal or a glTF triangulator can swap their depth mid-span.
        rearward=[p+Z*(.026*r) for p in pts]
        for tri in ((0,1,2),(0,2,3)):
            face([pts[q] for q in tri],ALLOY,-Z)
            face([rearward[q] for q in tri],SLATE,Z)
        center=sum(pts,Vector())*.25
        for j in range(4):
            edge=[pts[j-1],pts[j],rearward[j],rearward[j-1]]
            face(edge,STEEL if j==2 else CARBON,(pts[j-1]+pts[j])*.5-center)
    scaled(front,[(.333,-.832),(.319,-.531),(.232,-.339),(.131,-.283)],
           [ALLOY,STEEL,CARBON],16)
    disc(front,0,0,-.281*r,.133*r,LENS,16)
    ring(front,0,0,-.277*r,.107*r,.025*r,ICE,16)
    for i in range(4):
        t=i*tau/4
        scaled(front,[(.979,-1.81),(1.014,-1.64),(1.009,-1.12),(.941,-.463)],
               [STEEL,color,accent if i!=2 else SLATE],n//4,t+.036,t+1.53,close=True)
    # Nested composite bands. Keep seams dark and leave visible thermal breaks.
    lathe(casing,[(.961*r,z0-.045*r),(.988*r,z0+.13*r),(.989*r,z1),(.932*r,z1+.18*r)],
          [STEEL,CARBON,ALLOY],n)
    for q,u,m in ((0,.074,ALLOY),(.079,.282,color),(.29,.661,SLATE),(.668,.82,CARBON),(.834,1,color)):
        z=z0+(z1-z0)*q
        end=z0+(z1-z0)*u
        for i in range(4):
            t=i*tau/4
            lathe(casing,[(.979*r,z),(1.017*r,z+.052*r),(1.017*r,end-.051*r),(.977*r,end)],
                  [STEEL,m if i in (0,1) else ALLOY,CARBON],n//4,t+.029,t+1.538,close=True)
    for j in (0,1,3):
        t=j*tau/4
        for off,h,mat in ((.167,.187,accent),(.791,.805,accent)):
            lathe(casing,[(1.022*r,z0+(z1-z0)*off),(1.022*r,z0+(z1-z0)*h)],mat,
                  n//4,t+.064,t+1.516)
    for angle in (.798,1.583,-.826):
        normal=X*(k*cos(angle))+Y*sin(angle)
        surf=plane(Vector((k*x,y,(z0+z1)*.5))+normal*r*.998,Z,Y*cos(angle)-k*X*sin(angle),normal)
        l=z1-z0
        box(surf,0,0,r*.074,.923*l,.37*r,r*.128,CARBON,.047,.022,base=True)
        if angle>1.5:
            box(surf,-.236*l,0,.097*r,.34*l,.311*r,.082*r,accent,.043,.013)
            for i in range(4):
                z=(.05+i*.039)*l
                box(surf,z,0,.112*r,.021*l,.329*r,.056*r,STEEL,.015,.007)
        else:
            box(surf,.098*l,0,r*.093,.647*l,.305*r,.085*r,SLATE,.047,.011)
            box(surf,-.335*l,0,r*.105,.19*l,.148*r,.079*r,ICE if angle>0 else WARM,.029,.009)
            for i in range(5):
                box(surf,(.13+i*.04)*l,0,r*.121,.021*l,.258*r,.063*r,ALLOY,.012,.007)
    # Ceramic tail fairing, copper breaks and exposed cooling coils.
    scaled(rear,[(.935,-2.496),(.933,-2.171),(.96,-2.113),(.965,-1.822),
                 (.885,-1.739),(.839,-1.235),(.842,-.977),(.902,-.807),
                 (.855,-.104),(.823,-.069),(.753,-.068),(.675,-.631),(.583,-.744)],
           [ALLOY,STEEL,accent,ALLOY,WARM,CARBON,STEEL,ALLOY,STEEL,CARBON,WARM,BLACK])
    for j in range(4):
        z=-1.795+j*.157
        scaled(rear,[(.824,z),(.969,z+.029),(.969,z+.077),(.824,z+.105)],
               [ALLOY,STEEL,SLATE])
    for i in range(n//2):
        t=i*tau/(n//2)
        gap=tau/(n//2)
        # Inconel petals alternate with darker inserts. Light reveals the spacing.
        scaled(rear,[(.83,-1.218),(.931,-.862),(.916,-.445),(.859,-.041),
                     (.834,0),(.79,0),(.743,-.16)],
               [ALLOY,STEEL,ALLOY if i%2 else SLATE,STEEL,WARM,CARBON],
               2,t+.017,t+gap-.018,curved=False,close=True)
        if i%2==0:
            ring(rear,0,0,.002*r,.83*r,.026*r,accent,2,t+.063,t+gap-.065)
    # Concentric, stepped depths keep the throat readable in the chase view.
    disc(rear,0,0,-.74*r,.591*r,BLACK,n)
    scaled(rear,[(.727,-.335),(.705,-.406),(.661,-.545),(.613,-.65)],
           [ALLOY,RING,CARBON])
    ring(rear,0,0,-.716*r,.558*r,.104*r,CORE,n)
    ring(rear,0,0,-.684*r,.399*r,.023*r,STEEL,n)
    scaled(rear,[(.362,-.757),(.317,-.4),(.254,-.354),(.199,-.352)],
           [ALLOY,CARBON,STEEL],16)
    disc(rear,0,0,-.349*r,.152*r,CORE,16)
    for i in range(8):
        t=i*tau/8
        ring(rear,0,0,-.705*r,.569*r,.131*r,ALLOY,1,t,t+.126)


    # Wrap abrasion-resistant inlays and a service panel around the curved skins.
    def wrap(angle):
        def surface(z,w,h=0):
            t=angle+w/r
            return Vector((k*(x+(r*1.017+h)*cos(t)),y+(r*1.017+h)*sin(t),z))
        return surface
    belt=wrap(0)
    zlen=z1-z0
    outside=plane((k*(x+.977*r),y,(z0+z1)*.5),k*Z,Y,k*X)
    w=.309*zlen
    box(outside,0,0,r*.117,w,r*.748,r*.21,CARBON,.101,.034,SLATE,True)
    box(outside,0,0,r*.129,w-.081,r*.591,r*.033,ALLOY,.073,.018)
    stripe(outside,(-w*.372,-.128*r),(w*.369,-.128*r),r*.132,r*.039,accent)
    letters(outside,NAME,0,.063*r,r*.133,min(.211*r,w*.741/len(NAME)),PEARL,.629,.127)
    for i in SIDES:
        for j in SIDES:
            fastener(outside,i*(w*.5-.135),j*r*.161,r*.134,.024*r)
    for j in range(3):
        q=z0+zlen*(.705+j*.038)
        stripe(belt,(q-.081*r,.368*r),(q+.048*r,-.38*r),r*.011,r*.048,accent)
    for angle in (.421,1.127,-.49):
        mid=wrap(angle)
        for q,u in ((.126,.223),(.335,.441),(.692,.769)):
            a,b=z0+zlen*q,z0+zlen*u
            sf.sheet(mid,a,b,-.171*r,.171*r,.021,CARBON,(),(-.09*r,0,.09*r),.029,ALLOY)
            for i in range(6):
                z=a+(b-a)*(.118+i*.148)
                sf.sheet(mid,z,z+(b-a)*.084,-.139*r,.139*r,.042,STEEL if i==0 else ALLOY,
                         (),(-.077*r,0,.077*r),.024,SLATE)
        scuffs(mid,(z0+.29*zlen,.037*r),(z0+.618*zlen,.037*r),.014,15,.029,CLOUD)
    # Thermal warning glyphs on the accessible lip of each nozzle.
    for j in range(6):
        t=tau*j/6
        for i in range(3):
            phi=t+.109*i
            ring(rear,0,0,.001*r,.853*r,.051*r,WARM,1,phi,phi+.059)
        for i in range(4):
            phi=t+.092*i+.528
            disc(front,.71*r*cos(phi),.71*r*sin(phi),.002,.016*r,ALLOY,6)
    for j in range(26):
        t=sf.rng.random()*tau
        rad=sf.rng.uniform(.691,.729)
        face([sf.corner(front,(0,0),radius*r,angle,.003) for radius,angle in
              ((rad,t),(rad-.012,t+.015),(rad-.002,t+.033))],STEEL,-Z)


def shoulder(k,a,b,x,y,accent=PEARL,*,height=.67):
    """Inboard carry-through spar for both engines and the leading wing box."""
    s=plane((0,y,0),k*X,Z,Y)
    l=b-a
    path=[(2.28,a-.31),(x-.33,a),(x+.104,a+.854),(x+.21,b-.56),(x-.06,b),(2.29,b-.22)]
    plate(s,path,height*.55,height,ALLOY,.099,CARBON,True)
    h=height*.55+.05
    for j in range(3):
        q=a+.211+l*.304*j
        box(s,(2.415+x)*.5,q+l*.135,h,x-2.29,l*.262,.067,HULL,.071,.032,SLATE)
        for t in (q+.037,q+l*.226):
            stripe(s,(2.465,t),(x-.051,t),h+.003,.038,accent)
    under=plane((0,y-height*.45,0),X*k,Z,-Y)
    vents(under,(2.379+x)*.5,a+l*.467,.019,x-2.449,min(l*.42,2),9,STEEL,CARBON)
    for z in (a+.28*l,a+.7*l):
        box(under,(2.26+x)*.5,z,.059,x-2.304,.178,.098,accent,.046,.017)


def wing_fence(k,x,y,a,b,w,accent=PEARL):
    s=plane((k*x,y,0),X*k,Z,Y)
    path=[(-w*.26,a),(w*.38,a+.301),(w*.5,b-.433),(w*.343,b),(-w*.339,b),(-w*.5,a+.944)]
    plate(s,path,.234,.396,ALLOY,.073,CARBON,True)
    box(s,0,(a+b)*.5,.259,w*.758,b-a-.619,.08,HULL,.124,.027)
    box(s,0,(a+b)*.5,.267,w*.243,b-a-.817,.018,accent,.088,.006)
    for z in (a+.471,b-.468):
        for x0 in (-w*.245,w*.245):
            fastener(s,x0,z,.267,.029)


def wasp():
    # The interceptor's single high-output powerplant bifurcates ahead of the
    # pressure frame. Its narrow twin nozzles leave the full exit unobstructed.
    core=plane((0,2.274,0),X,Y,Z)
    lathe(core,[(.109,-2.631),(.411,-2.08),(.579,-1.426),(.618,1.739),
                (.578,2.675),(.44,3.911),(.297,4.52)],
          [STEEL,PEARL,HULL,SLATE,ALLOY,CARBON],24,close=True)
    for z in (-1.83,-1.44,.609,.77,2.239,2.58):
        r=.527 if z<-1.5 else .628 if z<2.1 else .613
        lathe(core,[(r*.898,z),(r,z+.041),(r,z+.088),(r*.909,z+.138)],
              [ALLOY,STEEL if z<1 else WARM,CARBON],24)
    crown=plane((0,2.849,0),X,-Z,Y)
    box(crown,0,-.416,.118,.537,3.407,.184,CARBON,.11,.041,ALLOY,True)
    for z in (-1.575,-.067,.744):
        vents(crown,0,z,.141,.491,.734,8,STEEL,SLATE)
    letters(crown,"SF-3",0,-.803,.123,.114,PEARL)
    for k in SIDES:
        bottom=Vector((k*3.123,.429,5.49))
        hub=Vector((k*.228,2.274,2.58))
        top=Vector((k*2.311,2.048,4.234))
        rod(hub,top,.476,CARBON,16,.432)
        for a,b,m in ((0,.45,HULL),(.456,.56,ALLOY),(.564,.733,PEARL),(.74,1.05,SLATE)):
            rod(hub.lerp(top,a),hub.lerp(top,b),.481-a*.035,m,16,.481-b*.035)
        rod(top,bottom,.45,CARBON,16,.339)
        for a,b,m in ((0,.19,ALLOY),(.205,.51,HULL),(.531,.77,PEARL),(.782,.98,SLATE)):
            rod(top.lerp(bottom,a),top.lerp(bottom,b),.475-a*.097,m,16,.475-b*.097)
        for d in (.053,.27,.603):
            rod(top.lerp(bottom,d),top.lerp(bottom,d+.024),.484-d*.096,STEEL,16)
        shoulder(k,-1.548,5.361,3.133,.352)
        span(k,[(2.334,-.856,4.746,.165,.234),(3.596,-.171,4.687,.192,.212),
                (5.741,2.174,5.194,.229,.14),(7.067,3.787,5.33,.266,.079)])
        span(k,[(2.141,-5.54,-3.359,-.288,.097),(3.294,-5.06,-3.363,-.419,.085),
                (4.771,-4.132,-3.407,-.559,.058)],PEARL,small=True)
        boom(k,4.721,-.553,-4.309,-3.119,.116,paint=SLATE)
        boom(k,7.035,.273,1.957,5.94,.219,needle=1.885)
        axial_drive(k,3.313,.205,-2.617,8.483,.886)
        rudder(k,3.329,.855,3.432,3.303,2.324,2.586,1.062,-.691)
        wing_fence(k,4.424,.307,1.02,4.911,.508)
        # Electronics fairing and three small cooling fins on each shoulder.
        ledge=plane((k*1.521,2.011,0),k*X-Y*.127,Z,Y)
        box(ledge,0,.697,.118,.926,4.969,.279,HULL,.269,.082,ALLOY,True)
        box(ledge,0,-.708,.162,.713,1.607,.113,CARBON,.119,.034)
        vents(ledge,0,-.963,.171,.621,.895,8,ALLOY,SLATE)
        for j in range(3):
            box(ledge,0,-.339+j*.105,.171,.39,.042,.026,ICE if j==0 else STEEL)
        for j in range(3):
            box(ledge,(j-1)*.178,1.323,.206,.11,1.948,.098,SLATE,.036,.018)
        stripe(ledge,(-.297,2.603),(.281,2.603),.128,.074,PEARL)
        scuffs(ledge,(-.318,-1.293),(-.318,2.585),.126,32,.027)


    # Regulator on the central manifold. Its concentric cap is visible below
    # the two coolant branches when approaching the open pressure hatch.
    tip=plane((0,2.274,4.52),X,Y,Z)
    lathe(tip,[(.291,-.116),(.361,-.074),(.364,.036),(.313,.088),(.239,.088)],
          [ALLOY,WARM,STEEL,CARBON],24)
    disc(tip,0,0,.038,.27,BLACK,24)
    ring(tip,0,0,.062,.197,.025,STEEL,24)
    ring(tip,0,0,.051,.131,.026,ICE,24)
    for i in range(4):
        t=i*tau/4+.785
        fastener(tip,.284*cos(t),.284*sin(t),.093)
    top=plane((0,1.989,4.839),X,-Z,Y)
    box(top,0,0,.082,2.739,1.322,.243,SLATE,.25,.056,CARBON,True)
    box(top,0,-.331,.105,1.763,.403,.051,CARBON,.081,.017)
    letters(top,"WASP",0,-.325,.109,.253,PEARL)
    for k in SIDES:
        vents(top,k*.899,.186,.113,.691,.621,6,STEEL,ALLOY)
        stripe(top,(k*1.157,-.303),(k*.993,-.303),.095,.148,HULL)
        for y in (-.115,.09,.295):
            fastener(top,k*1.305,y,.094,.028)
        p=Vector((.377*k,2.582,2.534))
        q=Vector((2.169*k,2.423,4.103))
        rod(p,q,.076,ALLOY,8)
        rod(p.lerp(q,.09),p.lerp(q,.918),.083,STEEL,8)
        for t in (.139,.459,.798):
            rod(p.lerp(q,t),p.lerp(q,t+.062),.106,CARBON,8)



def hatch(s,x,y,d,w,h,m,mark,*,legend="",slats=False):
    """Flush gasket, replaceable tile, four captive screws and a cut handhold."""
    corner=min(w,h)*.144
    box(s,x,y,d+.027,w,h,.064,CARBON,corner,.012,base=True)
    box(s,x,y,d+.055,w-.071,h-.071,.042,m,corner*.82,.019)
    for i in SIDES:
        for j in SIDES:
            sf.shoulder_bolt(s,x+i*(w*.5-.122),y+j*(h*.5-.122),d+.0591,.026)
    if slats:
        vents(s,x,y,d+.078,w-.339,h-.233,8,ALLOY,SLATE)
    elif legend:
        letters(s,legend,x,y,d+.061,min(h*.411,w*.733/len(legend)),PEARL,.642,.129)
        stripe(s,(x-w*.29,y-h*.307),(x+w*.29,y-h*.307),d+.062,.047,mark)
    else:
        frame(s,rect(x,y,w-.317,h-.319,.101),d+.061,.012,ALLOY)
        box(s,x,y-h*.203,d+.062,w*.446,.101,.017,CARBON,.032,.006)
        stripe(s,(x-w*.156,y-h*.198),(x+w*.156,y-h*.198),d+.069,.021,mark)
    scuffs(s,(x-.34*w,y+.5*h-.065),(x+.34*w,y+.5*h-.065),d+.059,15,.013)


def sensor_barrel(k,x,y,seat,length,r,accent=PEARL):
    """Split optical collimator in the former weapon mounting."""
    s=plane((k*x,y,seat),k*X,Y,-Z)
    profile=[(r*1.41,-.29),(r*1.4,.155),(r*1.286,.23),(r*1.1,.36),
             (r,length*.45),(r*.749,length*.548),(r*.714,length*.926),
             (r*.859,length*.951),(r*.859,length-.042),(r*.77,length),
             (r*.576,length),(r*.532,length-.117)]
    lathe(s,profile,[CARBON,ALLOY,STEEL,SLATE,accent,ALLOY,STEEL,CARBON,STEEL,
                     accent,BLACK],16)
    disc(s,0,0,length-.113,r*.54,LENS,16)
    ring(s,0,0,length-.106,r*.441,r*.091,ICE,16)
    disc(s,0,0,length-.103,r*.12,STEEL,12)
    for j in range(3):
        q=length*(.601+.085*j)
        lathe(s,[(r*.689,q),(r*.82,q+.023),(r*.82,q+.086),(r*.69,q+.111)],
              [ALLOY,WARM if j==0 else STEEL,SLATE],12)
    for j in range(6):
        t=tau*j/6
        rod(sf.corner(s,(0,0),r*1.13,t,.325),sf.corner(s,(0,0),r*1.02,t,length*.432),r*.102,STEEL,6)


def chin(k,accent):
    # The common survey hull already carries a downward lens under the nose.
    s=plane((k*.958,-1.099,-6.755),X*k,Z,-Y)
    box(s,0,0,.264,.794,2.218,.562,ALLOY,.182,.087,CARBON,True)
    box(s,0,0,.316,.645,1.987,.185,HULL,.162,.061,SLATE)
    vents(s,0,.499,.342,.533,.694,6,STEEL,SLATE)
    sensor_barrel(k,.946,-1.164,-7.725,2.158,.205,accent)


def hammer():
    # The paired drilling lasers are replaced with a four-aperture mineral
    # spectrometer. Its long booms still identify the SG-9 from directly above.
    deck=plane((0,2.072,0),X,-Z,Y)
    plate(deck,[(-1.532,2.14),(1.532,2.14),(2.118,1.233),(2.221,-4.793),
                (1.84,-5.541),(-1.84,-5.541),(-2.221,-4.793),(-2.118,1.233)],
          .276,.526,ALLOY,.12,CARBON,True)
    box(deck,0,-1.716,.415,1.648,7.127,.329,HULL,.255,.095,SLATE)
    hatch(deck,0,.795,.418,1.332,1.648,CARBON,RED,slats=True)
    hatch(deck,0,-.786,.418,1.332,1.313,SLATE,RED,legend=NUMBER)
    hatch(deck,0,-3.499,.418,1.332,2.956,ALLOY,RED,slats=True)
    for k in SIDES:
        for i in range(4):
            q=-4.527+i*1.559
            hatch(deck,k*1.382,q,.281,1.031,1.406,HULL if i%2 else SLATE,RED,slats=(i==1))
            stripe(deck,(k*1.923,q-.607),(k*1.923,q+.606),.284,.093,RED)
        chin(k,RED)
        shoulder(k,-2.576,5.51,3.966,.067,RED,height=1.692)
        span(k,[(3.604,1.211,6.661,.122,.376),(4.741,1.469,6.717,.201,.329),
                (6.172,2.314,6.423,.347,.273),(7.018,3.29,6.04,.453,.197)],RED,marks=False)
        # Belly and roof engines are linked by the load-bearing side pontoon.
        for j in SIDES:
            axial_drive(k,3.465,.152+j*.877,3.346,9.966,.851,RED,compact=True)
        s=plane((k*3.638,.072,0),k*X,Z,Y)
        box(s,0,-.272,1.553,2.482,10.719,2.862,CARBON,.446,.238,ALLOY,True)
        box(s,0,.423,1.714,2.364,9.012,.531,HULL,.28,.181,SLATE)
        box(s,0,-4.878,1.504,2.346,1.969,2.841,PEARL,.296,.131,SLATE,True)
        box(s,0,-4.318,1.581,2.392,.453,2.99,RED,.129,.072,RED,True)
        hatch(s,0,-5.104,1.515,1.592,.832,ALLOY,RED,legend=NUMBER)
        belly=plane(s(0,0,-1.309),k*X,Z,-Y)
        for q in (-2.782,1.966):
            lift(belly,0,q,.629,RED)
        hatch(belly,0,-.415,0,1.722,2.638,ALLOY,RED,slats=True)
        for i in SIDES:
            box(belly,i*.979,-.127,.106,.133,6.529,.177,ALLOY,.049,.019)
            for q in (-2.9,-1.5,.5,2.587):
                box(belly,i*.979,q,.142,.19,.382,.103,PEARL,.061,.021)
        for i in range(4):
            z=-2.977+2.175*i
            hatch(s,0,z,1.717,1.592,2.073,HULL if i%2 else SLATE,RED,slats=i in (0,3))
            for j in SIDES:
                box(s,j*.896,z,1.84,.165,1.91,.197,ALLOY,.056,.031)
                for t in (z-.667,z+.667):
                    box(s,j*.896,t,1.879,.199,.173,.091,RED,.022,.017)
        front=plane((k*3.638,.072,-5.864),X*k,Y,-Z)
        box(front,0,0,.073,1.656,2.301,.116,ALLOY,.244,.029)
        for j in SIDES:
            yy=j*.484
            box(front,0,yy,.128,1.503,.922,.078,CARBON,.179,.038)
            for u in (-.591,.591):
                box(front,u,yy,.165,.099,.46,.086,STEEL,.031,.021)
            sensor_barrel(k,3.638,.072+yy,-5.994,3.546 if j==1 else 2.992,.298,RED)
            for l in SIDES:
                fastener(front,l*.737,j*1.027,.081,.034)
        side=plane((k*4.881,.137,0),Z*k,Y,k*X)
        for h in SIDES:
            box(side,0,h*.957,.086,9.723,.337,.136,HULL,.069,.032,SLATE,True)
            for z in (-3.472,-1.238,.96,2.787):
                box(side,k*z,h*.957,.121,.437,.407,.222,ALLOY,.078,.042)
                stripe(side,(k*z-.146,h*.957),(k*z+.146,h*.957),.135,.069,RED)
        hatch(side,-2.719*k,0,.007,2.187,1.376,ALLOY,RED,legend=NAME)
        hatch(side,-.696*k,0,.007,1.737,1.376,HULL,RED,slats=True)
        for i in range(4):
            z=k*(.487+i*.888)
            box(side,z,0,.125,.702,1.386,.154,SLATE,.146,.039)
            stripe(side,(z-.105,-.188),(z+.105,.188),.131,.096,RED)
        for z in (-4.944,-4.673,-4.402):
            box(side,k*z,0,.101,.113,.61,.144,CARBON,.028,.012)
            box(side,k*z,0,.121,.062,.5,.049,LAMP,.019,.008)
        # Substantial wingtip instrument pylons are the only vertical fins.
        tip=plane((k*6.993,.487,4.676),k*X,Z,Y)
        box(tip,0,0,.564,.492,3.92,1.323,ALLOY,.188,.107,CARBON,True)
        box(tip,0,-.628,.604,.438,2.571,.166,HULL,.129,.051)
        box(tip,0,-.831,.639,.282,.923,.144,RED,.096,.037)
        for d in (-1.959,1.959):
            f=plane(tip(0,d),X*k,Y,Z if d>0 else -Z)
            box(f,0,-.14,.052,.266,.928,.153,STEEL,.099,.016)
            box(f,0,-.14,.079,.103,.681,.094,nav(k),.035,.013)
        sides=plane(tip(.24,0),-Z*k,Y,k*X)
        hatch(sides,.35,-.087,.013,2.224,.961,ALLOY,RED,legend=NUMBER)
        for i in range(4):
            stripe(sides,(-1.399+i*.134,-.331),(-1.313+i*.134,.148),.024,.063,RED)
        wing_fence(k,5.639,.628,2.272,6.16,.362,RED)
        # A visible thrust bridge mechanically ties the two main outlets.
        bridge=plane((3.465*k,.152,6.115),X*k,Z,Y)
        box(bridge,0,0,.211,1.461,2.889,.422,CARBON,.186,.08,ALLOY,True)
        for z in (-1.137,-.839,.588):
            box(bridge,0,z,.259,1.603,.184,.539,RED,.054,.044,RED,True)
        for j in SIDES:
            handle(bridge(.753*j,-1.094),bridge(.753*j,.988),k*j*X,.15,.051,STEEL)
    # Quarter-turn lifting eyes, cut in gold, sit just proud of the deck.
    for q in (1.24,-4.232):
        for k in SIDES:
            for j in SIDES:
                box(deck,k*.771,q+j*.293,.448,.212,.167,.234,ALLOY,.056,.031,SLATE,True)
            handle(deck(k*.771,q-.293,.429),deck(k*.771,q+.293,.429),Y,.194,.044,BRASS)



def sampler_rack(k,x,y,z,n,r,offset,accent):
    """Bolted instruments with two common cross-slides and removable fairings."""
    top=plane((k*x,y,z),k*X,Z,Y)
    control=plane((k*x,y,z),k*X,Z,-Y)
    w=(n-1)*offset+2.67*r
    box(top,0,0,.32,.827,2.597,.962,CARBON,.199,.082,ALLOY,True)
    box(top,0,0,.381,.684,2.377,.129,HULL,.115,.041)
    stripe(top,(0,-.979),(0,.979),.386,.184,accent)
    box(control,0,.27,.711,w,3.349,.269,HULL,.214,.063,ALLOY,True)
    for d in (-.911,1.396):
        box(control,0,d,.843,w+.097,.312,.369,STEEL,.096,.047,CARBON,True)
        for t in SIDES:
            box(control,t*(w*.5-.056),d,.914,.163,.377,.446,accent,.043,.039,ALLOY,True)
        p=Vector((k*(x+w*.5),y-.477,z+d))
        q=Vector((k*x,y-.202,z+d))
        rod(p,q,.098,CARBON,8)
        rod(p.lerp(q,.12),p.lerp(q,.777),.105,STEEL,8)
    for i in range(n):
        xx=x+(i-(n-1)*.5)*offset
        p=plane((k*xx,y-.769-r,z),X*k,Y,Z)
        nose=-2.879-(n-i-1)*.317
        aft=1.964-(n-i-1)*.111
        lathe(p,[(.286*r,nose),(.714*r,nose+.305),(.864*r,nose+.687),
                 (.987*r,nose+.812),(r,aft-.411),(.923*r,aft-.225),(.87*r,aft),(.64*r,aft)],
              [LENS,PEARL,STEEL,CARBON,SLATE,accent,ALLOY],16,close=True)
        for a,b,m in ((nose+.849,nose+1.11,accent),(nose+1.135,-1.147,SLATE),(-.61,.376,HULL),(.397,1.11,SLATE)):
            lathe(p,[(r*.966,a),(r*1.044,a+.049),(r*1.044,b-.049),(r*.988,b)],
                  [STEEL,m,ALLOY],16)
        for u in (-.911,1.396):
            lathe(p,[(r*.965,u-.128),(r*1.086,u-.098),(r*1.086,u+.092),(r*.965,u+.119)],
                  [ALLOY,STEEL,ALLOY],16)
        t=plane(p(0,0,nose),k*X,Y,-Z)
        disc(t,0,0,.008,r*.221,ICE,12)
        disc(p,0,0,aft+.002,r*.67,BLACK,16)
        ring(p,0,0,aft+.009,r*.534,r*.129,WARM,16)
        disc(p,0,0,aft+.013,r*.184,ICE,12)
        if i==n-1:
            s=plane(p(r,0,.661),-Z*k,Y,k*X)
            box(s,0,0,.053,.71,.216,.12,ALLOY,.037,.017,base=True)
            letters(s,"S"+str(n),0,0,.056,.132,PEARL)


def raptor():
    # Distracting protrusions stay outboard of the angular inner chine.
    dorsal=plane((0,2.072,0),X,-Z,Y)
    plate(dorsal,[(-.298,2.746),(.298,2.746),(.963,1.42),(1.39,-1.964),(.605,-5.425),
                  (-.605,-5.425),(-1.39,-1.964),(-.963,1.42)],.287,.477,HULL,.094,SLATE,True)
    box(dorsal,0,-.786,.358,1.102,5.935,.134,CARBON,.232,.053)
    hatch(dorsal,0,1.407,.36,.91,.901,SLATE,AMBER,legend=NUMBER)
    hatch(dorsal,0,-.157,.36,.91,1.962,HULL,AMBER,slats=True)
    hatch(dorsal,0,-2.841,.36,.91,1.466,SLATE,AMBER,slats=True)
    box(dorsal,0,-1.606,.466,.842,.67,.141,ALLOY,.101,.054)
    for j in range(3):
        box(dorsal,(j-1)*.209,-1.606,.49,.092,.41,.069,AMBER if j==1 else PEARL,.026,.014)
    hatch(dorsal,0,-4.591,.29,1.254,.816,SLATE,AMBER,legend=NAME)
    for k in SIDES:
        shoulder(k,-1.533,5.584,3.461,.032,PEARL)
        span(k,[(2.292,-2.636,4.997,-.217,.312),(4.089,-.235,5.324,-.128,.261),
                (5.521,1.108,5.556,-.011,.219),(7.238,2.871,6.212,.204,.172),
                (8.643,4.627,6.44,.371,.086)],PEARL,marks=False)
        # The cheek below the canopy is thin and chined for side visibility.
        fore=plane((0,-.736,0),X*k,Z,Y)
        plate(fore,[(1.955,-6.192),(2.322,-5.602),(3.674,-1.705),(4.901,.861),
                    (4.042,2.481),(2.312,.129),(2.045,-4.207)],.184,.477,HULL,.068,ALLOY,True)
        stripe(fore,(2.456,-4.931),(3.577,-1.666),.191,.094,PEARL)
        stripe(fore,(2.607,-4.134),(3.475,-1.647),.192,.048,AMBER)
        axial_drive(k,3.087,.332,-1.867,8.976,1.058,PEARL)
        rudder(k,3.221,1.061,3.632,3.831,2.137,2.737,1.36,-1.36,PEARL)
        sampler_rack(k,6.234,.196,3.556,3,.283,.652,AMBER)
        # A flush load-limiting rail and the probe telemetry head face aft.
        wing_fence(k,4.826,.144,.899,5.376,.606,PEARL)
        wing_fence(k,7.585,.343,3.674,6.171,.333,AMBER)
        cap=plane((k*8.596,.365,5.631),k*X,Z,Y)
        box(cap,0,0,.224,.252,2.651,.424,ALLOY,.085,.054,CARBON,True)
        box(cap,0,-.458,.279,.168,1.506,.129,HULL,.058,.021)
        box(cap,0,.836,.232,.142,.543,.089,nav(k),.054,.021)
        shoulder_cap=plane((k*1.637,2.031,0),k*X-Y*.111,Z,Y)
        plate(shoulder_cap,[(-.33,-2.014),(.526,-1.073),(.615,2.134),
                            (-.229,4.337),(-.66,4.447),(-.184,1.823)],
              .149,.41,SLATE,.051,ALLOY,True)
        vents(shoulder_cap,.201,.354,.168,.633,1.917,11,STEEL,ALLOY)
        for i in range(3):
            stripe(shoulder_cap,(-.059,1.415+.156*i),(.399,1.475+.156*i),.161,.089,PEARL)
        stripe(shoulder_cap,(.314,1.981),(-.341,3.995),.155,.097,AMBER)
        # Anti-icing rails below the canted fin roots.
        for j in SIDES:
            p=Vector((k*3.283+j*.309,1.266,4.159))
            q=Vector((k*3.283+j*.309,1.274,6.099))
            rod(p,q,.124,ALLOY,8)
            rod(p.lerp(q,.052),p.lerp(q,.936),.129,HULL,8)



def shrouded_drive(k):
    """Specter's flattened field nozzle. The upper and lower shields bracket
    the recessed hot surfaces from views a few degrees away from dead aft."""
    centre=3.612
    sections=[
        # z, centre offset, half width, half height, face height
        (-3.384,-.31,.918,.391,.084),(-3.178,-.297,1.017,.47,.136),
        (-1.87,-.117,1.211,.692,.17),(-.388,0,1.453,.951,.231),
        (2.43,.148,1.556,1.023,.278),(4.618,.172,1.53,.968,.231),
        (6.478,.086,1.388,.849,.238),(7.22,.041,1.274,.669,.233),
        (8.439,0,1.091,.434,.213)]
    rail=[(0,-1,-.527),(1,-.898,-.861),(2,-.581,-1),(3,.489,-1),(4,.882,-.677),
          (5,1,-.336),(6,1,.273),(7,.703,.811),(8,.388,1),(9,-.422,1),
          (10,-.808,.779),(11,-1,.437),(12,-1,-.527)]
    cuts=[row[0] for row in sections]
    def loft(z,q,d=0):
        off,w,h,y=sf.tabulate(z,sections)
        u,v=sf.tabulate(q,rail)
        n=Vector((k*u*h,v*w,0)).normalized()
        return Vector((k*(centre+off+u*w),y+v*h,z))+n*d
    def tile(a,b,u,v,d,m,depth=.03):
        sf.sheet(loft,a,b,u,v,d,m,cuts,range(13),max(depth,d+.006) if d else 0,CARBON,smooth=False)
    tile(cuts[0],cuts[-1],0,12,0,BLACK,0)
    for i,(l,r) in enumerate(zip(cuts,cuts[1:])):
        for j in range(12):
            mat=HULL
            if j in (1,3,7,9) or i==6:
                mat=CARBON
            if j in (0,5) or i==0:
                mat=ALLOY
            tile(l+.014,r-.014,j+.016,j+.984,.031,mat)
        if i in (3,4,5):
            for j in range(6):
                a=l+(r-l)*(.127+j*.112)
                tile(a,a+.052,6.311,6.862,.051,SLATE,.024)
            for u in (4.38,4.59,4.741):
                tile(l+.122,r-.169,u,u+.086,.053,CARBON,.026)
        if i in (3,5):
            tile(l+.084,r-.112,8.094,8.883,.046,ALLOY,.018)
            for j in range(11):
                a=l+(r-l)*(.139+j*.072)
                tile(a,a+.052,8.173,8.834,.068,BLACK,.027)
    for q in (7.224,7.489):
        tile(-1.419,5.511,q,q+.111,.052,SLATE,.03)
    # Flush heat tiles along the variable aspect-ratio shoulders. Their
    # shadow slots keep the ion shutters hidden from the forward quarter.
    for left,right in ((-2.941,-1.903),(-1.825,-.512),(.153,2.139),(5.07,6.11)):
        tile(left,right,6.112,6.894,.068,CARBON,.053)
        for j in range(7):
            z=left+(right-left)*(.069+.131*j)
            tile(z,z+.047,6.203,6.81,.086,SLATE,.031)
        tile(left+.053,right-.065,6.146,6.168,.078,STEEL,.019)
    for i in range(8):
        z=7.319+i*.131
        tile(z,z+.074,7.672,9.418,.062,ALLOY if i%2 else HULL,.042)
    # Layered rectangular iris. Glowing elements lie behind the outer cowl.
    for z,sign in ((cuts[0],-1),(cuts[-1],1)):
        off,w,h,y=sf.tabulate(z,sections)
        surface=plane((k*(centre+off),y,z),X*k,Y,Z*sign)
        radii=[(1,0),(.948,.077),(.892,.089),(.823,.069),(.72,-.316),(.682,-.357)]
        for i,((r,d),(t,g)) in enumerate(zip(radii,radii[1:])):
            for q in range(12):
                u,v=rail[q][1:]
                du,dv=rail[q+1][1:]
                a=surface(w*u*r,h*v*r,d)
                b=surface(w*du*r,h*dv*r,d)
                c=surface(w*du*t,h*dv*t,g)
                e=surface(w*u*t,h*v*t,g)
                face((a,b,c,e),(ALLOY,SLATE,STEEL if sign==1 else CARBON,ALLOY,BLACK)[i],
                     sign*Z+Vector((k*u,v,0))*(g-d)*4)
        face([surface(w*u*.682,h*v*.682,-.357) for q,u,v in rail[:-1]],BLACK,Z*sign)
        if sign>0:
            ENGINES.append((k*centre,y,round(z+.089,3),.279))
            # Separate rectangular primaries behind the cooled trailing lip.
            for j in range(3):
                x=(j-1)*.434
                for level in (-.193,.193):
                    box(surface,x,level,-.177,.363,.041,.197,ALLOY,.012,.007)
                    box(surface,x,level,-.164,.286,.018,.023,SLATE,.007,.004)
                for side in SIDES:
                    box(surface,x+side*.185,0,-.113,.029,.354,.258,CARBON,.012,.008)
                    box(surface,x+side*.185,0,-.105,.014,.242,.032,STEEL,.004,.002)
                for level in (-.096,.096):
                    box(surface,x,level,-.218,.278,.014,.068,CORE,.003,.003)
            for j in range(3):
                x=(j-1)*.434
                box(surface,x,0,-.309,.401,.382,.078,CARBON,.072,.022)
                for yy in (-.096,.096):
                    box(surface,x,yy,-.261,.339,.052,.066,RING,.014,.006)
                for i in (-1,0,1):
                    box(surface,x+.099*i,0,-.234,.019,.287,.081,ALLOY,.008,.003)
            for j in SIDES:
                shroud=plane(surface(0,j*h*.76),k*X,Z,j*Y)
                plate(shroud,[(-.95,-.664),(.95,-.664),(.924,.074),(.628,.405),
                              (.32,.193),(0,.393),(-.324,.193),(-.643,.419),(-.91,.132)],
                      .061,.117,ALLOY,.027,CARBON,True)
                for i in range(-4,5):
                    stripe(shroud,(i*.156,-.279),(i*.146,.126),.069,.043,SLATE)
        else:
            for j in range(9):
                x=(j-4)*.123
                box(surface,x,.168,-.042,.082,.041,.148,STEEL,.012,.006)
                box(surface,x,-.167,-.042,.082,.026,.148,HULL,.006,.003)
                box(surface,x,0,-.069,.056,.346,.324,ALLOY,.019,.014)
                stripe(surface,(x,-.114),(x,.114),-.052,.017,STEEL)
            lip=plane((0,0,0),X*k,Z,Y)
            plate(lip,[(2.54,-3.368),(2.901,-3.991),(3.611,-3.892),
                       (4.15,-3.297),(4.389,-2.488),(2.739,-2.631)],
                  -.158,.184,SLATE,.043,CARBON,True)


def specter():
    # The radar-absorbent saddle breaks reflections across three flat planes.
    top=plane((0,2.067,0),X,-Z,Y)
    plate(top,[(-.396,2.897),(.396,2.897),(1.835,1.341),(2.067,-2.395),
               (1.643,-5.126),(.926,-5.627),(0,-5.131),(-.926,-5.627),
               (-1.643,-5.126),(-2.067,-2.395),(-1.835,1.341)],
          .098,.365,HULL,.071,ALLOY,True)
    box(top,0,-1.123,.133,.613,6.681,.092,CARBON,.196,.03)
    box(top,0,-.654,.146,.271,3.911,.071,ALLOY,.113,.025)
    stripe(top,(0,-1.994),(0,1.071),.151,.039,RING)
    hatch(top,0,-4.73,.102,1.347,.67,CARBON,SLATE,legend=NUMBER)
    for k in SIDES:
        f=sf.body(k)
        for a,b in ((-10.841,-9.207),(-9.171,-7.677)):
            sf.sheet(f,a,b,6.06,11.02,.042,HULL,sf.ZCUT,sf.TCUT,.026,SLATE,smooth=False)
            sf.sheet(f,a+.039,b-.052,8.61,8.88,.059,SLATE,sf.ZCUT,sf.TCUT,.021,CARBON,smooth=False)
        # Long angular chines sweep continuously from the canopy into the wing.
        span(k,[(2.126,-5.873,5.493,-.216,.256),(4.77,-2.387,7.392,-.076,.496),
                (6.814,.117,6.717,.024,.314),(8.877,2.702,5.521,.12,.17),
                (9.94,3.994,4.973,.141,.079)],ALLOY,stealth=True,marks=False)
        shrouded_drive(k)
        rudder(k,4.103,.776,2.261,4.581,2.907,1.747,1.889,2.208,SLATE,stealth=True)
        s=plane((0,2.067,0),X*k,-Z,Y)
        outline=[(.411,1.672),(.822,1.688),(1.432,.944),(1.561,-2.676),
                 (1.298,-4.497),(.561,-3.938),(.391,-2.113)]
        plate(s,outline,.189,.107,CARBON,.054,ALLOY)
        stripe(s,(.511,1.325),(.544,-3.163),.193,.065,SLATE)
        for j in range(4):
            q=-.261-.863*j
            box(s,1.035,q,.196,.749,.801,.054,HULL,.091,.012)
            for i in range(6):
                z=q-.278+.094*i
                stripe(s,(.801,z), (1.243,z+.058),.199,.045,ALLOY)
        badge(plane(s(.986,.884,.193),X,-Z,Y),0,0,0,.512,SLATE)
        # Deliberately flush auxiliary bays run under the outer wing.
        bay=plane((k*5.855,-.461,3.827),k*X+Y*.133,Z,-Y)
        p=[(-.613,-2.141),(-.289,-1.987),(0,-2.136),(.33,-1.987),(.643,-2.128),
           (.789,1.442),(.369,1.893),(-.421,1.937),(-.761,1.687)]
        plate(bay,p,.092,.218,CARBON,.042,ALLOY,True)
        frame(bay,sf.inset(p,.084),.096,.021,SLATE)
        stripe(bay,(0,-1.843),(0,1.829),.098,.023,SLATE)
        letters(bay,"SPECTER",0,-1.258,.099,.156,ALLOY)
        for j in range(6):
            z=-1.426+j*.567
            for i in SIDES:
                box(bay,i*.486,z,.104,.081,.224,.017,ALLOY,.021,.009)
        # Chined silver registration is barely visible from above.
        wing=plane((k*7.89,.329,3.672),X-Y*k*.024,-Z,Y)
        if k<0:
            badge(wing,0,0,.008,.652,SLATE)
        else:
            letters(wing,NUMBER,0,0,.008,.232,SLATE)
        # The facets are interrupted only at the two removable sensor rails.
        bay_cover=plane((5.763*k,.482,3.127),k*X-Y*.052,Z,Y)
        panel=[(-.343,-2.14),(.413,-1.441),(.478,.477),(.166,.971),(-.39,.431)]
        plate(bay_cover,panel,.033,.071,HULL,.024,ALLOY,True)
        frame(bay_cover,sf.inset(panel,.063),.038,.017,ALLOY)
        for i in range(9):
            q=-1.108+i*.159
            stripe(bay_cover,(-.23,q),(.214,q+.171),.038,.04,ALLOY)
        for u,v in ((-.194,-1.711),(-.197,.312),(.294,-1.312),(.313,.366)):
            fastener(bay_cover,u,v,.039,.022)
        dorsal=plane((1.917*k,1.971,0),k*X-Y*.294,Z,Y)
        for q in (-.916,1.229,3.305):
            box(dorsal,0,q,.126,.544,2.035,.308,HULL,.132,.055,ALLOY,True)
            box(dorsal,0,q,.133,.281,1.439,.068,CARBON,.09,.019)
            for i in range(4):
                stripe(dorsal,(-.079,q-.516+i*.256),(.079,q-.366+i*.256),.136,.045,SLATE)
        for a,b in ((-10.741,-9.207),(-9.171,-7.677)):
            sf.sheet(f,a,b,4.827,5.118,.048,CARBON,sf.ZCUT,sf.TCUT,.031,ALLOY,smooth=False)
        # Stepped chines link the leading shoulder to the cockpit rail.
        cheek=plane((0,0,0),X*k,Z,Y)
        pts=[(2.193,-5.192),(2.329,-5.314),(3.729,-3.484),(4.161,-2.879),
             (3.409,-2.461),(2.347,-3.077)]
        plate(cheek,pts,-.181,.218,HULL,.047,SLATE,True)
        stripe(cheek,(2.668,-4.73),(3.397,-3.715),-.172,.059,ALLOY)



def gravimeter(k,x,y):
    # A long wheelbase between optics protects the precision gravity package.
    s=plane((k*x,y,0),k*X,Y,Z)
    lathe(s,[(.791,-1.633),(.934,-1.408),(1.091,-.725),(1.123,.526),
             (1.113,3.979),(.971,5.683),(.947,6.177),(.818,6.496),(.684,6.518)],
          [STEEL,PEARL,HULL,SLATE,HULL,ALLOY,STEEL,CARBON],24,curved=False,close=True)
    for z,r,w,m in ((-1.071,1.067,.226,PEARL),(-.254,1.138,.19,ALLOY),
                    (1.589,1.178,.167,ALLOY),(3.812,1.157,.19,PEARL),(5.464,1.077,.161,HULL)):
        lathe(s,[(r*.917,z-.063),(r,z),(r,z+w),(r*.91,z+w+.07)],
              [ALLOY,m,CARBON],24,curved=False)
    for n in range(8):
        t=n*tau/8+.044
        for a,b in ((.013,1.49),(1.884,3.715)):
            lathe(s,[(1.096,a),(1.139,a+.072),(1.139,b-.072),(1.098,b)],
                  [STEEL,HULL if n%2 else ALLOY,CARBON],3,t,t+.709,curved=False,close=True)
        for q in (-.475,-.364):
            lathe(s,[(1.104,q),(1.11,q+.043)],ALLOY,3,t,t+.709)
    side=plane((k*(x+1.116),y,0),-Z*k,Y,k*X)
    box(side,-2.116*k,0,.114,4.603,.799,.313,CARBON,.163,.072,ALLOY,True)
    hatch(side,-2.037*k,0,.117,2.483,.716,SLATE,PEARL,legend=NAME)
    for z in (.416,3.881):
        for i in range(3):
            u=(z+.126*i)*-k
            stripe(side,(u-.046,-.216),(u+.046,.216),.127,.074,PEARL)
    top=plane((k*x,y+1.118,0),X*k,Z,Y)
    box(top,0,2.102,.106,.836,4.873,.369,HULL,.216,.062,ALLOY,True)
    vents(top,0,2.884,.123,.697,2.211,14,STEEL,ALLOY)
    hatch(top,0,.802,.108,.748,1.633,ALLOY,PEARL,slats=False)
    stripe(top,(-.275,4.208),(.275,4.208),.11,.106,nav(k))
    base=plane((k*x,y-1.117,0),X*k,Z,-Y)
    box(base,0,2.783,.172,.962,4.717,.424,ALLOY,.162,.076,CARBON,True)
    for q in (1.323,4.26):
        box(base,0,q,.219,.791,1.321,.138,CARBON,.149,.032)
        vents(base,0,q,.24,.68,1.201,7,ALLOY,SLATE)
    for j in SIDES:
        box(base,j*.289,2.817,.243,.148,1.327,.191,STEEL,.074,.034)
    front=plane((k*x,y,-1.634),k*X,Y,-Z)
    disc(front,0,0,.013,.744,CARBON,24)
    ring(front,0,0,.036,.722,.036,STEEL,24)
    for i in range(12):
        t=i*tau/12+.216
        fastener(front,.673*cos(t),.673*sin(t),.02,.024)
    for j in SIDES:
        sensor_barrel(k,x+j*.318,y,-1.655,2.837,.191,PEARL)
        box(front,0,j*.411,.051,.618,.134,.063,ALLOY,.041,.016)
        stripe(front,(-.238,j*.411),(.235,j*.411),.066,.062,BRASS)
    ring(s,0,0,6.541,.656,.077,STEEL,24)
    disc(s,0,0,6.544,.551,BLACK,24)
    ring(s,0,0,6.549,.43,.031,ALLOY,24)
    disc(s,0,0,6.561,.332,LENS,24)
    for j in SIDES:
        box(s,0,j*.464,6.603,.721,.089,.129,STEEL,.029,.019)
        box(s,0,j*.464,6.609,.601,.038,.045,ICE,.009,.006)
    ring(s,0,0,6.569,.283,.028,nav(k),20)


def paladin():
    # The armoured prow widens the tip below the pilot's lower sightline.
    nose=plane((0,-.565,0),X,Z,Y)
    path=[(-.834,-10.984),(.834,-10.984),(1.374,-9.991),(1.78,-7.801),
          (1.329,-7.143),(-1.329,-7.143),(-1.78,-7.801),(-1.374,-9.991)]
    plate(nose,path,.297,.742,HULL,.148,ALLOY,True)
    box(nose,0,-10.156,.339,2.143,.735,.205,PEARL,.212,.074,ALLOY)
    for i in range(7):
        x=(i-3)*.199
        stripe(nose,(x,-10.391),(x,-9.926),.345,.077,SLATE)
    top=plane((0,2.077,0),X,-Z,Y)
    box(top,0,-1.598,.433,2.188,8.094,.752,CARBON,.42,.177,ALLOY,True)
    box(top,0,-.314,.597,1.762,5.501,.336,PEARL,.263,.102,HULL)
    box(top,0,-.262,.631,.553,5.039,.176,CARBON,.162,.049)
    stripe(top,(0,-2.572),(0,2.028),.64,.071,RING)
    hatch(top,0,-4.267,.435,1.762,1.922,HULL,PEARL,legend=NUMBER)
    for k in SIDES:
        f=sf.body(k)
        for z0,z1 in ((-3.661,-3.427),(-2.586,-2.372)):
            sf.sheet(f,z0,z1,6.223,12,.112,HULL,sf.ZCUT,sf.TCUT,.141,ALLOY)
            sf.sheet(f,z0+.062,z0+.131,6.223,12,.123,CARBON,sf.ZCUT,sf.TCUT,.024,ALLOY)
        stripe(nose,(k*1.042,-9.508),(k*1.322,-7.962),.313,.134,PEARL)
        chin(k,PEARL)
        underside=plane((.511*k,-1.011,-9.202),X*k,Z,-Y)
        box(underside,0,0,.042,.792,2.553,.178,ALLOY,.167,.032,SLATE,True)
        vents(underside,0,-.478,.058,.648,1.203,8,STEEL,CARBON)
        for t in (0,.156,.312):
            stripe(underside,(-.234,.384+t),(.234,.393+t),.047,.063,HULL)
        shoulder(k,-3.029,5.707,3.967,.151,PEARL,height=1.531)
        span(k,[(2.292,-2.935,5.631,-.108,.486),(4.547,-1.446,5.885,.007,.443),
                (6.967,.056,5.553,.227,.348),(8.231,1.413,4.834,.299,.274)],PEARL,marks=False)
        gravimeter(k,8.186,.251)
        wing_fence(k,5.179,.527,-.636,5.583,.838,PEARL)
        wing_fence(k,6.649,.588,.254,5.292,.531,PEARL)
        # Belly-mounted survey cartridges span the clear gap between the gear
        # and the outboard gravity heads, retaining the original six silos.
        sampler_rack(k,5.843,.277,2.527,3,.224,.506,PEARL)
        # Distinct square-sided thrust cages around four stacked nozzles.
        for j in SIDES:
            axial_drive(k,3.44,.037+j*.861,-3.921,8.759,.813,PEARL,compact=True)
        plate_top=plane((k*3.431,1.691,0),X*k,Z,Y)
        box(plate_top,0,3.765,.193,2.103,7.166,.315,HULL,.211,.087,ALLOY,True)
        box(plate_top,0,1.565,.268,1.807,2.493,.19,PEARL,.184,.076)
        hatch(plate_top,0,1.503,.269,1.411,1.916,ALLOY,PEARL,slats=True)
        hatch(plate_top,0,4.159,.202,1.613,2.375,HULL,PEARL)
        hatch(plate_top,0,6.32,.206,1.613,1.619,ALLOY,PEARL,legend=NUMBER)
        base=plane((k*3.431,-1.581,0),X*k,Z,-Y)
        box(base,0,3.761,.126,1.596,7.142,.307,ALLOY,.18,.069,CARBON,True)
        for q in (1.229,5.81):
            lift(plane(base(0,0,.126),X*k,Z,-Y),0,q,.549,PEARL)
        hatch(base,0,3.365,.128,1.396,2.566,SLATE,PEARL,slats=True)
        side=plane((k*4.352,.068,0),-Z*k,Y,X*k)
        box(side,-3.665*k,0,.092,7.321,3.481,.314,HULL,.224,.087,ALLOY,True)
        for i in range(5):
            q=-k*(.821+i*1.418)
            for j in SIDES:
                hatch(side,q,j*1.043,.093,1.245,.956,ALLOY if i%2 else SLATE,PEARL,slats=i%2==0)
            for j in SIDES:
                box(side,q,j*1.587,.148,1.179,.129,.229,PEARL,.031,.023)
        bridge=plane((k*3.432,.064,7.243),X*k,Y,Z)
        box(bridge,0,0,.212,2.039,.396,2.277,CARBON,.113,.035,ALLOY,True)
        for i in range(6):
            box(bridge,(i-2.5)*.291,0,.243,.151,.239,.058,STEEL,.023,.013)
        for q in (-1.419,-.761,-.103,.555,1.213,1.871):
            box(top,k*.529,q,.641,.341,.479,.106,HULL,.067,.024)
            for i in range(3):
                stripe(top,(k*.432,q-.116+i*.114),(k*.627,q-.116+i*.114),.647,.051,ALLOY)
        ledge=plane((1.677*k,1.991,0),k*X-Y*.141,Z,Y)
        for j in range(4):
            q=-1.195+j*1.794
            box(ledge,0,q,.311,1.159,1.753,.511,HULL,.157,.068,SLATE,True)
            hatch(ledge,0,q,.316,.896,1.523,SLATE,PEARL,slats=j%2==1)



def tiled_saddle(w,heavy=False):
    """The SF-12 and SA-14 retain their shared ceramic maintenance spine."""
    s=plane((0,2.067,0),X,-Z,Y)
    footprint=[(-w*.343,2.646),(w*.343,2.646),(w,1.072),(w,-3.993),
               (w*.499,-5.585),(-w*.499,-5.585),(-w,-3.993),(-w,1.072)]
    plate(s,footprint,.189,.447,ALLOY,.098,SLATE,True)
    plate(s,sf.inset(footprint,.127),.24,.098,HULL,.041,CARBON)
    stripe(s,(0,2.199),(0,-5.182),.247,.111,PEARL)
    for k in SIDES:
        stripe(s,(.278*k,2.26),((w-.227)*k,.923),.249,.063,PEARL)
        stripe(s,((w-.227)*k,.918),((w-.227)*k,-3.913),.249,.063,PEARL)
        stripe(s,((w-.227)*k,-3.917),((w*.492-.174)*k,-5.287),.249,.063,PEARL)
        q=(w-.517)*k if heavy else .421*k
        for i in range(7):
            z=-3.069+i*.59
            for j in range(3):
                x=(w-.093)*k
                stripe(s,(x,z+.112*j),(x-k*.104,z+.068+.112*j),.203,.048,STEEL)
            if heavy:
                box(s,q,z,.277,.276,.523,.065,SLATE,.059,.026)
                for j in range(3):
                    stripe(s,(q-.081,z+.113*(j-1)),(q+.081,z+.113*(j-1)),.283,.048,STEEL)
    body_w=1.695 if heavy else .911
    box(s,0,-1.521,.321,body_w,5.755,.146,CARBON,.231,.06,ALLOY)
    hatch(s,0,.681,.322,body_w-.113,1.104,SLATE,PEARL,legend=NUMBER)
    hatch(s,0,-.994,.322,body_w-.113,2.047,HULL,PEARL,slats=True)
    hatch(s,0,-3.153,.322,body_w-.113,2.118,SLATE,PEARL,slats=True)
    label=1.48 if not heavy else w*.993
    box(s,0,-4.769,.309,label,.491,.161,HULL,.086,.045,SLATE)
    letters(s,NAME,0,-4.767,.314,min(.199,label*.858/len(NAME)),PEARL,.667,.125)
    for k in SIDES:
        side=plane((k*(1.551 if heavy else 1.37),2.011,0),X*k-Y*.121,Z,Y)
        span_width=.957 if heavy else .839
        path=[(-.411,-1.322),(-.137,-1.931),(span_width*.503,-1.533),
              (span_width*.742,1.919),(.222,4.717),(-.338,4.989),(-.539,2.26)]
        plate(side,path,.181,.437,PEARL,.114,ALLOY,True)
        box(side,0,.377,.206,.677,3.8,.122,HULL,.13,.027)
        vents(side,0,-.499,.226,.541,1.436,9,SLATE,ALLOY)
        for t in range(5):
            box(side,0,.344+t*.311,.272,.512,.163,.099,ALLOY,.029,.018)
            stripe(side,(-.181,.328+t*.311),(.181,.328+t*.311),.276,.053,HULL)
        stripe(side,(0,2.697),(0,4.537),.194,.164,HULL)
        for q in (-.876,1.313,2.74,2.912,3.084):
            fastener(side,-.21,q,.214 if q<2 else .193)


def heat_exchanger(k,x,y,a,b,w):
    s=plane((x*k,y,0),X*k,Z,Y)
    c=(a+b)*.5
    l=b-a
    box(s,0,c,.196,w,l,.37,HULL,.202,.084,ALLOY,True)
    box(s,0,c-.43,.221,.765*w,l*.653,.098,ALLOY,.169,.034)
    vents(s,0,c-.43,.247,.611*w,l*.592,12,STEEL,CARBON)
    for j in SIDES:
        stripe(s,(j*w*.391,c-l*.412),(j*w*.391,c+l*.374),.207,.042,PEARL)
        for z in (a+.221,b-.236):
            fastener(s,j*w*.25,z,.199,.027)
    badge(plane(s(0,b-.671,.201),X,-Z,Y),0,0,.001,w*.571,PEARL)


def peregrine():
    tiled_saddle(.964)
    for k in SIDES:
        shoulder(k,-2.698,5.47,3.27,.09,HULL,height=.536)
        # Long high-aspect wings fold back into two narrow aft blades.
        span(k,[(2.266,-3.267,4.676,-.179,.224),(3.654,-1.183,5.624,-.229,.207),
                (5.298,1.896,6.712,-.265,.145),(6.818,4.913,7.707,-.322,.082)],HULL,
             skin=PEARL,marks=False)
        span(k,[(1.987,-6.291,-3.59,-.342,.111),(2.828,-5.894,-3.792,-.423,.089),
                (4.288,-5.019,-4.088,-.532,.051)],PEARL,small=True,skin=HULL)
        boom(k,4.248,-.529,-5.193,-3.89,.104,needle=.383,paint=HULL)
        axial_drive(k,3.37,.252,-3.434,9.443,.811,HULL,paint=PEARL)
        heat_exchanger(k,3.37,1.041,-1.996,4.779,.917)
        rudder(k,3.38,.875,3.314,4.237,2.576,2.938,1.271,1.037,PEARL)
        boom(k,4.81,-.405,-2.418,5.273,.258,needle=1.722,paint=HULL)
        wing_fence(k,4.794,-.087,1.531,5.764,.51,PEARL)
        # The tips carry slim optical baselines that keep the trailing sweep.
        boom(k,6.809,-.319,3.854,8.231,.149,needle=.671,paint=HULL)
        panel=plane((k*5.841,-.133,4.889),X*k-Y*.078,Z,Y)
        path=[(-.316,-1.409),(.241,-.627),(.297,1.473),(-.274,1.09)]
        plate(panel,path,.033,.171,HULL,.024,ALLOY,True)
        for j in range(7):
            z=-.244+j*.161
            stripe(panel,(-.185,z-.11),(.174,z+.096),.042,.059,STEEL)
        # Keep the swept shoulder shield below the lower canopy rail.
        chine=plane((0,-.461,0),X*k,Z,Y)
        plate(chine,[(2.292,-4.621),(2.696,-3.96),(3.255,-2.514),
                     (3.349,1.468),(2.518,.698)],.245,.36,HULL,.038,ALLOY,True)
        stripe(chine,(2.461,-4.161),(2.877,-3.153),.253,.076,PEARL)
        # A long dark inlay stops at the hinge of each upper quarter light.
        f=sf.body(k)
        sf.sheet(f,-10.851,-7.684,7.315,9.279,.049,HULL,sf.ZCUT,sf.TCUT,.033,ALLOY)
        sf.sheet(f,-10.699,-7.833,7.737,7.934,.065,PEARL,sf.ZCUT,sf.TCUT,.021,CARBON)
        for q in (-8.251,-8.137,-8.023):
            sf.sheet(f,q,q+.067,9.774,10.718,.05,HULL,sf.ZCUT,sf.TCUT,.035,ALLOY)
        # Small paired pitot rakes from the SF-12 nose.
        p=Vector((.716*k,-.627,-8.778))
        rod(p,p-Z*1.537,.094,CARBON,10,.054)
        rod(p-Z*1.519,p-Z*1.959,.061,STEEL,10,.029)



def aegis():
    tiled_saddle(1.717,heavy=True)
    for k in SIDES:
        shoulder(k,-1.882,5.844,4.632,.047,PEARL,height=.931)
        # The SA-14 spans both pairwise engine mounts with one deep wing box.
        span(k,[(2.339,-2.681,6.536,-.265,.288),(5.986,-1.556,6.718,-.109,.296),
                (7.808,-.844,6.557,.039,.266),(9.151,-.412,6.093,.187,.241)],HULL,
             skin=PEARL,marks=False)
        axial_drive(k,3.327,.17,-3.117,9.26,.854,PEARL,compact=True)
        axial_drive(k,5.234,.17,-2.201,8.72,.854,PEARL,compact=True)
        heat_exchanger(k,3.327,1.007,-1.831,5.077,1.092)
        heat_exchanger(k,5.234,1.007,-.947,3.62,1.14)
        rudder(k,5.226,.799,3.245,4.001,2.087,2.858,1.572,1.17,PEARL)
        # Truss uniting the adjacent drives, with a bright aft light cluster.
        yoke=plane((4.286*k,.171,0),k*X,Z,Y)
        box(yoke,0,2.725,.503,1.144,8.857,1.086,SLATE,.315,.16,CARBON,True)
        box(yoke,0,2.849,.578,.858,8.067,.257,HULL,.167,.077)
        for q in (.116,5.551):
            hatch(yoke,0,q,.582,.78,1.881,ALLOY,PEARL,slats=True)
        for z in (1.652,2.214,2.776,3.338,3.9):
            box(yoke,0,z,.643,.872,.344,.138,ALLOY,.049,.036,SLATE)
            stripe(yoke,(-.369,z),(.372,z),.651,.131,PEARL)
        f=plane(yoke(0,7.166),X*k,Y,Z)
        box(f,0,0,.063,.732,.876,.175,CARBON,.109,.045)
        for q in (-.211,0,.211):
            box(f,0,q,.097,.598,.096,.071,STEEL,.031,.013)
            stripe(f,(-.217,q),(.215,q),.113,.046,ICE)
        # Twin deep-range probes inside the armoured outboard equipment bay.
        sampler_rack(k,7.123,.264,1.927,2,.351,.808,PEARL)
        pod=plane((k*7.123,-.735,1.927),k*X,Z,Y)
        box(pod,0,.237,.422,2.087,4.022,.296,ALLOY,.334,.084,CARBON,True)
        for i in SIDES:
            box(pod,i*.939,-.188,.427,.261,5.287,1.227,HULL,.082,.049,ALLOY,True)
            box(pod,i*.942,-1.156,.471,.273,1.74,1.302,PEARL,.086,.05,SLATE,True)
            for q in (-1.71,.13,1.86):
                box(pod,i*.923,q,-.138,.319,.214,.741,ALLOY,.051,.041,CARBON,True)
            box(pod,i*.923,-.117,-.774,.224,4.553,.148,ALLOY,.068,.043,SLATE,True)
        outer=plane(pod(1.081,0,-.196),-Z*k,Y,k*X)
        hatch(outer,0,0,.024,1.781,.684,SLATE,PEARL,legend=NUMBER)
        # White service deck with broad crimson flashes and a relief serial.
        high=plane((k*7.081,.341,0),X*k+Y*.078,Z,Y)
        box(high,0,2.689,.183,1.653,6.133,.411,CARBON,.27,.078,ALLOY,True)
        box(high,0,2.738,.274,1.517,5.946,.259,HULL,.197,.093,SLATE)
        hatch(high,0,.879,.278,1.189,1.464,ALLOY,PEARL,slats=True)
        hatch(high,0,3.191,.278,1.189,2.934,SLATE,PEARL,slats=True)
        hatch(high,0,5.138,.278,1.157,.727,ALLOY,PEARL,legend=NAME)
        for z in (.257,1.346,2.435,3.524,4.613):
            for i in SIDES:
                fastener(high,i*.689,z,.276,.031)
        tip=plane((k*9.144,.237,0),X*k,Z,Y)
        box(tip,0,2.899,.303,.374,7.239,.652,HULL,.137,.077,ALLOY,True)
        box(tip,0,2.931,.347,.289,6.567,.206,SLATE,.086,.04,ALLOY)
        box(tip,0,2.931,.369,.166,5.531,.107,HULL,.079,.03)
        for i in SIDES:
            z=2.899+i*3.267
            box(tip,0,z,.378,.251,.51,.261,ALLOY,.109,.039)
            stripe(tip,(0,z-.173),(0,z+.173),.387,.131,nav(k))
        outside=plane((k*9.329,.211,0),-Z*k,Y,k*X)
        for z in (1.111,2.443,3.775,5.107):
            box(outside,-z*k,0,.044,1.206,.426,.148,ALLOY,.114,.028,SLATE,True)
            for i in range(7):
                x=-k*z+(i-3)*.131
                stripe(outside,(x-.028,-.113),(x+.028,.113),.051,.039,STEEL)
        # The forward optical package is underslung between cockpit and engine.
        ledge=plane((0,-.452,0),X*k,Z,Y)
        plate(ledge,[(2.22,-5.684),(2.391,-5.79),(3.451,-3.372),
                     (4.414,-1.133),(3.636,.187),(2.436,-.937)],
              -.147,.379,SLATE,.093,ALLOY,True)
        stripe(ledge,(2.456,-5.269),(3.23,-3.299),-.142,.092,HULL)
        chin(k,HULL)


def mission_prow(k,key):
    """Replaceable fairings outside the cell, tailored to each instrument.

    The body stations and perimeter at the glass are untouched. The combined
    rigid hull still passes the same low pilot rays as the unadorned cell.
    """
    ranges={
        # Added beam, ventral depth, camber and taper along the spine.
        "wasp":      (.139,.123,.131,(0.,.162,.582,.941,1.,.781,.0)),
        "hammer":    (.371,.293,.156,(0.,.595,.962,1.,.97,.735,.0)),
        "raptor":    (.224,.178,.133,(0.,.125,.391,.74,1.,.93,.0)),
        "specter":   (.296,.139,.129,(0.,.319,.572,.811,1.,.913,.0)),
        "peregrine": (.11,.097,.119,(0.,.096,.38,.697,1.,.974,.0)),
        "aegis":     (.285,.232,.149,(0.,.481,.877,1.,.899,.763,.0)),
    }
    beam,depth,camber,profile=ranges[key]
    base=sf.body(k)
    frames=[-10.82,-10.56,-9.984,-9.10,-8.659,-7.947,-7.669]
    shape=list(zip(frames,profile))
    facets=key in ("specter","hammer")
    def nose(z,t,d=0):
        width,lo,e,hi=sf.tabulate(z,sf.BODY)
        u,v=sf.tabulate(t,sf.PATH)
        flare=sf.tabulate(z,shape)[0]
        width+=.063+flare*beam
        lo-=.057+flare*depth
        e-=.031+flare*depth*.394
        # The forward edge sits well below the -6 degree sightline.
        hi=min(hi+.066+flare*camber,-.324+(z+10.82)*.102)
        y=e+v*(hi-e if v>0 else e-lo)
        normal=Vector((k*u,v,0)).normalized()
        return Vector((width*k*u,y,z))+normal*d
    def tile(a,b,u,v,d,m,h=.026,edge=SLATE):
        sf.sheet(nose,a,b,u,v,d,m,frames,sf.TCUT,h,edge,smooth=not facets)
    tile(frames[0],frames[-1],0,12,0,CARBON,0)
    for z,sign in ((frames[0],-1),(frames[-1],1)):
        for t in range(12):
            face([base(z,t),base(z,t+1),nose(z,t+1),nose(z,t)],ALLOY,Z*sign)
    # Material breaks follow the fitted cross section of each ship. Every
    # thermal tile has a dark mechanical return on its four exposed edges.
    colors={
        "wasp":(HULL,SLATE,PEARL,CARBON,HULL,PEARL,CARBON),
        "hammer":(SLATE,ALLOY,RED,HULL,SLATE,HULL,PEARL),
        "raptor":(CARBON,HULL,PEARL,HULL,AMBER,PEARL,HULL),
        "specter":(HULL,SLATE,CARBON,HULL,ALLOY,HULL,CARBON),
        "peregrine":(HULL,ALLOY,HULL,PEARL,HULL,PEARL,HULL),
        "aegis":(PEARL,HULL,CARBON,HULL,PEARL,HULL,PEARL),
    }
    rails=[.01,2.29,3.535,4.087,6.11,7.194,9.573,11.971]
    # The outer panel edges are hand-placed per fit, not a mirrored grid.
    cuts={
        "wasp":[-9.76,-9.216,-8.559,-8.136],"hammer":[-10.371,-9.591,-8.063],
        "raptor":[-10.22,-9.39,-8.72],"specter":[-9.838,-8.319],
        "peregrine":[-10.297,-8.94],"aegis":[-10.283,-9.631,-8.611,-7.988]
    }
    for j,(a,b) in enumerate(sf.pieces(frames[0],frames[-1],cuts[key])):
        for idx,(left,right) in enumerate(zip(rails,rails[1:])):
            m=colors[key][idx]
            if key=="wasp" and j%2==1 and idx in (0,5,6):
                m=CARBON
            if key=="hammer" and idx==5 and j in (0,3):
                m=RED
            if key=="raptor" and idx>=5 and j==0:
                m=SLATE
            if key=="aegis" and idx in (3,6) and j==2:
                m=PEARL if idx==3 else HULL
            tile(a+.009,b-.009,left+.021,right-.018,.019,m)
        tile(a+.022,b-.022,4.146,4.323,.027,ALLOY,.012)
        tile(a+.027,b-.027,9.621,9.738,.027,SLATE if facets else STEEL,.012)
    # Lateral optical ports occupy the flared face below the crest. Each
    # one is backed by a seal and projects into a massive raised bezel.
    count={"wasp":5,"hammer":2,"raptor":3,"specter":1,"peregrine":2,"aegis":3}[key]
    mark={"wasp":HULL,"hammer":RED,"raptor":AMBER,"specter":SLATE,
          "peregrine":HULL,"aegis":PEARL}[key]
    for j in range(count):
        a=-9.381+1.528*j/count
        b=-9.381+1.528*(j+1)/count-.041
        tile(a,b,4.685,5.899,.041,ALLOY,.042,CARBON)
        tile(a+.03,b-.031,4.767,5.793,.049,BLACK,.011)
        tile(a+.051,b-.063,5.133,5.53,.056,LENS,.011)
        tile(a+.069,b-.089,5.269,5.389,.061,RING if key=="specter" else ICE,.013)
    # Individual maintenance patterns above each optic.
    if key=="wasp":
        for z in (-9.63,-9.464,-9.298,-8.425,-8.259):
            tile(z,z+.092,7.122,8.981,.042,HULL,.034)
            tile(z+.021,z+.051,7.381,8.825,.046,BLACK,.008)
        tile(-10.628,-7.787,10.116,10.787,.031,HULL,.019)
        tile(-10.618,-7.793,10.81,10.993,.031,STEEL,.019)
    elif key=="hammer":
        tile(-9.733,-7.914,7.41,9.129,.048,CARBON,.053)
        for i in range(9):
            a=-9.679+i*.193
            tile(a,a+.108,7.486,9.016,.071,STEEL if i%3 else RED,.032)
        tile(-9.62,-7.967,10.161,10.737,.039,RED,.029)
        for i in range(5):
            z=-9.39+i*.213
            tile(z,z+.083,11.104,11.904,.037,ALLOY,.023)
    elif key=="raptor":
        for j in range(3):
            a=-10.396+j*.467
            tile(a,a+.328,8.097,9.196,.037,CARBON,.03)
            tile(a+.048,a+.268,8.221,9.081,.051,HULL,.022)
        tile(-9.805,-7.759,10.61,11.093,.031,PEARL,.023)
        tile(-9.063,-7.819,10.43,10.575,.037,AMBER,.023)
    elif key=="specter":
        for a,b in [(-10.527,-9.589),(-9.566,-8.898),(-8.864,-7.817)]:
            tile(a,b,7.71,10.18,.047,CARBON,.038)
            tile(a+.053,b-.114,7.93,9.941,.056,HULL,.015)
            tile(a+.067,b-.153,8.191,8.249,.063,SLATE,.014)
        tile(-8.67,-7.887,10.647,11.32,.031,ALLOY,.021)
        for i in range(7):
            a=-8.633+i*.103
            tile(a,a+.054,10.681,11.267,.044,CARBON,.016)
    elif key=="peregrine":
        tile(-10.693,-7.787,9.84,10.06,.029,STEEL,.013)
        tile(-10.657,-7.853,10.13,10.414,.035,PEARL,.021)
        for z in (-9.313,-9.182,-9.051,-8.2,-8.087,-7.974):
            tile(z,z+.064,7.615,8.966,.039,HULL,.027)
            tile(z+.023,z+.042,7.737,8.883,.047,ALLOY,.014)
    else:
        tile(-10.391,-7.751,10.642,11.381,.031,HULL,.021)
        for j in range(4):
            a=-9.65+.169*j
            tile(a,a+.103,7.425,9.066,.042,PEARL,.037)
        for a in (-8.933,-8.425,-7.937):
            tile(a,a+.164,10.17,11.889,.039,PEARL,.033)
    # Centred service access below the natural chine, readable from EVA.
    tile(-9.613,-7.819,1.467,2.581,.043,CARBON,.038)
    for i in range(7):
        a=-9.547+.233*i
        tile(a,a+.151,1.524,2.469,.061,mark if not i else STEEL,.028)


def sensor_window(s,r,m,illuminant,sides=24,faceted=False):
    """Short focus assembly with a recessed stop, index tabs and pressure seal."""
    profile=[(1,-.28),(1,.054),(.927,.136),(.761,.136),(.711,.083),
             (.711,-.014),(.644,-.082),(.563,-.083),(.536,-.052),(.457,-.052),(.419,-.105)]
    lathe(s,[(a*r,b*r) for a,b in profile],
          [ALLOY,STEEL,m,SLATE,BLACK,CARBON,STEEL,ALLOY,BLACK,SLATE],sides,curved=not faceted)
    disc(s,0,0,-.077*r,.501*r,LENS,sides)
    disc(s,0,0,-.068*r,.223*r,illuminant,sides)
    ring(s,0,0,-.062*r,.406*r,.064*r,illuminant,sides)
    for i in range(6):
        a=tau*i/6
        stripe(s,(.794*r*cos(a),.794*r*sin(a)),(.889*r*cos(a),.889*r*sin(a)),
               .143*r,.046*r,STEEL if i else PEARL)


def hose(path,r,m,clamps,metal=STEEL):
    """Protected bent pipe. Swaged collars are packed into the elbows."""
    for j,(a,b) in enumerate(zip(path,path[1:])):
        v=(b-a).normalized()
        rod(a-v*.011,b+v*.011,r,m,10)
        if j in clamps:
            p=a.lerp(b,.131)
            q=a.lerp(b,.827)
            for u in (p,q):
                rod(u-v*r*.73,u+v*r*.73,r*1.22,CARBON,10)
                rod(u-v*r*.38,u+v*r*.38,r*1.31,metal,10)


def atmosphere_lab():
    # A seven-cell intake for the filter carousel ahead of the split manifold.
    s=plane((0,2.321,-2.548),X,Y,-Z)
    lathe(s,[(.463,-.711),(.476,-.402),(.441,.163),(.406,.235),
             (.368,.238),(.333,.177),(.327,.119)],
          [CARBON,HULL,STEEL,PEARL,ALLOY,BLACK],30)
    disc(s,0,0,.131,.34,BLACK,30)
    for i in range(7):
        a=tau*i/6
        d=.203 if i!=6 else 0
        cyl=plane(s(d*cos(a),d*sin(a)),X,Y,-Z)
        lathe(cyl,[(.116,.122),(.114,.166),(.103,.178),(.085,.176),(.081,.135)],
              [ALLOY,STEEL,HULL if i==6 else SLATE,ALLOY],6,curved=False)
        ring(cyl,0,0,.141,.064,.023,ICE if i==6 else STEEL,6)
    for k in SIDES:
        f=plane((0,2.274,0),k*X,Z,Y)
        for t in (0,.163):
            hose([f(.355,-1.865,.146+t),f(.621,-1.604,.179+t),f(.66,-1.308,.179+t),
                  f(.685,1.661,.179+t),f(.492,2.086,.1+t)],.059,
                 STEEL if t else WARM,(2,))
        for z in (-.608,.912):
            box(f,.609,z,.434,.247,.155,.435,HULL,.048,.029,ALLOY,True)
            fastener(f,.655,z,.435,.035)
        # Insect-like lower cheek filters mirror the main collector and
        # stay below the small glass windows on the upper chine.
        axis=Vector((.296*k,.013,1)).normalized()
        center=Vector((1.124*k,-.821,-9.769))
        a=sf.radial_frame(center,axis)
        lathe(a,[(.129,.032),(.21,.105),(.242,.314),(.237,.773),(.195,1.554),
                 (.131,1.987),(.047,2.098)],[ALLOY,HULL,SLATE,HULL,PEARL,ALLOY],14,close=True)
        for t in (.244,.35,.463,.574,.685,.796):
            lathe(a,[(.221,t-.037),(.249,t),(.246,t+.039),(.227,t+.057)],
                  [CARBON,STEEL,ALLOY],14)
        nose=sf.radial_frame(center+axis*.032,-axis)
        lathe(nose,[(.121,-.028),(.13,.009),(.112,.023),(.083,.022),(.071,-.004)],
              [ALLOY,STEEL,PEARL,CARBON],14)
        disc(nose,0,0,.004,.079,BLACK,14)
        for z in (.411,1.363):
            p=center+axis*z
            rod(p,p-k*X*.474+Y*.099,.109,ALLOY,8,.154)


def mineral_press():
    for k in SIDES:
        # Parallel feed and return on a red-anodised clamp strip.
        f=plane((0,0,0),k*X,Z,Y)
        for t in (0,.168):
            hose([f(4.541,-5.431,1.303+t),f(4.921,-5.036,1.395+t),
                  f(5.061,-4.615,1.395+t),f(5.061,3.588,1.395+t),f(4.947,3.942,1.395+t),
                  f(4.501,4.478,1.311+t)],.069,RED if t else STEEL,(1,2,3))
        for z in (-4.362,-2.342,-.26,1.744,3.288):
            box(f,4.889,z,1.699,.545,.212,.529,HULL,.083,.05,ALLOY,True)
            box(f,5.057,z,1.709,.184,.131,.037,RED,.048,.012)
            sf.shoulder_bolt(f,4.744,z,1.717,.047)
        # Hydraulic clamshell with ceramic bite surfaces and a wear gauge.
        q=plane((0,-.514,0),k*X,Z,Y)
        path=[(.877,-10.094),(1.251,-10.013),(1.917,-8.631),(2.01,-7.849),
              (1.767,-7.611),(1.341,-7.733),(.837,-9.293)]
        plate(q,path,.111,.623,ALLOY,.098,CARBON,True)
        plate(q,[(.947,-10.033),(1.209,-9.969),(1.844,-8.587),(1.907,-7.932),
                 (1.723,-7.774),(1.507,-7.853),(.963,-9.361)],
              .187,.144,RED,.043,SLATE,True)
        p=q(1.159,-9.792,.189)
        end=q(1.758,-8.063,.227)
        rod(p,end,.073,STEEL,12)
        rod(p.lerp(end,.417),end,.121,ALLOY,12)
        rod(p.lerp(end,.499),p.lerp(end,.88),.127,HULL,12)
        for t in (.064,.363,.486,.891):
            u=p.lerp(end,t)
            v=(end-p).normalized()
            rod(u-v*.041,u+v*.041,.146,RED if t==.486 else SLATE,12)
            rod(u-Y*.117,u+Y*.039,.109,ALLOY,10)
            rod(u+Y*.061,u+Y*.136,.059,STEEL,6)
        for j in range(6):
            x=1.318+j*.105
            z=-9.742+.231*j
            plate(q,[(x-.068,z),(x+.063,z+.056),(x+.117,z+.136),(x-.012,z+.156)],
                  -.001,.494,STEEL,.029,ALLOY,True)
        # High-visibility safety markings on the lifting yokes.
        side=plane((k*4.881,0,0),Z,Y,X*k)
        for z in (-4.393,2.577):
            box(side,z,1.168,.19,.852,.352,.163,CARBON,.071,.036,ALLOY,True)
            handle(side(z-.233,1.135,.19),side(z+.233,1.135,.19),X*k,.171,.041,RED)
            for i in SIDES:
                fastener(side,z+.332*i,1.187,.193,.044)


def sample_return():
    for k in SIDES:
        # Tether reel. The cable runs to the hook on the outer side of the
        # shoulder rather than toward the nose or through the crew envelope.
        base=plane((k*1.638,2.136,-1.087),k*X,Z,Y)
        box(base,0,0,.115,.949,1.075,.297,HULL,.215,.062,ALLOY,True)
        lathe(base,[(.385,.106),(.412,.151),(.408,.21),(.334,.226),(.321,.449),
                    (.419,.47),(.423,.515),(.374,.542),(.25,.544),(.214,.517),(.21,.477)],
              [SLATE,STEEL,ALLOY,BLACK,ALLOY,AMBER,STEEL,HULL,ALLOY,BLACK],24)
        disc(base,0,0,.484,.246,CARBON,24)
        ring(base,0,0,.488,.153,.049,STEEL,16)
        disc(base,0,0,.491,.078,AMBER,6)
        for j in range(6):
            a=tau*j/6
            fastener(base,.31*cos(a),.31*sin(a),.548,.028)
        for j in range(5):
            d=.246+j*.043
            lathe(base,[(.321,d-.018),(.368,d-.009),(.376,d+.012),(.324,d+.025)],
                  [ALLOY,STEEL,WARM],22)
        p=base(.312,-.158,.344)
        q=base(.662,.409,.244)
        hose([p,q,base(.652,1.629,.115)],.034,WARM,(1,))
        box(base,.637,.428,.311,.201,.276,.616,ALLOY,.04,.031,CARBON,True)
        fastener(base,.634,.43,.317,.052)
        # Return capsules in low heat shields are stowed below each cheek.
        f=plane((0,-.722,0),k*X,Z,Y)
        plate(f,[(1.018,-9.798),(1.342,-9.611),(1.879,-8.158),(1.737,-7.435),
                 (1.179,-7.617),(.853,-9.137)],.171,.377,HULL,.081,CARBON,True)
        axis=Vector((.264*k,0,1)).normalized()
        origin=f(1.286,-9.549,.099)
        pod=sf.radial_frame(origin,axis)
        lathe(pod,[(.064,0),(.164,.099),(.218,.218),(.244,.408),(.226,1.219),(.141,1.631)],
              [ALLOY,PEARL,AMBER,PEARL,HULL],16,close=True)
        for z in (.382,.529,1.02,1.177):
            lathe(pod,[(.215,z-.024),(.251,z),(.249,z+.056),(.221,z+.081)],
                  [SLATE,AMBER if z==.529 else ALLOY,CARBON],16)
        p=origin+Y*.221
        rod(p+axis*.538,p+axis*1.077,.042,CARBON,8)
        rod(p+axis*.673,p+axis*.87,.046,AMBER,8)
        # Individually numbered clips on the outside of the sample tray.
        for j in range(3):
            s=plane((k*(5.582+j*.652),.396,3.774),X*k,Z,Y)
            box(s,0,0,.114,.497,.766,.248,HULL,.088,.054,SLATE,True)
            box(s,0,0,.148,.416,.578,.063,CARBON,.049,.018)
            letters(s,str(j+1),0,0,.153,.248,PEARL)
            stripe(s,(-.138,.193),(.135,.193),.155,.044,AMBER)


def passive_array():
    for k in SIDES:
        # A flush diamond section houses an off-axis optical scanner. It
        # deliberately avoids round reflectors and exposed rotating parts.
        f=plane((0,0,0),k*X,Z,Y)
        outline=[(.796,-10.07),(1.043,-10.142),(2.176,-8.339),(1.851,-7.39),
                 (1.29,-7.848),(.954,-8.888)]
        plate(f,outline,-.401,.417,CARBON,.067,ALLOY,True)
        plate(f,sf.inset(outline,.05),-.352,.136,HULL,.048,SLATE,True)
        flat=Vector((.532*k,0,.847))
        n=Vector((.847*k,0,-.532))
        s=plane((k*1.623,-.612,-9.207),flat,Y,n)
        box(s,0,0,.038,1.81,.283,.162,HULL,.113,.039,ALLOY,True)
        box(s,0,0,.053,1.596,.146,.039,BLACK,.048,.016)
        for i in range(7):
            x=(i-3)*.209
            plate(s,[(x-.082,-.055),(x+.052,-.055),(x+.088,.052),(x-.044,.052)],
                  .059,.012,LENS,.004,ALLOY)
            stripe(s,(x-.043,0),(x+.052,0),.064,.017,RING if i in (0,1,6) else STEEL)
        for j in range(4):
            q=-9.34+j*.253
            a=1.069+j*.153
            stripe(f,(a,q+.069),(a+.198,q-.013),-.347,.051,ALLOY)
        # Overlapping sawtooth chambers on the forward leading edge.
        for j in range(4):
            x=2.531+j*.279
            z=-4.768+j*.366
            plate(f,[(x-.169,z+.104),(x+.027,z-.164),(x+.319,z+.211),
                     (x+.167,z+.606),(x-.224,z+.527)],
                  -.119,.217,ALLOY,.037,CARBON,True)
            stripe(f,(x+.033,z-.024),(x+.221,z+.226),-.111,.053,HULL)
            stripe(f,(x-.012,z+.039),(x+.126,z+.237),-.111,.016,STEEL)
        # Low-aspect receiver blades turn inwards along the recessed drive
        # shoulders. Each site has six tiles and a diagnostic slit.
        for row in range(2):
            x=3.119+row*1.045
            top=plane((k*x,.745,-.961),k*X,Z+Y*.211,Y)
            plate(top,[(-.246,-.992),(-.009,-1.47),(.231,-.782),
                       (.288,.957),(.001,1.337),(-.296,.835)],
                  .368,.436,HULL,.083,CARBON,True)
            for i in range(6):
                z=-.729+i*.29
                box(top,0,z,.391,.339,.25,.093,ALLOY,.051,.016,CARBON)
                stripe(top,(-.119,z-.047),(.114,z+.016),.394,.052,BLACK)
            stripe(top,(-.103,.861),(.113,.937),.378,.021,RING)


def gravity_bridge():
    # Calibrated isolated mass on a two-point gimbal over the blunt bow.
    # A shallow relationship to the deck preserves the -6 degree sightline.
    dial=plane((0,-.234,-8.91),X,-Z,Y)
    box(dial,0,0,.003,1.728,1.608,.146,CARBON,.332,.036,ALLOY)
    lathe(dial,[(.763,-.036),(.756,.023),(.702,.041),(.611,.042),(.582,.02),
                (.561,.013),(.527,.029),(.444,.03),(.394,.008),(.322,.008)],
          [ALLOY,STEEL,HULL,SLATE,CARBON,ALLOY,BRASS,STEEL,CARBON],48)
    disc(dial,0,0,.009,.357,BLACK,36)
    ring(dial,0,0,.014,.286,.043,STEEL,28)
    disc(dial,0,0,.014,.207,LENS,28)
    ring(dial,0,0,.017,.106,.028,RING,18)
    for i in range(32):
        a=tau*i/32
        u=.474 if i%4==0 else .498
        stripe(dial,(u*cos(a),u*sin(a)),(.525*cos(a),.525*sin(a)),.034,.022,CARBON)
        if i%4==0:
            fastener(dial,.663*cos(a),.663*sin(a),.044,.033)
    for k in SIDES:
        bar=plane(dial(0,k*.171),X,-Z,Y)
        box(bar,0,0,.078,1.86,.118,.053,SLATE,.039,.013,ALLOY,True)
        stripe(bar,(-.753,0),(.754,0),.082,.041,BRASS)
        # Floating bearing cheeks mount on the existing return armour.
        side=plane((0,-.228,0),X*k,Z+Y*.043,Y)
        p=[(.746,-9.686),(1.249,-9.784),(1.914,-8.054),(1.668,-7.561),
           (1.088,-7.668),(.761,-8.364)]
        plate(side,p,.389,.476,HULL,.074,SLATE,True)
        plate(side,sf.inset(p,.093),.416,.081,PEARL,.026,ALLOY)
        plate(side,[(.91,-9.517),(1.227,-9.451),(1.713,-8.156),
                    (1.574,-7.858),(1.272,-7.928),(.925,-8.469)],
              .443,.128,CARBON,.037,ALLOY)
        for j in range(6):
            z=-9.393+j*.207
            x=1.083+j*.071
            box(side,x,z,.459,.229+.033*j,.127,.072,HULL,.029,.012,ALLOY)
            stripe(side,(x-.057,z),(x+.066,z),.465,.024,BRASS if j==0 else STEEL)
        # Conductors wrap the external gravity heads above their bay doors.
        f=plane((k*8.186,.251,0),k*X,Z,Y)
        for j in SIDES:
            for i in range(2):
                x=j*(.687+i*.148)
                y=1.059-i*.126
                hose([f(x*.789,-1.131,y*.621),f(x,-.653,y),f(x,4.355,y),
                      f(x*.807,4.981,y*.751)],.063,BRASS if i==0 else STEEL,(1,))
            axis=plane(f(.748*j,0,.935),k*X*.809-Y*.588*j,Z,k*X*.588*j+Y*.809)
            for z in (-.368,1.642,3.985):
                box(axis,0,z,.164,.492,.206,.393,ALLOY,.074,.044,CARBON,True)
                stripe(axis,(-.164,z),(.164,z),.169,.065,PEARL)
                sf.shoulder_bolt(axis,.134,z,.187,.041)


def astro_camera():
    # Star tracker on a yaw ring. Its insulated barrel pitches up above
    # the cockpit and sits between two elevation trunnions.
    base=plane((0,2.284,-1.779),X,Z,Y)
    lathe(base,[(.623,-.107),(.631,.057),(.598,.104),(.541,.108),
                (.49,.166),(.478,.214)],[ALLOY,PEARL,HULL,ALLOY,STEEL],32,close=True)
    for j in range(16):
        t=tau*j/16
        stripe(base,(.558*cos(t),.558*sin(t)),(.595*cos(t),.595*sin(t)),.112,.024,PEARL)
    aim=(-Z+Y*.431).normalized()
    pivot=base(0,0,.48)
    tube=sf.radial_frame(pivot,aim)
    lathe(tube,[(.193,-.659),(.281,-.544),(.303,-.226),(.315,.041),(.286,.392),
                (.32,.429),(.341,.798),(.329,.862),(.277,.873),(.259,.773)],
          [ALLOY,PEARL,SLATE,PEARL,ALLOY,HULL,STEEL,ALLOY,CARBON],24)
    rear=sf.radial_frame(pivot-aim*.659,-aim)
    disc(rear,0,0,.001,.194,SLATE,24)
    lathe(rear,[(.187,-.036),(.202,.012),(.181,.032),(.131,.029),(.126,-.021)],
          [CARBON,ALLOY,STEEL,BLACK],24)
    ring(rear,0,0,.006,.102,.016,PEARL,16)
    sensor_window(sf.radial_frame(pivot+aim*.773,aim),.273,HULL,ICE)
    for z in (-.405,.207,.511,.686):
        r=.303 if z<.4 else .34
        lathe(tube,[(r-.017,z-.028),(r+.008,z),(r+.006,z+.047),(r-.018,z+.062)],
              [ALLOY,STEEL if z<0 else PEARL,SLATE],24)
    for k in SIDES:
        trunnion=plane(pivot+k*X*.351,Z,Y,X*k)
        plate(trunnion,[(-.201,-.343),(-.163,.086),(-.064,.143),(.102,.147),
                        (.178,.026),(.219,-.343)],.067,.129,HULL,.027,ALLOY,True)
        rod(pivot+k*X*.227,pivot+k*X*.478,.126,STEEL,16)
        disc(trunnion,0,0,.129,.11,SLATE,18)
        fastener(trunnion,0,0,.141,.066)
        # Flush optical mapping baseline along the chine, beyond the
        # existing pitot rake. The field of view is outboard and forward.
        f=plane((0,-.618,0),X*k,Z,Y)
        plate(f,[(.82,-9.919),(1.052,-10.006),(1.78,-8.522),(1.86,-7.61),
                 (1.181,-7.954),(.903,-8.765)],.213,.358,HULL,.058,ALLOY,True)
        axis=Vector((k*.877,-.022,-.48))
        loc=Vector((k*1.367,-.569,-9.246))
        rod(loc-axis*.165,loc+axis*.117,.206,PEARL,18,.186)
        sensor_window(sf.radial_frame(loc+axis*.133,axis),.177,HULL,ICE,18)
        for i in range(3):
            x=1.301+.086*i
            z=-8.881+i*.213
            stripe(f,(x,z+.074),(x+.159,z-.033),.222,.054,PEARL)
        stripe(f,(1.566,-8.34),(1.732,-7.827),.22,.041,STEEL)


def rescue_cradle():
    for k in SIDES:
        # Twin work lights sit in a rubber-cushioned crash rail under the
        # side cameras. The central keel remains the lowest step to the gear.
        front=plane((k*1.452,-.735,-9.404),X*k,Y,-Z)
        box(front,-.071,0,.093,.919,.654,.951,ALLOY,.167,.086,SLATE,True)
        box(front,.034,.007,.157,.834,.539,.186,HULL,.137,.056,PEARL,True)
        box(front,.038,0,.196,.749,.416,.118,CARBON,.093,.024,ALLOY)
        for i in SIDES:
            win=plane(front(.038+i*.177,0,.234),k*X,Y,-Z)
            sensor_window(win,.161,PEARL,ICE,18)
        for j in SIDES:
            handle(front(-.236,j*.215,.151),front(.304,j*.215,.151),-Z,.168,.026,STEEL)
        p=plane((0,-.735,0),k*X,Z,Y)
        plate(p,[(1.026,-8.761),(1.775,-8.934),(1.93,-8.651),
                 (1.648,-7.538),(1.308,-7.731)],.273,.523,HULL,.087,SLATE,True)
        for z in (-8.456,-8.274,-8.092):
            stripe(p,(1.494,z),(1.634,z+.049),.277,.063,PEARL)
        # Compact emergency rafts lie just above the outboard probe bays.
        # External catches, handles and bright markings are legible in EVA.
        f=plane((k*8.449,.674,0),X*k,Z,Y)
        box(f,0,2.942,-.141,.895,4.348,.437,SLATE,.186,.073,ALLOY,True)
        box(f,0,2.934,-.089,.768,4.01,.131,PEARL,.164,.038)
        can=plane((k*8.449,.8,0),X*k,Y,Z)
        lathe(can,[(.166,1.193),(.289,1.284),(.355,1.416),(.358,4.401),
                   (.343,4.559),(.253,4.667),(.191,4.694)],
              [ALLOY,HULL,PEARL,HULL,STEEL,ALLOY],20,close=True)
        for z in (1.516,1.727,3.997,4.218):
            lathe(can,[(.342,z-.022),(.374,z),(.378,z+.109),(.347,z+.142)],
                  [ALLOY,HULL,CARBON],20)
            for j in SIDES:
                box(f,.347*j,z+.057,.267,.151,.199,.468,ALLOY,.041,.032,SLATE,True)
                sf.shoulder_bolt(f,.35*j,z+.057,.282,.041)
        top=plane((k*8.449,1.143,2.897),k*X,Z,Y)
        box(top,0,0,.042,.417,1.489,.154,HULL,.137,.033,ALLOY,True)
        label=plane(top(0,0),Z*k,-k*X,Y)
        letters(label,"RESCUE",0,0,.047,.208,PEARL)
        for t in (-.914,.941):
            handle(top(-.163,t,-.056),top(.163,t,-.056),Y,.143,.032,STEEL)
        # A folded cross-belt and a three-bar release tab at the cap.
        cap=plane((k*8.449,.8,1.192),X*k,Y,-Z)
        ring(cap,0,0,.011,.152,.036,STEEL,16)
        disc(cap,0,0,.014,.098,CARBON,16)
        for j in range(3):
            y=(j-1)*.049
            stripe(cap,(-.068,y),(.068,y),.018,.021,PEARL)


def build_variant(key):
    global HULL,CORE,RING,NAME,NUMBER,COLOR
    NUMBER,paint,glow=PALETTES[key]
    NAME=key.upper()
    COLOR=linear(paint)
    light=linear(glow)
    HULL=material(key+"_hull",COLOR,.28,.39)
    CORE=material(key+"_engine_core",light,.19,.25,(light,3.28))
    RING=material(key+"_engine_ring",light,.24,.31,(light,1.827))
    sf.LIT.update((CORE,RING))
    ENGINES.clear()
    sf.rng.seed(3814+list(PALETTES).index(key))
    with section(key.title()+"Survey"):
        builders={"wasp":wasp,"hammer":hammer,"raptor":raptor,"specter":specter,
                  "paladin":paladin,"peregrine":peregrine,"aegis":aegis}
        builders[key]()
        if key!="paladin":
            for k in SIDES: mission_prow(k,key)
        tools={"wasp":atmosphere_lab,"hammer":mineral_press,"raptor":sample_return,
               "specter":passive_array,"paladin":gravity_bridge,
               "peregrine":astro_camera,"aegis":rescue_cradle}
        tools[key]()
    kit=sf.batches[-1]
    cull_internal_seams(kit)
    return kit


def validate(batch):
    # Test the required 3.65 m envelope, independently of the 3.3 m internal kit.
    zone=[(0,1,-1.825),(0,-1,1.825),(1,1,-1.05),(1,-1,1.55),(2,1,-5.30),(2,-1,5.82)]
    for ids in batch.f:
        poly=[batch.v[j] for j in ids]
        if sf.intersect(poly,zone):
            raise AssertionError(("cabin",batch.name,poly))
    if batch.name!="SurveyCell":
        # Reserve the upper pivots of all four oleos, not just their centerlines.
        for z,x in ((-2.70,1.45),(3.10,2.)):
            for k in SIDES:
                mount=[(0,1,k*x-.58),(0,-1,k*x+.58),(1,-1,-1.49),
                       (2,1,z-.18),(2,-1,z+.78)]
                for ids in batch.f:
                    poly=[batch.v[j] for j in ids]
                    if sf.intersect(poly,mount):
                        raise AssertionError(("landing gear",batch.name,poly))
    collision=sf.clearance()
    for k in SIDES:
        for x,z in ((1.45,-2.70),(2.,3.10)):
            p=collision.ray_cast(Vector((k*x,-3.3,z)),Y,1.79)[0]
            assert p and -1.67<p.y<-1.62,("gear anchor",p,x,z)
    return collision


def publish(batch,stem,tree):
    mesh=batch.mesh().data
    mesh.calc_loop_triangles()
    faces=len(mesh.loop_triangles)
    print(f"{stem}   {faces} triangles   {len(mesh.materials)} surfaces   drive terminals {ENGINES}",flush=True)
    if args.check_only:
        return
    sf.batches[:]=[batch]
    sf.ambient_bake(tree)
    OUT.mkdir(exist_ok=True,parents=True)
    path=OUT/(stem+".glb")
    bpy.ops.object.select_all(action="DESELECT")
    batch.obj.select_set(True)
    bpy.context.view_layer.objects.active=batch.obj
    bpy.ops.export_scene.gltf(
        filepath=str(path),export_format="GLB",export_vertex_color="ACTIVE",
        export_texcoords=True,export_yup=True,export_normals=True,export_cameras=False,
        export_lights=False,export_animations=False,use_selection=True,export_apply=True)
    raw=path.read_bytes()
    length=struct.unpack_from("<I",raw,12)[0]
    asset=json.loads(raw[20:20+length])
    assert len(asset["meshes"])==len(asset["nodes"])==1
    assert not any(key in asset for key in ("images","cameras","animations","skins"))
    assert not any(key in asset["nodes"][0] for key in ("translation","rotation","scale","matrix"))
    draws=asset["meshes"][0]["primitives"]
    assert all({"COLOR_0","TEXCOORD_0","NORMAL"}.issubset(p["attributes"]) for p in draws)
    count=sum(asset["accessors"][p["indices"]]["count"]//3 for p in draws)
    assert count==faces and len(draws)<=22,(count,faces,len(draws))
    assert any(m["name"].endswith("_hull") for m in asset["materials"])
    if stem!="survey_cell":
        assert any("_engine" in m["name"] for m in asset["materials"])
    print("Validated GLB",path.name,round(len(raw)/1000000,3),"MB",flush=True)


def studio():
    sc.render.engine="CYCLES"
    sc.cycles.device="CPU"
    sc.cycles.samples=2 if args.quick else 5
    sc.cycles.max_bounces=4
    sc.cycles.use_denoising=True
    sc.cycles.denoising_use_gpu=False
    sc.render.resolution_x=1032 if args.quick else 1344
    sc.render.resolution_y=720 if args.quick else 936
    sc.render.resolution_percentage=100
    sc.render.image_settings.file_format="PNG"
    sc.view_settings.view_transform="AgX"
    sc.view_settings.look="AgX - Medium High Contrast"
    sc.world=bpy.data.worlds.new("Hangar")
    sc.world.color=(.039,.061,.099)
    bg=sc.world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value=(.03,.047,.067,1)
    for loc,power,color,size in [((-6,15,-9),6100,(1,.916,.813),9),
                                 ((8,11,13),5600,(.72,.87,1),7),
                                 ((16,3,-4),3100,(1,.946,.836),8),
                                 ((-13,-5,9),2200,(.522,.728,1),9),
                                 ((0,-3,-12),1080,(.57,.79,1),6)]:
        lamp=bpy.data.lights.new("Softbox","AREA")
        lamp.energy=power
        lamp.color=color
        lamp.shape="DISK"
        lamp.size=size
        obj=bpy.data.objects.new(lamp.name,lamp)
        sc.collection.objects.link(obj)
        obj.location=sf.xyz(loc)
        obj.rotation_euler=(-obj.location).to_track_quat("-Z","Y").to_euler()
    data=bpy.data.cameras.new("Survey")
    cam=bpy.data.objects.new(data.name,data)
    sc.collection.objects.link(cam)
    sc.camera=cam
    args.preview.mkdir(exist_ok=True,parents=True)


def turntable(key):
    # The shared hull receives its runtime livery only after the neutral export.
    CELL.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value=(*COLOR,1)
    angles={
        "bow":((21,16,-24),(0,.48,-.27),44),
        "chase":((-13,9.3,29),(0,.44,1.25),43),
        "stern":((0,-1.21,21.5),(0,.331,6.18),34),
        "port":((-31,4,-9),(0,.61,-.3),45),
        "plan":((0,35,.01),(0,0,-.8),37),
        "aft":((3.182,1.324,14.4),(3.86,.132,8.815),43),
        "horizon":((.001,.485,-3.8),(0,.485,-6),22),
        "underside":((9,-21.5,-19),(0,-.54,-1),35),
        "ground":((12,-1.4,-14),(0,.25,-2.14),27)}
    cam=sc.camera
    for view in args.views:
        position,target,focal=angles[view]
        cam.location=sf.xyz(position)
        cam.rotation_euler=(Vector(sf.xyz(target))-cam.location).to_track_quat("-Z","Y").to_euler()
        cam.data.lens=focal
        sc.render.filepath=str(args.preview.resolve()/(key+"-"+view+".png"))
        bpy.ops.render.render(write_still=True)


def main():
    cell=pressure_cell()
    cell.name="SurveyCell"
    if args.kits_only:
        validate(cell)
        cell.mesh()
    else:
        publish(cell,"survey_cell",validate(cell))
    if args.cell_only:
        return
    if args.preview:
        studio()
    for key in dict.fromkeys(args.ships):
        sf.batches[:]=[cell]
        kit=build_variant(key)
        publish(kit,key+"_survey",validate(kit))
        if args.preview:
            turntable(key)
        mesh=kit.obj.data
        bpy.data.objects.remove(kit.obj,do_unlink=True)
        bpy.data.meshes.remove(mesh)


if __name__=="__main__":
    main()
