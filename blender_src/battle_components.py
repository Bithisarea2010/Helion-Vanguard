"""Shipboard machinery. Components share the same local planes as the hull."""

from battle_forms import *


def stencil(p, text, height, ink=MARK, z=.002):
    """Aircraft-style broken segments cut from a paint mask."""
    numbers = ("012345","12","01643","01623","5162","05623","054326",
               "012","0123456","012356")
    segments = [((-.22,.48),(.22,.48)),((.27,.43),(.27,.045)),
                ((.27,-.045),(.27,-.43)),((.22,-.48),(-.22,-.48)),
                ((-.27,-.43),(-.27,-.045)),((-.27,.045),(-.27,.43)),
                ((-.22,0.),(.22,0.))]
    for i,c in enumerate(text):
        x = (i-(len(text)-1)*.5)*height*.79
        for line in numbers[int(c)]:
            (a,b),(u,v) = segments[int(line)]
            p.stroke((x+(a+b*.12)*height,b*height),(x+(u+v*.12)*height,v*height),
                     height*.102,ink,z)


def crest(p, size, navy=False, z=.001):
    for k in SIDES:
        if navy:
            ring = [(.035,-.46),(.17,.18),(.42,-.13),(.36,-.28),(.21,-.105),(.13,-.46)]
        else:
            ring = [(.04,-.48),(.51,.43),(.25,.33),(.04,-.03)]
        p.patch([(k*x*size,y*size) for x,y in ring],MARK,z)
    if navy:
        p.patch([(0,.5*size),(.1*size,.13*size),(0,-.17*size),(-.1*size,.13*size)],MARK,z)
    else:
        p.mark(0,.27*size,.16*size,.19*size,LAMP,z,.027*size)


def torch(p,r,length,large=True,plates=SKIN,edge=EDGE):
    """Pulsed ion motor with a segmented throat and telescoping nozzle."""
    n = 24 if large else 16
    profile = [(.7*r,-length),(.94*r,-.84*length),(.94*r,-.51*length),
               (.78*r,-.36*length),(.79*r,-.23*length),(.88*r,-.045*length),
               (.83*r,0.),(.72*r,0.),(.496*r,-.427*r),(.35*r,-.455*r)]
    p.turn(profile,[GUN,plates,GUN,DARK,GUN,edge,GUN,DARK,JET],n)
    for t,b,m in ((.8,.99,edge),(.715,.982,GUN),(.56,.987,edge),(.48,.944,DARK)):
        h = -t*length
        p.turn([(r*b,h-.036*r),(r*b,h+.036*r),(.86*r,h+.053*r),(.86*r,h-.053*r)],
               m,n,closed=True)
    for i in range(n//2):
        a,b = tau*i*2/n,tau*(i*2+1.79)/n
        p.turn([(.785*r,-.335*length),(.902*r,-.053*length),
                (.869*r,-.052*length),(.763*r,-.335*length)],
               edge if i%3==0 else GUN,2,a,b,True)
        p.ring(.716*r,.064*r,JET,-.036*r,2,a,b)
        if large or i%2==0:
            s = p.moved(angle=(a+b)*.5)
            s.pad(.932*r,0,.117*r,.194*r,length*.186,GUN,.029*r,.02*r,edge,z=-length*.742)
            s.pad(.964*r,0,.066*r,.077*r,length*.128,edge,z=-length*.727)
    p.turn([(.38*r,-.46*r),(.32*r,-.225*r),(.21*r,-.14*r),(.175*r,-.123*r)],
           [GUN,DARK,edge],n)
    p.disc(.146*r,JET,-.116*r,n)
    p.ring(.32*r,.029*r,JET,-.212*r,n)


def intake(p,r,n=10):
    """Bladed intake set behind a deep bezel."""
    p.turn([(r*.87,-r*.76),(r,-r*.11),(.92*r,0.),(.73*r,0.),(.695*r,-.46*r)],
           [SKIN,GUN,EDGE,DARK],2*n)
    for i in range(n):
        vane = p.moved(angle=i*tau/n)
        vane.poly([(.11*r,-.046*r),(.73*r,.04*r),(.71*r,.173*r),(.13*r,.067*r)],
                  .14*r,GUN,z=-.38*r)
    p.turn([(.285*r,-.472*r),(.22*r,-.138*r),(.078*r,-.16*r)],
           [EDGE,GUN],n=n)
    p.disc(.06*r,LAMP,-.137*r,n)


def gun(p,r,length):
    """Bore terminates on p, the nominal firing point."""
    p.turn([(r*1.35,-length),(r*1.35,-length*.5),(r*1.025,-length*.37),
            (r*.68,-length*.32),(r*.68,-r*.86),(r,-r*.72),(r,0),
            (r*.53,0),(r*.53,-r*.77)], [GUN,SKIN,EDGE,GUN,DARK,EDGE,GUN,DARK],n=10)
    p.disc(.393*r,LAMP,-.72*r)
    for t in (.81,.6,.35):
        h = -length*t
        p.turn([(r*1.4,h-.1*r),(r*1.4,h+.1*r),(.87*r,h+.1*r),(.87*r,h-.1*r)],
               EDGE,n=10,closed=True)


def aerial(p,length,r,lit=True):
    p.turn([(r,0.),(.83*r,length*.09),(.48*r,length*.165),(.33*r,length*.81),
            (.16*r,length*.84),(.13*r,length)], [GUN,EDGE,SKIN,GUN,EDGE],n=6)
    if lit:
        p.turn([(.295*r,.93*length),(.295*r,.977*length),(.2*r,length)],LAMP,n=6)


def radiator(p, length, height, width, n=7, metal=GUN, tip=EDGE):
    """Radial bank of heat pipes and vanes with a solid root manifold."""
    p.pad(0,0,width,height,length*.18,metal,min(width,height)*.13,z=-length*.025)
    d = height/n
    for i in range(n):
        y = (i-(n-1)*.5)*d
        p.pad(0,y,width,.285*d,length*(.8+.06*(i%3)),metal,c=.093*d,z=length*.072)
        p.pad(0,y,width*1.025,.365*d,.046*length,tip,z=length*(.861+.06*(i%3)))
    for k in SIDES:
        p.pad(k*width*.38,0,width*.115,height*.95,length*.89,GUN)


def hangar_gate(p,w,h,flood=LAMP,number=False):
    """Docking shutters and luminous guides around a recessed aperture."""
    d = min(w,h)
    p.pad(0,0,w,h,.12*d,GUN,.13*d,.04*d,EDGE,z=-.048*d)
    p.pad(0,0,.86*w,.81*h,.026*d,DARK,.08*d,z=.07*d)
    for k in SIDES:
        p.pad(.452*w*k,0,.033*w,.69*h,.078*d,EDGE,z=.051*d)
        p.pad(.414*w*k,0,.015*w,.56*h,.047*d,flood,z=.071*d)
        p.mark(0,k*h*.365,w*.718,.035*h,flood,.099*d)
        bars(p.moved(0,k*h*.455),w*.66,h*.046,12,MARK,z=.075*d)
    for i in range(7):
        p.mark(0,(i-3)*h*.079,w*.718,h*.014,GUN,.098*d)
    if number:
        stencil(p,"07",h*.34,MARK,z=.107*d)


def shield_node(p):
    p.turn([(.84,-.9),(.98,-.6),(.98,-.32),(.72,.02),(.69,.31),(.49,.69),
            (.21,.85),(.12,.87)],[GUN,SKIN,GUN,JET,JET,JET,GUN],n=20)
    p.turn([(1.,-.39),(1.,-.28),(.87,-.25),(.83,-.4)],EDGE,20,closed=True)
    p.turn([(.661,.26),(.713,.3),(.685,.39),(.566,.41)],GUN,20,closed=True)
    for i in range(10):
        p.turn([(.94,-.296),(.815,.18),(.57,.646),(.262,.864),(.248,.814),
                (.541,.591),(.743,.096),(.78,-.34)], SKIN,2,tau*i/10,tau*(i+.33)/10,True)
    p.ring(.243,.095,GUN,.867)
    p.disc(.136,JET,.875)


def reactor_node(p):
    p.turn([(.86,-.9),(.98,-.68),(.916,-.47),(.73,-.38),(.654,.25),
            (.82,.32),(.828,.51),(.64,.823),(.32,.918)], [GUN,SKIN,DARK,JET,EDGE,GUN,JET,DARK],n=24)
    for i in range(12):
        t = i*tau/12
        q = p.moved(angle=t)
        q.pad(.813,0,.214,.135,.957,SKIN,.03,.021,EDGE,z=-.51)
        q.pad(.884,0,.124,.088,.64,GUN,z=-.311)
        p.turn([(.94,.38),(.714,.839),(.347,.978),(.32,.913),(.67,.773),(.732,.32)],
               GUN,2,t,t+.235,True)
    p.ring(.331,.073,JET,.929)
    p.disc(.154,JET,.941)


def radar_node(p):
    p.turn([(.72,-.83),(.78,-.64),(.5,-.52),(.25,-.38),(.25,.371)],
           [GUN,EDGE,GUN,SKIN],n=12)
    p.pad(0,0,1.93,.361,.237,GUN,.085,.033,EDGE,z=.036)
    for k in SIDES:
        q = p.moved(k*.56,0,.163)
        q.pad(0,0,.815,.243,.677,SKIN,.071,.021,GUN)
        grille(Plane(p.f,q.at(0.,.122,.38),-X,Y),.74,.141,7,GUN,GUN,LAMP,.024)
        q.pad(0,0,.83,.3,.071,EDGE,z=.618)
    aerial(p.moved(0.,0.,.21),.893,.119)


def launcher_node(p):
    p.pad(0,0,1.97,1.82,.81,GUN,.134,.071,EDGE,z=-.79)
    for k in SIDES:
        p.pad(.847*k,0,.255,1.867,.631,SKIN,.059,.042,EDGE,z=-.153)
        for i in range(4):
            q = p.moved(k*.375,(i-1.5)*.436)
            q.turn([(.214,.0),(.214,.449),(.16,.502),(.139,.359)],
                   [SKIN,EDGE,DARK],n=8)
            q.turn([(.134,.356),(.096,.461),(.044,.54)],GUN,n=8)
            q.disc(.051,LAMP,.542,n=8)


def command_node(p):
    for i in range(3):
        q = p.moved(z=-.892+i*.603)
        q.pad(0,0,1.684-.153*i,1.36,.63,SKIN,.211,.085,GUN)
        q.pad(0,.06,1.82,.94,.151,EDGE,.12,z=.44)
    p.pad(0,0,1.92,1.53,.252,GUN,.23,.05,EDGE,z=.635)
    grille(Plane(p.f,p.at(0,.761,.762),-X,Y),1.376,.224,8,GUN,EDGE,LAMP,.053)
    p.pad(.25,-.114,.82,.59,.133,EDGE,.08,.04,z=.884)


def axial_reactor(f):
    """Sovereign's ventral mount t7 sits inside this toroidal jacket."""
    p = f.top((0.,-13.,60.),-1)
    p.turn([(7.,-8.),(8.,-5.62),(7.81,-3.91),(6.97,-3.27),
            (6.81,2.66),(7.43,3.173),(7.63,5.083),(6.087,7.83),
            (5.217,8.),(4.78,7.76),(4.59,6.17),(4.531,-6.84)],
           [GUN,SKIN,DARK,JET,EDGE,GUN,JET,SKIN,EDGE,JET,GUN,GUN],24,closed=True)
    p.turn([(5.15,-7.3),(5.15,-2.14),(4.24,-1.3),(3.596,-.49)],
           [GUN,EDGE,SKIN],24)
    for i in range(12):
        t = i*tau/12
        q = p.moved(angle=t)
        q.pad(6.492,0,1.87,1.119,8.243,SKIN,.227,.157,EDGE,z=-4.1)
        p.turn([(7.817,3.437),(6.33,7.822),(5.287,7.92),(5.28,7.57),(6.116,7.16),
                (6.161,3.47)],GUN,2,t,t+.235,True)
    p.ring(4.896,.301,JET,.113,n=24)


def spinal_launcher(f):
    """Two rows of launch cells flank the recessed point-defence mount t6."""
    p = f.top((0.,-7.5,0.),-1)
    p.pad(-.549,-27.76,13.022,31.332,4.553,GUN,1.781,.392,EDGE)
    p.pad(-.549,-34.719,11.413,16.798,.72,DARK,1.311,.116,EDGE,z=4.341)
    for k in SIDES:
        p.pad(k*5.61-.572,-27.99,1.57,29.921,3.841,SKIN,.646,.277,EDGE,z=4.114)
        for j in range(4):
            q = p.moved(k*2.293-.551,-40.167+j*4.039)
            q.turn([(1.931,4.834),(1.916,6.927),(1.553,8.513),(1.43,6.416)],
                   [SKIN,EDGE,DARK],10)
            q.turn([(1.34,6.39),(.96,7.627),(.398,8.319)],GUN,10)
            q.disc(.415,LAMP,8.367,n=8)
        q = p.moved(k*4.091-.47,-19.838,4.536)
        q.pad(0,0,1.423,10.899,2.531,EDGE,.462,.197,GUN)


def subsystem(f,name,key):
    """Draw in the correct direction before mapping to the saved local frame."""
    p = f.top((0,0,0))
    if key=="sovereign" and "reactor" in name:
        axial_reactor(f)
    elif key=="sovereign" and "launcher" in name:
        spinal_launcher(f)
    elif "engine" in name:
        torch(f.front((0,0,0),1),1.,4.7,True,SKIN,GUN)
    elif "shield" in name:
        shield_node(p)
    elif "reactor" in name:
        reactor_node(f.top((0,0,0),-1))
    elif "radar" in name:
        radar_node(p)
    elif "launcher" in name:
        launcher_node(f.top((0,0,0),-1 if "spinal" in name else 1))
    elif "command" in name:
        command_node(p)
    elif "hangar" in name:
        f.box((0,0,0),2.,.84,1.,SKIN,.119,.047,EDGE)
        hangar_gate(f.front((0.,0.,.49),1),2.,.81,LAMP)
        for k in SIDES:
            f.top((.9*k,.41,0)).pad(0,0,.144,.92,.19,GUN,.021,.029,EDGE)
    else:
        raise ValueError(f"No design for {key}/{name}")
    f.fit()


def access_cover(p,w,d,h,tag):
    """Flush quarter-turn locks and tactile bolt heads around a maintenance hatch."""
    p.pad(0,0,w,d,h*.64,DARK,d*.18,z=-h*.24)
    p.pad(0,0,w*.93,d*.84,h*.58,tag,d*.146,h*.19,EDGE,z=h*.36)
    for k in SIDES:
        p.mark(w*.41*k,0,.063*w,.477*d,GUN,h*1.05)
        for t in SIDES:
            p.moved(w*.406*k,d*.191*t).disc(.042*d,EDGE,1.14*h,6)
    p.mark(0,0,.47*w,d*.18,GUN,1.02*h)
    p.mark(-w*.05,0,.31*w,.054*d,EDGE,1.16*h)


def conduit(p,w,d,h,lit):
    p.pad(0,0,w,d,h*.8,GUN,d*.13,h*.121,EDGE,z=-h*.18)
    p.mark(0,0,w*.94,d*.833,DARK,.711*h,.096*d)
    p.mark(0,-d*.322,w*.764,.061*d,EDGE,.74*h)
    for j in range(3):
        q = p.moved(y=d*(j-1)*.233)
        q.f.rod(q.at(-.401*w,0,h*.871),q.at(.401*w,0,h*.871),
                .298*h,EDGE if j!=2 else SKIN,n=6)
    for a in (-.37,.193,.366):
        p.pad(a*w,0,w*.047,d*.761,h*.643,SKIN,z=h*.557)
        if lit and a>.25:
            p.mark(a*w,0,w*.031,d*.42,LAMP,1.34*h)


def fastener(p,diam,h):
    p.disc(.58*diam,DARK,h*.132,9)
    p.turn([(.466*diam,-h*.493),(.476*diam,h),(.372*diam,1.247*h)],
           [GUN,EDGE],n=8)
    p.mark(0,0,.624*diam,.199*diam,DARK,h*1.34)


def service_patch(p,w,d,h,tag,kind):
    """Small-scale physical details and painted data strips on the outer skin."""
    if kind==0:
        access_cover(p,w,d,h,tag)
    elif kind==1:
        conduit(p,w,d,h,False)
    elif kind==2:
        vent(p,w,d,5,deep=h)
        for k in SIDES:
            p.mark(k*.443*w,0,.035*w,.77*d,EDGE,h*1.14)
    elif kind==3:
        p.mark(0,0,.891*w,.762*d,GUN,.35*h,.108*d)
        p.mark(0,0,.856*w,.692*d,tag,.477*h,.087*d)
        for k in SIDES:
            p.pad(.376*w*k,0,.135*w,.472*d,1.843*h,EDGE,.045*d,.245*h,GUN,z=-.476*h)
            p.mark(.376*w*k,0,.081*w,.192*d,DARK,1.41*h)
        p.mark(-w*.117,0,.306*w,d*.472,DARK,h*.55)
        bars(p.moved(-.114*w,0),w*.267,d*.281,5,MARK,z=.693*h)
    elif kind==4:
        p.mark(0,0,.837*w,.139*d,GUN,.61*h)
        for t in SIDES:
            fastener(p.moved(t*.393*w),.263*d,h)
        p.mark(-.064*w,.196*d,.48*w,.083*d,MARK,.67*h)
        p.mark(-.178*w,.294*d,.252*w,.027*d,GUN,.67*h)
    else:
        p.mark(0.,-.102*d,.817*w,.044*d,EDGE,.747*h)
        p.mark(-.216*w,.204*d,.375*w,.138*d,DARK,.677*h)
        for i in range(5):
            p.mark(.058*w,.24*d-i*.133*d,.026*w,.072*d,GUN,h*.681)
        p.mark(.192*w,0,.131*w,.471*d,GUN,.747*h)
        p.mark(.316*w,0,.074*w,.471*d,EDGE,.747*h)
        p.mark(.371*w,.175*d,.014*w,.118*d,LAMP,h*.747)


def panel_frame(f,face,threshold):
    """A largest-edge basis and conservative inner rectangle of a convex plate."""
    pts = [f.vertices[i] for i in face]
    delta = [b-a for a,b in zip(pts,pts[1:]+pts[:1])]
    axis = max(delta,key=lambda v:v.length_squared)
    if axis.length < threshold:return
    center = sum(pts,Vector())/len(pts)
    n = sum((a.cross(b) for a,b in zip(pts,pts[1:]+pts[:1])),Vector())
    if n.length < threshold**2*.318:return
    frame = Plane(f,center,axis,n.cross(axis))
    co = [p-center for p in pts]
    uv = [(p.dot(frame.u),p.dot(frame.v)) for p in co]
    w = min(max(x for x,y in uv),-min(x for x,y in uv))
    d = min(max(y for x,y in uv),-min(y for x,y in uv))
    score = 1.
    for (x,y),(a,b) in zip(uv,uv[1:]+uv[:1]):
        nx,ny = b-y,x-a
        support = nx*x+ny*y
        if support<=0.:return
        score = min(score,support/max(.000001,abs(nx)*w+abs(ny)*d))
    # Slightly folded hull strips can receive fittings if depth covers the bend.
    dev = max(abs(v.dot(frame.n)) for v in co)
    if dev>min(d*.083,threshold*.041) or min(w,d)*score<threshold*.197:return
    return frame,w*score,d*score,dev


def fittings(f,unit,budget):
    """Fit service kits to unobstructed faces. Keep the approved outer envelope.

    Run after the last fit. Filter hidden plates against the complete hull so a
    service channel cannot be laid inside an intake or under another blister.
    """
    from mathutils.bvhtree import BVHTree
    tree = BVHTree.FromPolygons(f.vertices,f.faces)
    rng = f.rng
    candidates = []
    for face,tag in zip(f.faces,f.tags):
        if tag not in (SKIN,PLATE,PAINT) or len(face)<4:continue
        region = panel_frame(f,face,unit*.62)
        if not region:continue
        p,w,d,dev = region
        merit = min(w,unit*3.1)*min(d,unit*1.836)*rng.uniform(.73,1.3)
        candidates.append((merit,p,w,d,dev,tag))
    count = 0
    for _,p,w,d,dev,tag in sorted(candidates,key=lambda v:-v[0]):
        if count>=budget:break
        pad = min(unit*.711,d*.783,w*.465)
        depth = max(pad*.14,dev*2.7,unit*.031)
        # Shift small assemblies toward an edge of the large unmarked plates.
        width = min(w*1.716,pad*rng.uniform(2.46,4.27))
        height = pad*rng.uniform(.803,1.291)
        u = (w-width*.57)*rng.choice((-.78,-.14,.79))
        v = (d-height*.546)*rng.choice((-.78,-.35,.67))
        q = p.moved(u,v)
        exposed = True
        for x,y in ((0,0),(-.42,-.39),(.42,-.39),(-.42,.39),(.42,.39)):
            a = q.at(x*width,y*height,dev+unit*.001)
            if tree.ray_cast(a,q.n,unit*1.341)[0] is not None:
                exposed=False
                break
        if not exposed:continue
        layer = (len(f.vertices),len(f.faces))
        kind = rng.randrange(6)
        surface = PLATE if tag==SKIN else SKIN
        if tag==PAINT:
            surface = PAINT
            if kind==1:kind=4
        service_patch(q,width,height,depth,surface,kind)
        if (w>unit*1.2 and d>height*1.03 and abs(v)>height*.45 and tag!=PAINT):
            # Two interruptible edge strips and a maintenance triangle.
            q = p.moved(-u*.7,-v*.893)
            size = min(pad*.348,d*.19)
            q.mark(0,0.,size*3.326,size*.238,EDGE,depth*.638)
            q.mark(size*1.241,size*.436,size*.837,size*.217,MARK,depth*.638)
            q.patch([(-2.87*size,-.394*size),(-2.421*size,.418*size),
                     (-1.93*size,-.394*size)],GUN,depth*.638)
        if any(any(a<b or a>c for a,b,c in zip(x,f.lo,f.hi)) for x in f.vertices[layer[0]:]):
            del f.vertices[layer[0]:]
            del f.faces[layer[1]:]
            del f.tags[layer[1]:]
            continue
        count+=1
