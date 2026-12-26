// Orbital weather material for the Helion gas giants.
// c++ -O3 -std=c++17 tools/giant_weather.cpp -lz -o /tmp/giant_weather
// /tmp/giant_weather assets/textures/shear.png 2048
// Coordinates cover two by one radians / pi. Longitude wraps and the wind
// vanishes at both poles. No photographs, reference textures or GPU required.
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <thread>
#include <vector>
#include <zlib.h>

using namespace std;
constexpr double tau = 6.283185307179586;
constexpr int grid = 768;
using byte_t = unsigned char;
using bytes = vector<byte_t>;
struct Vec {
    double x = 0, y = 0;
    Vec operator+(Vec b) const { return {x + b.x, y + b.y}; }
    Vec operator*(double s) const { return {x*s, y*s}; }
};
inline double sat(double x) { return clamp(x, 0., 1.); }
inline double s_curve(double x) { x = sat(x); return x*x*(3-2*x); }
inline double blend(double a, double b, double x) { return a+(b-a)*x; }
inline double wrap(double x) { return x-2*floor(.5*x); }
inline double grain(unsigned x, unsigned y, uint32_t seed) {
    uint32_t v = x*1176383137u + y*15731u + seed*19717u;
    v ^= v >> 15;
    v *= 2246822519u;
    v ^= v >> 13;
    v *= 3266489917u;
    v ^= v >> 16;
    return v * (2./4294967296.)-1.;
}
inline double noise(Vec p, int turns, double rise, unsigned seed) {
    double x = wrap(p.x)*turns, y = p.y*rise;
    int i = int(x), j = int(floor(y)), k = i+1 == turns*2 ? 0 : i+1;
    double a = s_curve(x-i), b = s_curve(y-j);
    return blend(blend(grain(i,j,seed),grain(k,j,seed),a),
                 blend(grain(i,j+1,seed),grain(k,j+1,seed),a),b);
}
struct Eddy { double x, y, a, b, spin; };
vector<Vec> flow(2*grid*grid);
vector<Eddy> storms;
double potential(Vec p) {
    double phi = 0., strength = .00043;
    for(int k=0;k<6;k++) {
        const int n = 8<<k;
        phi += strength*noise(p, n, n*1.6, 12+k*4);
        strength *= .29;
    }
    return phi;
}
void wind_map() {
    // Primary anticyclones and their much smaller trailing cells.
    storms = {{.824,.626,.116,.044,-8.7}, {1.778,.403,.067,.028,8.5},
              {.42,.292,.061,.038,9.3}, {1.137,.728,.043,.027,-11.8},
              {.904,.494,.032,.018,8.2},{1.335,.258,.049,.024,-10.5}};
    for(int i=0;i<570;i++) {
        double x = grain(i,2,270)+1., y = .5+.418*grain(i,4,271);
        double b = .0018+.0148*pow(.5+.5*grain(i,7,271),4.6);
        double a = b*(1.14+1.39*abs(grain(i,3,677)));
        double spin = (4.55+3.97*grain(i,4,493))*(grain(i,10,9)>.0?-1.:1.);
        bool intersects = false;
        for(auto s : storms) {
            double xx = (wrap(x-s.x+1.)-1.)/(s.a+a), yy = (y-s.y)/(s.b+b);
            if(xx*xx+yy*yy<1.38) { intersects = true; break; }
        }
        if(!intersects) storms.push_back({x,y,a,b,spin});
    }
    for(int j=0;j<grid;j++) for(int i=0;i<2*grid;i++) {
        Vec p{double(i)/grid,double(j)/(grid-1)};
        const double e = .5/grid, latitude = (p.y-.5)*tau;
        double jet = .071*sin(4*latitude-.7) + .028*sin(13*latitude+.31)
                   + .008*sin(28*latitude+.8*sin(latitude*4));
        // Rotating the gradient of a scalar stream function by pi/2 makes
        // the analytic disturbance divergence free before sampling.
        double u = (potential(p+Vec{0,e})-potential(p+Vec{0,-e}))/(2*e);
        double v = (potential(p+Vec{-e,0})-potential(p+Vec{e,0}))/(2*e);
        flow[j*grid*2+i] = {jet+u, v};
    }
    for(auto s : storms) {
        int row = int(s.y*grid), col = int(s.x*grid);
        int rx = int(s.a*grid*3.4)+2, ry = int(s.b*grid*3.4)+2;
        for(int j=max(0,row-ry);j<=min(grid-1,row+ry);j++) for(int i=col-rx;i<col+rx;i++) {
            double x = (double(i)/grid-s.x)/s.a, y = (double(j)/(grid-1)-s.y)/s.b;
            double tilt = .14*sin(113*s.x)+.077*sin(48*s.y);
            double bend = tilt*x+.064*x*x*cos(37*s.x);
            y += bend;
            double r2 = x*x+y*y;
            double swirl = s.spin*(.62+1.67*r2)*exp(-1.35*r2);
            Vec &w = flow[j*grid*2+(i+grid*2)%(grid*2)];
            // Attenuate crosswinds at the core of long-lived storms.
            w = w*(1.-.86*exp(-1.4*r2))+Vec{-s.a*y*swirl,s.b*(x+y*(tilt+.128*x*cos(37*s.x)))*swirl};
        }
    }
    for(int j=0;j<grid;j++) {
        double attenuation = s_curve(double(min(j,grid-1-j))/(grid*.082));
        for(int i=0;i<grid*2;i++) {
            Vec &w = flow[j*grid*2+i];
            w = w*attenuation;
        }
    }
}
inline Vec wind(Vec p) {
    double x = wrap(p.x)*grid, y = sat(p.y)*(grid-1);
    int i = int(x), j = min(int(y),grid-2), k = i+1==grid*2 ? 0 : i+1;
    const Vec *r = flow.data()+j*grid*2;
    double u = x-i, v = y-j;
    Vec top = r[i]*(1-u)+r[k]*u, bottom = r[i+grid*2]*(1-u)+r[k+grid*2]*u;
    return top*(1-v)+bottom*v;
}

double cloud(Vec p) {
    // Backward midpoint advection. Fresh convective plumes are injected at
    // three different ages to retain filaments even in the persistent vortices.
    Vec q = p;
    double pigment = 0., polar = s_curve((.490-abs(p.y-.5))/.135);
    constexpr double dt = -1./30;
    for(int s=0;s<30;s++) {
        q = q + wind(q+wind(q)*(.5*dt))*dt;
        if(s==4 || s==13 || s==22) {
            pigment += noise(q,25,142.,89+s)*.039 + noise(q,105,334.,91+s)*.032;
        }
    }
    double v = q.y + .009*noise(q,5,18,21) + .003*noise(q,17,50,24);
    double lat = (v-.5)*tau;
    double jet = .115*sin(lat*4.2+1.6) + .107*sin(lat*9.3+.49*sin(lat*4.1))
               + .044*sin(lat*16+.38)+.031*sin(lat*37);
    double belt = .103*noise({q.x,v},3,63.,36)+.047*noise(q,11,214.,38)
                + .021*noise(q,22,472.,39);
    double whorl = .045*noise(q,44,55.,52)+.034*noise(q,99,214.,53)+.017*noise(q,363,664.,54);
    double fine = .016*noise(p,712,1442.,55);
    double layer = .53*noise(q,22,187.,65)+.39*noise(q,75,279.,68);
    double fronts = s_curve((layer+.4)*1.32);
    double val = .50+jet+belt+whorl+pigment+fine+.048*(fronts-.47);
    // The top caps are deliberately nearly uniform. Longitudinal variation
    // vanishes at the singularities where all meridians share a point.
    return sat(blend(.49+.057*cos(lat*18.),val,polar));
}
void u32(bytes &buf, uint32_t n) {
    for(int i=24;i>=0;i-=8) buf.push_back(byte_t(n>>i));
}
void chunk(bytes &result,const char *name,const bytes &body) {
    u32(result,uint32_t(body.size()));
    const auto offset = result.size();
    result.insert(result.end(),name,name+4);
    result.insert(result.end(),body.begin(),body.end());
    u32(result,uint32_t(crc32(0,result.data()+offset,uInt(body.size()+4))));
}
int main(int argc,char **argv) {
    if(argc!=3) return 1;
    int h=atoi(argv[2]), w=h*2;
    if(h<128 || h>4096) return 2;
    ofstream output(argv[1],ios::binary);
    if(!output) { perror(argv[1]); return 5; }
    wind_map();
    double seam = 0.;
    for(int i=0;i<=h;i+=2)
        seam = max(seam,abs(cloud({0.,double(i)/h})-cloud({2.,double(i)/h})));
    printf("%zu vortices, periodic seam %.8g, %d x %d pixels\n",storms.size(),seam,w,h);
    if(seam>1.e-6) return 3;
    bytes raw(h*(w+1));
    atomic_int next{0};
    auto worker = [&](){
        for(;;) {
            int y = next++;
            if(y>=h) return;
            int k = y*(w+1);
            raw[k++] = 1; // PNG Sub filter for smooth bands
            int previous = 0;
            for(int x=0;x<w;x++) {
                Vec p{(x+.5)/h,(y+.5)/h};
                int sample = int(cloud(p)*255.+.5);
                raw[k++] = byte_t(sample-previous);
                previous = sample;
            }
        }
    };
    thread second(worker);
    worker();
    second.join();
    bytes png{137,80,78,71,13,10,26,10}, info;
    u32(info,w);
    u32(info,h);
    info.insert(info.end(),{8,0,0,0,0});
    chunk(png,"IHDR",info);
    uLongf len = compressBound(raw.size());
    bytes zipped(len);
    if(compress2(zipped.data(),&len,raw.data(),raw.size(),8)!=Z_OK) return 4;
    zipped.resize(len);
    chunk(png,"IDAT",zipped);
    chunk(png,"IEND",{});
    output.write(reinterpret_cast<const char*>(png.data()),png.size());
    output.close();
    if(!output) { perror(argv[1]); return 6; }
    return 0;
}
