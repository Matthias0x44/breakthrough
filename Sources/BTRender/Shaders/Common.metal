// Shared by every renderer. Each library compiles this file followed by its own (see shaderLibrary in GPUSupport.swift).
#include <metal_stdlib>
using namespace metal;

struct Vertex { float3 pos; float3 normal; float4 pigment, edgeDistance; };
// materialOrigin places the part's local origin in its owner's rest pose (see Instance in Drawing.swift).
struct Instance { float4x4 model; float4 materialOrigin; };
struct World {
    float4 position [[position]];
    float3 world, normal;
    // Rest-pose position and part-local position, so surface detail travels with a moving part.
    float3 material, local;
    // Planar texture coordinates in the rest pose, and their axes turned into world space.
    float2 tex;
    float3 materialNormal [[flat]], tangentU [[flat]], tangentV [[flat]];
    float4 pigment, edgeDistance;
};
struct Screen { float4 position [[position]]; float2 uv; };
float hash21(float2 p) {
    float3 q=fract(float3(p.xyx)*float3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z);
}
float noise(float2 p) {
    float2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash21(i),hash21(i+float2(1,0)),f.x),
               mix(hash21(i+float2(0,1)),hash21(i+1.),f.x),f.y);
}
float fbm(float2 p) {
    float sum=0.,a=.56;
    for(int i=0;i<4;++i){ sum+=a*noise(p); p=float2(.80*p.x-.60*p.y,.60*p.x+.80*p.y)*2.05+13.2; a*=.49; }
    return sum;
}
vertex Screen screenVertex(uint id [[vertex_id]]) {
    float2 p=float2((id<<1)&2,id&2); Screen o; o.position=float4(p*2.-1.,0,1);
    o.uv=float2(p.x,1.-p.y); return o;
}
// Places a mesh vertex in the world and on screen, with the rest-pose data the material patterns need.
World placeWorld(Vertex a,Instance k,float4x4 vp,float2 viewport) {
    World o;
    float4 w=k.model*float4(a.pos,1);
    o.world=w.xyz; o.normal=(k.model*float4(a.normal,0)).xyz;
    o.local=a.pos; o.material=a.pos+k.materialOrigin.xyz; o.materialNormal=a.normal;
    o.pigment=a.pigment; o.edgeDistance=a.edgeDistance;
    // Project the material tiles along the face's dominant rest-pose axis. Faces are flat, so the choice holds per face.
    float3 axes=abs(a.normal),u=float3(1,0,0),t=float3(0,1,0);
    if(axes.y>=max(axes.x,axes.z)) t=float3(0,0,1);
    else if(axes.x>axes.z) u=float3(0,0,1);
    o.tex=float2(dot(o.material,u),dot(o.material,t));
    o.tangentU=(k.model*float4(u,0)).xyz; o.tangentV=(k.model*float4(t,0)).xyz;
    o.position=vp*w;
    // A fraction of a scene pixel preserves small fittings and straight long edges.
    if(a.pigment.w!=1. && o.position.w>.2){
        float2 grid=viewport*1.5;
        float2 ndc=o.position.xy/o.position.w;
        o.position.xy=mix(ndc,round(ndc*grid)/grid,.47)*o.position.w;
    }
    return o;
}
// 3×3 percentage-closer sample of a sun depth map.
float sunShadow(float3 p,float3 n,float4x4 sunVP,depth2d<float> sm,float offset,float bias) {
    constexpr sampler cmp(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
    float4 lc=sunVP*float4(p+n*offset,1); float3 q=lc.xyz/lc.w;
    float2 uv=q.xy*float2(.5,-.5)+.5;
    if(any(uv<0.) || any(uv>1.) || q.z>1. || q.z<0.) return 1.;
    float s=0.; for(int i=-1;i<=1;i++) for(int j=-1;j<=1;j++)
        s+=sm.sample_compare(cmp,uv+float2(i,j)/float(sm.get_width()),q.z-bias);
    return s/9.;
}
// Array slices match the authored tiles in bake-materials.py.
enum Tile { Paint, Casting, Fitting, Contact, Tread, Cement, Tire, Timber, Fabric, Powder, Gravel, FloorSlab };
struct Finish { float3 color, normal; float roughness, metalness, cavity; };

// tex and the world-space axes come from worldVertex, so the tile stays attached to a moving part.
Finish sampleFinish(float2 tex,float3 n,float3 uAxis,float3 vAxis,float repeats,uint tile,texture2d_array<float> colors,texture2d_array<float> surfaces) {
    constexpr sampler materialSampler(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
    float2 uv=tex*repeats;
    float4 color=colors.sample(materialSampler,uv,tile);
    float4 data=surfaces.sample(materialSampler,uv,tile);
    float2 xy=data.rg*2.-1.;
    float3 t=normalize(uAxis-n*dot(uAxis,n));
    float3 b=normalize(vAxis-n*dot(vAxis,n)-t*dot(vAxis,t));
    Finish result;
    result.color=color.rgb; result.cavity=color.a;
    result.normal=normalize(n*sqrt(max(.04,1.-dot(xy,xy)))+t*xy.x+b*xy.y);
    result.roughness=data.b; result.metalness=data.a;
    return result;
}
// GGX distribution with correlated Smith visibility, integrated against the light's solid angle.
float3 specularLight(float3 n,float3 view,float3 light,float roughness,float3 f0) {
    float3 halfway=normalize(view+light);
    float nv=max(.025,dot(n,view)),nl=saturate(dot(n,light));
    float nh=saturate(dot(n,halfway)),vh=saturate(dot(view,halfway));
    float a2=pow(max(.16,roughness),4.);
    float h=nh*nh*(a2-1.)+1.;
    float distribution=a2/(3.14159*h*h);
    float visibility=.5/(nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2));
    return distribution*visibility*nl*(f0+(1.-f0)*pow(1.-vh,5.));
}
