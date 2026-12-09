// The design workshop hall. Compiled after Common.metal.
// Daylight comes in through skylights, the window band and the open door; pendant lamps light the bay.
// The scene pass draws surfaces and dust; the volume pass marches the air for sun shafts and lamp glow.

struct WorkshopFrame {
    float4x4 vp, inverseVP, sunVP;
    float4 eyeTime;   // eye, seconds
    float4 viewport;  // scene target size
    float4 sun;       // direction towards the sun, intensity
    float4 haze;      // density per metre, extra density at the floor, dust brightness, exposure
    float4 lamps[8];  // bulb position, intensity
};

constant float3 sunColor = float3(1.0,.93,.82);
constant float3 lampColor = float3(1.0,.74,.46);
// Mean luminance of each material tile, so a tile can carry detail without changing a paint colour.
constant float tileLuminance[12] = {0.1118,0.1006,0.2124,0.2939,0.0733,0.2454,0.0369,0.0851,0.1224,0.5744,0.0751,0.2743};
constant float bayer[16] = {0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5};
// Dust scatters sunlight far more strongly forward than the ambient haze does, which is what makes shafts read.
constant float shaftGain = 7.;

float luminance(float3 c) { return dot(c,float3(.2126,.7152,.0722)); }
float phaseHG(float c,float g) { float g2=g*g; return (1.-g2)/(12.566*pow(max(1e-4,1.+g2-2.*g*c),1.5)); }

/// Daylight spilling in at the door end, strongest near the opening.
float doorGlow(float3 p) { return smoothstep(4.,22.,p.x)*(1.-.5*smoothstep(5.,13.,abs(p.z))); }

vertex World workshopVertex(uint id [[vertex_id]],uint iid [[instance_id]],const device Vertex *v [[buffer(0)]],constant WorkshopFrame &f [[buffer(1)]],const device Instance *instances [[buffer(2)]]) {
    return placeWorld(v[id],instances[iid],f.vp,f.viewport.xy);
}
vertex float4 workshopShadowVertex(uint id [[vertex_id]],uint iid [[instance_id]],const device Vertex *v [[buffer(0)]],constant WorkshopFrame &f [[buffer(1)]],const device Instance *instances [[buffer(2)]]) {
    return f.sunVP*(instances[iid].model*float4(v[id].pos,1));
}

/// Light from a glowing surface: glazing, the yard outside, lamp bulbs and the office window.
float3 emission(World in,int mat,float3 p) {
    float3 tint=in.pigment.rgb;
    if(mat==5){
        if(p.y<3.5){ // Office window: warm light behind slatted blinds.
            float slat=smoothstep(.25,.45,abs(fract(p.y/.085)-.5));
            return tint*(1.1+1.3*slat)*(.85+.3*noise(p.zy*3.));
        }
        return tint*16.;
    }
    if(p.x>21.9 && p.y<0.){ // Trodden snow in the yard.
        float drift=fbm(p.xz*.21), ruts=1.-smoothstep(.3,.9,abs(abs(p.z)-1.4));
        return tint*(3.0+.5*drift-.7*ruts*smoothstep(22.,30.,p.x)*(1.-smoothstep(45.,70.,p.x)));
    }
    if(p.x>100.){ // Winter sky over a hazy tree line.
        float3 sky=mix(float3(3.7,3.8,3.9),float3(1.7,2.2,3.0),smoothstep(2.,45.,p.y));
        float trees=step(p.y,3.5+2.2*noise(float2(p.z*.18,1.))+1.4*noise(float2(p.z*.7,4.)));
        return mix(sky,float3(1.05,1.15,1.25),trees);
    }
    // Wired glass, dirtier towards the frame, brighter on the side the sun strikes.
    float3 outward=abs(p.z)>12.9 ? float3(0,0,sign(p.z)) : (p.x<-21.9 ? float3(-1,0,0) : normalize(float3(0,1,.27*sign(p.z))));
    float lit=saturate(dot(outward,normalize(float3(.42,.62,.66))));
    float2 g=abs(fract(in.tex/.32)-.5);
    float wire=1.-smoothstep(.0,.04,min(g.x,g.y));
    float grime=fbm(in.tex*1.7+3.1);
    return tint*(1.2+2.6*lit)*(1.-.38*smoothstep(.45,.8,grime))*(1.-.45*wire);
}

fragment float4 workshopFragment(World in [[stage_in]],constant WorkshopFrame &f [[buffer(1)]],depth2d<float> sm [[texture(0)]],texture2d_array<float> colors [[texture(1)]],texture2d_array<float> surfaces [[texture(2)]]) {
    float3 p=in.world,view=normalize(f.eyeTime.xyz-p);
    int mat=int(in.pigment.w+.5);
    if(mat==5 || mat==21) return float4(emission(in,mat,p),1);
    // Single-sided panels are lit from whichever side is seen.
    float3 n=normalize(in.normal); if(dot(n,view)<0.) n=-n;
    float3 faceNormal=n, m=in.material, mn=in.materialNormal;
    float3 paint=pow(max(float3(.001),in.pigment.rgb),float3(1.65));
    float3 albedo=paint;
    float roughness=.7,metalness=0.,cavity=1.;
    float edge=min(min(in.edgeDistance.x,in.edgeDistance.y),min(in.edgeDistance.z,in.edgeDistance.w));
    float grain=noise(m.xz*9.+m.y*7.), patina=fbm(float2(m.x+m.z,m.y)*1.3);

    uint tile=Paint; float repeats=.7;
    switch(mat){
        case 2: tile=Timber; break;
        case 3: tile=Cement; repeats=.57; break;
        case 6: tile=Tire; repeats=1.18; break;
        case 10: tile=Casting; break;
        case 23: // Blackened wheel and suspension steel
        case 11: tile=Fitting; repeats=1.18; break;
        case 12: tile=Contact; repeats=1.18; break;
        case 24: // Cast shoe and connector steel
        case 13: tile=Tread; break;
        case 14: tile=Fabric; break;
        case 17: case 18: case 19: tile=FloorSlab; repeats=.45; break;
    }
    Finish finish=sampleFinish(in.tex,n,in.tangentU,in.tangentV,repeats,tile,colors,surfaces);
    float detail=luminance(finish.color)/tileLuminance[tile];
    roughness=finish.roughness; metalness=finish.metalness; cavity=finish.cavity;

    if(mat==17 || mat==18 || mat==19){
        // Power-floated slab: saw cuts on the pour grid, oil, polished traffic lanes from the door to the bay.
        float2 q=p.xz;
        float2 cut=abs(fract(q/float2(2.75,3.25)+.5)-.5)*float2(2.75,3.25);
        float2 w=max(fwidth(q)*.8,float2(.004));
        float joint=max(1.-smoothstep(.003,.003+w.x,cut.x),1.-smoothstep(.003,.003+w.y,cut.y));
        float stain=smoothstep(.6,.82,fbm(q*.27+3.7))*(.55+.45*noise(q*2.3));
        float lane=(1.-smoothstep(.3,.95,abs(abs(q.y)-1.45)))*smoothstep(2.,9.,q.x)*(.55+.45*noise(float2(q.x*.12,q.y*5.)));
        float bay=1.-smoothstep(7.,10.,max(abs(q.x)*.67,abs(q.y)));
        float3 slab=pow(float3(.52,.50,.46),float3(1.65))*detail;
        slab*=1.-.42*stain-.2*lane-.1*bay*noise(q*.9);
        albedo=slab*(1.-.55*joint);
        roughness=clamp(mix(finish.roughness,.3,saturate(stain*.9+lane*.45+bay*.15)),.22,1.);
        n=normalize(mix(faceNormal,finish.normal,.45));
        if(mat==18 || mat==19){
            float3 coat=paint;
            if(mat==19){ // Diagonal hazard stripes.
                float s=fract((m.x+m.y+m.z)/.62);
                coat=mix(coat,float3(.016,.016,.015),step(.5,s));
            }
            float wear=smoothstep(.52,.74,fbm(m.xz*2.6+m.y*1.7)+.3*(noise(m.xz*15.+m.y*11.)-.5)+.25*lane);
            bool floorLevel=faceNormal.y>.9 && p.y<.06;
            if(!floorLevel) wear*=.35;
            albedo=mix(coat*(.86+.2*detail),floorLevel?slab:float3(.06,.06,.06),wear);
            roughness=mix(.5,roughness,wear);
        }
    } else if(mat==20){
        // Corrugated sheet: the ribs run vertically on walls and down the slope on the roof.
        bool alongZ=abs(mn.x)>.5;
        float c=alongZ?m.z:m.x;
        float rib=sin(c*6.2832/.19);
        float3 across=alongZ?float3(0,0,1):float3(1,0,0);
        n=normalize(faceNormal+across*cos(c*6.2832/.19)*.5);
        float streak=noise(float2(c*2.6,m.y*.35)), soot=smoothstep(2.,10.,m.y);
        albedo=paint*(.62+.38*detail)*(1.-.28*smoothstep(.4,.8,streak)-.22*soot*(.5+.5*patina));
        cavity=.82+.18*rib; roughness=.62; metalness=.05;
    } else if(mat==0 || mat==22 || mat==4 || mat==10){
        // Painted steel and enamel: the paint takes the tile's grain, chips at edges, grime near the floor.
        albedo=paint*(.72+.28*detail);
        float chip=(1.-smoothstep(.004,.03,edge))*smoothstep(.3,.7,grain*.55+patina*.45);
        float grime=(1.-smoothstep(.0,1.1,m.y))*(.4+.6*patina);
        albedo=mix(albedo,float3(.05,.045,.04),grime*.45);
        albedo=mix(albedo,mix(float3(.09,.05,.03),float3(.32,.33,.32),grain),chip*.85);
        metalness=max(chip*.7,finish.metalness); roughness=mat==4?mix(.28,.45,patina):mix(finish.roughness,.38,chip);
        n=normalize(mix(faceNormal,finish.normal,mat==10?.88:.49));
    } else if(mat==3){
        albedo=finish.color*clamp(in.pigment.rgb/float3(.30,.323,.324),.5,1.6);
        albedo*=1.-.25*(1.-smoothstep(.0,.6,m.y))*patina;
        n=finish.normal;
    } else if(mat==2){
        albedo=finish.color*(in.pigment.rgb/float3(.5,.38,.24))*(.75+.35*patina); n=finish.normal;
    } else if(mat==23 || mat==24){
        // Keep the machined grain and cast pits; the mesh sets the underlying steel colour.
        float shoe=mat==24 ? 1. : 0.;
        float micro=clamp(detail,.42,1.72);
        albedo=paint*mix(1.,micro,mix(.33,.62,shoe));
        float oxide=shoe*(1.-finish.metalness)*(1.-cavity);
        albedo=mix(albedo,float3(.085,.063,.047),oxide*.50);
        roughness=clamp(finish.roughness*.62+mix(.16,.23,shoe),.31,.79);
        metalness=mix(.49,.84,finish.metalness)*(1.-.45*oxide);
        n=normalize(mix(faceNormal,finish.normal,mix(.50,.72,shoe)));
    } else if(mat==6 || mat==11 || mat==12 || mat==13 || mat==14){
        albedo=finish.color*(mat==6?1.:(.8+.4*patina)); n=finish.normal;
    } else {
        albedo=paint*(.8+.2*detail);
    }
    roughness=clamp(roughness,.16,1.);

    // Ambient: dim bounce inside the hall, more of it near the doorway. Contact shade at the floor and walls.
    float glow=doorGlow(p);
    float ao=faceNormal.y>.9 && p.y<.1 ? mix(.5,1.,smoothstep(0.,1.4,min(21.9-abs(p.x),12.9-abs(p.z)))) : mix(.62,1.,smoothstep(0.,.9,p.y));
    float3 fill=mix(float3(.034,.030,.027),float3(.040,.047,.056),saturate(n.y*.5+.5))*(1.+2.6*glow)*ao*cavity;
    float3 sunDir=f.sun.xyz;
    float sh=sunShadow(p,faceNormal,f.sunVP,sm,.03,.0004);
    float3 sunRad=sunColor*f.sun.w*sh;
    float3 diffuse=fill+sunRad*saturate(dot(n,sunDir));
    float3 f0=mix(float3(.04),albedo,metalness);
    float3 spec=sunRad*specularLight(n,view,sunDir,roughness,f0);
    for(int k=0;k<8;k++){
        float3 L=f.lamps[k].xyz-p; float r2=dot(L,L); L*=rsqrt(r2);
        float cone=smoothstep(.12,.7,L.y);
        float3 rad=lampColor*f.lamps[k].w*cone/(r2+.35);
        diffuse+=rad*saturate(dot(n,L));
        spec+=rad*specularLight(n,view,L,roughness,f0);
    }
    float3 color=albedo*diffuse*(1.-metalness)+spec;
    float3 r=reflect(-view,n);
    float3 environment=mix(float3(.018,.018,.02),float3(.05,.056,.064),saturate(r.y*.5+.5))*(1.+3.*glow);
    float grazing=pow(1.-saturate(dot(n,view)),5.);
    color+=environment*(f0+(max(float3(1.-roughness),f0)-f0)*grazing)*cavity;
    return float4(color,1);
}

// MARK: Dust

struct Mote { float4 position [[position]]; float2 uv; float3 light; };
vertex Mote dustVertex(uint id [[vertex_id]],uint instance [[instance_id]],constant WorkshopFrame &f [[buffer(0)]],depth2d<float> sm [[texture(0)]]) {
    const float2 corners[6]={float2(-1,-1),float2(1,-1),float2(-1,1),float2(-1,1),float2(1,-1),float2(1,1)};
    float i=float(instance),t=f.eyeTime.w;
    float3 seed=float3(hash21(float2(i,1)),hash21(float2(i,2)),hash21(float2(i,3)));
    float r=hash21(float2(i,7));
    // Slow convection: drifting towards the door, rising in the sun, wandering.
    float3 drift=float3(.05*t+.18*sin(t*.11+seed.y*20.),.012*t+.1*sin(t*.07+seed.z*31.),.08*sin(t*.09+seed.x*17.));
    float3 lo=float3(-21.,.1,-12.5),size=float3(42.,8.6,25.);
    float3 p=lo+fract(seed+drift/size)*size;
    // Sunlit or not, read straight from the sun's depth map.
    float4 lc=f.sunVP*float4(p,1); float3 q=lc.xyz/lc.w; float2 uv=q.xy*float2(.5,-.5)+.5;
    float lit=1.;
    if(all(uv>0.) && all(uv<1.)){
        uint2 texel=uint2(uv*float2(sm.get_width(),sm.get_height()));
        lit=step(q.z-.002,sm.read(texel));
    }
    float3 view=normalize(p-f.eyeTime.xyz);
    float3 light=sunColor*f.sun.w*lit*mix(.08,phaseHG(dot(view,f.sun.xyz),.7),.8)*2.;
    for(int k=0;k<8;k++){
        float3 L=f.lamps[k].xyz-p; float r2=dot(L,L);
        light+=lampColor*f.lamps[k].w*smoothstep(.12,.7,L.y*rsqrt(r2))/(r2+.35)*.006;
    }
    float4 clip=f.vp*float4(p,1);
    float px=(1.+1.6*r)*smoothstep(.3,1.2,clip.w)*(1.-smoothstep(14.,30.,clip.w));
    Mote o; o.position=clip;
    o.position.xy+=corners[id]*px/f.viewport.xy*2.*clip.w;
    o.uv=corners[id]; o.light=light*f.haze.z*(.35+.65*r)/max(1.,px*px*.6);
    return o;
}
fragment float4 dustFragment(Mote in [[stage_in]]) {
    float a=1.-smoothstep(.3,1.,length(in.uv));
    return float4(in.light*a,1);
}

// MARK: Air

/// Schlick's approximation of the Henyey-Greenstein phase function: no pow, nearly the same lobe.
float phaseSchlick(float c,float g) { float k=1.55*g-.55*g*g*g, d=1.-k*c; return (1.-k*k)/(12.566*d*d); }

/// Marches each view ray through the hall air at half the scene resolution: sun shafts from the depth map,
/// glow round the lamps. Writes in-scattered light and the fraction of the surface that still shows through.
fragment float4 volumeFragment(Screen in [[stage_in]],constant WorkshopFrame &f [[buffer(0)]],depth2d<float> depth [[texture(0)]],depth2d<float> sm [[texture(1)]]) {
    constexpr sampler cmp(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
    uint2 px=uint2(in.position.xy);
    float d=depth.read(uint2(in.uv*float2(depth.get_width(),depth.get_height())));
    float4 w=f.inverseVP*float4(in.uv.x*2.-1.,1.-2.*in.uv.y,d,1);
    float3 eye=f.eyeTime.xyz,ray=w.xyz/w.w-eye;
    float len=length(ray); float3 rd=ray/max(len,1e-4);
    len=min(len,60.);
    const int steps=22;
    float dt=len/float(steps), jitter=(bayer[(px.y&3u)*4u+(px.x&3u)]+.5)/16.;
    float sunPhase=mix(.0796,phaseSchlick(dot(rd,f.sun.xyz),.6),.8);
    float3 sunRad=sunColor*f.sun.w*sunPhase*shaftGain;
    float3 scatter=float3(0); float transmittance=1.;
    for(int i=0;i<steps;i++){
        float3 p=eye+rd*((float(i)+jitter)*dt);
        float density=f.haze.x*(1.+f.haze.y*exp(-max(p.y,0.)*.55));
        density*=.65+.7*noise(p.xz*.21+float2(p.y*.37,f.eyeTime.w*.012));
        if(p.x>22.) density*=.25;
        float4 lc=f.sunVP*float4(p,1); float3 q=lc.xyz/lc.w; float2 uv=q.xy*float2(.5,-.5)+.5;
        float lit=(any(uv<0.)||any(uv>1.)) ? 1. : sm.sample_compare(cmp,uv,q.z-.0005);
        float3 light=sunRad*lit+float3(.010,.011,.013)*(1.+2.5*doorGlow(p));
        for(int k=0;k<8;k++){
            float3 L=f.lamps[k].xyz-p; float r2=dot(L,L);
            if(r2>70.) continue;
            float inv=rsqrt(r2), up=L.y*inv;
            if(up<.12) continue;
            light+=lampColor*(f.lamps[k].w*smoothstep(.12,.7,up)/(r2+.35)*mix(.0796,phaseSchlick(-dot(rd,L)*inv,.5),.6));
        }
        float a=density*dt;
        scatter+=transmittance*a*light;
        transmittance*=exp(-a);
    }
    return float4(scatter,transmittance);
}

// MARK: Output

/// At scene resolution: lays the air over the surfaces, adds glare round the glazing and bulbs,
/// then exposes, tone maps and adds film grain.
fragment float4 resolveFragment(Screen in [[stage_in]],texture2d<float> hdr [[texture(0)]],texture2d<float> air [[texture(1)]],constant WorkshopFrame &f [[buffer(0)]]) {
    constexpr sampler pix(coord::normalized,address::clamp_to_edge,filter::nearest);
    constexpr sampler smooth(coord::normalized,address::clamp_to_edge,filter::linear);
    float2 uv=in.uv;
    float4 a=air.sample(smooth,uv);
    float3 col=hdr.sample(pix,uv).rgb*a.a+a.rgb;
    float3 bloom=float3(0);
    for(int j=0;j<12;j++){
        float t=float(j)*.5236+.26;
        float2 off=float2(cos(t),sin(t))*(j<6?2.5:7.)/f.viewport.xy;
        float4 b=air.sample(smooth,uv+off);
        bloom+=max(hdr.sample(pix,uv+off).rgb*b.a+b.rgb-1.,0.)*(j<6?1.:.6);
    }
    col+=bloom*.045;
    col*=f.haze.w;
    col*=1.-.2*smoothstep(.2,.85,length(uv-.5));
    col=col/(.86+.42*col);
    col=pow(max(col,0.),float3(1./2.2));
    col+=(hash21(floor(uv*f.viewport.xy)+floor(f.eyeTime.w*12.)*.37)-.5)*.014;
    return float4(saturate(col),1.);
}

/// Blows the scene-resolution image up to the window with hard pixel edges.
fragment float4 upscaleFragment(Screen in [[stage_in]],texture2d<float> image [[texture(0)]]) {
    constexpr sampler pix(coord::normalized,address::clamp_to_edge,filter::nearest);
    return image.sample(pix,in.uv);
}
