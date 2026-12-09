import SwiftUI
import BTDesign

/// A line icon drawn on a 24 × 24 grid: strokes, faint strokes, light fills and accent strokes.
struct Glyph {
    var stroke = Path(), faint = Path(), fill = Path(), accent = Path()

    static func area(_ a: DesignArea) -> Glyph? {
        switch a {
        case .runningGear: return runningGear
        case .hull: return hull
        case .sponsons: return sponsons
        case .turret: return turret
        case .powertrain: return engine
        }
    }
    static func component(_ c: Component) -> Glyph? {
        if let part = c.hullPart { return plate(part) }
        switch c {
        case .runningGear: return runningGear
        case .sponsons: return sponsons
        case .turretRing: return ring
        case .turretBasket: return basket
        case .engine: return engine
        case .gearbox: return gearbox
        case .steering: return steering
        case .finalDrive: return finalDrive
        default: return nil
        }
    }
    static func category(_ c: PartCategory) -> Glyph? {
        switch c {
        case .exterior: return parts["stowageBin"]
        case .mantlets: return mantletCategory
        case .turrets: return area(.turret)
        case .machineGuns: return machineGun
        }
    }
    static func part(_ id: String) -> Glyph? { parts[id] }
}

// MARK: Drawing helpers

private typealias P = (CGFloat,CGFloat)
private extension Path {
    mutating func poly(_ points: [P],closed: Bool = false) {
        guard let first = points.first else { return }
        move(to:CGPoint(x:first.0,y:first.1))
        for p in points.dropFirst() { addLine(to:CGPoint(x:p.0,y:p.1)) }
        if closed { closeSubpath() }
    }
    mutating func line(_ a: P,_ b: P) { poly([a,b]) }
    mutating func box(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,r: CGFloat = 0) {
        addRoundedRect(in:CGRect(x:x,y:y,width:w,height:h),cornerSize:CGSize(width:r,height:r))
    }
    mutating func circle(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat) { addEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)) }
    mutating func oval(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat) { addEllipse(in:CGRect(x:x,y:y,width:w,height:h)) }
    /// An open arc; angles in degrees, clockwise on screen from +x.
    mutating func arc(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ from: Double,_ to: Double) {
        move(to:CGPoint(x:x+r*CGFloat(cos(from * .pi/180)),y:y+r*CGFloat(sin(from * .pi/180))))
        addArc(center:CGPoint(x:x,y:y),radius:r,startAngle:.degrees(from),endAngle:.degrees(to),clockwise:false)
    }
    /// Short radial strokes round a circle, for gear teeth and scales.
    mutating func ticks(_ x: CGFloat,_ y: CGFloat,_ r0: CGFloat,_ r1: CGFloat,count: Int,offset: Double = 0) {
        for k in 0..<count {
            let a = (Double(k)/Double(count)*360+offset) * .pi/180
            line((x+r0*CGFloat(cos(a)),y+r0*CGFloat(sin(a))),(x+r1*CGFloat(cos(a)),y+r1*CGFloat(sin(a))))
        }
    }
}
private func glyph(_ build: (inout Path,inout Path,inout Path,inout Path) -> Void) -> Glyph {
    var g = Glyph(); build(&g.stroke,&g.faint,&g.fill,&g.accent); return g
}

// MARK: Areas and components

private let runningGear = glyph { s,_,f,_ in
    s.box(2,7.5,20,11,r:5.5)
    for x: CGFloat in [7,12,17] { s.circle(x,13,2.5); f.circle(x,13,2.5) }
}
private let hullOutline: [P] = [(2,13.5),(6.5,8.5),(17.5,8.5),(22,10.5),(22,16),(6,17.5)]
private let hull = glyph { s,_,f,_ in
    s.poly(hullOutline,closed:true); f.poly(hullOutline,closed:true)
    s.line((8,11),(10.5,11))
}
private let sponsons = glyph { s,_,f,_ in
    s.box(7,5,10,14,r:1.5)
    s.box(2,10,5,6,r:1); s.box(17,10,5,6,r:1)
    f.box(2,10,5,6,r:1); f.box(17,10,5,6,r:1)
    s.circle(4.5,13,1.1); s.circle(19.5,13,1.1)
}
private let turret = glyph { s,_,f,_ in
    let dome: [P] = [(4,16),(6,10.5),(9,8),(15,8),(17.5,10.5),(18.5,16)]
    s.poly(dome,closed:true); f.poly(dome,closed:true)
    s.line((17.5,11.5),(23,11.5))
    s.line((2.5,17.5),(20,17.5))
    s.poly([(9.5,8),(10.5,6),(13.5,6),(14.5,8)])
}
private let engine = glyph { s,_,f,_ in
    s.box(3,10,13,9,r:1); f.box(3,10,13,9,r:1)
    s.box(4.5,6,4,4,r:0.8); s.box(10.5,6,4,4,r:0.8)
    s.line((16,14.5),(17.5,14.5)); s.circle(20,14.5,2.6)
    s.line((6,13),(13,13)); s.line((6,16),(13,16))
}
private func plate(_ part: HullPart) -> Glyph {
    glyph { _,faint,fill,accent in
        faint.poly(hullOutline,closed:true)
        let p = hullOutline
        switch part {
        case .upperGlacis: accent.line(p[0],p[1])
        case .roof: accent.poly([p[1],p[2],p[3]])
        case .rear: accent.line(p[3],p[4])
        case .floor: accent.line(p[4],p[5])
        case .lowerGlacis: accent.line(p[5],p[0])
        case .sides: accent.box(7.5,10.8,12,4.6,r:0.8); fill.box(7.5,10.8,12,4.6,r:0.8)
        }
    }
}
private let ring = glyph { s,faint,f,_ in
    s.circle(12,12,8.5); s.circle(12,12,5.8)
    faint.ticks(12,12,6.4,8,count:16)
    f.circle(12,12,2)
}
private let basket = glyph { s,faint,f,_ in
    s.oval(3,4.5,18,5.5)
    s.line((5,8),(5,17.5)); s.line((19,8),(19,17.5))
    s.arc(12,17.5,7,0,180)
    faint.arc(12,17.5,7,180,360)
    f.box(9,12,6,4,r:1); s.line((10,16),(10,19)); s.line((14,16),(14,19))
}
private let gearbox = glyph { s,_,f,_ in
    s.circle(9,9.5,5); s.ticks(9,9.5,5,6.8,count:10)
    s.circle(16.8,16.2,3.2); s.ticks(16.8,16.2,3.2,4.7,count:7,offset:12)
    f.circle(9,9.5,1.4); f.circle(16.8,16.2,1.1)
}
private let steering = glyph { s,_,f,_ in
    s.line((3.5,20),(20.5,20))
    s.line((8.5,20),(6.5,5.5)); s.line((15.5,20),(17.5,5.5))
    s.circle(6.3,4.5,1.7); s.circle(17.7,4.5,1.7); f.circle(6.3,4.5,1.7); f.circle(17.7,4.5,1.7)
}
private let finalDrive = glyph { s,_,f,_ in
    s.circle(12,12,6.2)
    for k in 0..<10 {
        let a = Double(k)*36 * .pi/180, d = 0.22
        func at(_ r: CGFloat,_ t: Double) -> P { (12+r*CGFloat(cos(t)),12+r*CGFloat(sin(t))) }
        s.poly([at(6.2,a-d),at(8.8,a),at(6.2,a+d)])
    }
    s.circle(12,12,2.4); f.circle(12,12,2.4)
}

// MARK: Part categories

private let mantletCategory = glyph { s,_,f,_ in
    let shield: [P] = [(4,5),(20,5),(20,15),(12,20.5),(4,15)]
    s.poly(shield,closed:true); f.poly(shield,closed:true)
    s.circle(12,11.5,2.4)
}
private let machineGun = glyph { s,faint,_,_ in
    s.line((2,10),(12,10))
    faint.box(4,8.7,6,2.6,r:1.3)
    s.box(12,8,7,4.6,r:0.8)
    s.poly([(19,8.8),(22.5,10.5),(22.5,13.5),(19,12.2)])
    s.line((15,12.6),(13.8,16.5))
}

// MARK: Parts

private let parts: [String: Glyph] = [
    "headlight": glyph { s,_,f,_ in
        s.circle(9.5,12,5.2); f.circle(9.5,12,3)
        s.arc(9.5,12,7.2,200,340)
        s.poly([(9.5,17.2),(9.5,21),(13.5,21)])
        s.line((17,8.5),(21,6.5)); s.line((17.5,12),(22,12)); s.line((17,15.5),(21,17.5))
    },
    "stowageBin": glyph { s,_,f,_ in
        s.box(3,9,16,10,r:1); f.box(3,9,16,10,r:1)
        s.poly([(3,9),(6.5,5.5),(22,5.5),(19,9)])
        s.poly([(19,9),(22,5.5),(22,15.5),(19,19)])
        s.line((8.5,9),(8.5,19)); s.line((14,9),(14,19))
    },
    "fuelCans": glyph { s,faint,f,_ in
        for x: CGFloat in [3,13] {
            s.box(x,8,8,13,r:1.2); f.box(x,8,8,13,r:1.2)
            faint.line((x+1.5,10.5),(x+6.5,18.5)); faint.line((x+6.5,10.5),(x+1.5,18.5))
            s.poly([(x+1.5,8),(x+1.5,5),(x+5,5),(x+5,8)])
        }
    },
    "spareLinks": glyph { s,_,f,_ in
        for (i,x) in ([2,9,16] as [CGFloat]).enumerated() {
            let y: CGFloat = i == 1 ? 8 : 10
            s.box(x,y,6,6,r:1.6); f.box(x,y,6,6,r:1.6)
            s.circle(x+1.8,y+3,0.7); s.circle(x+4.2,y+3,0.7)
        }
        s.line((5,16),(5,19)); s.line((12,14),(12,17)); s.line((19,16),(19,19))
    },
    "smokeDischargers": glyph { s,_,f,_ in
        s.box(3,16,18,4,r:1); f.box(3,16,18,4,r:1)
        for x: CGFloat in [5.5,10.5,15.5] {
            s.poly([(x,16),(x+2.4,6),(x+5,6.6),(x+2.6,16)])
            s.circle(x+3.7,5.8,1)
        }
    },
    "towCable": glyph { s,faint,_,_ in
        s.oval(2.5,6,12,8); faint.oval(4.5,8,12,8); s.oval(6.5,10,12,8)
        s.line((17,16.5),(19,18)); s.circle(20.5,19.2,1.9)
    },
    "visionBlock": glyph { s,_,f,_ in
        s.poly([(5,6),(19,6),(21,12),(3,12)],closed:true)
        f.box(6,8.2,12,1.8,r:0.9)
        s.box(8,12,8,6.5,r:0.5)
        s.line((4.5,18.5),(19.5,18.5))
    },
    "antenna": glyph { s,_,f,_ in
        s.box(8,18,8,3,r:1); f.box(8,18,8,3,r:1)
        s.poly([(12,18),(13.6,16.8),(10.6,15.6),(13.6,14.4),(12,13.2)])
        s.line((12,13.2),(15.5,2.8)); s.circle(15.7,2.4,0.9)
    },
    "trackGuard": glyph { s,faint,f,_ in
        faint.box(2,12.5,20,8,r:4)
        s.poly([(1.5,10.5),(4.5,7.5),(22,7.5),(22,10)])
        f.poly([(1.5,10.5),(4.5,7.5),(22,7.5),(22,10)],closed:true)
        s.line((8,7.5),(8,12)); s.line((16,7.5),(16,12))
    },
    "flatMantlet": glyph { s,_,f,_ in
        s.box(4,4,16,16,r:1)
        for (x,y) in [(6.5,6.5),(17.5,6.5),(6.5,17.5),(17.5,17.5)] as [P] { f.circle(x,y,0.8); s.circle(x,y,0.8) }
        s.box(10.5,7.5,3,9,r:1.5); f.box(10.5,7.5,3,9,r:1.5)
    },
    "boxMantlet": glyph { s,_,f,_ in
        s.box(3.5,8,12.5,11.5,r:0.5)
        s.poly([(3.5,8),(7.5,4),(20.5,4),(16,8)])
        s.poly([(16,8),(20.5,4),(20.5,15.5),(16,19.5)])
        s.circle(9.75,13.75,2.2); f.circle(9.75,13.75,2.2)
    },
    "roundedMantlet": glyph { s,_,f,_ in
        var dome = Path(); dome.move(to:CGPoint(x:3,y:18)); dome.addArc(center:CGPoint(x:12,y:18),radius:9,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false); dome.closeSubpath()
        s.addPath(dome); f.addPath(dome)
        s.circle(12,13,2.3)
    },
    "internalMantlet": glyph { s,_,f,_ in
        let front: [P] = [(3,19.5),(5.5,5.5),(18.5,5.5),(21,19.5)]
        s.poly(front,closed:true); f.poly(front,closed:true)
        s.box(9.5,10,5,6,r:1); s.circle(12,13,1.3)
    },
    "pigsHeadMantlet": glyph { s,_,f,_ in
        let bell: [P] = [(3,4.5),(9.5,6.5),(16,10.2),(16,13.8),(9.5,17.5),(3,19.5)]
        s.poly(bell,closed:true); f.poly(bell,closed:true)
        s.line((16,12),(23,12))
    },
    "rotorShield": glyph { s,_,f,_ in
        var band = Path()
        band.addArc(center:CGPoint(x:12,y:23),radius:11,startAngle:.degrees(200),endAngle:.degrees(340),clockwise:false)
        band.addArc(center:CGPoint(x:12,y:23),radius:7,startAngle:.degrees(340),endAngle:.degrees(200),clockwise:true)
        band.closeSubpath()
        s.addPath(band); f.addPath(band)
        s.circle(12,14.3,1.7)
    },
    "coaxialMG": glyph { s,_,f,_ in
        s.box(2,7.5,14.5,3.6,r:1.3)
        s.box(16,5,6,14,r:1); f.box(16,5,6,14,r:1)
        s.line((7,15),(16,15)); s.box(13,13.7,3,2.6,r:0.6)
    },
    "ballMountMG": glyph { s,faint,f,_ in
        faint.poly([(4,3),(8,3),(8,21),(4,21)])
        faint.circle(11,12,6.2)
        s.circle(11,12,4.4); f.circle(11,12,4.4)
        s.line((15.4,12),(23,12))
    },
    "pintleMG": glyph { s,_,f,_ in
        s.line((12,21),(12,12)); s.box(8,20,8,2.2,r:1); f.box(8,20,8,2.2,r:1)
        s.line((2.5,9),(13,9)); s.box(12.5,7,6,4.2,r:0.8)
        s.poly([(18.5,7.8),(22,9.5),(22,11.5),(18.5,10.6)])
    },
    "cupolaAA": glyph { s,_,f,_ in
        var dome = Path(); dome.move(to:CGPoint(x:3.5,y:19)); dome.addArc(center:CGPoint(x:12,y:19),radius:8.5,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false); dome.closeSubpath()
        s.addPath(dome); f.addPath(dome)
        s.line((2,19),(22,19))
        s.line((12,11),(21,3.5)); s.circle(12,11,1.6)
    },
    "heavyMG": glyph { s,faint,f,_ in
        s.box(2,8.6,13,3.6,r:1.8)
        for x: CGFloat in [4.5,7.5,10.5] { faint.line((x,10.4),(x+1.2,10.4)) }
        s.box(14,7,6,6.5,r:1); f.box(14,7,6,6.5,r:1)
        s.line((20,8),(22.5,8)); s.line((20,12.5),(22.5,12.5))
        s.line((16.5,13.5),(12.5,21)); s.line((16.5,13.5),(20.5,21))
    },
    "twinAA": glyph { s,_,f,_ in
        s.line((6.5,14),(19,3.5)); s.line((9,16.5),(21.5,6))
        s.circle(8,16,3); f.circle(8,16,3)
        s.line((8,19),(8,21.5)); s.line((4,21.5),(12,21.5))
    },
]

/// Draws a glyph at any size, centred, with round caps.
struct GlyphView: View {
    let glyph: Glyph
    var color: Color
    var accent: Color = Theme.accent
    var lineWidth: CGFloat = 1.55
    var body: some View {
        Canvas { ctx,size in
            let s = min(size.width,size.height)/24
            let t = CGAffineTransform(translationX:(size.width-24*s)/2,y:(size.height-24*s)/2).scaledBy(x:s,y:s)
            let w = lineWidth*max(0.85,min(1.4,s))
            let style = StrokeStyle(lineWidth:w,lineCap:.round,lineJoin:.round)
            ctx.fill(glyph.fill.applying(t),with:.color(color.opacity(0.22)))
            ctx.stroke(glyph.faint.applying(t),with:.color(color.opacity(0.4)),style:style)
            ctx.stroke(glyph.stroke.applying(t),with:.color(color),style:style)
            ctx.stroke(glyph.accent.applying(t),with:.color(accent),style:StrokeStyle(lineWidth:w*1.9,lineCap:.round,lineJoin:.round))
        }
    }
}

// MARK: Shaping

/// A hull in plan, nose to the right, for the mirroring toggles.
private let planOutline: [P] = [(3,7.5),(17.5,7.5),(21.5,10),(21.5,14),(17.5,16.5),(3,16.5)]
extension Glyph {
    /// Left and right copy each other across the centreline.
    static let mirrorSides = glyph { s,faint,f,a in
        s.poly(planOutline,closed:true); f.poly(planOutline,closed:true)
        a.line((1.5,12),(23,12))
        faint.line((10,9.5),(10,5)); faint.line((10,14.5),(10,19))
    }
    /// Front and rear copy each other across the middle.
    static let mirrorEnds = glyph { s,faint,f,a in
        s.poly(planOutline,closed:true); f.poly(planOutline,closed:true)
        a.line((12,4.5),(12,19.5))
        faint.line((8.5,12),(5,12)); faint.line((15.5,12),(19,12))
    }
    /// Each stock turret shape in side view, front to the right.
    static func turretShape(_ shape: TurretShape) -> Glyph {
        let profile: [P]
        switch shape {
        case .sloped: profile = [(2.5,17),(4.5,10),(15.5,10),(20,17)]
        case .box: profile = [(3,17),(3,9),(19.5,9),(19.5,17)]
        case .cast: profile = [(3.5,17),(3,13),(4.5,10),(7.5,8.2),(12,7.6),(16,8.6),(18.5,11),(19.5,14),(19,17)]
        case .dome: profile = [(3,17),(2,15),(4,12.4),(8,10.8),(12,10.4),(16,10.9),(19.5,12.6),(21,15),(20,17)]
        case .composite: profile = [(1.5,17),(1.5,11),(16,11),(21.5,12.5),(21.5,17)]
        }
        return glyph { s,faint,f,_ in
            s.poly(profile,closed:true); f.poly(profile,closed:true)
            faint.line((1,19),(23,19))
        }
    }
}
