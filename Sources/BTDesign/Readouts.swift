import Foundation

/// A derived figure shown under the parameters, with an optional warning when the design will not work as drawn.
public struct Readout: Identifiable, Equatable {
    public let title: String, value: String
    public let warning: String?
    public var id: String { title }
    init(_ title: String,_ value: String,warning: String? = nil) { self.title = title; self.value = value; self.warning = warning }
}

public enum Readouts {
    public static func of(_ component: Component,_ d: VehicleDesign) -> [Readout] {
        if let part = component.hullPart {
            let p = d.hull[part]
            var rows: [Readout] = []
            if part.isAngled {
                rows.append(Readout("Line-of-sight thickness",format(lineOfSight(p),0)+" mm"))
            }
            rows.append(Readout("Hull volume",format(d.hull.length*d.hull.width*d.hull.height,1)+" m³"))
            rows.append(Readout("Overall height",format(d.hull.height+d.hull.groundClearance,2)+" m"))
            return rows
        }
        switch component {
        case .runningGear:
            let g = d.runningGear, fit = TrackLayout(d)
            let spacing = Double(fit.run)/Double(fit.wheelCount-1)
            let overlap = spacing < g.wheelDiameter && !g.suspension.allowsOverlap
            return [
                Readout("Wheel spacing",format(spacing*1000,0)+" mm",
                        warning:overlap ? "Wheel diameter is limited by the available spacing." : nil),
                Readout("Fitted wheel diameter",format(Double(fit.roadRadius)*2000,0)+" mm"),
                Readout("Track gauge",format(Double(fit.offset)*2,2)+" m"),
                Readout("Width over tracks",format(Double(fit.offset*2+fit.width),2)+" m",
                        warning:g.trackOffset-g.trackWidth/2 < d.lowerHullHalfWidth ? "Track offset increased to clear the hull side." : nil),
                Readout("Drive teeth","\(fit.teeth) per crown"),
                Readout("Track links","\(fit.links) per side · "+format(Double(fit.pitch)*1000,0)+" mm pitch"),
            ]
        case .sponsons:
            guard d.sponsons.enabled else { return [Readout("Armament sponsons","None fitted")] }
            let s = d.sponsons
            let outside = d.hull.width/2+s.protrusion, track = d.runningGear.trackOffset+d.runningGear.trackWidth/2
            return [
                Readout("Width over sponsons",format(max(outside*2,widthOverTracks(d)),2)+" m"),
                Readout("Clearance over track",format((outside > track ? 0 : track-outside)*1000,0)+" mm"),
                Readout("Sponson faces",format(s.armour,0)+" mm × \(s.sides.count)"),
            ]
        case .turretRing:
            let margin = ringMargin(d)
            return [
                Readout("Ring margin",format(margin*1000,0)+" mm",warning:margin < 0.1 ? "The ring is too wide for the hull roof." : nil),
                Readout("Full traverse",format(360/d.turret.ring.traverseRate,1)+" s"),
            ]
        case .turretBasket:
            let clearance = basketClearance(d)
            return [
                Readout("Floor clearance",format(clearance*1000,0)+" mm",warning:clearance < 0 ? "The basket hangs through the floor plate." : nil),
                Readout("Crew in turret","\(d.turret.basket.crew) of \(d.turret.basket.crew+2)"),
            ]
        case .engine:
            let e = d.powertrain.engine
            return [
                Readout("Specific output",format(e.power/e.displacement,1)+" hp/L"),
                Readout("Torque at rated speed",format(engineTorque(d),0)+" N·m"),
                Readout("Per cylinder",format(e.displacement/Double(e.cylinders),2)+" L"),
            ]
        case .clutch:
            let margin = clutchMargin(d)
            return [Readout("Torque margin",format(margin,2)+" ×",warning:margin < 1.1 ? "The clutch will slip at full power." : nil)]
        case .gearbox:
            let g = d.powertrain.gearbox
            return [
                Readout("Gear spread",format(g.firstRatio/g.topRatio,2)+" : 1"),
                Readout("Step between gears",g.forwardGears > 1 ? format(pow(g.firstRatio/g.topRatio,1/Double(g.forwardGears-1)),2)+" ×" : "—"),
            ]
        case .steering:
            let s = d.powertrain.steering
            return [
                Readout("Turn radius to gauge",format(s.fixedRadius/(d.runningGear.trackOffset*2),1)+" ×"),
                Readout("Pivot turn",s.neutralSteer ? "Neutral steer" : "Brake one track"),
            ]
        case .finalDrive:
            return [
                Readout("Top speed",format(topSpeed(d),1)+" km/h"),
                Readout("Tractive effort, first",format(tractiveEffort(d)/1000,1)+" kN"),
            ]
        default: return []
        }
    }

    // MARK: Figures

    public static func lineOfSight(_ p: Plate) -> Double { p.thickness/cos(p.angle * .pi/180) }
    public static func wheelSpacing(_ g: RunningGear) -> Double { g.contactLength/Double(max(1,g.roadWheels-1)) }
    public static func widthOverTracks(_ d: VehicleDesign) -> Double {
        let fit=TrackLayout(d)
        return Double(fit.offset*2+fit.width)
    }
    public static func trackLinks(_ d: VehicleDesign) -> Int {
        TrackLayout(d).links
    }
    public static func ringMargin(_ d: VehicleDesign) -> Double { d.hull.width-d.turret.ring.diameter }
    public static func basketClearance(_ d: VehicleDesign) -> Double { d.hull.height-d.turret.basket.depth-d.hull.floor.thickness/1000 }
    /// Newton metres at the rated speed.
    public static func engineTorque(_ d: VehicleDesign) -> Double {
        let e = d.powertrain.engine
        return e.power*745.7/(e.ratedSpeed*2 * .pi/60)
    }
    public static func clutchMargin(_ d: VehicleDesign) -> Double { d.powertrain.clutch.torqueCapacity/engineTorque(d) }
    /// Kilometres an hour in top gear at the rated speed, ignoring slip and resistance.
    public static func topSpeed(_ d: VehicleDesign) -> Double {
        let p = d.powertrain
        return p.engine.ratedSpeed/60 * .pi*p.finalDrive.sprocketDiameter/(p.gearbox.topRatio*p.finalDrive.ratio)*3.6
    }
    /// Newtons at the sprocket rim in first gear, at 85 % transmission efficiency.
    public static func tractiveEffort(_ d: VehicleDesign) -> Double {
        let p = d.powertrain
        return engineTorque(d)*p.gearbox.firstRatio*p.finalDrive.ratio*0.85/(p.finalDrive.sprocketDiameter/2)
    }

    static func format(_ v: Double,_ decimals: Int) -> String { String(format:"%.\(decimals)f",v) }
}
