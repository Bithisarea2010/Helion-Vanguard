"""Original capital vessels. Deck elevations follow their live gun sockets.

The stationary Bastion, forked carriers and four warship classes share the
same shipyard parts, scaled for each task. All charts are in ship coordinates.
"""
from battle_components import *


def battery(p, span, height, depth, code):
    """Broadside cassette with blast panels, coolant ribs and firing slits."""
    p.pad(0,0,span,height,depth,GUN,.131*height,.11*depth,EDGE,z=-.18*depth)
    a = -.19*span
    q = p.moved(a,0,.81*depth)
    q.pad(0,0,span*.551,height*.85,depth*.29,PLATE if code%3==0 else SKIN,
          .11*height,.072*depth,EDGE)
    q.pad(0,-height*.255,span*.488,height*.134,depth*.141,DARK,.032*height,z=depth*.285)
    if code%3:
        ink = MARK if code%2==0 else PAINT
        for i in range(3):
            q.mark(span*(-.201+.051*i),.069*height,.027*span,.346*height,ink,.303*depth)
    else:
        grille(q.moved(0,.098*height,.288*depth),.452*span,.243*height,7,DARK,GUN,LAMP)
    wing = p.moved(.283*span,0,.813*depth)
    vent(wing,.337*span,.724*height,5,deep=.197*depth)


def walk(p, span, width, n, glow=True):
    """Raised service channel, clamp blocks and transverse pipes."""
    p.pad(0,0,span,width,.101*width,DARK,width*.21,z=-width*.037)
    for k in SIDES:
        f = p.f
        f.rod(p.at(-.471*span,k*.249*width,.147*width),
              p.at(.471*span,k*.249*width,.147*width),width*.094,EDGE if k==1 else GUN)
    for i in range(n):
        x = (i-(n-1)*.5)*span/n
        p.pad(x,0,.165*span/n,.752*width,.273*width,GUN,c=.032*width)
        if glow and i%3==1:
            p.mark(x,0,.072*span/n,.31*width,LAMP,.279*width)


def superstructure(p,w,l,h,navy=False,cap=True):
    s = min(w,l)
    p.pad(0.,0.,w,l,h*.457,GUN,.19*s,.044*s,EDGE,z=-.071*h)
    p.pad(0.,-.017*l,.849*w,l*.888,h*.313,SKIN,.133*s,.04*s,PLATE,z=.326*h)
    for i in range(2):
        t = .346+.136*i
        p.pad(0.,-.017*l,.879*w,l*.897,.051*h,PLATE,.12*s,z=t*h)
    p.pad(0,0,.967*w,l*.96,.098*h,EDGE,.174*s,z=.608*h)
    p.pad(0,0,1.067*w,l,.172*h,DARK,.161*s,z=.677*h)
    p.pad(0,0,1.093*w,1.02*l,.135*h,SKIN,.147*s,.028*s,PLATE,z=.829*h)
    for k in SIDES:
        side = Plane(p.f,p.at(k*.534*w,0.,.768*h),k*p.v,p.n)
        grille(side,.593*l,.122*h,10,DARK,EDGE,LAMP,deep=.009*s)
        side = Plane(p.f,p.at(0.,k*.501*l,.768*h),-k*p.u,p.n)
        grille(side,.594*w,.117*h,8,DARK,EDGE,LAMP,deep=.009*s)
    if cap:
        p.pad(0,-.013*l,w*.57,l*.55,.061*h,PAINT,.08*s,z=.945*h)
        q = p.moved(0,0,1.002*h)
        crest(q,.429*s,navy,.009*h)


def tower(f,x,z,base,roof,w,l,navy=False,perch=True):
    """Stacked command section with an overhanging two-level bridge."""
    p = f.top((x,base,z))
    h = roof-base
    p.pad(0,0,1.209*w,l*1.41,.349*h,SKIN,.31*w,.095*w,GUN,z=-.08*h)
    p.pad(0,0,.642*w,.861*l,.518*h,GUN,.115*w,.037*w,EDGE,z=.168*h)
    for i in range(3):
        q = p.moved(0,-.061*l,h*(.346+i*.101))
        q.pad(0,0,.943*w,.867*l,.064*h,PLATE,.163*w,.028*w,GUN)
        q.pad(0,.046*l,.823*w,.819*l,.043*h,DARK,.168*w,z=.055*h)
    superstructure(p.moved(0,0,.554*h),w,l,.447*h,navy,not perch)
    if perch:
        p.turn([(.274*w,.941*h),(.262*w,.994*h),(.223*w,h)],[GUN,EDGE],n=16)
    for k in SIDES:
        aerial(p.moved(k*.503*w,-.447*l,.212*h),h*(.58 if k<0 else .692),.06*w)
        p.pad(.484*w*k,-.234*l,.126*w,.373*l,.44*h,PAINT,.049*w,z=.232*h)


def splinter(f,k,x,y,z,tip,fore,aft,sweep,depth,ink,sign=1):
    """Tapered cantilevered fin with a ribbed core and perimeter paint."""
    p = f.top((k*x,y,z),sign)
    u = tip-k*x
    v = -sign
    shape = [(0.,v*fore),(u*.61,v*(fore*.61+sweep*.62)),
             (u,v*sweep),(u*.976,v*(sweep+aft*.255)),(u*.42,v*(sweep+aft*.749)),(0.,v*aft)]
    p.poly(shape,depth,GUN,depth*.15,EDGE,z=-.64*depth)
    center = sum((Vector(v) for v in shape),Vector((0.,0.)))/len(shape)
    def ring(t):
        return [tuple(Vector(a).lerp(center,t)) for a in shape]
    p.poly(ring(.095),.516*depth,SKIN,.112*depth,PLATE,z=.28*depth)
    for j in (0,1,2,3):
        q = [ring(.121)[j],ring(.121)[j+1],ring(.364)[j+1],ring(.364)[j]]
        p.poly(q,.103*depth,ink if j<2 else PLATE,depth*.032,z=.794*depth)
    p.stroke(ring(.259)[1],ring(.259)[2],depth*.165,MARK,.906*depth)
    p.stroke(ring(.29)[1],ring(.29)[2],depth*.052,MARK,.907*depth)
    for j in range(4):
        t = .31+j*.09
        a = Vector(ring(.52)[0]).lerp(Vector(ring(.52)[2]),t)
        b = Vector(ring(.52)[5]).lerp(Vector(ring(.52)[3]),t)
        p.stroke(a,b,.136*depth,GUN,.816*depth)
    p.mark(k*abs(u)*.913,v*(sweep+.12*aft),depth*.182,depth*.456,LAMP,.914*depth)


def blade(f,k,x,y,z,tip,root,apex,sweep,thick,c,sign=1):
    """Armoured dorsal and ventral thermal sails."""
    p = f.side((k*x,y,z),k)
    h = (tip-y)
    u = -k
    shape = [(-u*root*.52,0),(-u*root*.19,h*.674),(u*sweep,h),
             (u*(sweep+apex),h*.931),(u*root*.572,h*.297),(u*.529*root,0.)]
    p.poly(shape,thick,GUN,thick*.237,EDGE,z=-.47*thick)
    for t in SIDES:
        q = Plane(f,p.at(z=thick*(.491*t+.03)),p.u*t,p.v)
        layer = [(t*a*.856,.854*b+.066*h) for a,b in shape]
        q.poly(layer,.083*thick,c,.03*thick,PLATE)
        q.stroke(layer[1],layer[2],.103*thick,MARK,.091*thick)
        a,b = Vector(layer[0]),Vector(layer[1])
        d,e = Vector(layer[5]),Vector(layer[4])
        for i in range(4):
            q.stroke(a.lerp(b,.078*i+.216),d.lerp(e,.078*i+.35),.112*thick,GUN,.094*thick)


def socket(f,point,unit,tree):
    """A load-bearing seat. Its cap ends at the original turret's pivot."""
    direction = 1 if point.y>0 else -1
    r = min(3.2,max(1.33,unit*.97),f.hi.x-point.x,point.x-f.lo.x,
            f.hi.z-point.z,point.z-f.lo.z)*.986
    p = f.top(point,direction)
    # Run a continuous support down to the permanent hull, even if a removable
    # station such as Sovereign's launcher sits immediately behind the gun.
    depth = tree.ray_cast(point+p.n*.056,-p.n,9.*r)[3]
    if depth is None:
        raise ValueError(f"No structural backing for {point}")
    length = max(1.62*r,depth+.167*r)
    p.turn([(r*.88,-length),(.91*r,-.63*r),(r,-.56*r),
            (.975*r,-.22*r),(.82*r,-.123*r),(.79*r,-.003)],
           [GUN,SKIN,SKIN,EDGE,GUN],n=16)
    p.ring(.71*r,.063*r,MARK,-.001,n=16)


def bay_spine(f,stations,unit,seed):
    """Built-up double skin. Ducts and service bays sit below the outer armour."""
    sections = hull(f,stations,GUN,.319)
    accents = [(i,j) for i in (1,len(stations)-3) for j in (1,3,5,7)]
    panels(f,sections,unit,seed,accents)
    for k in SIDES:
        for i,(a,b) in enumerate(zip(stations,stations[1:])):
            za,wa,ba,ta = a
            zb,wb,bb,tb = b
            room = min(ta-ba,tb-bb)
            if zb-za<unit*2.7 or room<unit*2.5:continue
            u = Vector((wa-wb,0.,(za-zb)*k)).normalized()
            p = f.plane((k*(wa+wb)*.5,(ba+ta+bb+tb)*.25,(za+zb)*.5),u,Y)
            length = sqrt((zb-za)**2+(wb-wa)**2)
            height = min(room*.315,unit*2.18)
            if i%3==0:
                walk(p,length*.831,height,5)
            else:
                battery(p,length*.891,height,.36*unit,i)
    return sections


def exhaust_harness(f,engines,unit):
    """Aft transmission from the spine to each detachable motor bell."""
    for x,y,z,r,length in engines:
        p = f.front((x,y,z),1)
        p.turn([(.71*r,-length),(.96*r,-length*.826),(1.095*r,-length*.316),
                (1.041*r,-.026*length),(.886*r,.0)], [GUN,SKIN,PAINT,EDGE],n=16)
        p.ring(.897*r,.061*r,GUN,.004*unit,16)
        for i in range(4):
            q = p.moved(angle=tau*(i+.5)/4)
            q.pad(.909*r,0,.347*r,.446*r,.466*length,GUN,.087*r,.058*r,EDGE,z=-.595*length)
            q.pad(.984*r,0,.237*r,.117*r,.353*length,PLATE,z=-.545*length)


def deck_panels(p,width,length,unit,n,number):
    """Services spine with modular maintenance access and clear identification."""
    p.pad(0,0,width,length,unit*.427,GUN,.114*width,.096*unit,EDGE,z=-.226*unit)
    for i in range(n):
        stride = length/n
        q = p.moved(0,(i-(n-1)*.5)*stride,.198*unit)
        q.pad(0,0,.936*width,.921*stride,.18*unit,PLATE if i%3==1 else SKIN,
              .21*unit,.049*unit,EDGE)
        if i==n-2:
            stencil(q,number,min(.331*width,.641*stride),DARK,z=.19*unit)
        elif i%3==0:
            vent(q.moved(z=.18*unit),width*.71,stride*.623,6,deep=.126*unit)
        else:
            q.mark(0,0,.39*width,stride*.793,PAINT,.189*unit)
            q.mark(.256*width,0,.041*width,stride*.793,MARK,.192*unit)
            for k in SIDES:
                q.mark(k*.358*width,.203*stride,.11*width,.184*stride,DARK,.19*unit)
                q.mark(k*.358*width,.203*stride,.043*width,.056*stride,LAMP,.191*unit)


def bow_fork(f,k,x,tip,root,y,rise,w,paint=PAINT):
    """Chisel-ended reinforced prow and underside rail cannon."""
    length = root-tip
    rows = [(tip,w*.21,y-rise*.18,y+.231*rise),
            (tip+.172*length,w*.451,y-rise*.425,y+.418*rise),
            (tip+.68*length,w*.61,y-rise*.55,y+.531*rise),
            (root,w*.53,y-rise*.54,y+.435*rise)]
    start = len(f.vertices)
    chart = hull(f,rows,GUN,.275)
    for j,row in enumerate(chart):
        for i in range(len(row)): row[i].x += x*k
    # The central keel was drawn at X=0, move the indexed vertices as well.
    for p in f.vertices[start:]: p.x += x*k
    panels(f,chart,w*.24,19,[(1,4),(1,3 if k>0 else 5)])
    q = f.front((k*x,y,tip-.003))
    q.pad(0,0,w*.294,rise*.23,.013*rise,DARK,.039*rise)
    q.mark(0,0,w*.153,rise*.072,LAMP,.014*rise)
    walk(f.side((k*(x+w*.542),y,tip+length*.71),k),length*.412,rise*.475,6)


def kraken(f):
    rows = [(-30.,1.271,-.85,1.01),(-23.6,3.349,-1.475,1.633),(-17.,4.18,-1.972,2.443),
            (-9.6,4.657,-2.131,2.23),(-3.1,4.951,-2.14,2.57),(5.4,4.971,-2.237,2.79),
            (12.51,4.333,-2.273,2.517),(19.78,4.115,-1.733,1.912),(23.81,3.47,-1.432,1.318)]
    bay_spine(f,rows,.839,11)
    for k in SIDES:
        bow_fork(f,k,1.953,f.lo.z+.005,-15.28,-.368,2.49,1.831)
        splinter(f,k,3.,.12,-6.,f.hi.x if k>0 else f.lo.x,-6.,13.,3.72,1.55,PAINT)
        blade(f,k,3.252,-1.483,4.783,f.lo.y if k<0 else -6.31,13.4,2.21,2.28,.78,PAINT)
        blade(f,k,3.043,1.333,15.731,4.73,9.12,1.412,2.496,.654,SKIN)
        q = f.top((k*3.431,1.953,-7.2))
        q.pad(0,0,1.824,11.44,.617,SKIN,.522,.112,EDGE,z=-.134)
        vent(q.moved(0,1.13,.495),1.139,4.62,9)
        bars(q.moved(0,-2.695),1.043,.531,4,MARK,z=.496)
        f.rod((k*3.39,-1.3,-1.2),(k*3.902,-1.091,16.3),.181,EDGE)
        f.rod((k*3.49,-1.6,-1.2),(k*3.932,-1.451,16.3),.128,GUN)
    deck_panels(f.top((0.,2.283,-9.6)),3.82,10.43,1.,4,"33")
    superstructure(f.top((0.,2.419,8.77)),4.36,6.28,2.27)
    aerial(f.top((1.17,4.303,10.476)),f.hi.y-4.303,.196)
    deck_panels(f.top((0.,-2.096,1.31),-1),3.49,12.37,.86,5,"03")
    exhaust_harness(f,[(k*2.6,0.,f.hi.z,1.701,5.51) for k in SIDES],.83)


def talon(f):
    rows = [(-44.79,.537,-.75,.588),(-36.27,1.617,-1.24,1.54),(-25.,3.82,-2.61,2.77),
            (-18.,5.72,-3.161,3.124),(-11.,6.371,-3.71,3.557),(4.1,6.491,-3.13,3.602),
            (12.66,5.193,-3.226,3.011),(19.,5.475,-2.44,2.978),(29.,5.561,-2.678,2.632),
            (34.71,4.881,-2.174,2.188)]
    bay_spine(f,rows,1.21,43)
    p = f.top((0.,3.581,-5.736))
    deck_panels(p,6.372,19.642,1.41,6,"57")
    superstructure(f.top((0.,3.236,7.636)),5.71,8.314,2.273,True)
    aerial(f.top((-1.587,4.765,9.382)),f.hi.y-4.765,.267)
    for k in SIDES:
        edge = f.hi.x if k>0 else f.lo.x
        splinter(f,k,3.83,.77,1.94,edge,-15.,19.,2.2,1.691,PAINT)
        splinter(f,k,3.71,-.222,24.8,k*9.579,-7.41,5.81,.661,1.168,PLATE)
        blade(f,k,4.168,1.849,23.1,6.278,9.17,1.383,1.1,.658,PAINT)
        f.rod((k*1.637,-.53,-27.),(k*1.253,-.212,-41.67),.251,GUN)
        gun(f.front((k*1.29,-.211,-42.01)),.235,6.75)
        battery(f.top((3.8*k,3.071,-1.8)).moved(angle=tau*.25),12.1,1.433,.791,3)
        f.rod((k*4.716,1.388,30.751),(k*4.97,1.72,44.96),.285,EDGE,8)
        f.rod((k*4.97,1.72,44.96),(k*4.97,1.72,f.hi.z),.149,LAMP)
    deck_panels(f.top((9.652,2.1,2.281)),3.083,10.213,.868,4,"57")
    radiator(f.top((12.037,2.116,2.316)),.593,6.927,1.076,12)
    deck_panels(f.top((0.,-3.714,-8.12),-1),3.141,6.761,.96,2,"57")
    f.box((0.,-4.116,11.44),1.83,1.95,12.41,GUN,.45,.182,EDGE)
    exhaust_harness(f,[(k*3.,0.,34.322,2.01,6.98) for k in SIDES],.945)


def warden(f):
    rows = [(-68.1,1.973,-1.813,1.013),(-58.5,4.939,-3.289,3.213),
            (-48.,8.77,-4.88,5.471),(-37.,9.855,-5.141,5.836),(-20.,11.25,-5.578,5.831),
            (-10.,12.51,-6.211,6.378),(5.61,12.391,-6.318,6.361),
            (21.71,10.283,-5.109,5.902),(39.,9.551,-4.377,5.817),
            (54.,8.849,-4.141,4.119),(59.17,7.771,-3.776,3.489)]
    bay_spine(f,rows,1.606,39)
    tower(f,0.,18.,5.602,16.086,9.22,15.383)
    for k in SIDES:
        bow_fork(f,k,3.991,f.lo.z+.041,-41.732,-.512,5.412,4.119)
        tip = f.hi.x if k>0 else f.lo.x
        splinter(f,k,6.43,.04,-9.,tip,-16.692,25.511,5.212,4.103,PAINT)
        splinter(f,k,6.78,1.612,33.781,k*19.117,-13.213,13.964,3.751,1.791,SKIN)
        # Thin articulated missile galleries rise above the armoured shoulder.
        q = f.top((k*8.351,5.702,-27.172))
        q.pad(0,0,3.216,21.7,1.534,PAINT,.832,.278,GUN,z=-.938)
        for i in range(6):
            shelf = q.moved(0,(i-2.5)*3.147,.573)
            shelf.pad(0,0,2.266,2.79,.28,DARK,.229)
            shelf.pad(k*.37,0,1.36,2.49,.42,PLATE,.21,.115,EDGE,z=.214)
            shelf.mark(-k*.631,0,.412,.666,LAMP,.31)
        f.box((k*8.796,.19,57.11),3.781,5.382,22.94,SKIN,1.283,.38,EDGE)
        blade(f,k,9.14,1.16,46.6,14.883,18.42,3.117,3.861,1.631,PAINT)
        blade(f,k,8.124,-1.941,24.36,-9.613,17.114,4.3,1.51,1.631,PLATE)
        f.rod((k*9.47,1.218,58.556),(k*9.271,.54,78.533),.544,GUN)
        f.rod((k*9.271,.54,77.481),(k*9.24,.477,f.hi.z),.276,LAMP,tip=.137)
        battery(f.side((k*10.611,.573,58.291),k),15.741,4.122,1.14,k+2)
        q = f.side((k*12.32,.288,-6.427),k)
        hangar_gate(q,9.171,3.898)
    deck_panels(f.top((0.,5.886,-11.86)),6.82,12.841,1.6,3,"08")
    deck_panels(f.top((0.,-5.01,14.42),-1),9.33,30.719,1.91,7,"41")
    aerial(f.top((-4.33,12.43,21.713)),8.622,.417)
    exhaust_harness(f,[(k*5.,0.,59.376,3.663,12.87) for k in SIDES],1.22)


def broadside(f,k,x,y,z,length,h,w,ink):
    """Interlocking side blisters raised over a coolant trench."""
    p = f.side((k*x,y,z),k)
    p.pad(0,0,length,h,w*.471,GUN,h*.286,w*.076,EDGE,z=-.113*w)
    walk(p.moved(0,-h*.235,w*.361),length*.841,h*.247,13)
    for i in range(7):
        u = (i-3)*length*.133
        t = p.moved(u,h*.081,w*.344)
        t.pad(0,0,length*.119,h*.511,w*.489,SKIN if i%3 else ink,h*.105,w*.051,EDGE)
        if i%3:
            grille(t.moved(z=w*.51),length*.086,h*.116,7,DARK,GUN,LAMP)
        else:
            vent(t.moved(z=w*.51),length*.075,h*.333,4)
        t.pad(0,h*.314,length*.077,h*.118,w*.563,GUN,z=-w*.062)


def sovereign(f):
    rows = [(-143.,3.995,-3.661,2.829),(-119.91,10.767,-7.483,6.917),
            (-97.,15.728,-8.552,9.23),(-72.,19.162,-10.141,11.322),
            (-48.,22.418,-10.541,11.153),(-24.,23.562,-10.679,10.897),
            (-2.,24.375,-11.137,11.148),(22.58,23.896,-10.65,10.711),
            (58.,21.317,-10.118,10.297),(82.,19.628,-9.857,10.43),
            (117.,18.97,-9.75,9.913),(127.93,15.74,-8.817,8.51)]
    bay_spine(f,rows,2.481,7731)
    for k in SIDES:
        # Split chisel prow with recessed hot channels between each tine.
        bow_fork(f,k,8.991,f.lo.z+.08,-75.87,-1.14,14.139,10.781)
        edge = f.lo.x if k<0 else f.hi.x
        splinter(f,k,16.093,-1.02,-4.487,edge,-73.14,42.376,-22.3,8.191,PAINT)
        splinter(f,k,11.983,.48,83.17,k*35.146,-30.83,33.612,1.649,5.261,GUN)
        blade(f,k,19.131,2.193,62.749,35.783 if k<0 else 29.138,48.351,9.421,4.172,4.598,PAINT)
        blade(f,k,15.78,-8.628,23.372,f.lo.y if k<0 else -35.197,57.78,10.81,10.113,3.537,SKIN)
        f.box((k*21.84,.93,100.453),9.24,11.538,59.217,GUN,2.371,1.252,EDGE)
        broadside(f,k,18.1,2.781,-56.27,39.217,10.877,7.372,PAINT)
        broadside(f,k,23.81,3.229,3.781,64.14,14.331,6.137,PAINT)
        broadside(f,k,24.127,.891,94.161,53.113,10.797,5.283,PLATE)
        # Four articulated auxiliary rails around the buried spinal battery.
        f.rod((k*11.351,-6.417,-56.281),(k*10.77,-7.884,-114.4),1.372,GUN)
        gun(f.front((k*10.772,-7.88,-125.411)),1.047,33.73)
        f.box((k*21.67,-3.848,122.25),6.789,8.217,46.763,SKIN,1.844,.621,EDGE)
        f.rod((k*21.988,-4.13,139.26),(k*21.968,-4.13,f.hi.z),1.117,EDGE,tip=.712)
        p = f.top((k*11.813,10.612,72.631))
        vent(p,6.741,25.477,10,deep=.873)
        p = f.top((k*8.646,10.977,-69.98))
        walk(p.moved(angle=tau*.25),31.143,4.687,8)
        f.rod((k*11.352,22.341,53.847),(k*11.352,37.83,53.847),.719,GUN)
        f.rod((k*6.771,25.286,49.12),(k*11.352,22.341,53.847),.913,GUN)
        aerial(f.top((k*11.352,37.1,53.847)),2.154,.573)
        for y in (28.2,37.83):
            f.rod((k*5.47,17.834,38.364),(k*11.352,y,53.847),.578,EDGE)
    tower(f,0.,44.,10.274,30.693,17.814,23.711)
    aerial(f.top((-6.18,26.721,47.671)),f.hi.y-26.721,.694)
    aerial(f.top((6.18,26.721,47.671)),8.238,.694)
    deck_panels(f.top((0.,11.049,-29.44)),12.837,58.171,3.24,8,"66")
    deck_panels(f.top((0.,10.884,13.449)),11.491,20.352,2.743,3,"04")
    deck_panels(f.top((0.,-9.883,-73.42),-1),9.811,54.109,2.942,8,"06")
    p = f.top((0.,11.123,-64.23))
    p.pad(0,0,12.417,15.367,1.183,PAINT,1.73,.417,EDGE)
    crest(p,8.898,z=1.214)
    exhaust_harness(f,[(11.,3.,127.912,6.829,22.),(-11.,3.,127.912,6.829,22.),
                         (0.,-8.,127.712,6.829,22.)],2.451)


def runway(p,w,length,number,unit):
    """Catapult troughs, arresting wires, threshold bars and deck identification."""
    p.pad(0,0,w,length,unit*1.613,SKIN,unit*1.31,unit*.172,PLATE,z=-unit*1.613)
    p.pad(0,0,.817*w,.975*length,.091*unit,GUN,unit*.631,z=-.052*unit)
    for k in SIDES:
        p.mark(k*.338*w,0,w*.016,.924*length,PLATE,.057*unit)
        p.mark(k*.379*w,0,w*.012,.921*length,MARK,.057*unit)
        for row in range(17):
            y = (row-8)*.054*length
            q = p.moved(k*w*.458,y)
            q.pad(0,0,.071*w,.047*length,.217*unit,
                  PLATE if row%3 else PAINT,.174*unit,.061*unit,EDGE,z=-.04*unit)
            q.mark(0,0,.024*w,.018*length,JET,.184*unit)
        p.pad(k*.145*w,0.,.047*w,.733*length,.047*unit,DARK,.103*unit,z=.04*unit)
        p.mark(k*.145*w,0.,.019*w,.731*length,EDGE,.093*unit)
        for i in range(3):
            y = length*(-.272+i*.166)
            p.mark(k*.268*w,y,.074*w,.023*length,PLATE,.06*unit)
        bars(p.moved(k*.192*w,.446*length),.248*w,length*.021,6,PLATE,z=.068*unit)
    for row in range(17):
        y = (row-8)*.044*length
        p.mark(0,y,.024*w,.026*length,MARK,.058*unit)
    for j in range(3):
        q = p.moved(0.,-.36*length+j*.018*length,.127*unit)
        p.f.rod(q.at(-.34*w),q.at(.34*w),unit*.041,EDGE)
    stencil(p.moved(0,.394*length),number,w*.269,PLATE,.076*unit)
    stencil(p.moved(0,-.413*length,angle=tau*.5),number,w*.257,MARK,.067*unit)


def gantry(f,root,end,y,z,height,length,count):
    """A load-bearing lattice, with alternating cross-braces on both sides."""
    radius = min(height*.064,length*.059)
    for a in SIDES:
        for b in SIDES:
            f.rod((root,y+a*height*.5,z+b*length*.5),
                  (end,y+a*height*.5,z+b*length*.5),radius,EDGE,n=6)
    for k in SIDES:
        u = z+k*length*.5
        for i in range(count):
            x0,x1 = lerp(root,end,i/count),lerp(root,end,(i+1)/count)
            h = height*.5*(-1 if i%2 else 1)
            f.rod((x0,y+h,u),(x1,y-h,u),.761*radius,PLATE,n=5)
            f.rod((x1,y+h,u),(x1,y-h,u),.647*radius,GUN,n=5)
            f.rod((x1,y+k*height*.5,z-length*.5),(x1,y+k*height*.5,z+length*.5),
                  .644*radius,GUN,n=5)
    span = abs(root-end)
    f.box(((root+end)*.5,y,z),span,height*.52,length*.46,GUN,.571*radius)
    p = f.top(((root+end)*.5,y+.51*height,z))
    for j in range(0,count,2):
        x = (j-(count-1)*.5)*span/count
        p.pad(x,0,span/count*.836,length*1.017,radius*.861,PAINT,
              radius*.526,.172*radius,EDGE,z=-radius*.273)


def carrier(f):
    rows = [(f.lo.z,5.51,-3.23,1.719),(-102.38,12.67,-4.53,7.143),
            (-85.46,14.61,-6.887,8.238),(-62.8,16.793,-7.53,9.331),
            (-38.5,17.13,-8.234,9.589),(-15.148,18.781,-9.495,9.295),
            (8.331,19.36,-10.521,9.14),(37.58,18.779,-10.473,9.367),
            (63.41,17.864,-9.832,9.141),(93.184,16.893,-8.098,8.456),
            (113.731,14.594,-6.112,6.259)]
    bay_spine(f,rows,2.117,891)
    runway(f.top((0.,10.913,3.713)),16.754,213.419,"14",2.236)
    for k in SIDES:
        p = f.top((k*12.091,9.283,2.173))
        p.pad(0,0,6.643,149.381,1.352,SKIN,1.186,.321,EDGE,z=-.674)
        walk(p.moved(0,-3.221,.688,tau*.25),56.6,2.77,14)
        deck_panels(p.moved(0,47.139,.691),3.959,22.07,1.31,5,"14")
        deck_panels(p.moved(0,-57.48,.69),4.726,22.16,1.182,5,"14")
        f.box((k*17.78,.76,-27.5),12.78,10.8,71.381,SKIN,4.35,.963,EDGE)
        q = f.side((k*24.112,.81,-27.18),k)
        for i in range(3):
            hangar_gate(q.moved((i-1)*19.21,0.),17.442,8.834,JET,i==1)
        p = f.top((k*19.89,6.225,-27.5))
        for i in range(5):
            battery(p.moved(0,(i-2)*12.452,angle=tau*.25),11.818,6.08,1.282,i+1)
        splinter(f,k,12.17,-2.14,36.16,f.hi.x if k>0 else f.lo.x,-16.179,29.571,5.3,4.13,PAINT)
        splinter(f,k,10.77,-1.182,-64.071,26.341*k,-14.66,11.31,1.074,3.122,PLATE)
        blade(f,k,12.771,-4.279,37.88,f.lo.y if k<0 else -26.381,36.75,7.383,6.47,2.791,PAINT)
        broadside(f,k,16.11,.977,65.83,65.752,11.71,6.115,PAINT)
        f.box((k*12.,0.,95.49),10.267,11.481,40.31,GUN,3.928,1.117,EDGE)
        torch(f.front((k*11.83,.565,f.hi.z),1),5.714,25.11)
        f.rod((k*13.23,2.15,71.8),(k*12.1,2.583,113.62),.872,PLATE)
        f.rod((k*15.32,2.83,73.41),(k*15.74,2.776,112.13),.557,EDGE)
        p = f.top((k*13.113,8.09,93.712))
        vent(p,6.313,12.693,9)
    tower(f,16.286,-16.713,6.131,22.491,10.427,18.943,True,False)
    aerial(f.top((17.114,21.64,-11.83)),5.324,.633)
    aerial(f.top((13.193,21.66,-17.517)),3.53,.511)
    f.box((-14.03,7.,-17.02),8.7,7.25,17.196,SKIN,1.941,.58,PLATE)
    superstructure(f.top((-14.32,10.21,-17.221)),8.93,11.813,3.76,True)
    p = f.top((0.,-9.172,18.264),-1)
    p.pad(0,0,16.44,91.248,4.861,SKIN,4.917,.947,EDGE,z=-1.783)
    deck_panels(p.moved(z=3.12),12.397,72.813,3.131,9,"14")
    for x in (-4.213,4.213):
        torch(f.front((x,-2.045,128.73),1),4.073,17.977)
    hangar_gate(f.front((0.,-.519,f.lo.z-.016)),9.572,4.084,JET)


def sponson(f,k):
    """Leviathan's flight decks are separate hulls around the central lift."""
    x = k*25.421
    rows = [(-218.927,3.313,-2.,4.873),(-199.734,8.111,-6.882,8.213),
            (-173.672,11.97,-9.741,9.573),(-123.13,12.746,-11.581,9.523),
            (-81.38,14.318,-11.818,9.443),(-37.1,14.236,-10.436,9.634),
            (19.13,14.624,-11.812,9.476),(55.256,14.13,-11.476,9.423),
            (96.71,13.079,-9.998,9.483),(131.34,11.38,-8.512,8.813),
            (164.11,9.681,-7.671,8.12),(183.619,7.683,-5.736,6.791)]
    start = len(f.vertices)
    sections = hull(f,rows,GUN,.277)
    for row in sections:
        for v in row: v.x+=x
    for v in f.vertices[start:]:v.x+=x
    panels(f,sections,2.712,231,[(1,3),(1,5),(8,3),(8,5)])
    runway(f.top((x,11.117,-20.765)),19.433,324.686,"27" if k<0 else "09",2.841)
    for i,where in enumerate((-135.,-69.,-3.,63.)):
        broadside(f,k,34.575,.881,where,63.431,15.417,7.913,PAINT if i%2 else PLATE)
    for i,z in enumerate((-146.648,-118.35,-50.21,49.31,81.876)):
        q = f.side((k*40.897,-1.77,z),k)
        hangar_gate(q,17.74,8.437,JET,i%2==0)
    # End caps on both deck ends carry approach lights around the arrestor tracks.
    for sign,z in [(-1,-218.837),(1,183.53)]:
        q = f.front((x,1.051,z),sign)
        grille(q,5.635,2.448,6,DARK,JET,LAMP,.662)
    f.box((k*25.493,.253,176.291),15.046,9.152,67.154,SKIN,4.992,1.031,EDGE)
    p = f.top((k*25.418,4.838,183.6))
    deck_panels(p,11.811,36.17,2.791,6,"71")
    f.box((k*25.493,.253,206.991),9.933,6.235,13.939,GUN,2.451,.538,EDGE)
    hangar_gate(f.front((k*25.493,.267,213.52),1),8.061,4.22,JET)


def leviathan(f):
    # The upper keel falls away below the hangar, so the destructible lift
    # remains reachable between the two separate aerodromes.
    rows = [(f.lo.z,8.61,-4.516,4.86),(-209.,17.377,-10.87,6.117),
            (-174.1,22.174,-13.471,7.714),(-143.6,21.97,-13.681,6.341),
            (-118.871,22.09,-13.682,-3.816),(-93.171,23.613,-14.812,-4.139),
            (-63.82,24.382,-15.173,-4.543),(-9.81,24.073,-15.116,-4.13),
            (20.17,24.176,-13.02,6.13),(49.665,24.061,-12.631,6.628),
            (86.382,23.496,-13.486,6.974),(116.31,22.77,-13.15,7.119),
            (153.182,21.611,-13.336,7.437),(187.18,19.417,-11.613,6.548)]
    bay_spine(f,rows,3.016,517)
    hangar_gate(f.front((0.,.013,f.lo.z+.35)),15.464,6.7,JET,True)
    for k in SIDES:
        sponson(f,k)
        # Clear the line of sight to the generators, high above the axial battery.
        f.box((k*21.99,10.673,120.1),11.776,3.891,13.947,GUN,3.688,.673,EDGE)
        p = f.top((k*22.,12.664,120.))
        p.ring(5.4,.643,MARK,n=24)
        blade(f,k,18.72,-9.169,92.741,f.lo.y if k<0 else -43.22,54.1,9.361,9.738,4.429,PAINT)
        battery(f.top((k*7.923,-13.163,56.524),-1).moved(angle=tau*.25),33.46,7.311,2.181,3)
        f.rod((k*6.847,-3.997,-93.282),(k*6.817,-4.217,-126.27),.75,EDGE)
        gun(f.front((k*6.851,-4.183,-142.831)),1.161,32.176)
        for j in range(7):
            q = f.side((k*10.921,2.18,-89.33+j*13.836),-k)
            battery(q,11.167,6.278,1.147,j)
    deck_panels(f.top((0,6.853,-163.457)),14.783,36.16,3.432,5,"27")
    deck_panels(f.top((0,6.815,78.316)),14.925,107.82,2.971,11,"09")
    deck_panels(f.top((0,6.974,152.427)),13.677,30.847,3.191,3,"71")
    # Offset starboard island and its paired aerial spires.
    f.box((37.31,8.1,8.167),16.71,15.617,44.311,SKIN,4.161,1.473,EDGE)
    tower(f,35.163,9.223,14.616,28.314,14.917,23.793,True)
    p = f.top((43.813,12.54,16.81))
    p.pad(0,0,7.277,18.177,22.314,GUN,2.449,1.062,EDGE,z=-1.13)
    for j in range(4):
        p.pad(0,0,8.814,15.372-j*.742,1.387,PLATE,2.417,.611,EDGE,z=4.2+j*4.831)
    aerial(p.moved(0.,-2.612,20.72),f.hi.y-33.26,1.493)
    aerial(p.moved(.117,4.93,20.72),16.107,1.213)
    q = f.side((47.29,21.73,15.43))
    vent(q,10.246,9.781,9,deep=1.723)
    # Port-side gantry for the exposed refuelling and resupply locks.
    for z in (-53.21,27.093):
        gantry(f,-33.134,-77.424,-3.61,z,10.673,15.171,7)
    f.box((-77.217,-2.817,-13.133),16.277,17.115,119.163,GUN,6.914,1.551,EDGE)
    p = f.top((-77.641,5.822,-12.413))
    deck_panels(p,11.893,104.971,3.471,10,"27")
    for i in range(4):
        q = f.side((-85.371,-2.716,-52.781+i*26.917),-1)
        q.pad(0,0,20.722,13.642,4.642,SKIN,2.216,.719,PLATE,z=-1.827)
        hangar_gate(q.moved(z=2.76),17.631,10.42,JET,i in (0,3))
    f.box((-88.773,-1.693,-13.594),6.018,2.681,5.441,EDGE,.891)
    f.box((46.114,4.371,-4.114),9.921,2.812,13.663,PAINT,1.121,.481,EDGE)
    exhaust_harness(f,[(k*14.,y,187.318,7.197,27.71) for k in SIDES for y in (4.,-7.)],2.65)



def port_sector(p,i):
    """The Bastion perimeter carries eight alternating gun and service stations."""
    a = tau*i/16
    q = p.moved(angle=a)
    mount = i%2==1
    # Leave an opening for the launch port. Its sealed gate is destructible.
    if i==12:
        for sign in SIDES:
            q.pad(85,sign*19.,36.37,5.336,13.574,GUN,1.843,1.311,EDGE,z=-7.364)
            q.pad(91,sign*19.,27,4.479,2.369,SKIN,1.748,.691,PLATE,z=4.593)
            q.mark(91,sign*19.,21.489,1.142,PAINT,6.982)
        q.pad(85.83,0,35.87,37.94,3.717,SKIN,1.561,.782,EDGE,z=-9.268)
        runway(q.moved(95.872,0,-5.443,-tau*.25),30.271,16.715,"07",.79)
        return
    q.turn([(66.8,-7.12),(78,-8.347),(86.711,-5.1),(87.182,1.176),
            (85.672,2.21),(69.212,2.21),(66.532,.61)],
           [GUN,GUN,DARK,EDGE,GUN,EDGE,SKIN],5,-.194,.194,True)
    # Interlocking rim tiles, with individual blast doors on the outer face.
    q.turn([(68.231,-6.221),(85.46,-6.177),(88.651,-4.368),
            (88.651,-3.35),(86.317,-2.681),(69.183,-2.881)],
           [GUN,SKIN,PLATE,GUN,SKIN,GUN],5,-.171,.171,True)
    color = PAINT if mount else PLATE
    q.turn([(69.712,-.44),(88.671,-.41),(88.671,1.312),
            (86.728,3.167),(70.327,3.167),(69.712,2.69)],
           [GUN,SKIN,color,SKIN,GUN,PLATE],5,-.18,.18,True)
    face = Plane(p.f,q.at(87.507,0,-1.54),q.v,q.n)
    grille(face,16.216,1.872,18,DARK,GUN,LAMP,.392)
    for k in SIDES:
        q.pad(78.1,k*11.195,12.741,2.281,1.11,color,.551,.323,EDGE,z=3.102)
        q.mark(79.4,k*11.195,4.131,.542,MARK,4.242)
        q.pad(85.747,k*11.473,3.392,2.676,7.468,PLATE,.392,.481,GUN,z=-4.211)
    if mount:
        q.pad(79.5,0,16.591,16.173,1.28,GUN,2.17,.476,EDGE,z=2.954)
        q.pad(79.5,0,15.731,15.511,1.189,SKIN,2.146,.421,PLATE,z=4.084)
        q.ring(78.1,.217,MARK,5.307,4,-.067,.067)
        for k in SIDES:
            t = q.moved(78.,k*6.176,5.284)
            t.mark(0,0,9.58,1.017,PAINT,.009)
            bars(t.moved(2.84,0.),3.8,.831,5,MARK,z=.026)
        vent(q.moved(74.4,0.,5.283),3.238,6.775,6)
    elif i in (2,10):
        q.pad(77.643,0,13.637,15.372,8.084,SKIN,2.486,.474,PLATE,z=2.983)
        q.pad(77.643,0,14.028,16.316,.922,PAINT,2.563,z=8.741)
    elif i%4==0:
        q.turn([(68.,3.111),(69.,4.844),(80.,5.016),(81.716,3.094)],
               SKIN,5,-.123,.123,True)
    else:
        battery(q.moved(78.,0,3.231,tau*.25),17.133,11.02,1.996,i)


def docking_arm(p,i):
    a = tau*i/8
    q = p.moved(angle=a)
    # Stiffened spoke, bracketed diagonal trusses, paired pressure tubes.
    q.pad(56.341,0,35.65,13.71,12.538,GUN,1.563,1.041,EDGE,z=-6.107)
    for k in SIDES:
        q.pad(56.371,k*6.323,34.824,2.719,9.19,SKIN,1.187,.782,EDGE,z=-4.513)
        for j in range(5):
            x0,x1 = 42.37+j*4.876,42.37+(j+1)*4.876
            h = 4.141*(-1 if j%2 else 1)
            p.f.rod(q.at(x0,k*7.694,h),q.at(x1,k*7.694,-h),.653,PLATE)
        p.f.rod(q.at(41.64,k*4.,6.663),q.at(66.657,k*4.,6.663),1.136,EDGE,n=8)
        p.f.rod(q.at(36.117,k*5.,-12.879),q.at(71.675,k*5.,-5.984),1.327,GUN,n=8)
    if i!=2:
        deck_panels(q.moved(55.8,0,6.386,tau*.25),6.2,21.694,1.61,4,str(40+i))
    if i==6:
        q.pad(53.872,0.,28.417,25.862,4.729,SKIN,3.87,.926,EDGE,z=-6.513)


def bastion_hub(p):
    """Nested habitat drums, thermal ring and ribbed reactor socket."""
    p.turn([(17.,-43.34),(22.812,-39.119),(26.648,-28.543),(35.361,-22.566),
            (39.818,-16.283),(44.121,-12.131),(44.121,9.218),
            (39.724,13.841),(37.471,20.36),(27.567,29.52),
            (23.441,31.318),(18.811,34.481),(11.316,35.74)],
           [GUN,SKIN,GUN,SKIN,PLATE,GUN,EDGE,SKIN,GUN,EDGE,PLATE,SKIN],40)
    for h in (-10.9,-4.23,2.24,8.96):
        p.turn([(43.716,h-1.6),(45.883,h-1.6),(46.343,h-.579),
                (46.189,h),(44.745,h+.598),(43.618,h+.59)],
               [GUN,GUN,PLATE,SKIN,GUN,GUN],40,closed=True)
    for i in range(16):
        q = p.moved(angle=tau*i/16)
        t = PAINT if i%4==1 else (SKIN if i%2 else PLATE)
        q.turn([(36.14,16.233),(39.793,16.683),(37.483,23.467),(28.006,31.117),
                (25.631,31.53),(25.611,30.216),(35.761,19.5)],
               [GUN,SKIN,t,PLATE,GUN,GUN,GUN],4,-.19,.19,True)
        q.turn([(35.175,-22.87),(30.479,-24.647),(21.613,-36.116),
                (23.163,-38.193),(26.371,-38.281),(35.813,-25.243)],
               [GUN,SKIN,GUN,PLATE,t,EDGE],4,-.187,.187,True)
        # Individual blast shutters and optical relays on the sloping crown.
        cover = Plane(p.f,q.at(32.648,0.,27.383),q.v,-q.u*.777+q.n*.629)
        if i%4==1:
            cover.pad(0,0,6.818,6.112,.784,GUN,.743,.173,EDGE,z=-.472)
            crest(cover,4.19,z=.383)
            cover.mark(0,2.52,4.834,.184,MARK,.363)
        elif i%2==0:
            vent(cover,7.143,4.819,6,deep=.586)
        else:
            walk(cover,8.941,3.246,5)
        for k in SIDES:
            cover.pad(k*5.463,-.394,.467,8.579,.894,EDGE,.214,.135,GUN,z=-.461)
            cover.mark(k*4.74,2.814,.289,1.636,MARK,.336)
        if i%2:
            plate = Plane(p.f,q.at(44.472,0,1.137),q.v,q.n)
            for h in (-8.23,-1.928,4.449):
                grille(plate.moved(0,h),12.541,2.146,12,DARK,GUN,LAMP,.325)
            q.pad(44.417,-7.931,4.27,1.913,23.067,t,.53,.683,EDGE,z=-11.312)
            q.pad(41.231,0,6.317,12.281,3.858,SKIN,1.117,.531,EDGE,z=10.866)
            vent(q.moved(41.231,0,14.681),3.458,9.496,7)
        else:
            q.pad(27.217,0,2.146,9.134,21.13,GUN,.361,.34,EDGE,z=-41.218)
            radiator(Plane(p.f,q.at(28.,0,-34.421),q.v,q.n),5.58,12.512,7.267,7)
    for i in range(4):
        q = p.moved(angle=tau*(i+.5)/4)
        q.pad(20.847,0.,5.372,8.713,19.761,SKIN,.871,.561,EDGE,z=-52.173)
        q.pad(20.847,0.,6.291,9.217,4.671,PAINT,1.117,.739,EDGE,z=-49.774)
        p.f.rod(q.at(20.847,0.,-50.),q.at(20.847,0.,-60.5),1.274,GUN,n=8,tip=.646)
        for k in SIDES:
            p.f.rod(q.at(27.843,k*4.,-33.8),q.at(20.847,k*3.71,-49.1),.882,EDGE,n=8)
    p.turn([(23.152,30.321),(25.144,32.53),(24.482,33.422),
            (22.684,34.189),(21.421,31.182)], [GUN,DARK,SKIN,PLATE,EDGE],48,closed=True)
    for i in range(12):
        port = p.moved(angle=i*tau/12)
        t = Plane(p.f,port.at(24.829,0.,32.953),port.v,port.n)
        grille(t,8.48,.744,11,GUN,EDGE,LAMP,.271)
        p.f.rod(port.at(19.842,0.,33.248),port.at(8.484,0.,38.2),.361,EDGE,n=6)
        port.pad(15.836,0,7.243,2.93,2.463,GUN,.684,.373,EDGE,z=33.483)
    # Core antenna and watch platform.
    p.turn([(9.781,34.417),(8.123,41.832),(6.172,42.713),(5.583,47.274)],
           [SKIN,EDGE,GUN],16)
    superstructure(p.moved(z=45.37),16.146,13.617,6.473)
    aerial(p.moved(z=51.29),26.71,1.817)
    for k in SIDES:
        aerial(p.moved(k*5.648,1.246,51.118),11.738,.942)


def bastion(f):
    p = f.top((0.,0.,0.))
    for i in range(16):
        port_sector(p,i)
    for i in range(8):
        docking_arm(p,i)
    bastion_hub(p)
    # The command bridge and tracking array are separate destructible assets.
    tower(f,0.,-30.,16.,41.317,20.371,21.261)
    tower(f,0.,-60.,4.61,22.12,16.321,12.638)
    for k in SIDES:
        f.rod((k*6.343,28.246,-31.215),(k*4.211,14.248,-58.73),1.27,GUN)
        f.rod((k*5.741,24.186,-31.45),(k*4.211,15.71,-58.73),.733,EDGE)
        q = f.side((k*86.819,-1.438,3.686),k)
        aerial(q,3.181 if k>0 else 5.701,1.04)
    aerial(f.front((-5.38,-1.438,-86.34)),5.59,1.041)


def capital(f,key,mounts):
    blueprints = {"kraken":(kraken,.835),"talon":(talon,.971),"warden":(warden,1.497),
                  "sovereign":(sovereign,2.53),"carrier":(carrier,2.341),
                  "leviathan":(leviathan,2.814),"bastion":(bastion,2.61)}
    method,unit = blueprints[key]
    method(f)
    f.fit()
    fittings(f,unit*1.38,{"bastion":118,"carrier":98,"leviathan":143,
                         "sovereign":127,"talon":66,"warden":81,"kraken":63}[key])
    from mathutils.bvhtree import BVHTree
    frame = BVHTree.FromPolygons(f.vertices,f.faces)
    for mount in mounts:
        socket(f,mount,unit,frame)
