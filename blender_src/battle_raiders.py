"""VEX raider family. Razor scythes, Jackal lances, Mauler racks and Widow optics."""

from battle_components import *


def cockpit(f,table):
    rings = []
    for z,w,b,t in table:
        rings.append([Vector((w*x,b+y*(t-b),z)) for x,y in
                      ((-1,0),(1,0),(.96,.41),(.68,.82),(.32,1),
                       (-.32,1),(-.68,.82),(-.96,.41))])
    f.loft(rings,GLASS)
    for i,ring in enumerate(rings):
        if i not in (0,2,len(rings)-1): continue
        mid = sum(ring,Vector())/len(ring)
        loops = [[mid+(q-mid)*s+Z*d for q in ring]
                 for s,d in ((1.02,-.029),(1.074,-.021),(1.074,.042),(1.03,.052))]
        f.loft(loops+[loops[0]],GUN,False)
    for a,b in zip(rings,rings[1:]):
        for j in (1,2,7):
            f.rod(a[j],b[j],.033,GUN)
        for j in (4,5):
            f.rod(a[j],b[j],.013,EDGE)
    # Seat, pilot, respirator and instrument combiner seen through the glazing.
    z,w,b,t = table[2]
    base = lerp(b,t,.221)
    top = t-.089
    r = min(.172,(top-base)*.389)
    y = top-r
    x = z-r*.766
    f.box((0,base,z+.171),w*1.423,.152,.713,DARK,.056)
    f.box((0,(y+base)*.5,z+.197),.485,y-base+.19,.213,GUN,.073,.021,EDGE)
    f.box((0,y+.021,z+.126),.299,.181,.164,DARK,.059,.026)
    # The pressure collar and arms rise clear of the dipping forward deck.
    # This silhouette must survive through the low-alpha in-game canopy.
    shoulder = y-.809*r
    deck = min(base+.088,shoulder-.093)
    f.box((0.,deck-.061,x-.123),w*1.383,.127,1.193,DARK,.143,.029,GUN)
    f.box((0.,(y+deck)*.5-.06,x+.024),.399,y-deck+.081,.246,GUN,.073,.043,SKIN)
    f.box((0.,base+.128,z+.224),w*.994,.272,.221,GUN,.038,.026,DARK)
    f.rod((0.,shoulder-.071,x+.018),(0.,y-.473*r,x),r*.828,DARK,10)
    for k in SIDES:
        f.rod((k*.142,shoulder+.024,x+.078),(k*.077,deck-.007,x-.122),.036,PAINT)
        f.rod((k*.163,shoulder-.02,x+.021),(k*.093,deck+.022,x-.13),.017,EDGE)
        f.box((k*.203,shoulder-.037,x+.046),.131,.134,.217,SKIN,.041,.027,EDGE)
        f.box((k*.211,shoulder+.019,x+.055),.097,.039,.127,PAINT,.023)
        f.box((k*.263,deck-.012,x-.256),.117,.102,.41,GUN,.027)
        f.box((k*.26,deck+.047,x-.277),.048,.019,.082,LAMP)
    visor = f.top((0,y,x))
    visor.turn([(.516*r,-.974*r),(.752*r,-.751*r),(.989*r,-.167*r),
                (.968*r,.556*r),(.76*r,.811*r),(.43*r,r)],
               [GUN,DARK,PAINT,SKIN,PLATE],n=16)
    visor.turn([(1.024*r,-.163*r),(1.054*r,.319*r),(.966*r,.466*r),(.871*r,-.157*r)],
               DARK,11,.251,2.891,True)
    visor.turn([(1.053*r,.32*r),(.996*r,.437*r),(.886*r,.314*r)],
               EDGE,8,.476,2.665,True)
    f.box((0,y-r*.345,x-r*.855),r*.764,.673*r,r*.451,GUN,.032,.011,EDGE)
    for k in SIDES:
        f.rod((k*r*.254,y-.47*r,x-.977*r),(k*r*.83,base+.044,x-r*.477),r*.095,DARK)
        headset = f.side((k*.924*r,y-.062*r,x+.12*r),k)
        headset.turn([(.356*r,-.113*r),(.414*r,.083*r),(.366*r,.187*r),
                      (.267*r,.199*r)], [DARK,EDGE,GUN],n=9)
        headset.mark(0,0,.303*r,.083*r,LAMP,.217*r)
        headset.mark(0,-.116*r,.236*r,.037*r,PLATE,.219*r)
        elbow = (k*.21,deck+.047,x-.151)
        f.rod((k*.202,shoulder-.048,x+.023),elbow,.065,GUN,tip=.052)
        f.rod(elbow,(k*.132,deck+.108,x-.388),.056,SKIN,tip=.041)
        f.rod((k*.163,deck+.082,x-.298),(k*.156,deck+.094,x-.347),.056,GUN)
        guard = f.side((k*.243,deck+.045,x-.143),k)
        guard.turn([(.06,-.017),(.054,.027),(.039,.042)],[DARK,GUN],n=8)
        guard.disc(.026,PAINT,.044,8)
        f.box((k*.129,deck+.104,x-.411),.081,.067,.088,DARK,.032)
        f.rod((k*.124,deck-.014,x-.409),(k*.124,deck+.127,x-.426),.013,EDGE)
    base = deck-.013
    f.box((0,base+.036,x-.567),.429,.19,.162,DARK,.036,.014)
    grille(f.front((0,base+.066,x-.483),1),.341,.069,7,GUN,LAMP,JET,.012)
    f.box((0,base+.164,x-.513),.264,.122,.009,GLASS)
    f.box((0,base+.133,x-.511),.123,.013,.012,LAMP)


def ventral(f,length,width,y,z):
    p = f.top((0,y,z),-1)
    p.pad(0,0,width,length,.155,GUN,.14,.037,EDGE,z=-.055)
    p.pad(0,-length*.14,width*.68,length*.41,.144,SKIN,.084,.026,PLATE,z=.092)
    vent(p.moved(0.,length*.25,.104),width*.65,length*.25,5)
    for k in SIDES:
        f.rod(p.at(k*width*.42,-length*.24,.114),p.at(k*width*.42,length*.38,.114),.031,EDGE)


def wing(f,k,shape,y,h,ink=PAINT):
    p = f.top((0,y,0))
    pts = [(k*x,-z) for x,z in shape]
    p.poly(pts,h,GUN,.031,EDGE,z=-h)
    middle = sum((Vector(v) for v in pts),Vector((0.,0.)))/len(pts)
    def inset(fac):
        return [tuple(Vector(a).lerp(middle,fac)) for a in pts]
    p.poly(inset(.067),.046,SKIN,.015,PLATE,z=-.005)
    n = len(pts)
    for j in range(n):
        co = [inset(.091)[j],inset(.091)[(j+1)%n],inset(.39)[(j+1)%n],inset(.39)[j]]
        ctr = sum((Vector(v) for v in co),Vector((0.,0.)))/4
        panel = [tuple(Vector(v).lerp(ctr,.028)) for v in co]
        p.poly(panel,.026,ink if j<2 else PLATE,.008,z=.039)
        p.stroke(inset(.124)[j],inset(.124)[(j+1)%n],.017,MARK if j<2 else EDGE,.067)
    p.poly(inset(.442),.034,SKIN,.016,GUN,z=.036)
    for j in (0,1):
        a,b = Vector(inset(.23)[j]),Vector(inset(.23)[(j+1)%n])
        for r in (.19,.23,.27):
            x = a.lerp(b,r)
            p.stroke(x,x.lerp(middle,.05),.018,MARK,.068)
    f.top((0,y-h,0),-1).poly([(x,-v) for x,v in inset(.146)],.048,SKIN,.023,EDGE)


def fin(f,k,anchor,length,height,tilt,lean,paint=PAINT):
    p = f.plane(anchor,-k*Z,Vector((k*sin(tilt),cos(tilt),0)))
    pts = [(k*length*.55,0),(k*(.55*length-lean),height),
           (k*(.27*length-lean),height),(-k*length*.535,height*.28),(-k*length*.49,0)]
    p.poly(pts,.128,SKIN,.027,EDGE,z=-.064)
    for s in SIDES:
        face = Plane(f,p.at(z=.065*s),p.u*s,p.v)
        scaled = [(a*s*.902,b*.896+.042*height) for a,b in pts]
        face.poly(scaled,.012,paint,.006,GUN)
        if height>.65:
            x = k*s*(.42*length-.84*lean)
            face.mark(x,.804*height,.198*length,.034,MARK,.015)
            face.mark(x,.74*height,.176*length,.016,MARK,.015)
    f.rod(p.at(pts[1][0],height,.0),p.at(pts[1][0]-k*.12,height,.0),.026,LAMP)


def nacelle(f,k,x,y,front,rear,r,ink=PAINT):
    # Armoured compressor, annular thermal joint, afterburner and guide rails.
    z1 = rear-1.42*r
    p = f.front((x*k,y,z1),1)
    stations = [(.82*r,front-z1+.472*r),(.98*r,front-z1+.637*r),
                (1.01*r,front-z1+.92*r),(1.03*r,-1.62*r),(.857*r,0.)]
    p.turn(stations,[GUN,ink,SKIN,GUN],n=14)
    intake(f.front((k*x,y,front),-1),.868*r,9)
    torch(f.front((k*x,y,rear),1),r,1.76*r,False)
    length = z1-front
    mid = (front+z1)*.5
    crown = f.top((k*x,y+r*.958,mid))
    crown.pad(0.,0.,r*.83,length*.773,.19*r,ink,.12*r,.062*r,EDGE,z=-.08*r)
    vent(crown.moved(0.,-length*.18,.109*r),.551*r,min(.68*r,length*.26),4)
    bars(crown.moved(0.,.229*length),.523*r,.18*r,4,MARK,z=.114*r)
    for s in (-.68,.74):
        f.rod((k*(x+.746*r),y+r*s,front+.72*r),
              (k*(x+.746*r),y+r*s,z1-.29*r),.052*r,EDGE)
    p = f.side((k*(x+r*.951),y,mid),k)
    p.pad(0,0,length*.74,r*.76,.16*r,PLATE,.127*r,.032*r,GUN,z=-.03*r)
    p.pad(k*.157*length,0,.187*length,r*.42,.056*r,DARK,.06*r,z=.122*r)
    for a in range(3):
        p.mark(k*length*(.11+.045*a),0,.017*length,r*.259,LAMP,.181*r)


def torpedo(f,k,x,y,z,r,length):
    p = f.front((k*x,y,z),1)
    p.turn([(.142*r,-length*.52),(.75*r,-length*.452),(.98*r,-length*.317),
            (r,length*.32),(.92*r,length*.45),(.675*r,length*.5)],
           [LAMP,PAINT,PLATE,GUN,EDGE],n=10)
    p.disc(.553*r,JET,length*.503,n=10)
    for i in range(4):
        q = p.moved(angle=tau*(i+.5)/4)
        q.pad(r*1.063,0,r*.75,r*.093,length*.18,GUN,z=.24*length)
    for v in (-.26,.19):
        p.turn([(r*1.036,length*v),(r*1.036,length*v+.086*r),
                (.956*r,length*v+.096*r),(.956*r,length*v)],MARK,n=10,closed=True)


def razor(f):
    sections = hull(f,[(-6.48,.104,-.095,.035),(-4.3,.424,-.27,.14),
        (-2.21,.69,-.42,.335),(-.49,.72,-.513,.358),(1.36,.833,-.497,.37),
        (3.4,.777,-.464,.382),(5.4,.595,-.32,.293),(5.99,.23,-.183,.143)])
    panels(f,sections,.5,222,((0,4),(1,3),(1,5),(5,4)))
    cockpit(f,[(-3.87,.127,.097,.225),(-2.87,.343,.142,.511),(-1.41,.481,.21,.797),
               (-.644,.405,.24,.733),(.157,.176,.18,.418)])
    ventral(f,4.14,.718,-.467,.505)
    for k in SIDES:
        # Back-swept leading edge returns to the fixed pulse cannon.
        wing(f,k,[(.4,-1.61),(2.65,.91),(3.72,1.08),(3.07,2.13),
                  (.5,4.76)],.064,.316)
        wing(f,k,[(1.1,3.8),(2.06,5.17),(1.14,5.61)],.153,.144,PLATE)
        nacelle(f,k,.983,.012,1.86,6.634,.529)
        fin(f,k,(k*.941,.247,4.651),1.69,.713,.62,.934)
        f.box((k*2.9,-.002,1.86),.443,.41,1.47,SKIN,.113,.053,EDGE)
        q = f.top((k*2.9,.207,1.83))
        q.mark(0,0,.145,.822,PAINT,.001)
        q.mark(0,.248,.085,.168,LAMP,.003)
        fin(f,k,(k*1.711,-.186,2.284),1.85,.86,2.76,.943,PLATE)
    f.fit()
    for k in SIDES: gun(f.front((2.9*k,.1,1.)),.107,1.107)


def jackal(f):
    sections = hull(f,[(-9.1,.16,-.19,.067),(-7.12,.496,-.354,.231),
        (-4.78,.74,-.45,.418),(-2.46,.92,-.65,.639),(-.95,1.11,-.72,.771),
        (1.28,1.297,-.746,.814),(3.7,1.131,-.681,.724),(5.91,.833,-.526,.521),
        (6.51,.789,-.48,.491)])
    panels(f,sections,.741,983,((1,2),(1,6),(3,3),(3,5),(5,0)))
    cockpit(f,[(-5.586,.24,.292,.467),(-4.62,.532,.332,.963),(-2.72,.635,.413,1.265),
               (-1.59,.48,.573,1.167),(-.671,.323,.63,.818)])
    ventral(f,4.915,.88,-.715,.414)
    for k in SIDES:
        tip = f.hi.x if k>0 else abs(f.lo.x)
        wing(f,k,[(.54,-2.61),(1.983,-1.21),(tip-.215,2.126),(tip,4.127),
                  (1.56,4.347),(.586,3.147)],.026,.336)
        nacelle(f,k,1.322,.107,-.872,7.416,.682)
        fin(f,k,(k*1.288,.53,4.979),2.564,1.607,.578,1.218)
        f.box((k*.651,-.089,-4.88),.476,.44,3.97,GUN,.151,.069,EDGE)
        q = f.top((k*.664,.152,-4.8))
        q.pad(0,0,.37,2.466,.145,PAINT,.113,.039,EDGE)
        for i in range(5): q.mark(0,.32+i*.142,.24,.04,MARK,.148)
        f.box((k*2.851,-.354,2.393),.56,.33,2.802,GUN,.16,.049,EDGE)
        torpedo(f,k,2.85,-.54,2.3,.178,4.41)
        fin(f,k,(k*.683,-.479,3.86),1.953,.849,2.821,1.075,PLATE)
        q = f.top((k*.646,.725,1.84))
        vent(q,.428,1.482,7)
    f.top((0,.749,1.86)).pad(0,0,.712,3.864,.214,PAINT,.195,.054,EDGE)
    crest(f.top((0,.964,.767)),.485)
    f.fit()
    for k in SIDES:
        gun(f.front((k*.72/1.1,-.05/1.1,-8.3/1.1)),.146,1.91)


def mauler(f):
    sections = hull(f,[(-5.18,.854,-.562,.371),(-4.64,1.112,-.69,.543),
        (-2.677,1.337,-.738,.69),(-1.05,1.614,-.817,.802),
        (1.29,1.733,-.91,.939),(4.19,1.68,-.87,.813),
        (6.87,1.276,-.595,.666),(7.673,.94,-.477,.474)])
    panels(f,sections,1.07,467,((0,4),(1,2),(1,6),(4,3),(4,5),(5,0)))
    cockpit(f,[(-4.974,.253,.287,.5),(-4.338,.787,.366,1.122),(-3.117,.912,.54,1.438),
               (-2.099,.819,.552,1.384),(-1.34,.653,.573,.799)])
    ventral(f,6.1,1.497,-.892,2.173)
    sight = f.front((0,-.139,-5.154))
    sight.pad(0,0,.864,.593,.209,GUN,.108,.042,EDGE)
    sight.pad(0,0,.683,.379,.065,DARK,.056,z=.2)
    sight.mark(-.105,0,.332,.193,LAMP,.271,.049)
    sight.mark(.188,0,.131,.205,JET,.272)
    for k in SIDES:
        wing(f,k,[(.79,-2.477),(2.88,-1.56),(4.354,1.027),(4.213,4.325),
                  (2.281,4.761),(1.236,5.117)],.227,.737)
        nacelle(f,k,1.753,.152,-1.37,8.438,.916,SKIN)
        fin(f,k,(k*1.923,.85,5.377),2.338,1.067,.49,.977)
        q = f.top((k*3.426,.298,2.43))
        q.pad(0,0,1.177,3.71,.295,PAINT,.281,.07,EDGE)
        vent(q.moved(0,-.927,.304),.81,1.003)
        stencil(q.moved(0,.63), "81",.447,z=.301)
        f.box((3.246*k,-.596,1.243),1.197,.383,4.19,GUN,.148,.055,EDGE)
        torpedo(f,k,3.246,-.985,1.342,.421,7.49)
        torpedo(f,k,2.439,-.843,1.017,.222,5.697)
        gun(f.front((k*.718,-.196,-5.5)),.135,1.556)
    f.box((0,1.112,2.047),1.71,.665,3.825,GUN,.365,.124,EDGE)
    q = f.top((0,1.447,2.166))
    for k in SIDES:
        q.pad(.409*k,0,.669,3.176,.289,PLATE,.175,.057,EDGE)
        vent(q.moved(.409*k,0,.288),.433,1.88)
    q.pad(0,0,.209,2.691,.27,PAINT,.076)
    f.fit()


def widow(f):
    p = f.front((0,0,-1.145))
    p.turn([(.57,-2.285),(.966,-1.847),(1.043,-1.206),
            (.941,-.422),(.797,-.183),(.578,-.165),(.45,-.427)],
           [GUN,SKIN,SKIN,PAINT,EDGE,GUN,DARK],n=18)
    p.turn([(.493,-.464),(.459,-.192),(.326,-.078),(.126,0.)],
           [GUN,LAMP,JET],n=18)
    p.disc(.117,DARK,.003,12)
    p.ring(.715,.044,LAMP,-.159,24)
    for i in range(6):
        a = tau*(i+.5)/6
        q = p.moved(angle=a)
        q.turn([(1.184,-1.182),(1.367,-.602),(.984,-.531),(.85,-1.24)],
               SKIN,4,-.352,.352,True)
        q.pad(1.748,0,1.614,.255,.897,GUN,.103,.057,EDGE,z=-1.506)
        q.pad(1.793,0,1.724,.112,.187,EDGE,z=-.633)
        q.pad(2.777,.171,.57,.914,1.152,PAINT,.115,.057,EDGE,z=-1.367)
        q.pad(2.774,.14,.327,.664,.15,DARK,.058,z=-.224)
        q.mark(2.783,.142,.146,.551,LAMP,-.065)
        q.poly([(2.63,-.31),(3.247,-.72),(3.225,.914),
                (3.083,1.41),(2.911,.711),(2.691,.64)],.542,PLATE,.04,EDGE,z=-1.036)
        q.pad(1.59,.23,1.173,.089,.193,MARK,.034,z=-1.111)
    torch(f.front((0,0,1.456),1),.756,.982,False)
    f.fit()


def raider(f,key):
    {"razor":razor,"jackal":jackal,"mauler":mauler,"widow":widow}[key](f)
    fittings(f,.289 if key=="widow" else .461,27 if key=="widow" else 29)
