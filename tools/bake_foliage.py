"""Generate the original Elysian leaf and branch mask atlas with Python + Pillow.

R carries local light, G separates stem from leaf, B adds tip warmth and
A is coverage. No photographs, external textures, or runtime dependency.
"""
from math import cos, sin, pi
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw, ImageChops


S = 512
SS = 3
UNIT = S * SS
rng = Random(1977)
rand = rng.uniform
atlas = Image.new("RGBA", (S * 4, S * 2))


def pt(p):
    return round(p.real * UNIT), round(p.imag * UNIT)


def stroke(a, b, width, shade=128, leaf=0, warmth=70):
    ink.line((pt(a), pt(b)), fill=(int(shade), leaf, warmth, 255),
             width=max(1, round(width * UNIT)))


def taper(a, b, width, shade, warmth=115, leaf=255):
    cross = (b-a)*0.5j * width / max(0.0001, abs(b-a))
    ink.polygon((pt(a-cross), pt(a+cross), pt(b)), fill=(int(shade), leaf, warmth, 255))


def leaf(a, b, shade, simple=False):
    axis = b-a
    cross = axis * 1j * rand(0.17, 0.29)
    warmth = rng.randrange(48, 246)
    for side in (-1, 1):
        outline = [a, a+0.19*axis+0.76*side*cross, a+0.42*axis+side*cross,
                   a+0.72*axis+0.67*side*cross, b]
        ink.polygon([pt(p) for p in outline], fill=(int(shade*(1+0.11*side)), 255, warmth, 255))
    if not simple:
        stroke(a, a+axis*0.85, 0.0016, min(250, shade*1.17), 248, 210)
        for t in (0.25, 0.45, 0.62):
            for side in (-1, 1):
                stroke(a+axis*t, a+axis*(t+0.13)+side*cross*(1-t)*0.8,
                       0.0008, shade*1.075, 255, 158)


def spruce():
    def shoot(a, b, val):
        stroke(a, b, 0.005, val*0.75)
        for i in range(11):
            p = a+(b-a)*i/11
            for sign in (-1, 1):
                tip = p+(b-a)*complex(rand(0.19, 0.55), sign*rand(0.089, 0.233))
                taper(p, tip, rand(0.0012, 0.0032), val*rand(0.63, 1.27), rng.randrange(10, 225))

    taper(0.5+1j, 0.5+0.04j, 0.012, 128, leaf=0)
    for i in range(12):
        for side in (-1, 1):
            t = (i+rand(-0.24, 0.42))/12
            p = complex(0.5, 0.96 - t*0.81)
            v = complex(side*(1-t)**0.64*rand(0.191, 0.331), -(1-t)**0.49*rand(0.13, 0.28))
            taper(p, p+v, 0.008*(1-t*0.65), 90, leaf=0)
            for k in range(6):
                root = p+v*(0.14+0.128*k)
                for sign in (-1, 1):
                    branch = v*complex(rand(0.15, 0.32), sign*rand(0.11, 0.27))
                    shoot(root, root+branch, 115+26*t+rand(-24, 39))
            shoot(p+v*0.62, p+v*0.94, rand(145, 182))
    shoot(0.5+0.25j, 0.502+0.079j, 177)


def aspen():
    taper(0.5+1j, 0.49+0.09j, 0.022, 115, leaf=0)
    for i in range(6):
        for sign in (-1, 1):
            t = (i+rand(0, .45))/6
            a = complex(0.5-0.01*t, .94-t*.76)
            v = complex(sign*rand(.28,.39)*(1-t)**.5, -rand(.07,.22)*(1-t)**.55)
            taper(a, a+v, .011, 112, leaf=0)
            for k in range(6):
                p = a+v*(.14+k*.15)
                vec = v*complex(.14, (-1)**k*rand(.13,.41))
                stroke(p,p+vec,.004,131)
                scale = rand(.052,.09)
                for sign2 in (-1, 1):
                    tip = p+vec+v/abs(v)*complex(.81,.59*sign2)*scale
                    leaf(p+vec*.83,tip,rand(96,198)*(0.85+0.17*t))
                leaf(p+vec*.42,p+vec*.42+vec/abs(vec)*scale,rand(116,211))
    for i in range(7):
        a = complex(.49,.12+rand(0,.15))
        leaf(a, a+complex(rand(-.09,.09),-rand(.065,.10)),rand(147,201))


def fern():
    taper(.5+1j,.5+.02j,.018,208,215)
    for n in range(24):
        for side in (-1,1):
            t = (n+rand(-.14,.14))/24
            p = complex(.5, .92-.88*t)
            v = complex(side*(.19+.293*sin((.13+t)*pi))*(1-t)**.58*rand(.92,1.04), -.087*(1-t)**.6)
            shade = rand(103,173)*(1+t*.15)
            taper(p,p+v,.014,shade+32,177)
            for i in range(20):
                base = p+v*i/20
                for sign in (-1,1):
                    tip = base+v*complex(rand(.048,.107),sign*rand(.04,.078))
                    taper(base,tip,.009, shade*rand(.81,1.15),rng.randrange(40,213))


def fir_crown(x=.5, y=1., span=.43, height=.983, brightness=1.):
    # Asymmetric whorls leave sky between the trailing tips when projected
    # onto a very small screen footprint. Light is continuous across the crown.
    toe = complex(x,y)
    lean = rand(-.039,.044)*span
    tip = toe + complex(lean,-height)
    taper(toe,tip,span*.079,114*brightness,leaf=0)
    for i in range(20):
        u=(i+rand(-.18,.27))/20
        reach=span*(1-u)**.674*(.736+min(.264,u*1.4))
        for sign in (-1,1):
            t=.224+u*.749+rand(-.015,.016)
            p=toe+(tip-toe)*t
            v=complex(sign*reach*rand(.54,1.02),(.091-.106*u)*height*rand(.53,1.22))
            taper(p,p+v,span*(.029-.017*u),79,leaf=0)
            for n in range(15):
                f=(n+.1)/15
                a=p+v*f
                w=(.22+.817*(1-f))*(1-u)**.57
                for j in (-1,1,1):
                    q=a+complex(sign*rand(.048,.248)*span,rand(.018,.075)*height*j)*w
                    val=(109+52*u+37*f+rand(-43,47))*brightness
                    taper(a,q,span*rand(.023,.101)*w,val,rng.randrange(49,203))
                    for twig in (-1,1):
                        b=a+(q-a)*rand(.41,.89)
                        apex=b+(q-a)*complex(.72,twig*.61)
                        taper(b,apex,span*rand(.007,.03)*w,min(246,val*rand(.88,1.21)),154)
    taper(toe+(tip-toe)*.88,tip,span*.027,173)


def aspen_crown(x=.5,y=1.,span=.42,height=.976,brightness=1.):
    toe=complex(x,y)
    taper(toe,toe-height*.85j,span*.079,151*brightness,leaf=0)
    for i in range(41):
        angle=i*2.399
        edge=rand(.02,1)**.5
        a=toe+complex(.736*span*edge*cos(angle),height*(.256*edge*sin(angle)-.61))
        taper(complex(x,a.imag+.268*height),a,span*.019,156*brightness,leaf=0)
        base=(108+105*(y-a.imag))*brightness
        for n in range(46):
            theta=rand(0,2*pi)
            p=a+complex(span*1.74*cos(theta),height*sin(theta))*rand(.017,.106)
            leaf(p,p+complex(span*rand(-.161,.161),height*rand(-.057,.042)),base*rand(.68,1.19),True)


def feather():
    """Slender pendant shoots for a spruce's trailing tips."""
    taper(.5+1j,.5+.043j,.031,125,leaf=0)
    for i in range(13):
        for side in (-1,1):
            t=(i+rand(-.31,.31))/13
            p=complex(.5,.925-t*.838)
            v=complex(side*rand(.12,.383)*(1.-t)**.49,-rand(.082,.216)*(1.-t)**.42)
            taper(p,p+v,.014,127,leaf=0)
            for k in range(17):
                a=p+v*(k/17)
                for sign in (-1,1):
                    q=a+v*complex(rand(.048,.337),sign*rand(.101,.324))
                    taper(a,q,rand(.0024,.0068),rand(110,214),rng.randrange(72,233))
    for j in range(20):
        a=complex(.5,.253-j*.011)
        for side in (-1,1):
            taper(a,a+complex(rand(.025,.073)*side,-rand(.024,.068)),.005,rand(144,221))


def willow():
    """Hanging sprays with smaller leaflets at the outer edge of the canopy."""
    taper(.5+1j,.5+.072j,.014,142,leaf=0)
    for i in range(10):
        for side in (-1,1):
            t=(i+rand(-.1,.3))/10
            a=complex(.5,.976-.89*t)
            v=complex(side*rand(.144,.351)*(1-t)**.516,rand(-.189,-.04))
            stroke(a,a+v,.006,114)
            for j in range(6):
                p=a+v*(j+1)/6
                for sign in (-1,1):
                    tip=p+complex(side*rand(.031,.084),rand(.022,.106)*sign)
                    leaf(p,tip,rand(103,201))
    leaf(.5+.13j,.483+.024j,177)


def tussock():
    for _ in range(68):
        x=rand(.127,.873)
        height=rand(.37,.95)*(1-abs(x-.5))
        skew=rand(-.13,.13)+(x-.5)*.24
        light=rand(110,225)
        root=complex(x,.99)
        width=rand(.0057,.0164)
        for i in range(1,7):
            t=i/6
            pt1=complex(x+skew*t*t,.99-height*t)
            stroke(root,pt1,width*(1-t*.89),light*(.44+.56*t),255,171)
            root=pt1


for tile, func in enumerate([spruce, aspen, fern, fir_crown, aspen_crown, tussock,
                             feather, willow]):
    image = Image.new("RGBA", (UNIT, UNIT))
    ink = ImageDraw.Draw(image)
    func()
    # A gutter keeps hardware-generated mipmaps from borrowing adjacent leaves.
    gutter = 16
    image = image.resize((S-2*gutter, S-2*gutter), Image.Resampling.LANCZOS)
    atlas.paste(image, ((tile%4)*S + gutter, (tile//4)*S + gutter))

atlas.save(Path(__file__).resolve().parents[1] / "assets/textures/explore/leaf_sprays.png")


# Additional walking-distance plants. Green identifies photosynthetic tissue,
# blue distinguishes dry stalks, leaf tips and pale silky awns.
def rachis(a, b, spread, pale=196):
    """The open, arching panicle of a ripening meadow grass."""
    taper(a, b, .009, 157, 145)
    for k in range(8):
        t = .05 + k * .119
        root = a + (b-a)*t
        for sign in (-1, 1):
            delta = (b-a)*complex(.13, spread*sign*(1-t)*rand(.36, 1.))
            stem = root+delta
            stroke(root, stem, .0029, pale, 245, 186)
            for s in (-1, 1):
                bud = stem+(b-a)*complex(rand(.042,.073), .033*s)
                taper(stem, bud, .012, rand(154,228), 242)
                taper(bud, bud+(bud-stem)*.84, .0031, 226, 253)


def grasses(dry=False):
    for i in range(68 if not dry else 53):
        root=complex(rand(.096,.904),1.)
        tilt=(root.real-.5)*.37 + rand(-.11,.11)
        h=rand(.24,.96)*(1.-abs(root.real-.5)*1.13)
        width=rand(.0061,.0161)
        curl=rand(.024,.23)
        twist=rand(-.078,.078)
        warmth=rng.randrange(135,226) if dry else rng.randrange(21,167)
        shade=rand(82,182)
        a=root
        for j in range(12):
            t=(j+1)/12
            b=root+complex(tilt*t*t+twist*t,-h*t-curl*sin(t*pi))
            stroke(a,b,width*max(.041,1-t**1.46),shade*(.31+.93*t),255,warmth)
            a=b
        if dry and i%9 == 0:
            end=a+complex(tilt*.23,-rand(.082,.154))
            rachis(a,end,.36)
    # A shorter weft of fallen stems covers the bare base of the tuft.
    for i in range(38):
        x=rand(.09,.91)
        a=complex(x,.998)
        tip=complex(.5+(x-.5)*.92+rand(-.13,.13),rand(.71,.96))
        knee=a*.41+tip*.59-.051j
        stroke(a,knee,rand(.005,.013),rand(69,145),255,rng.randrange(68,204))
        taper(knee,tip,.008,rand(78,153),164)


def sorrel():
    """Triplets of folded, notched heart-shaped wood sorrel leaflets."""
    for i in range(32):
        angle=i*2.39996
        p=.5+.5j+complex(cos(angle),sin(angle))*(.385-i*.01)*rand(.77,1.03)
        scale=rand(.045,.126)
        stem=p+complex(.037,.081)
        stroke(stem,p,.003,106,223)
        for k in range(3):
            phi=angle+2*pi*k/3
            axis=complex(cos(phi),sin(phi))*scale
            light=rand(101,206)
            for sign in (1,-1):
                wing=[p]
                for j in range(15):
                    u=j/14
                    v=complex(.81*sin(u*pi*.75)+u*.28,.43*sin(u*pi)**.73*sign)
                    wing.append(p+v*axis)
                ink.polygon([pt(v) for v in wing],fill=(int(light*(1+sign*.16)),255,91,255))
                for u in (.31,.5,.68):
                    stroke(p+axis*u,p+axis*complex(u+.18,sign*.28),.0014,light*1.14,255,162)
            taper(p,p+axis*.93,.004,light*1.21,174)


def toothed_leaf(a,b,light):
    """Each serration follows an individual vein on an ovate birch leaf."""
    axis=b-a
    cross=axis*1j*rand(.28,.39)
    warmth=rng.randrange(44,211)
    for sign in (-1,1):
        wing=[a]
        for j in range(1,17):
            t=j/17
            r=sin(t*pi)**.72*(1.38-.81*t)*(.93 if j%2 else 1.064)
            wing.append(a+axis*t+cross*sign*r)
        wing.append(b)
        ink.polygon([pt(v) for v in wing],fill=(int(light*(1.+sign*.154)),255,warmth,255))
        for k in (3,6,9,12):
            stroke(a+axis*((k-2)/17),wing[k],.0019,light*1.12,242,179)
    taper(a,a+axis*.93,.0041,min(250,light*1.23),205)


def birch(wide=False):
    for i in range(6):
        t=i/6
        a=complex(.5+.037*sin(i*.88),1.-.895*t)
        b=complex(.5+.037*sin((i+1)*.88),1.-.895*(i+1)/6)
        stroke(a,b,.013-.01*t,104)
        for sign in (-1,1):
            root=a+(b-a)*rand(.01,.27)
            tip=root+complex(sign*rand(.171,.353)*(1-t)**.52,-rand(.026,.176))
            taper(root,tip,.009,109,leaf=0)
            for j in range(6 if wide else 4):
                u=(j+1)/6
                p=root+(tip-root)*u
                direction=complex(sign*rand(.21,.89),rand(-.9,.95) if wide else rand(-1.,.51))
                limb=direction/(abs(direction)+.04)*rand(.091,.157)
                base=p+limb*.25
                stroke(p,base,.0027,110)
                toothed_leaf(base,p+limb,rand(94,198))
    for j in range(3):
        a=.49+.179j
        toothed_leaf(a,a+complex(rand(-.114,.114),-rand(.069,.15)),rand(149,184))


def cushions():
    """Dense, springy moss interrupted by small trails of copper leaf litter."""
    for i in range(318):
        theta=rand(0,2*pi)
        p=.5+.5j+complex(cos(theta),sin(theta))*rand(.04,.365)
        r=rand(.012,.065)
        s=rand(51,184)
        for k in range(13):
            phi=k*2.39996
            q=p+complex(cos(phi),sin(phi))*r
            taper(p,q,r*.39,s*rand(.77,1.23),rng.randrange(58,191))
    for i in range(14):
        angle=rand(0,2*pi)
        p=.5+.5j+complex(cos(angle),sin(angle))*rand(.031,.379)
        axis=complex(rand(-.14,.14),rand(-.079,.081))
        # Curled leaves expose a darker back and a thin amber vein.
        shade=rand(111,173)
        for side in (-1,1):
            wing=[p]
            for j in range(1,11):
                t=j*.1
                width=sin(pi*t)**.73*(.38 if j%2 else .289)
                wing.append(p+axis*complex(t,width*side))
            ink.polygon([pt(v) for v in wing],fill=(int(shade*(1.+side*.23)),255,246,255))
        stroke(p,p+axis*.93,.005,shade*1.36,255,229)


def pinna():
    """An individual pinnate frond, wider at the stem and with fine lobes."""
    taper(.5+1j,.5+.021j,.018,210,164)
    for i in range(19):
        for side in (-1,1):
            u=(i+rand(-.15,.15))/19
            root=complex(.5,.94-u*.876)
            axis=complex(side*rand(.315,.439)*(1-u)**.49,-(.079+.151*u)*(1-u)**.57)
            taper(root,root+axis,.019,165,163)
            for k in range(12):
                p=root+axis*k/12
                for s in (-1,1):
                    q=p+axis*complex(.075, .101*s*(1.-k*.045))
                    taper(p,q,.021,rand(82,191),rng.randrange(76,181))


def seedhead():
    # A single connected ear is narrow enough for a blade of grass. Extra
    # thickness in the veins keeps them connected through the first mip levels.
    stroke(.5+1j,.5+.093j,.031,156,255,124)
    for i in range(10):
        for sign in (-1,1):
            t=(i+(.5 if sign>0 else 0))/10
            a=complex(.5,.91-.731*t)
            b=a+complex(sign*rand(.211,.424)*(1.-t*.72),-rand(.076,.124))
            stroke(a,b,.014,151,255,159)
            for u in (.38,.72,1.):
                q=a+(b-a)*u
                axis=complex(sign*rand(.024,.068),-rand(.059,.101))
                taper(q,q+axis,.047,rand(144,211),rng.randrange(178,231))
                taper(q+axis*.52,q+axis*1.72,.009,211,247)
    taper(.5+.18j,.5+.041j,.038,193,241)


def bake_meadow():
    global ink
    rng.seed(396156)
    tiles=(grasses, lambda: grasses(True), sorrel, birch,
           cushions, pinna, seedhead, lambda: birch(True))
    meadow=Image.new("RGBA",(S*4,S*2))
    for i,func in enumerate(tiles):
        layer=Image.new("RGBA",(UNIT,UNIT))
        ink=ImageDraw.Draw(layer)
        func()
        tile=layer.resize((S-32,S-32),Image.Resampling.LANCZOS)
        meadow.paste(tile,((i%4)*S+16,(i//4)*S+16))
    meadow.save(Path(__file__).resolve().parents[1] / "assets/textures/explore/meadow_sprays.png")


bake_meadow()


def bark_map():
    """Tileable relief. R is spruce plates, G is aspen lenticels, B is lichen."""
    rng.seed(6886)
    size=1024
    pine=Image.new("L",(size,size),63)
    aspen_wood=Image.new("L",(size,size),156)
    moss=Image.new("L",(size,size),8)
    wood=ImageDraw.Draw(pine)
    silver=ImageDraw.Draw(aspen_wood)
    lichen=ImageDraw.Draw(moss)

    def wrap(x,y,extent):
        # Repeat any stroke that meets either seam.
        for a in (-size,0,size):
            for b in (-size,0,size):
                if -extent<x+a<size+extent and -extent<y+b<size+extent:
                    yield x+a,y+b

    def lattice(n):
        values=[rng.randrange(256) for _ in range(n*n)]
        grid=Image.new("L",(n*3,n*3))
        grid.putdata([values[x%n+n*(y%n)] for y in range(n*3) for x in range(n*3)])
        return grid.resize((size*3,size*3),Image.Resampling.BICUBIC).crop(
            (size,size,size*2,size*2))

    # Vertically staggered scales grow on top of a fissured inner layer.
    # Their ends split open at different heights and curl along one edge.
    for count,rows,low,high in [(39,9,83,151),(61,15,104,181)]:
        pitch=size/count
        for i in range(count):
            for j in range(rows):
                cx=(i+rand(-.14,.18))*pitch
                cy=(j+rand(-.51,.51))*size/rows
                w=rand(.38,.78)*pitch
                h=rand(.42,1.08)*size/rows
                lean=rand(-7,7)
                shade=rng.randrange(low,high)
                def point(t,edge):
                    bend=sin(.119*i+t*3.1)*w*.19 + lean*t
                    return (bend+edge*w*(1-.59*abs(t)**3),h*t)
                contour=[point((k/9-1)*sign,sign*rand(.66,1.24))
                         for sign in (-1,1) for k in range(19)]
                rift=[point(t,rand(-.14,.11)) for t in [-.93,-.79,-.56,-.39,-.08,.14,.29]]
                for x,y in wrap(cx,cy,h+9):
                    a=[(x+u,y+v) for u,v in contour]
                    wood.polygon(a,fill=shade,outline=62)
                    wood.line(a[1:19],fill=shade+35,width=2)
                    wood.line(a[23:34],fill=shade-44,width=2)
                    wood.line([(x+u,y+v) for u,v in rift],fill=shade-59,width=1)
    # Paper bark has pale peeling lenticels and curved scars below branches.
    for i in range(2470):
        cx,cy=rand(0,size),rand(0,size)
        w,h=rand(2,18),rand(.4,1.56)
        dark=rng.randrange(49,151)
        knot=i%167 == 0
        if knot:
            w,h=rand(26,61),rand(10,27)
            dark=38
        for x,y in wrap(cx,cy,w+8):
            if knot:
                for j in range(4):
                    width=w*(1.+j*.22)
                    band=[(x+width*t/18,y-h*(1.-abs(t)/18)**1.59+j*.21*h) for t in range(-18,19)]
                    silver.line(band,fill=52+29*j,width=4-j)
                silver.ellipse((x-.27*w,y-h*.51,x+.23*w,y+h*.68),fill=23)
                silver.arc((x-.43*w,y-h*.83,x+.43*w,y+h*.78),1,175,fill=225,width=2)
            else:
                trace=[(x-w,y-h),(x-w*.37,y),(x+w*.64,y-h*.27),(x+w,y+1.)]
                silver.line(trace,fill=dark,width=2)
                silver.line([(u,v+2) for u,v in trace],fill=216,width=1)
    # Pale shelf lichens have scalloped lobes and concentrate in patches.
    for i in range(340):
        cx,cy=rand(0,size),rand(0,size)
        for j in range(26):
            angle=rand(0,2*pi)
            px,py=cx+cos(angle)*rand(1,28),cy+sin(angle)*rand(1,37)
            r=rand(.8,5.2)
            green=rng.randrange(87,222)
            for x,y in wrap(px,py,r+1):
                lichen.ellipse((x-r,y-r,x+r,y+r),fill=green,outline=244)
    grain=lattice(843)
    chips=lattice(241)
    shade=lattice(19)
    for layer in (pine,aspen_wood):
        layer.paste(Image.blend(layer,Image.blend(grain,chips,.41),.23))
    pine=Image.blend(pine,ImageChops.add(pine,shade,1.04,-116),.26)
    pine=Image.blend(pine,ImageChops.add(chips,pine,1.92,0),.23)
    aspen_wood=Image.blend(aspen_wood,ImageChops.add(aspen_wood,shade,1.55,-31),.29)
    moss=Image.blend(moss,Image.blend(chips,shade,.54),.42)
    return Image.merge("RGB",(pine,aspen_wood,moss))


bark_map().save(Path(__file__).resolve().parents[1] / "assets/textures/explore/bark_relief.png")
