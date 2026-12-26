// Manufacture a tile of relief data in linear light. R = machining striations,
// G = sintered / painted coating, B = impact and abrasion, .5 at rest.
// c++ -std=c++17 -O3 tools/hull_finish.cpp -lz -o /tmp/hvfinish
// /tmp/hvfinish assets/textures/hull_finish.png
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <vector>
#include <zlib.h>

namespace {
constexpr int N=1024;
constexpr double tau=6.283185307179586;
using data_t=std::vector<unsigned char>;
double clamp(double x) { return std::clamp(x,0.,1.); }
double shape(double t) { t=clamp(t); return t*t*(3.-2.*t); }
double lerp(double a,double b,double t) { return a+(b-a)*t; }
unsigned int hash(unsigned int v) {
    v ^= v>>16; v*=0x7feb352du; v^=v>>15; v*=0x846ca68bu; return v^(v>>16);
}
unsigned int key=55017;
double random_unit() { return hash(++key)/4294967296.; }
double field(double x,double y,int sx,int sy,unsigned int salt) {
    x*=sx; y*=sy;
    int a=int(floor(x)),b=int(floor(y));
    auto at=[=](int i,int j) {
        return hash(((i+sx)%sx+65537u*((j+sy)%sy))^salt)/2147483648.-1.;
    };
    double u=shape(x-a),v=shape(y-b);
    return lerp(lerp(at(a,b),at(a+1,b),u),lerp(at(a,b+1),at(a+1,b+1),u),v);
}
// Fold individual tracks over the periodic boundary. Each contact presses
// in the centre and pushes displaced material up into a narrow outer lip.
double scars[N*N];
void imprint(double cx,double cy,double r,double depth) {
    for(int y=int(floor(cy-r*1.6));y<=cy+r*1.6;y++) {
        for(int x=int(floor(cx-r*1.6));x<=cx+r*1.6;x++) {
            double q=hypot(cx-x,cy-y)/r;
            double v=depth*(-shape((1.-q)*1.5)+.46*shape(1.-fabs(q-1.11)*2.5));
            double &dst=scars[((y+N)%N)*N+(x+N)%N];
            if(std::abs(v)>std::abs(dst)) dst=v;
        }
    }
}
void wear() {
    for(int i=0;i<165;i++) {
        double x=random_unit()*N,y=random_unit()*N;
        double a=i%4==0?random_unit()*tau:.17*(random_unit()-.5);
        double l=4+168.*pow(random_unit(),3.),bend=(random_unit()-.5)*.003;
        double w=.56+1.33*pow(random_unit(),2.);
        double strength=.25+.75*random_unit();
        int n=1+int(5.*pow(random_unit(),3.));
        for(int k=0;k<n;k++) {
            double base=(random_unit()-.5)*14., start=l*.17*random_unit();
            for(double d=start;d<l;d+=.42) {
                double offset=base+bend*d*d;
                double z=shape((d-start)*.26)*shape((l-d)*.09);
                imprint(x+d*cos(a)-offset*sin(a),y+d*sin(a)+offset*cos(a),
                        w*(.76+.35*z),z*strength*(.68+.32*random_unit()));
            }
        }
    }
    for(int i=0;i<4700;i++) {
        double x=random_unit()*N,y=random_unit()*N;
        double spread=field(x/N,y/N,9,9,1879);
        if(spread<-.24) continue;
        double size=.64+2.6*pow(random_unit(),8.);
        imprint(x,y,size,.26+.6*random_unit());
    }
}
void word(data_t& buf,uint32_t n) {
    for(int i=24;i>=0;i-=8) buf.push_back(static_cast<unsigned char>(n>>i));
}
void chunk(data_t& out,const char* tag,const data_t& data) {
    word(out,uint32_t(data.size()));
    const auto offset=out.size();
    out.insert(out.end(),tag,tag+4);
    out.insert(out.end(),data.begin(),data.end());
    word(out,uint32_t(crc32(0,out.data()+offset,uInt(data.size()+4))));
}
}
int main(int argc,char** argv) {
    if(argc!=2) return 1;
    wear();
    data_t raw;
    raw.reserve(N*(N*3+1));
    int cuts=0;
    for(int y=0;y<N;y++){
        raw.push_back(0);
        for(int x=0;x<N;x++) {
            double u=(x+.5)/N,v=(y+.5)/N;
            double fine=field(u,v,N,N,2437);
            double bend=v+.00057*field(u,v,4,23,813);
            double roll=.43*field(u,bend,5,940,753)+.21*field(u,bend,18,410,535)
                       +.14*field(u,bend,9,113,619)+.18*field(u,bend,2,37,873)+.35*fine;
            double spray=.22*field(u,v,5,5,524)+.16*field(u,v,18,18,681)
                        +.16*field(u,v,67,67,971)+.35*field(u,v,282,282,441)+.57*fine;
            double impact=scars[y*N+x];
            if(impact<-.35) cuts++;
            for(double t:{.5+.54*roll,.5+.48*spray,.5+.50*impact})
                raw.push_back(static_cast<unsigned char>(std::lround(255.*clamp(t))));
        }
    }
    data_t out{137,80,78,71,13,10,26,10},info;
    word(info,N);word(info,N);
    info.insert(info.end(),{8,2,0,0,0});
    chunk(out,"IHDR",info);
    uLongf len=compressBound(raw.size());
    data_t zipped(len);
    if(compress2(zipped.data(),&len,raw.data(),raw.size(),8)!=Z_OK) return 2;
    zipped.resize(len);
    chunk(out,"IDAT",zipped);
    chunk(out,"IEND",{});
    std::ofstream file(argv[1],std::ios::binary);
    file.write(reinterpret_cast<const char*>(out.data()),out.size());
    file.close();
    printf("%d x %d, %d scored texels, %zu bytes\n",N,N,cuts,out.size());
    return !file || cuts<400 || cuts>68000;
}
