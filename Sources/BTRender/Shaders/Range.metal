// The outdoor proving ground. Compiled after Common.metal.
struct Frame {
    float4x4 vp, inverseVP, sunVP;
    float4 eyeTime, viewport, weather, lamp;
};
float3 skyColor(float3 ray,constant Frame &f) {
    float t=f.eyeTime.w,clear=f.weather.z, y=max(0.,ray.y);
    float3 horizon=mix(float3(.111,.219,.255),float3(.336,.402,.436),clear);
    float3 zenith=mix(float3(.026,.076,.105),float3(.085,.186,.291),clear);
    float3 sky=mix(horizon,zenith,1.-exp(-y*4.5));
    float2 plane=ray.xz/(y+.19);
    float wisps=fbm(plane*1.64+float2(t*.009,1.3));
    float shelf=fbm(plane*.68+float2(t*.004,7.9)+wisps*.46);
    float cloud=(shelf-.48)*.175+(wisps-.49)*.066;
    sky+=cloud*(1.-clear*.54)*smoothstep(-.08,.17,ray.y);
    float west=pow(max(0.,dot(ray,normalize(float3(-.87,.09,-.48)))),7.);
    return max(float3(.01),sky+float3(.073,.019,-.011)*west);
}
fragment float4 skyFragment(Screen in [[stage_in]],constant Frame &f [[buffer(0)]]) {
    float4 w=f.inverseVP*float4(in.uv.x*2.-1.,1.-2.*in.uv.y,0.95,1);
    return float4(skyColor(normalize(w.xyz/w.w-f.eyeTime.xyz),f),1);
}
vertex World worldVertex(uint id [[vertex_id]],uint iid [[instance_id]],const device Vertex *v [[buffer(0)]],constant Frame &f [[buffer(1)]],const device Instance *instances [[buffer(2)]]) {
    return placeWorld(v[id],instances[iid],f.vp,f.viewport.xy);
}
vertex float4 shadowVertex(uint id [[vertex_id]],uint iid [[instance_id]],const device Vertex *v [[buffer(0)]],constant Frame &f [[buffer(1)]],const device Instance *instances [[buffer(2)]]) {
    return f.sunVP*(instances[iid].model*float4(v[id].pos,1));
}
float shadowValue(float3 p,float3 n,constant Frame &f,depth2d<float> sm) { return sunShadow(p,n,f.sunVP,sm,.018,.0006); }
// Five scanlines of stencil ink, evaluated on the plate to keep lettering stable at distance.
float stencilDigit(float2 uv, int numeral) {
    if(any(uv<0.) || any(uv>=1.)) return 0.;
    int x=int(uv.x*3.), y=int((1.-uv.y)*4.999);
    int bits=7;
    if(numeral==0) bits=(y==0 || y==4)?7:5;
    if(numeral==2) bits=(y==1)?1:((y==3)?4:7);
    if(numeral==7) bits=y==0?7:(y<3?1:2);
    return float((bits>>(2-x))&1);
}
float3 fog(float3 c,float3 p,constant Frame &f) {
    float3 delta=p-f.eyeTime.xyz; float dist=length(delta);
    float density=f.weather.y*(1.+.28*exp(-max(p.y,0.)*.4));
    float drift=noise(p.xz*.074+float2(f.eyeTime.w*.019,0.));
    density*=.91+.39*drift*exp(-max(p.y,0.)*.48);
    float a=exp(-max(dist-9.,0.)*density);
    float3 air=mix(float3(.104,.211,.246),float3(.33,.399,.427),f.weather.z);
    return mix(air,c,a);
}
fragment float4 worldFragment(World in [[stage_in]],constant Frame &f [[buffer(1)]],depth2d<float> sm [[texture(0)]],texture2d_array<float> colors [[texture(1)]],texture2d_array<float> surfaces [[texture(2)]]) {
    float3 p=in.world,n=normalize(in.normal),view=normalize(f.eyeTime.xyz-p);
    // Lighting uses the world position p; wear, grime and markings use the rest pose m.
    float3 m=in.material,mn=in.materialNormal;
    int mat=int(in.pigment.w+.5);
    float dist=distance(p,f.eyeTime.xyz);
    float3 l=normalize(float3(-.58,.74,.42)),lampDir=f.lamp.xyz-p;
    float ld=max(.01,length(lampDir)); lampDir/=ld;
    float3 albedo=pow(max(float3(.001),in.pigment.rgb),float3(1.65));
    float ice=0.,clear=f.weather.z,sh=shadowValue(p,n,f,sm);
    float roughness=.80,metalness=0.,cavity=1.;
    float3 faceNormal=n;
    float limit=saturate(1.-dist/100.);
    if(mat==1){
        float2 cell=floor(p.xz*24.)/24.;
        float banks=fbm(cell*.51),crust=noise(cell*3.1),grain=hash21(floor(cell*24.))-.5;
        float lane=p.z-.012*p.x*p.x-.014*p.x;
        float breakup=noise(cell*2.1)*.12+(banks-.5)*.32;
        float rutDist=abs(abs(lane)-1.33);
        float ruts=1.-smoothstep(.22,.47,rutDist+breakup-.06);
        float cut=abs(fract((cell.x+.33*abs(lane))/.235)-.5);
        float shoes=1.-smoothstep(.31,.46,cut);
        float service=1.-smoothstep(.23,.51,abs(abs(p.x-1.85-p.z*.55+.028*p.z*p.z)-1.33)+breakup-.05);
        service*=smoothstep(2.3,4.5,p.z);
        float broken=smoothstep(.38,.77,banks+.19*crust);
        float packed=max(ruts*(.79+.21*shoes),service*(.91+.09*shoes));
        float earth=saturate(packed*(.84+broken*.39)+smoothstep(.62,.85,banks+.09*crust)*.63);
        float3 snow=mix(float3(.188,.259,.315),float3(.438,.525,.578),banks*.66+crust*.34);
        float3 mud=mix(float3(.022,.034,.037),float3(.109,.137,.142),crust);
        float weathering=noise(cell*1.17+crust*.17);
        float flecks=smoothstep(.51,.68,weathering+.16*grain);
        earth=saturate(earth+.18*packed*flecks);
        albedo=mix(snow,mud,earth)*(1.+grain*.31*limit);
        albedo*=1.-.31*packed*crust;
        albedo+=float3(.047,.051,.051)*flecks*packed*(1.-shoes);
        Finish powder=sampleFinish(in.tex,n,in.tangentU,in.tangentV,.86,Powder,colors,surfaces);
        Finish gravel=sampleFinish(in.tex,n,in.tangentU,in.tangentV,1.07,Gravel,colors,surfaces);
        albedo*=mix(powder.color/float3(.51,.58,.60),gravel.color/float3(.085,.066,.047),earth);
        n=normalize(mix(powder.normal,gravel.normal,earth)*.64+n*.36);
        ice=packed*(.4+.6*crust);
        roughness=mix(powder.roughness,gravel.roughness,earth)-ice*(.19+.18*f.weather.w);
        cavity=mix(powder.cavity,gravel.cavity,earth);
        // Accumulated contact shade under the chassis and the tread footprints.
        // Fixed to the vehicle's parked position; it becomes a per-vehicle uniform once vehicles drive.
        float2 beyond=max(abs(p.xz/float2(2.85,1.43))-.69,0.);
        albedo*=mix(.44,1.,smoothstep(0.,.53,length(beyond)));
    } else if(mat==5){ return float4(fog(float3(4.4,1.75,.51),p,f),1); }
    else {
        uint tile=Paint;
        switch(mat) {
            case 2: tile=Timber; break;
            case 3: tile=Cement; break;
            case 6: tile=Tire; break;
            case 10: tile=Casting; break;
            case 11: tile=Fitting; break;
            case 12: tile=Contact; break;
            case 13: tile=Tread; break;
            case 14: tile=Fabric; break;
        }
        float frequency=tile==Cement?.57:(tile==Tire || tile==Fitting || tile==Contact ? 1.18:.70);
        Finish finish=sampleFinish(in.tex,n,in.tangentU,in.tangentV,frequency,tile,colors,surfaces);
        float side=1.-abs(mn.y);
        float2 wall=float2(abs(mn.x)>abs(mn.z)?m.z:m.x,m.y);
        float runoff=noise(wall*float2(10.,.88)+m.z*.06);
        float patina=fbm(wall*1.13+m.z*.21);
        float grain= noise(wall*32.+m.xz*9.);
        float edge=min(min(in.edgeDistance.x,in.edgeDistance.y),min(in.edgeDistance.z,in.edgeDistance.w));
        float nick=(1.-smoothstep(.004,.034,edge))*smoothstep(.32,.71,grain*.50+patina*.50);
        float thaw=f.weather.w;
        roughness=finish.roughness; metalness=finish.metalness; cavity=finish.cavity;
        n=finish.normal;
        if(mat==0 || mat==8 || mat==9 || mat==10){
            float3 tint=clamp(in.pigment.rgb/float3(.142,.184,.151),.30,1.45);
            albedo=finish.color*tint;
            // Washed vertical plates; road clay and salt accumulate below the return run.
            albedo*=1.-.38*side*smoothstep(.42,.77,runoff)*smoothstep(.25,.67,patina);
            float clay=(1.-smoothstep(.33,1.46,m.y))*(.23+.69*smoothstep(.34,.69,patina+grain*.16));
            albedo=mix(albedo,float3(.106,.078,.044)*(.53+patina),clay);
            float3 exposed=mix(float3(.107,.057,.029),float3(.29,.30,.28),grain);
            albedo=mix(albedo,exposed,nick*.88);
            metalness=mix(metalness,.79,nick)*(1.-clay);
            roughness=mix(roughness,.36,nick);
            float frost=smoothstep(.63,.96,faceNormal.y)*smoothstep(.46,.79,patina*.68+grain*.32);
            albedo=mix(albedo,float3(.36,.42,.42),frost*.48*(1.-thaw*.85));
        } else if(mat==3){
            albedo=finish.color*clamp(in.pigment.rgb/float3(.30,.323,.324),.5,1.3);
            float seam=abs(fract(wall.y/.32+noise(wall*5.)*.011)-.5)*.32;
            float boardLine=(1.-smoothstep(.002,.012,seam))*side;
            float2 holes=(fract(wall/float2(1.2,.64)+float2(.13,.16))-.5)*float2(1.2,.64);
            float socket=(1.-smoothstep(.014,.033,length(holes)))*side;
            float damp=(1.-smoothstep(.02,.54,m.y+(patina-.5)*.49))*(.6+.4*runoff);
            albedo*=1.-.14*boardLine-.41*socket;
            albedo*=1.-(.40*damp+.19*side*runoff);
            albedo=mix(albedo,float3(.28,.265,.219),nick*.51);
            roughness=clamp(roughness-.20*damp-.23*thaw,.38,.99);
            cavity*=1.-.29*socket;
        } else if(mat==11 || mat==12 || mat==13){
            albedo=finish.color;
            if(mat==13){ albedo*=.83+.24*patina; }
        } else if(mat==6){
            // Tyres are modelled round their own axle, so the moulding ring sits at a fixed local radius.
            float radius=length(in.local.xy);
            float mould=(1.-smoothstep(.003,.011,abs(radius-.44)))*abs(mn.z);
            albedo=finish.color*(.75+.28*patina-.19*mould);
            float splash=(1.-smoothstep(.22,.77,m.y))*(.21+.6*runoff);
            albedo=mix(albedo,float3(.095,.073,.046),splash*.73);
        } else if(mat==2 || mat==14){
            albedo=finish.color*(.72+.35*patina);
        } else if(mat==15){
            n=faceNormal; metalness=0.; cavity=1.; albedo=in.pigment.rgb*.24; roughness=.16+.09*runoff;
        } else {
            n=faceNormal; metalness=0.; cavity=1.; albedo*=.76+.42*patina; roughness=mat==4?.51:.91;
        }
        if((mat==8 || mat==9) && mn.z>.9){
            float2 uv=(mat==8)?(m.xy-float2(6.13,1.86))/float2(.40,.69):(m.xy-float2(-.725,2.245))/float2(.21,.255);
            float ink=max(stencilDigit(uv,mat==8?0:2),stencilDigit(uv-float2(1.32,0),mat==8?2:7));
            ink*=.92-.22*smoothstep(.54,.75,grain)-.48*nick;
            albedo=mix(albedo,float3(.55,.53,.44),ink); metalness*=1.-ink;
        }
        if(mat!=3 && mat!=15){ roughness=max(.18,roughness-thaw*(.13+.18*saturate(faceNormal.y))); }
    }
    roughness=clamp(roughness,.16,1.);
    float hemi=.28+.64*saturate(n.y*.5+.5);
    float sunStrength=.52+.48*clear, lampFalloff=17./(2.+ld*ld);
    float3 sunRadiance=float3(.84,.87,.84)*sh*sunStrength;
    float3 lampRadiance=float3(2.82,1.02,.31)*lampFalloff;
    float3 lighting=float3(.58,.75,.87)*hemi*cavity+sunRadiance*saturate(dot(n,l))+lampRadiance*saturate(dot(n,lampDir));
    float3 color=albedo*lighting*(1.-metalness);
    float3 f0=mix(float3(mat==6?.023:.039),albedo,metalness);
    color+=sunRadiance*specularLight(n,view,l,roughness,f0);
    color+=lampRadiance*specularLight(n,view,lampDir,roughness,f0);
    // Broad sky reflections remain visible on the shaded faces of exposed metal.
    float3 reflected=reflect(-view,n);
    float skyFraction=smoothstep(-.36,.62,reflected.y);
    float3 environment=mix(float3(.094,.102,.100),float3(.32,.41,.46),skyFraction);
    float grazing=pow(1.-saturate(dot(n,view)),5.);
    float3 fresnel=f0+(max(float3(1.-roughness),f0)-f0)*grazing;
    color+=environment*fresnel*cavity*(.90-.28*roughness);
    if(mat==1){ // Drifting loose surface snow, advected independently of the falling flakes.
        float gust=fbm(p.xz*float2(.17,.81)-float2(f.eyeTime.w*.35,f.eyeTime.w*.043));
        color+=float3(.15,.17,.18)*smoothstep(.47,.76,gust)*f.weather.x*.57;
    }
    return float4(fog(color,p,f),1);
}
struct Flake { float4 position [[position]]; float2 uv; float alpha; };
vertex Flake snowVertex(uint id [[vertex_id]],uint instance [[instance_id]],constant Frame &f [[buffer(0)]]) {
    const float2 corners[6]={float2(-1,-1),float2(1,-1),float2(-1,1),float2(-1,1),float2(1,-1),float2(1,1)};
    float i=float(instance),t=f.eyeTime.w,r=hash21(float2(i,11));
    float3 seed=float3(hash21(float2(i,1)),hash21(float2(i,2)),hash21(float2(i,3)));
    float sleet=f.weather.w;
    float gust=sin(t*.61+seed.z*4.)*.28+sin(t*1.7+seed.y*9.)*.07;
    float3 drift=float3((1.42+gust)*t+.25*sin(t+seed.z*18.),-(1.37+r*1.17+sleet*4.5)*t,.19*t);
    float3 extent=float3(32,15,37);
    float3 p=f.eyeTime.xyz+(fract(seed+drift/extent)-.5)*extent;
    float4 clip=f.vp*float4(p,1); float2 c=corners[id];
    float edge=smoothstep(0.,1.1,p.y)*smoothstep(.32,1.7,clip.w);
    float aspect=f.viewport.x/f.viewport.y;
    float width=(.003+r*.009)*(1.-.48*sleet),height=(.014+r*.031)*(1.+2.4*sleet);
    clip.xy+=float2((c.x*width-c.y*height*.36)/aspect,c.y*height)*3.65;
    Flake o;o.position=clip;o.uv=c;o.alpha=(.17+.38*r)*edge*f.weather.x;return o;
}
fragment float4 snowFragment(Flake in [[stage_in]]) {
    float a=(1.-smoothstep(.17,1.,length(in.uv)))*in.alpha;
    return float4(.73,.80,.82,a);
}
fragment float4 finishFragment(Screen in [[stage_in]],texture2d<float> hdr [[texture(0)]],constant Frame &f [[buffer(0)]]) {
    constexpr sampler pix(coord::normalized,address::clamp_to_edge,filter::nearest);
    float2 uv=in.uv; float3 col=hdr.sample(pix,uv).rgb;
    float4 cp=f.vp*float4(f.lamp.xyz,1);
    float2 lampUV=cp.xy/max(cp.w,1e-4)*float2(.5,-.5)+.5;
    float2 d=(uv-lampUV)*float2(f.viewport.x/f.viewport.y,1);
    float r=length(d);
    // Forward scatter from the range light through the mist, with a small hot core. None once the lamp is behind the eye.
    col+=float3(1.0,.31,.09)*(.23*exp(-r*32.)+.72*exp(-r*141.))*(1.-f.weather.z*.6)*step(.15,cp.w);
    // Highlight bloom, sampled in scene texels before quantising the output.
    float3 bloom=float3(0.);
    for(int j=0;j<8;j++){
        float a=float(j)*.785398;
        float2 off=float2(cos(a),sin(a))*(2.+float(j%3)*2.)/f.viewport.xy;
        bloom+=max(hdr.sample(pix,uv+off).rgb-.90,0.);
    }
    col+=bloom*.052;
    float vignette=1.-.14*smoothstep(.13,.8,length(uv-.5));
    col*=vignette*.87;
    col=col/(.89+.39*col);
    col=pow(max(col,0.),float3(1./2.2));
    float film=hash21(floor(uv*f.viewport.xy)+floor(f.eyeTime.w*13.)*.37)-.5;
    col+=film*.012;
    return float4(saturate(col),1.);
}