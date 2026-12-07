"""Bake seamless, two-metre material tiles. Only needed when reauthoring the surfaces.
Requires numpy, scipy and Pillow. Output is layer-major RGBA8, row zero at v=0.
Color stores sRGB reflectance and cavity. Surface stores tangent normal XY, roughness and metalness.
"""
from pathlib import Path
import numpy as np
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree
from PIL import Image, ImageDraw

SIZE = 256
rng = np.random.default_rng(2702)
y, x = np.mgrid[:SIZE, :SIZE]
out = Path(__file__).resolve().parents[1] / 'Sources/BTRender/Materials'
out.mkdir(exist_ok=True)
color_layers, surface_layers = [], []

def field(scale):
    v = gaussian_filter(rng.normal(size=(SIZE, SIZE)), scale, mode='wrap')
    return np.clip((v-v.mean())/max(v.std(), 1e-6), -3, 3)

def clamp(a):
    return np.clip(a, 0, 1)

def tint(rgb, factor):
    return np.array(rgb)[None,None,:]*factor[...,None]

def blend(rgb, color, weight):
    return rgb+(np.asarray(color)-rgb)*clamp(weight)[...,None]

def marks(count, length, width, vertical=False):
    """Rare scratches or fibres with variable length, orientation and broken edges."""
    canvas = Image.new('L',(SIZE,SIZE))
    pen = ImageDraw.Draw(canvas)
    for _ in range(count):
        a,b = rng.integers(SIZE,size=2)
        run = rng.uniform(*length)
        theta = rng.normal(np.pi/2 if vertical else 0, 0.31)
        dx,dy = np.cos(theta)*run,np.sin(theta)*run
        for ox in (-SIZE,0,SIZE):
            for oy in (-SIZE,0,SIZE):
                pen.line((a+ox,b+oy,a+ox+dx,b+oy+dy),fill=int(rng.integers(95,255)),width=int(rng.integers(1,width+1)))
    return np.asarray(canvas)/255

def mineral_grains(count, seed):
    """Small angular stones with individual tones. Periodic Voronoi cells wrap at every tile edge."""
    random = np.random.default_rng(seed)
    seeds = random.uniform(0, SIZE, (count, 2))
    distances, ids = cKDTree(seeds, boxsize=SIZE).query(np.stack((x,y),axis=-1), k=2)
    core = clamp((distances[:,:,1]-distances[:,:,0])*.85)
    tones = random.choice([-.27,-.15,-.06,.08,.18,.35],count)
    return core, tones[ids[:,:,0]]

def bake(rgb, relief, roughness, metallic, cavity):
    dx=(np.roll(relief,1,axis=1)-np.roll(relief,-1,axis=1))*0.5
    dy=(np.roll(relief,1,axis=0)-np.roll(relief,-1,axis=0))*0.5
    inv=1/np.sqrt(1+dx*dx+dy*dy)
    c=np.dstack((np.clip(rgb,0,255)/255,np.broadcast_to(clamp(cavity),x.shape)))
    s=np.stack(np.broadcast_arrays(dx*inv*.5+.5,dy*inv*.5+.5,clamp(roughness),clamp(metallic)),axis=-1)
    color_layers.append(np.rint(c*255).astype('uint8'))
    surface_layers.append(np.rint(s*255).astype('uint8'))

# Coating: subdued olive pigment, lifted flakes with a dark primer rim, sparse steel scratches.
for cast in (False,True):
    macro, flakes, grit, fine = field(20),field(2.4),field(.75),field(.25)
    runs=field((15,1.8))
    chip=clamp((flakes*.74+macro*.44+grit*.27-1.32)*2.9)
    exposed=clamp((chip-.36)*2)
    scratches=marks(63,(3,32),1)*clamp(.82+.34*grit)
    wear=np.maximum(exposed,scratches)
    rgb=tint([89,96,76] if not cast else [84,91,72],1+.094*macro+.037*runs+.03*grit)
    rgb=blend(rgb,[53,46,37],chip)
    rgb=blend(rgb,[136,135,119],wear)
    oxidation=clamp((macro+.62*grit-.36)*.64)*wear
    rgb=blend(rgb,[112,76,48],oxidation)
    relief=(.40 if cast else .12)*grit+(.21 if cast else .07)*fine-chip*1.6-scratches*.90
    bake(rgb,relief,.63+.08*macro+.03*fine-.28*wear+.23*oxidation,wear*(1-oxidation),1-.25*chip*(1-exposed))

# Exposed fittings and work-polished contact ribs.
for contact in (False,True):
    coarse,fine,brush=field(17),field(.65),field((.46,7))
    pits=clamp((field(2)+.5*coarse-1.0)*1.8)
    polish=clamp(.64+.26*coarse+.11*brush) if contact else clamp(.31+.17*brush+.12*coarse)
    rust=pits*(1-polish)
    rgb=tint([119,124,123],.92+.14*coarse+.08*brush+.04*fine+.30*polish)
    # Bright, flattened bearing faces retain directional score marks. Oxidised pits scatter light.
    score=clamp((-brush-1.05)*1.5)*polish
    rgb=blend(rgb,[178,180,174],polish*(.58 if contact else .32))
    rgb=blend(rgb,[89,67,48],rust)
    rgb*=1-score[...,None]*.13
    relief=(.30*fine+.23*brush)*(1-.55*polish)-1.6*pits-.68*score
    bake(rgb,relief,.52-.32*polish+.33*rust+.055*score,.96-.84*rust,1-.27*pits)

# Track castings: pitted oxide in recesses, pressed earth and scattered bare points.
oxide, earth, grit=field(8),field(3),field(.65)
mud=clamp(.32+earth*.35+oxide*.26)
rgb=tint([84,77,67],1+.14*oxide+.075*grit)
rgb=blend(rgb,[64,57,45],mud)
bare=clamp((grit*.5+earth*.55-.78)*1.8)
rgb=blend(rgb,[132,133,124],bare)
bake(rgb,.53*grit+.65*earth,.72+.12*mud-.32*bare,.33+.57*bare-.24*mud, .89+.075*earth)

# Concrete: cement laitance, exposed crushed aggregate, casting voids and board grain.
cloud,stone,silt=field(17),field(.85),field(2.7)
board=field((.7,11))
aggregate=clamp((silt+cloud*.64-.15)*1.5)
pores=clamp((-stone*.84-field(1.65)*.42-1.23)*1.9)
rgb=tint([148,145,132],1+.093*cloud+.028*board+.031*silt)
core,tone=mineral_grains(2700,121)
# On weathered patches the cement skin breaks away and reveals fractured stones.
spall=clamp((silt*.40+cloud*.76-.55)*1.8)
rgb=blend(rgb,tint([130,127,118],1+tone*core+.09*stone),aggregate*(.55+.44*spall))
rgb=blend(rgb,[68,65,59],pores*.82)
bake(rgb,.18*board+.41*stone*aggregate+core*spall*1.12-1.3*spall-2.25*pores,
     .87+.04*silt-.12*aggregate*core,0,1-.43*pores-.13*spall*(1-core))

# Rubber blooms grey on scuffed surfaces and stays matte in the small cuts.
bloom,grain=field(13),field(.75)
cuts=marks(210,(2,10),1)
rgb=tint([53,54,50],1+.15*bloom+.065*grain)
rgb=blend(rgb,[30,31,29],cuts)
bake(rgb,.25*grain-.95*cuts,.83+.043*grain-.07*bloom,0,1-.22*cuts)

# Long, twisted grain and split fibres on creosoted timber.
warp=field(17)*3
fibres=np.sin((x+warp)*2*np.pi/16)
split=clamp((field((13,1))+.4*fibres-1.1)*1.9)
rgb=tint([96,82,64],1+.15*field(9)+.14*fibres+.06*field((7,.85)))
rgb=blend(rgb,[40,34,28],split*.8)
bake(rgb,.58*fibres-1.6*split,.84+.045*field(4),0,1-.33*split)

# Woven canvas: the weave runs through the faded folds.
weave=(np.sin(x*np.pi/2)*np.cos(y*np.pi/2))*.5
fold=field((11,3))
rgb=tint([100,98,74],1+.12*fold+.10*weave+.07*field(21))
bake(rgb,fold*.65+weave*.62,.92-.04*fold,0,.95+.035*fold)

# Granular pressed snow and frozen gravel are layered by the existing tread masks.
for snow in (True,False):
    macro,shard,grit=field(11),field(1.6),field(.42)
    gravel=clamp((shard-.35)*1.85)
    if snow:
        rgb=tint([189,201,204],1+.042*macro+.054*shard+.035*grit)
        bake(rgb,.85*shard+.48*grit,.79+.07*shard,0,.94+.034*grit)
    else:
        rgb=tint([71,63,51],1+.16*macro+.11*grit)
        rgb=blend(rgb,tint([117,108,87],1+.14*grit),gravel*.85)
        bake(rgb,1.35*shard+.41*grit,.69+.16*gravel+.068*macro,0,.86+.08*shard)

# Power-floated floor. Broad trowel passes polish the paste; traffic exposes fine stone flush with it.
paste, polish, dust=field(13),field(21),field(2.3)
core,tone=mineral_grains(3900,174)
centres=np.array([[46.,62.],[172.,188.],[110.,113.]])
sweep=np.zeros_like(x,dtype=float)
for cx,cy in centres:
    dx=(x-cx+SIZE/2)%SIZE-SIZE/2
    dy=(y-cy+SIZE/2)%SIZE-SIZE/2
    radius=np.hypot(dx,dy)
    crescent=clamp(1-np.abs(radius-70)/25)*clamp(dx/40+.5)
    sweep+=crescent*np.sin(radius*.45+paste*.30)
exposed=clamp(.43+polish*.28)
rgb=tint([143,142,134],1+.052*paste+.030*sweep+.021*dust+exposed*core*tone*.73)
bake(rgb,.085*paste+.10*dust+.16*exposed*core+.13*sweep,
     .66-.11*polish-.07*sweep-.065*exposed*core,0,.98+.016*dust)

for name,layers in [('Color',color_layers),('Surface',surface_layers)]:
    (out/(name+'.rgba')).write_bytes(np.stack(layers).tobytes())
