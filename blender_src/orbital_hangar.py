"""Meridian service berth. Build with Blender 5.2 in background factory mode.

All coordinates are metres in the game frame, with +Y up, the flight line
along -Z and the turntable at the origin. The pressure hull opens onto space
behind the cradle. The rig, deck, counterweight and gantry travel independently.
"""
from pathlib import Path
from math import cos, sin, pi, tau, sqrt
from random import Random
import hashlib
import json
import struct
import sys
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).parent))
from vanguard_survey import (
    ROOT, sc, batches, X, Y, Z, section, plane, radial_frame, box, fill,
    rect, stripe, strip_frame, fastener, vents, letters, badge, rod, handle,
    ring, disc, lathe, scuffs, ambient_bake, xyz, GLYPH, CARBON, STEEL, WHITE,
    SLATE, BLUE, ALLOY, AMBER, BLACK, ICE, RED, LAMP, LENS, WARM, CLOUD,
    material, LIT, face, plate
)

GLYPH.update({"3": "04 34 43 32 12|32 41 30 00", "B": "00 04 34 43 32 02|32 41 30 00",
              "M": "00 04 22 44 40", "K": "00 04|44 12 40", "X": "00 44|04 40",
              "W": "04 00 22 40 44", "Q": "14 34 43 41 30 10 01 03 14|21 40",
              "4": "34 02 42|34 30", "5": "44 04 02 32 41 30 00", "6": "44 14 03 01 10 30 41 32 02",
              "8": "14 34 43 32 41 30 10 01 12 03 14|12 32", "9": "42 12 03 14 34 43 41 30 00",
              "/": "00 44", "+": "02 42|24 20"})
rng = Random(865102)
floor = -3.455
DECK = material("anodized_deck", (.070, .091, .124), .64, .277)
PORCELAIN = material("service_ivory", (.42, .46, .491), .39, .361)
NEON = material("bay_strip", (.54,.79,.87), .14, .2, ((.57,.82,1.), 4.1))
PANEL = material("flood_panel", (.9,.785,.65), .17, .24, ((1.,.819,.603), 4.2))
RUBBER = material("mat_teardown", (.021,.027,.039), .029, .747)
LIT.update({PANEL, NEON})
target = ROOT / "assets/models/explore/meridian_hangar.glb"


def inset_ring(s, radius, width, material, height, count, arc=.88, start=0):
    for i in range(count):
        a = start + i*tau/count
        ring(s,0,0,height,radius,width,material,6,a,a+tau/count*arc)


def tread(s, n, x, y, d, pitch, color):
    for i in range(n):
        pos = x + (i-(n-1)*.5)*pitch
        stripe(s,(pos-.22*pitch,y-.41*pitch),(pos+.22*pitch,y+.41*pitch),d,.33*pitch,color)


def turntable():
    s = plane((0,floor,0),X,-Z,Y)
    with section("Carousel"):
        lathe(s,[(.06,-.48),(13.75,-.48),(13.91,-.33),(13.91,-.11),(13.79,-.025),
                 (2.79,-.025),(2.63,-.17),(.06,-.17)], [SLATE,STEEL,ALLOY,BLACK,CARBON,STEEL,BLACK],96)
        disc(s,0,0,-.093,2.77,CARBON,54)
        ring(s,0,0,-.088,2.44,.084,LAMP,56)
        ring(s,0,0,-.086,2.25,.211,ALLOY,56)
        badge(s,0,0,-.076,2.43,CLOUD)
        letters(s,"HELION",0,-1.62,-.069,.26,CLOUD)
        for tier,(r1,r2,count) in enumerate([(2.81,5.25,18),(5.27,8.35,24),(8.37,11.685,36),(11.72,13.69,48)]):
            for i in range(count):
                ang = (i+tier*.365)*tau/count
                a = pi/count-.0021
                pts = [(r*cos(ang+t),r*sin(ang+t)) for r,t in
                       [(r1,-a),(r2,-a),(r2,0),(r2,a),(r1,a),(r1,0)]]
                plate(s,pts,0.,.04,DECK if i%7 else ALLOY,.0095,BLACK,
                      gain=rng.uniform(.77,.97))
                u=Vector((cos(ang),0,-sin(ang)))
                q=plane(s(0,0),u,Y.cross(u),Y)
                for side in (-1,1):
                    stripe(q,(r1+.13,side*(r1*a-.112)),(r2-.13,side*(r2*a-.112)),.003,.009,SLATE)
                if i%2==0:
                    for side in (-1,1):
                        disc(q,r1+.105,side*(r1*a-.14),.006,.032,CARBON,6)
                        disc(q,r1+.105,side*(r1*a-.14),.008,.014,STEEL,5)
                for k in range(4):
                    length=rng.uniform(.02,.48)
                    px,py=rng.uniform(r1+.31,r2-.61),rng.uniform(-.45,.45)
                    stripe(q,(px,py),(px+length,py+rng.uniform(-.08,.08)),.0038,rng.uniform(.003,.011),STEEL,.48)
                if tier==2 and i%3==0:
                    box(q,10.26,0,.013,1.8,.52,.021,CARBON,.07,.009)
                    for k in range(8):
                        box(q,9.552+k*.2,0,.028,.082,.39,.017,ALLOY,.012)
                if tier==3 and i%3==0:
                    stripe(q,(12.54,-.58),(12.54,.58),.009,.12,AMBER)
                    for side in (-1,1):
                        stripe(q,(12.31,side*.35),(12.02,0),.012,.09,WHITE)
        for r,w,m,h in [(3.14,.033,STEEL,.011),(5.77,.035,CLOUD,.008),(8.13,.052,SLATE,.014),
                        (11.443,.055,AMBER,.013),(13.42,.09,STEEL,.009)]:
            ring(s,0,0,h,r,w,m,122)
        inset_ring(s,7.83,.045,AMBER,.012,32,.74)
        inset_ring(s,13.06,.131,NEON,.014,32,.39)
        inset_ring(s,12.95,.016,WHITE,.009,32,.37)
        for sign in (-1,1):
            letters(s,"14",sign*6.66,0,.012,1.11,WHITE,.62,.135)
            for z in (-1,1):
                for i in range(5):
                    stripe(s,(sign*.4,z*(6.2+i*.96)),(sign*.4,z*(6.64+i*.96)),.017,.063,WHITE)
                box(s,sign*4.32,z*3.47,.012,2.67,1.56,.023,RUBBER,.146,.008,STEEL)
                tread(s,12,sign*4.32,z*3.47+.625,.023,.174,SLATE)


def foundation():
    with section("Foundation"):
        s=plane((0,floor,0),X,-Z,Y)
        box(s,0,0,-.58,58.,78.,.38,CARBON,.1,base=True)
        for sign in (-1,1):
            box(s,sign*20.8,0,-.035,12.87,67.,.61,DECK,.27,.12,ALLOY)
            box(s,0,sign*24.16,-.035,28.8,19.65,.61,DECK,.18,.061,ALLOY)
            for offset in range(8):
                box(s,sign*(15.02+offset*1.52),0,-.005,1.492,66.,.065,DECK,.05,.021,ALLOY)
            for x in [9.,11.1,14.95,15.58,18.42,20.2]:
                segments = 17 if x>14. else 7
                for z in (-1,1):
                    length = segments*1.88
                    y = z*(32.-length*.5)
                    box(s,x*sign,y,.028,.166,length,.059,SLATE,.023,.021)
                    box(s,x*sign,y,.045,.086,length-.22,.028,STEEL)
                    for k in range(0,segments,2):
                        stripe(s,(x*sign,z*(31.4-k*1.88)),(x*sign,z*(30.46-k*1.88)),.048,.063,
                               NEON if x>14. else LAMP)
            for z in (-1,1):
                for i in range(9):
                    stripe(s,(sign*9.39,z*(15.28+i*1.94)),(sign*9.39,z*(16.07+i*1.94)),.024,.121,AMBER)
                for j in range(4):
                    y=z*(15.1+j*4.5)
                    if sign<0: box(s,0,y,.002,16.9,1.83,.059,DECK,.14,.026)
                    stripe(s,(1.07*sign,y-.23),(1.07*sign,y+.56),.009,.055,WHITE)
        ring(s,0,0,-.021,14.18,.377,WARM,128)
        ring(s,0,0,.008,14.11,.16,CARBON,124)
        inset_ring(s,14.12,.071,LAMP,.009,72,.72)
        for x in (-1.,1.):
            for z in (-1.,1.):
                q=plane((0,floor,0),X*x,Z*z,Y)
                fill(q,[(2.8,14.3),(14.3,14.3),(14.3,2.8),(13.1,6.1),(10.1,10.3),(5.9,13.2)],.008,SLATE)
                for i in range(3):
                    stripe(q,(7.6+i*.34,14.2),(14.2,7.6+i*.34),.013,.064,AMBER)
        for z in (-18.26,-23.32,18.26):
            box(s,0,z,.011,4.7,.802,.035,CARBON,.13)
            letters(s,"KEEP CLEAR",0,z,.023,.386,AMBER)


def soffit(s, x, y, d, w, h, shade):
    # Recessed reflector, louvers, light blades and two captive brackets.
    box(s,x,y,d,w,h,.29,CARBON,.12,.038,ALLOY,base=True)
    box(s,x,y,d+.066,w-.12,h-.09,.09,STEEL,.065,.028)
    for k in (-1,1):
        box(s,x,y+k*h*.21,d+.105,w-.36,h*.33,.079,shade,.056,.018,WHITE)
        box(s,x+k*(w*.5-.19),y,d+.132,.06,h-.06,.064,SLATE,.012)


def pressure_gate():
    s=plane((0,0,-28.3))
    with section("Gate14"):
        for sign in (-1,1):
            box(s,sign*22.48,5.25,.04,10.43,17.4,1.52,CARBON,.4,.16,SLATE,True)
            box(s,sign*17.64,4.4,.74,.91,15.23,1.66,ALLOY,.12,.09,STEEL,True)
            for x,m in [(17.22,BLACK),(17.36,ICE),(17.85,STEEL),(18.,AMBER)]:
                box(s,sign*x,3.8,.85,.11,13.43,.2,m,.03,.021)
            for j in range(7):
                box(s,sign*19.,-2.41+2.35*j,.63,1.62,2.24,1.07,SLATE,.24,.065,STEEL)
                if j%2:
                    box(s,sign*19.,-2.41+2.35*j,.66,.67,1.1,.14,ALLOY,.06)
                    for i in range(6):
                        stripe(s,(sign*18.77,-2.83+2.35*j+i*.16),(sign*19.23,-2.83+2.35*j+i*.16),.68,.083,BLACK)
            for z in [0.,1.22]:
                for j in range(3):
                    a,b,c=(17.15-j*.25,8.35-j*.25,11.35-j*.25)
                    p,q=Vector((sign*a,b,z)),Vector((sign*(a-4.1),c,z))
                    rod(s(*p),s(*q),.21,ALLOY if j else STEEL,8)
            box(s,sign*19.4,9.,1.32,3.14,3.62,.73,BLUE,.31,.16,ALLOY,True)
            strip_frame(s,rect(sign*19.4,9.,2.83,3.34,.235),1.324,.035,AMBER)
            letters(s,"14",sign*19.4,9.12,1.33,1.62,WHITE,.49,.136)
            tread(s,9,sign*19.4,7.86,1.331,.232,AMBER)
            # Aprons covering the triangular shoulders of the open door.
            pts=[(sign*x,y) for x,y in [(17.53,7.6),(17.53,14.4),(8.4,14.4),(8.4,11.8),(12.48,11.8)]]
            plate(s,pts,-.06,.39,ALLOY,.052,CARBON,True)
            x=sign*16.63
            for k in range(4):
                z=-.21-.48*k
                rod((x-.19*sign,-3.3,-29.+z),(x-.19*sign,7.784,-29.+z),.135,SLATE,8)
        box(s,0,14.09,.34,47.6,5.76,1.86,CARBON,.32,.11,ALLOY,True)
        box(s,0,12.35,.67,30.,1.99,.91,ALLOY,.19,.09,STEEL,True)
        letters(s,"M E R I D I A N",0,12.57,.685,1.02,CLOUD,.66,.079)
        for k in (-1,1):
            soffit(s,11.76*k,12.2,1.04,5.48,.8,NEON)
            for i in range(6):
                x=k*(.74+1.79*i)
                box(s,x,11.066,.256,1.62,.43,1.3,STEEL,.065,.044,ALLOY,True)
                stripe(s,(x-.51,11.066),(x+.51,11.066),.272,.134,ICE if i!=4 else LAMP)
        # Second, more distant frame outside the pressure seals.
        q=plane((0,0,-35.24))
        for sign in (-1,1):
            box(q,sign*18.9,5.66,.08,4.05,18.18,3.,BLUE,.47,.23,ALLOY,True)
            box(q,sign*17.83,4.4,.17,.19,15.17,.23,LAMP,.042)
        box(q,0,12.34,-.03,39.18,2.84,2.95,SLATE,.21,.115,ALLOY,True)
        for i in range(17):
            box(q,(i-8)*1.84,11.57,.046,1.66,.18,.12,AMBER,.045,.02)


def catwalk(s, y, start, end):
    box(s,(start+end)*.5,y,3.93,end-start,.34,2.81,SLATE,.04,.05,STEEL,True)
    box(s,(start+end)*.5,y-.23,3.82,end-start,.16,1.27,CARBON,base=True)
    divs=round((end-start)/2.45)
    step=(end-start)/divs
    for side in (.17,.89,1.26):
        rod(s(start,y+side,3.87),s(end,y+side,3.87),.036 if side<1. else .049,
            STEEL if side<1. else AMBER,7)
    for j in range(divs+1):
        x=start+step*j
        rod(s(x,y+.13,3.87),s(x,y+1.26,3.87),.037,STEEL,7)
        if j==divs: continue
        rod(s(x,y-1.11,1.56),s(x,y-.23,3.85),.093,ALLOY,7)
        if j%3!=1:
            stripe(s,(x+.17,y),(x+step-.17,y),3.939,.059,ICE)
        else:
            tread(s,10,x+step*.5,y,3.94,.18,AMBER)


def utility_wall(sign):
    # The wall's face points inward. Running services are in a raised
    # trench above the maintenance gallery, clear of the door raceways.
    s=plane((sign*24.,0,0),Z*sign,Y,-X*sign)
    for j in range(8):
        x=(j-3.5)*7.2
        box(s,x,5.61,.0,7.22,18.04,.93,CARBON,.03,base=True)
        for i in range(3):
            y=1.19+i*4.64
            box(s,x,y,.23,6.99,4.53,.39,BLUE if (i+j)%3 else SLATE,.43,.09,ALLOY)
            strip_frame(s,rect(x,y,6.78,4.36,.33),.24,.037,ALLOY)
        box(s,x,5.86,.52,6.34,2.75,.41,ALLOY,.32,.086,STEEL)
        box(s,x,5.94,.59,6.06,2.32,.19,BLACK,.211)
        for i in range(5):
            pane=x-2.36+i*1.18
            box(s,pane,5.96,.622,1.09,2.12,.09,LENS,.076,.02)
            stripe(s,(pane-.46,6.67),(pane+.46,6.67),.637,.044,NEON if (i+j)%4 else LAMP)
            for r in range(4):
                yy=5.1+rng.random()*.6
                xx=pane-.43+rng.random()*.66
                stripe(s,(xx,yy),(xx+.17,yy),.639,.014,ICE if r%2 else WARM)
        soffit(s,x,3.22,.55,4.44,.74,PANEL)
        # Heavy web carrying an independent arch at each bay seam.
        a=x+3.26
        box(s,a,4.93,1.38,.812,16.58,1.59,STEEL,.205,.061,ALLOY,True)
        box(s,a,5.,1.52,.47,15.68,.26,ALLOY,.092,.032)
        box(s,a,6.34,1.59,.195,9.1,.16,AMBER,.067)
        for y in (-2.03,1.78,7.89,11.98):
            box(s,a,y,1.94,.99,.46,.95,CARBON,.067,.042,STEEL,True)
            for dir_x in (-1,1):
                fastener(s,a+dir_x*.32,y,1.953,.097)
        for h in range(3):
            x0=x+(h-1)*1.61
            box(s,x0,-.972,.82,1.48,3.41,1.13,SLATE,.185,.092,STEEL)
            box(s,x0,-.44,.863,1.17,1.98,.14,ALLOY,.09)
            for l in range(5):
                stripe(s,(x0-.45,.22-l*.153),(x0+.45,.22-l*.153),.88,.096,BLACK)
            stripe(s,(x0-.18,-1.064),(x0+.18,-1.064),.887,.052,ICE)
        for tube in range(4):
            h=8.04+tube*.48
            rod(s(x-3.61,h,2.461),s(x+3.61,h,2.461),.203 if tube==2 else .144,
                [WARM,ALLOY,STEEL,AMBER][tube],10)
            for k in (-1,1):
                rod(s(x+k*2.71-.068,h,2.461),s(x+k*2.71+.068,h,2.461),.237,CARBON,8)
        box(s,x,11.,.998,5.68,1.23,.661,ALLOY,.16,.035,STEEL,True)
        letters(s,"H-"+str(10+j),x,11.,1.008,.678,WHITE)
        # Angled corner between side wall and roof.
        f=plane(s(x,13.35,3.34),Z*sign,(-X*sign+Y).normalized(),(-X*sign-Y).normalized())
        box(f,0,0,.0,7.12,6.17,.652,SLATE,.19,.127,CARBON,True)
        soffit(f,0,0,.48,5.55,1.37,PANEL if j%2 else NEON)
        for k in (-1,1):
            rod(f(-3.64,k*1.61,.39),f(3.64,k*1.61,.39),.104,STEEL,10)
    catwalk(s,3.95,-28.,27.)


def canopy():
    with section("MaintenanceDeck"):
        for side in (-1,1):
            utility_wall(side)
        lid=plane((0,15.46,0),X,Z,-Y)
        box(lid,0,0,-.7,40.5,65.,1.45,CARBON,.27,.15,ALLOY,True)
        for k in range(8):
            z=(k-3.5)*7.2
            box(lid,0,z,-.11,36.1,7.11,.66,BLUE,.31,.16,SLATE,True)
            box(lid,0,z+3.26,.72,36.8,.84,1.08,ALLOY,.1,.047,STEEL,True)
            for x in [-12.5,-4.8,4.8,12.5]:
                soffit(lid,x,z,.21,6.32,1.24,NEON if k%4 else PANEL)
                for sign in (-1,1):
                    box(lid,x,z+sign*1.52,.07,6.5,.25,.3,SLATE,.06,base=True)
        for sign in (-1,1):
            box(lid,sign*8.59,0,1.08,.88,57.3,1.28,CARBON,.08,base=True)
            box(lid,sign*8.59,0,1.27,1.23,57.41,.2,AMBER,.06,.058,STEEL,True)
            for j in range(3):
                rod((sign*(9.6+j*.27),14.88,-27.),(sign*(9.6+j*.27),14.88,27.),.108,
                    WARM if j==2 else STEEL,9)
        for z in (-17.9,12.3):
            box(lid,0,z,2.25,18.96,1.16,.975,STEEL,.165,.075,ALLOY,True)
            box(lid,0,z,2.41,16.75,.71,.24,BLUE,.065,.037,CARBON,True)
        # Repeated secondary structures beyond the pressure threshold
        # catch light from outside, framing the planet.
        for sign in (-1,1):
            z=-40.
            f=plane((sign*16.,4.2,z))
            box(f,0,0,0.,1.41,17.,3.82,STEEL,.42,.18,SLATE,True)
            for i in range(-4,5):
                box(f,-sign*.43,i*1.81,.16,.271,1.44,.36,ALLOY,.03,.021)
                stripe(f,(-sign*.43,i*1.81-.52),(-sign*.43,i*1.81+.52),.168,.086,LAMP)
            for k in range(4):
                rod(f(.713,7.1-k*.68,-3.15),f(5.5,10.8-k*.68,2.14),.21,STEEL,7)


def elbow(point, axis, radius=1.):
    p=Vector(point)
    rod(p-axis*.49,p+axis*.49,radius,SLATE,16)
    for k in (-1.,1.):
        s=radial_frame(p+axis*.485*k,axis*k)
        lathe(s,[(radius*.94,0),(radius*.94,.08),(radius*.87,.15),(radius*.75,.15),
                 (radius*.745,.075),(radius*.495,.075),(radius*.495,.126)],
              [CARBON,ALLOY,STEEL,ALLOY,CARBON,SLATE],18)
        disc(s,0,0,.127,radius*.495,AMBER,19)
        disc(s,0,0,.132,radius*.24,BLACK,17)
        ring(s,0,0,.135,radius*.199,.032,LAMP,19)
        for i in range(6):
            a=i*tau/6
            disc(s,radius*.815*cos(a),radius*.815*sin(a),.154,.047,CARBON,6)


def service_arm(sign):
    v=X*sign
    o=Vector((sign*15.46,floor,-10.51))
    seat=plane(o,X,-Z,Y)
    box(seat,0,0,.37,4.07,5.13,.387,ALLOY,.33,.09,CARBON,True)
    box(seat,0,0,.87,3.8,4.673,.57,BLUE,.32,.11,SLATE,True)
    lathe(seat,[(1.73,.79),(1.73,1.11),(1.52,1.25),(1.51,1.37),
                (1.12,1.37),(1.12,1.59)], [CARBON,STEEL,AMBER,ALLOY,STEEL],23,close=True)
    for k in (-1,1):
        for j in (-1,1):
            p=o+v*1.48*k+Z*1.80*j
            rod(p+Y*.53,p+Y*.96,.155,STEEL,7)
    a=o+Y*2.35
    b=a+Y*4.192+v*.85-Z*1.437
    c=b-v*4.8+Y*(1.9 if sign>0 else 1.15)-Z*1.23
    e=c-v*1.62-Z*.7-Y*.47
    # Telescopic joints with a second hydraulic ram and a flexible hose.
    for i,(p,q) in enumerate([(a,b),(b,c),(c,e)]):
        axis=(q-p).normalized()
        n=axis.cross(Z).normalized()
        mid=(q+p)*.5
        w=[.76,.55,.31][i]
        length=(p-q).length
        elbow(p,Z,w*1.19)
        for side in (-1,1):
            s=plane(mid,n,axis,Z*side)
            box(s,0,0,.4,w*1.6,length,.412,AMBER if i!=1 else PORCELAIN,.136,.045,STEEL,True)
            box(s,0,0,.463,w*1.27,length*.68,.117,SLATE,.088,.034,ALLOY)
            box(s,0,0,.496,w*.96,length*.51,.054,CARBON,.048,.02)
            stripe(s,(-w*.27,0),(w*.27,0),.501,.09,LAMP)
            if i<2:
                for j in range(6):
                    z=(j-2.5)*.11+.45
                    stripe(s,(-w*.38,z),(w*.38,z),.502,.044,STEEL)
                tread(s,4,0,-.58,.51,.133,AMBER)
        for k in (-1,1):
            f=p+n*w*.94+Z*.13*k
            g=q+n*w*.94+Z*.13*k
            rod(f,g,.068,WARM if k>0 else ALLOY,8)
            rod(f.lerp(g,.17),f.lerp(g,.62),.101,CARBON,8)
        f=p-n*w*1.16
        g=q-n*w*1.16
        rod(f,g,.115,STEEL,10)
        rod(f,f.lerp(g,.535),.166,BLUE,10)
        rod(f.lerp(g,.49),f.lerp(g,.56),.193,AMBER,10)
    elbow(e,Z,.382)
    tool=radial_frame(e,-v)
    lathe(tool,[(.46,0),(.46,.51),(.36,.61),(.36,.93),(.27,.96),(.27,.765)],
          [CARBON,AMBER,STEEL,NEON,ALLOY],16)
    disc(tool,0,0,.77,.27,LENS,17)
    for side in (-1,1):
        rod(e+Z*.29*side,e-v*.86+Z*.5*side,.074,STEEL,8)
        rod(e-v*.86+Z*.5*side,e-v*1.39+Z*.26*side,.055,AMBER,7)


def ground_equipment():
    with section("LiftingGear"):
        for sign in (-1.,1.):
            service_arm(sign)
            for j in range(6):
                base=Vector((sign*(16.8+.28*(j%3)),floor,-18.95+j*6.79))
                q=plane(base,X,-Z,Y)
                box(q,0,0,.148,.69,.65,.16,ALLOY,.1,.03)
                rod(base+Y*.14,base+Y*1.28,.101,AMBER,10)
                rod(base+Y*1.17,base+Y*1.34,.126,LAMP,10)
                rod(base+Y*1.335,base+Y*1.38,.132,STEEL,10)
        for sign in (-1.,1.):
            for i in range(16):
                p=Vector((sign*(17.17+rng.random()*1.32),floor+.038,-24.83+i*3.23))
                s=plane(p,X,-Z,Y)
                h=rng.uniform(.78,1.74)
                box(s,0,0,h,1.86,2.36,h,SLATE if i%4 else AMBER,.093,.083,ALLOY,True)
                box(s,0,0,h+.053,1.56,2.14,.11,CARBON,.109,.024)
                for offset in (-1,1):
                    a=plane(p,Z*offset,Y,X*offset)
                    for sign2 in (-1,1):
                        box(a,.91*sign2,h*.5,.996,.165,h*.93,.104,STEEL,.042,.024)
                    box(a,0,h*.53,.99,.97,.318,.106,BLUE,.053,.017)
                    letters(a,"HV-"+str(10+i),0,h*.53,1.,.165,WHITE)


def export():
    scene_vertices=[]
    scene_faces=[]
    for b in batches:
        start=len(scene_vertices)
        scene_vertices.extend(b.v)
        scene_faces.extend([tuple(start+i for i in q) for q in b.f])
        b.mesh()
    tree=BVHTree.FromPolygons(scene_vertices,scene_faces)
    # The pressure collar must leave a clear line out to the deep field.
    for i in range(-14,15):
        for j in range(1,10):
            assert tree.ray_cast((i,j*.78,-16.),(0,0,-1),48.)[0] is None, (i,j)
    # Animate the ship and its cradle separately from the service equipment.
    for k in range(48):
        angle=tau*k/48.
        hit=tree.ray_cast((cos(angle)*9.1,2.,sin(angle)*9.1),(0,-1,0),20.)
        assert hit[0] and abs(hit[0].y-floor)<.055, hit
    ambient_bake(tree)
    sc.name="Meridian berth 14"
    bpy.ops.export_scene.gltf(
        filepath=str(target),export_format="GLB",export_vertex_color="ACTIVE",
        export_texcoords=True,export_yup=True,export_normals=True,export_cameras=False,
        export_lights=False,export_animations=False,export_apply=True)
    raw=target.read_bytes()
    size=struct.unpack_from("<I",raw,12)[0]
    doc=json.loads(raw[20:20+size])
    groups=[pr for m in doc["meshes"] for pr in m["primitives"]]
    triangles=sum(doc["accessors"][p["indices"]]["count"]//3 for p in groups)
    assert len(doc["meshes"])==len(batches)
    assert all("COLOR_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in groups)
    print("Berth",len(raw),"bytes",triangles,"triangles",len(groups),"surfaces",hashlib.sha256(raw).hexdigest())
    # Independent glTF reimport and check with no retained source geometry.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(target))
    parts=[o for o in bpy.data.objects if o.type=="MESH"]
    assert {o.name for o in parts} == {b.name for b in batches}
    for obj in parts:
        assert not obj.data.validate(verbose=True),obj.name
    print("Round trip OK",len(parts),"parts",sum(len(o.data.polygons) for o in parts),"triangles")


if __name__=="__main__":
    turntable()
    foundation()
    pressure_gate()
    canopy()
    ground_equipment()
    export()
