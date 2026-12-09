import Foundation
import simd

public enum ShaftLink: String, CaseIterable, Codable {
    case propeller, left, right
    public var title:String {
        switch self {
        case .propeller:return "Engine → gearbox"
        case .left:return "Left steering → final drive"
        case .right:return "Right steering → final drive"
        }
    }
    /// The part whose output flange drives the shaft, and the part it drives.
    public var from:Component { self == .propeller ? .engine:.steering }
    public var to:Component { self == .propeller ? .gearbox:.finalDrive }
    public var fromTitle:String { switch self {case .propeller:return "engine";case .left:return "left steering unit";case .right:return "right steering unit"} }
    public var toTitle:String { switch self {case .propeller:return "gearbox";case .left:return "left final drive";case .right:return "right final drive"} }
}

/// The station is measured between flanges, so a saved joint follows the engine or transmission.
/// Offsets are metres above/across the direct shaft in vehicle coordinates.
public struct ShaftGuide: Codable, Equatable {
    public var station:Double, rise:Double, lateral:Double
    public init(station:Double,rise:Double=0,lateral:Double=0) {
        self.station=station; self.rise=rise; self.lateral=lateral
    }
}
public struct ShaftRouting: Codable, Equatable {
    public var setback=0.0
    private var propeller=[ShaftGuide](), left=[ShaftGuide](), right=[ShaftGuide]()
    public init() {}
    public subscript(_ link:ShaftLink)->[ShaftGuide] {
        get {switch link {case .propeller:return propeller;case .left:return left;case .right:return right}}
        set {switch link {case .propeller:propeller=newValue;case .left:left=newValue;case .right:right=newValue}}
    }
}

public struct ShaftRun {
    public typealias Point=SIMD3<Double>
    public let start:Point, end:Point, radius:Double
    public let enabled:Bool
    public let guides:[ShaftGuide], points:[Point]
    public var length:Double {zip(points,points.dropFirst()).reduce(0){$0+simd_distance($1.0,$1.1)}}
    public var minimumStationGap:Double { min(1, max(0.09,0.13/max(0.001,abs(end.x-start.x)))) }
    public var largestSpan:Int? {
        guard enabled,guides.count<4 else {return nil}
        let stations=[0]+guides.map(\.station)+[1]
        var k=0
        for i in 1..<(stations.count-1) {
            if stations[i+1]-stations[i] > stations[k+1]-stations[k] { k=i }
        }
        return stations[k+1]-stations[k]>=2*minimumStationGap ? k:nil
    }
    public var jointAngle:Double {
        guard enabled else {return 0}
        let axis=Point(end.x>=start.x ? 1:-1,0,0)
        let directions=[axis]+zip(points,points.dropFirst()).compactMap { a,b -> Point? in
            let v=b-a;return simd_length(v)>0.00001 ? simd_normalize(v):nil
        }+[axis]
        return zip(directions,directions.dropFirst()).map{acos(min(1,max(-1,simd_dot($0,$1))))*180 / .pi}.max() ?? 0
    }

    init(start:Point,end:Point,radius:Double,enabled:Bool,custom:[ShaftGuide],interior:HullInterior) {
        self.start=start;self.end=end;self.radius=radius;self.enabled=enabled
        let step=min(1,max(0.09,0.13/max(0.001,abs(end.x-start.x))))
        let capacity=max(0,min(4,Int(floor(1/step))-1))
        let raw=enabled ? Array(custom.prefix(capacity)):[]
        var fitted=[ShaftGuide](), path=[start], previous=0.0
        for (i,g) in raw.enumerated() {
            let t=min(1-step*Double(raw.count-i),max(previous+step,g.station))
            let line=start+(end-start)*t
            let y=min(interior.ceiling-radius,max(interior.floorHeight+radius,line.y+g.rise))
            let width=max(0,interior.bounds(from:y-radius,to:y+radius).half-radius)
            let z=min(width,max(-width,line.z+g.lateral))
            let p=Point(line.x,y,z)
            path.append(p); fitted.append(ShaftGuide(station:t,rise:y-line.y,lateral:z-line.z)); previous=t
        }
        path.append(end);points=path;guides=fitted
    }
    public func inserted()->(guides:[ShaftGuide],index:Int)? {
        guard let i=largestSpan else {return nil}
        let left=i==0 ? ShaftGuide(station:0):guides[i-1]
        let right=i==guides.count ? ShaftGuide(station:1):guides[i]
        let guide=ShaftGuide(station:(left.station+right.station)/2,rise:(left.rise+right.rise)/2,lateral:(left.lateral+right.lateral)/2)
        var result=guides;result.insert(guide,at:i);return(result,i)
    }
    public func moving(_ i:Int,to p:Point)->[ShaftGuide]? {
        guard guides.indices.contains(i),abs(end.x-start.x)>0.001 else {return nil}
        let t=min((i+1==guides.count ? 1:guides[i+1].station)-minimumStationGap,
                  max((i==0 ? 0:guides[i-1].station)+minimumStationGap,(p.x-start.x)/(end.x-start.x)))
        let base=start+(end-start)*t
        var result=guides;result[i]=ShaftGuide(station:t,rise:p.y-base.y,lateral:p.z-base.z)
        return result
    }

    /// Clip each segment against the basket's expanded circular footprint before taking its highest point.
    public func clearance(below bottom:Double,center:SIMD2<Double>,basketRadius:Double)->Double? {
        var gap:Double?
        for (a,b) in zip(points,points.dropFirst()) {
            let v=b-a, delta=SIMD2(a.x,a.z)-center, step=SIMD2(v.x,v.z)
            let aa=simd_dot(step,step),bb=simd_dot(delta,step),cc=simd_dot(delta,delta)-pow(basketRadius+radius,2)
            var lo=0.0,hi=1.0
            if aa<1e-12 {if cc>0 {continue}}
            else {
                let discriminant=bb*bb-aa*cc
                if discriminant<0 {continue}
                lo=max(0,(-bb-sqrt(discriminant))/aa);hi=min(1,(-bb+sqrt(discriminant))/aa)
                if lo>hi {continue}
            }
            gap=min(gap ?? .infinity,bottom-a.y-max(v.y*lo,v.y*hi)-radius)
        }
        return gap
    }
}

public extension DrivetrainLayout {
    func shaft(_ link:ShaftLink)->ShaftRun {
        if link == .propeller {
            return ShaftRun(start:engineOutput,end:gearboxInput,radius:Self.shaftRadius,enabled:true,custom:routing[link],interior:interior)
        }
        let s:Double=link == .left ? -1:1
        let z=s*(steeringOuter+finalInner-0.025)/2
        if setback>0 {
            return ShaftRun(start:.init(cross.x+direction*0.06,cross.y,z),end:.init(finalInput.x-direction*0.06,finalInput.y,z),
                            radius:0.026,enabled:true,custom:routing[link],interior:interior)
        }
        return ShaftRun(start:.init(cross.x,cross.y,s*steeringOuter),end:.init(finalInput.x,finalInput.y,s*(finalInner-0.025)),
                        radius:0.04,enabled:false,custom:[],interior:interior)
    }
}

public extension VehicleDesign {
    /// Clearance of the visible shaft tube against the same component envelopes used for cutaway picking.
    func shaftInterference(_ link:ShaftLink,layout:DrivetrainLayout)->String? {
        let run=layout.shaft(link)
        guard run.enabled,layout.connected.contains(link) else {return nil}
        let placed=enginePlacement
        let engine=powertrain.isFitted(.engine) ? placed.layout.boxes.map{("engine",placed.vehicle($0))}:[]
        let boxes=engine+layout.parts.map{part in
            (part.box == layout.driver.box ? "driver’s station":part.component.title.lowercased(),part.box)
        }
        for (a,b) in zip(run.points,run.points.dropFirst()) {
            let delta=b-a
            var stations=[0.0,1.0]
            if abs(delta.y)>1e-8 {
                for offset in [-run.radius,0,run.radius] {
                    let t=(layout.interior.waistTub.y+offset-a.y)/delta.y
                    if t>0 && t<1 {stations.append(t)}
                }
            }
            for t in stations {
                let p=a+delta*t, r=run.radius
                let bounds=layout.interior.bounds(from:p.y-r,to:p.y+r)
                if p.x-r<bounds.rear || p.x+r>bounds.front || abs(p.z)+r>bounds.half ||
                    p.y-r<layout.interior.floorHeight-1e-8 || p.y+r>layout.interior.ceiling+1e-8 {return "Shaft intersects the hull."}
            }
            for (label,box) in boxes {
                var lo=0.0,hi=1.0
                for axis in 0..<3 {
                    let low=box.min[axis]-run.radius, high=box.max[axis]+run.radius
                    if abs(delta[axis])<1e-9 {
                        if a[axis]<low || a[axis]>high {hi = -1;break}
                    } else {
                        let u=(low-a[axis])/delta[axis],v=(high-a[axis])/delta[axis]
                        lo=max(lo,min(u,v));hi=min(hi,max(u,v))
                    }
                }
                if lo<=hi {
                    // The flange intentionally enters its mating housing.
                    let length=simd_length(delta)
                    if a==run.start && hi*length<=0.13 {continue}
                    if b==run.end && (1-lo)*length<=0.13 {continue}
                    return "Shaft intersects the \(label)."
                }
            }
        }
        let roof=RoofDeck(hull).height+HullInterior.benchLift
        for i in 0..<mountCount {
            let turret=self[mount:i]
            if let gap=run.clearance(below:roof-turret.basket.depth,center:turret.ring.center,basketRadius:turret.ring.diameter/2),gap<0 {
                return "Shaft intersects turret basket \(i+1)."
            }
        }
        return nil
    }
}
