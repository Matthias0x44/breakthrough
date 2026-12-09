import Foundation
import simd
import BTCore

// A gas turbine laid along its output shaft: the intake plenum at the front, the compressor, the combustion cans, the
// free power turbine and its exhaust, then the reduction gearbox to the output flange. A recuperated engine wraps its
// hot end in the heat exchanger that warms the compressed air with the exhaust. Every length scales with the airflow.

extension EngineAssetBuilder {
    var ts: Double { g.turbineScale }

    /// Air comes in through a box on top of the plenum and turns into the compressor's bellmouth.
    mutating func turbineIntake() {
        let s = ts
        box(D3(-0.30*s,0.52*s,-0.22*s),D3(0.30*s,0.80*s,0.30*s),P.paint,.paintedSteel)
        box(D3(-0.20*s,0.56*s,0.30*s),D3(0.20*s,0.76*s,0.44*s),P.paint,.paintedSteel)
        box(D3(-0.22*s,0.54*s,0.44*s),D3(0.22*s,0.78*s,0.46*s),P.darkPaint,.metal)
        // Screen ribs across the inlet.
        for n in 0..<5 {
            let x = (Double(n)-2)*0.08*s
            box(D3(x-0.006*s,0.56*s,0.46*s),D3(x+0.006*s,0.76*s,0.47*s),P.steel,.blackenedSteel)
        }
        lathe(D3(0,0.52*s,0),D3(0,-1,0),[D2(0.24*s,0),D2(0.23*s,0.01*s),D2(0.21*s,0.02*s),D2(0,0.02*s)],P.alloy,.bareSteel,sides:24)
        // Bolted flange round the plenum's face.
        cylinder(D3(0,0.80*s,0.04*s),D3(0,0.81*s,0.04*s),0.10*s,P.steel,.blackenedSteel,sides:16)
    }

    /// The axial compressor's casing, narrowing stage by stage, ending in the centrifugal stage's diffuser.
    mutating func turbineCompressor() {
        let s = ts
        lathe(D3(0,0.50*s,0),D3(0,-1,0),[D2(0.215*s,0),D2(0.205*s,0.12*s),D2(0.19*s,0.24*s),D2(0.18*s,0.28*s),D2(0.28*s,0.29*s),D2(0.29*s,0.33*s),D2(0.20*s,0.35*s),D2(0,0.35*s)],
              P.alloy,.bareSteel,sides:24)
        for n in 0..<5 {
            let y = 0.48*s-Double(n)*0.06*s, r = 0.215*s-Double(n)*0.007*s+0.012*s
            cylinder(D3(0,y-0.006*s,0),D3(0,y+0.006*s,0),r,P.steel,.blackenedSteel,sides:24)
        }
        // Bleed valve and its pipe down to the accessory gearbox side.
        let bleed = D3(0.27*s,0.18*s,0.10*s)
        cylinder(bleed,bleed+D3(0.05*s,0,0),0.04*s,P.steel,.blackenedSteel,sides:10)
    }

    /// The combustion cans round the shaft, the fuel ring feeding them and their igniters.
    mutating func turbineCombustor() {
        let s = ts
        cylinder(D3(0,0.15*s,0),D3(0,-0.10*s,0),0.14*s,P.heatBlue,.bareSteel,sides:18)
        let cans = 6
        for n in 0..<cans {
            let a = 2 * Double.pi*(Double(n)+0.5)/Double(cans), d = D3(sin(a),0,cos(a))
            let c = d*0.20*s
            cylinder(c+D3(0,0.15*s,0),c+D3(0,-0.09*s,0),0.058*s,P.heatBlue,.bareSteel,sides:12)
            lathe(c+D3(0,0.15*s,0),D3(0,1,0),[D2(0.058*s,0),D2(0.04*s,0.02*s),D2(0,0.024*s)],P.heatBlue,.bareSteel,sides:12)
            cylinder(c+D3(0,0.175*s,0),c+D3(0,0.20*s,0),0.01*s,P.copper,.polishedSteel,sides:6)
            if n % 3 == 0 { cylinder(c+d*0.05*s+D3(0,0.05*s,0),c+d*0.085*s+D3(0,0.05*s,0),0.012*s,P.cream,.enamel,sides:6) }
        }
        let ring = (0..<24).map { i -> D3 in let a = 2 * Double.pi*Double(i)/24; return D3(0.20*s*sin(a),0.20*s,0.20*s*cos(a)) }
        pipe(ring,0.008*s,P.copper,.polishedSteel,sides:6,closed:true)
    }

    /// The free power turbine's casing and the exhaust collector behind it.
    mutating func powerTurbine() {
        let s = ts
        lathe(D3(0,-0.10*s,0),D3(0,-1,0),[D2(0.20*s,0),D2(0.21*s,0.08*s),D2(0.24*s,0.22*s),D2(0.25*s,0.30*s),D2(0,0.30*s)],P.heatBlue,.bareSteel,sides:24)
        for y in [-0.12*s,-0.28*s] { cylinder(D3(0,y-0.006*s,0),D3(0,y+0.006*s,0),0.235*s,P.steel,.blackenedSteel,sides:24) }
        // The collector scroll that turns the exhaust upward.
        let scroll = Self.convexHull(Self.circle(D2(0,0),0.27*s,24)+[D2(-0.20*s,0.34*s),D2(0.20*s,0.34*s)])
        prismXZ(scroll,-0.48*s,-0.40*s,P.heatBlue,.bareSteel)
    }

    /// The exhaust stack: up from the collector, or out of the top of the recuperator.
    mutating func turbineExhaust() {
        let s = ts
        if e.recuperator {
            box(D3(-0.26*s,-0.30*s,0.38*s),D3(0.26*s,0.04*s,0.56*s),P.heatBlue,.bareSteel)
            box(D3(-0.28*s,-0.32*s,0.56*s),D3(0.28*s,0.06*s,0.58*s),P.steel,.blackenedSteel)
            return
        }
        box(D3(-0.20*s,-0.47*s,0.30*s),D3(0.20*s,-0.30*s,0.52*s),P.heatBlue,.bareSteel)
        box(D3(-0.22*s,-0.49*s,0.52*s),D3(0.22*s,-0.28*s,0.54*s),P.steel,.blackenedSteel)
    }

    /// The heat exchanger round the hot end: an eight-sided drum with headers top and bottom.
    mutating func recuperator() {
        let s = ts
        let octagon = (0..<8).map { i -> D2 in let a = 2 * Double.pi*(Double(i)+0.5)/8; return D2(0.40*s*sin(a),0.40*s*cos(a)) }
        prismXZ(octagon,-0.42*s,0.12*s,P.paint,.paintedSteel)
        for y in [-0.40*s,-0.15*s,0.10*s] { prismXZ(octagon.map { $0*1.03 },y-0.012*s,y+0.012*s,P.darkPaint,.metal) }
        // Air from the compressor runs back to the matrix and returns warmed to the combustor.
        for sx in [1.0,-1.0] {
            pipe(Self.fillet([D3(sx*0.20*s,0.20*s,0.12*s),D3(sx*0.34*s,0.17*s,0.20*s),D3(sx*0.38*s,0.08*s,0.22*s)],0.05*s),0.05*s,P.alloy,.bareSteel,sides:10)
        }
    }

    /// The reduction gearbox from the power turbine's speed down to the output flange.
    mutating func reductionGear() {
        let s = ts
        let outline = Self.convexHull(Self.circle(D2(0,0),0.24*s,22)+Self.circle(D2(0,-0.14*s),0.17*s,18))
        prismXZ(outline,g.face,-0.48*s,blockPaint,.castArmor)
        prismXZ(outline.map { $0*1.04 },-0.50*s,-0.48*s,blockPaint,.metal)
        lathe(D3(0,g.face,0),D3(0,-1,0),[D2(0.16*s,0),D2(0.16*s,0.01*s),D2(0.12*s,0.02*s),D2(0,0.02*s)],blockPaint,.metal,sides:16)
        outputFlange(D3(0,g.face,0),to:g.outputFace)
        let top = outline.map(\.y).max() ?? 0.24*s
        box(centre:D3(0,-0.60*s,top+k(0.03)),size:D3(0.024,k(0.07),k(0.03)),blockPaint,.castArmor)
    }

    /// The accessory gearbox under the compressor: starter-generator, fuel control and oil pump.
    mutating func turbineAccessories() {
        let s = ts
        box(D3(-0.16*s,0.20*s,-0.36*s),D3(0.16*s,0.60*s,-0.20*s),blockPaint,.castArmor)
        let sg = D3(0.24*s,0.30*s,-0.28*s)
        cylinder(sg-D3(0,0.08*s,0),sg+D3(0,0.18*s,0),0.08*s,P.darkPaint,.metal,sides:14)
        box(D3(0.16*s,0.24*s,-0.30*s),D3(0.18*s,0.36*s,-0.24*s),blockPaint,.castArmor)
        box(D3(-0.34*s,0.30*s,-0.36*s),D3(-0.16*s,0.50*s,-0.22*s),P.alloy,.bareSteel)
        box(centre:D3(-0.25*s,0.40*s,-0.215*s),size:D3(0.10*s,0.08*s,0.012*s),P.cream,.enamel)
        cylinder(D3(-0.25*s,0.35*s,-0.22*s),D3(-0.20*s,0.30*s,0.10*s),0.012*s,P.copper,.polishedSteel,sides:6)
    }

    /// Two pedestals: under the accessory gearbox and under the reduction gearbox.
    mutating func turbineMounts() {
        let s = ts, floor = floorZ
        for (y,top) in [(0.40*s,-0.36*s),(-0.62*s,-0.30*s)] {
            box(D3(-0.12*s,y-0.05*s,floor),D3(0.12*s,y+0.05*s,top-0.012),P.darkPaint,.paintedSteel)
            box(D3(-0.30*s,y-0.08*s,floor),D3(0.30*s,y+0.08*s,floor+0.012),P.darkPaint,.paintedSteel)
            for sx in [1.0,-1.0] { cylinder(D3(sx*0.07*s,y,top-0.012),D3(sx*0.07*s,y,top),0.035*s,P.rubber,.rubber,sides:10) }
        }
    }
}
