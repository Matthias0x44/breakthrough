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
                Readout("Width over tracks",format(Double(fit.offset*2+fit.width),2)+" m"),
                Readout("Drive teeth","\(fit.teeth) per crown"),
                Readout("Track links","\(fit.links) per side · "+format(Double(fit.pitch)*1000,0)+" mm pitch"),
            ]
        case .sponsons:
            return [Readout("Width at shelves",format(d.hull.upperWidth*(d.hull.form?.belt.width ?? 1),2)+" m")]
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
            return connectionRows(.engine,d)+engineRows(d)
        case .gearbox, .steering, .finalDrive:
            return connectionRows(component,d)+drivetrainRows(component,d)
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
    public static func ringMargin(_ d: VehicleDesign) -> Double { RoofDeck(d.hull).maxDiameter(at:d.turret.ring.center)-d.turret.ring.diameter }
    public static func basketClearance(_ d: VehicleDesign) -> Double { d.hull.height-d.turret.basket.depth-d.hull.floor.thickness/1000 }
    /// Newton metres at the rated speed.
    public static func engineTorque(_ d: VehicleDesign) -> Double { EnginePerformance(d.powertrain.engine).rated.torque }
    /// Clutch capacity over the engine's peak torque.
    public static func clutchMargin(_ d: VehicleDesign) -> Double { DrivetrainPerformance(d).clutchMargin }
    /// Kilometres an hour in top gear at the rated speed, ignoring resistance.
    public static func topSpeed(_ d: VehicleDesign) -> Double { DrivetrainPerformance(d).speeds.last ?? 0 }
    /// Newtons at both sprocket rims in first gear at the torque peak, after the train's losses.
    public static func tractiveEffort(_ d: VehicleDesign) -> Double { DrivetrainPerformance(d).tractiveEffort }

    static func format(_ v: Double,_ decimals: Int) -> String { String(format:"%.\(decimals)f",v) }
    public static func grouped(_ v: Double) -> String { Int(v.rounded()).formatted() }

    static func engineRows(_ d: VehicleDesign) -> [Readout] {
        let e = d.powertrain.engine, p = EnginePerformance(e), r = p.rated
        let layout = d.engineLayout, box = layout.envelope, fit = d.engineFit()
        var rows = [
            Readout("Power",grouped(r.power)+" hp at "+grouped(r.rpm)+" rpm",
                    warning:r.power < 50 ? "Friction eats almost everything this engine makes." : nil),
            Readout("Torque",grouped(r.torque)+" N·m · peak "+grouped(p.peakTorque.torque)+" at "+grouped(p.peakTorque.rpm)),
            Readout("Torque rise",format(p.torqueRise,2)+" ×",
                    warning:p.torqueRise < 1.03 ? "Nothing in reserve below rated speed: it will lug and stall on slopes." : nil),
        ]
        if e.isPiston {
            rows += [
                Readout("Displacement","\(e.totalCylinders) cylinders · "+format(e.displacement,1)+" L · "+format(p.specificOutput,1)+" hp/L"),
                Readout("Mean piston speed",format(r.pistonSpeed,1)+" m/s",
                        warning:r.pistonSpeed > 13 ? "Rings and bores will wear out quickly at this speed." : nil),
                Readout("Peak cylinder pressure",grouped(r.peakPressure)+" of "+grouped(e.block.pressureLimit)+" bar",
                        warning:r.peakPressure > e.block.pressureLimit ? "More than the "+e.block.title.lowercased()+" block can hold: gaskets will blow." : nil),
            ]
            if let f = p.firing {
                rows.append(Readout("Firing",f.isEven ? "Even, every "+grouped(f.ideal)+"°" : "Uneven, "+grouped(f.shortest)+"° to "+grouped(f.longest)+"°",
                                    warning:f.spread > 0.6 ? "Cylinders fire in bunches: the crank and drive line take the blows." : nil))
            }
            rows.append(Readout("Balance",p.balanceTitle,warning:p.balance < 0.65 ? "It will shake its bearers loose and tire the crew." : nil))
            if let k = p.knockMargin {
                rows.append(Readout("Knock margin",(k >= 0 ? "+" : "−")+grouped(abs(k))+" octane",
                                    warning:k < 0 ? "Knocks on this fuel: the timing is retarded and the pistons are at risk." : nil))
            }
        } else {
            rows.append(Readout("Compressor delivery",format(r.peakPressure,1)+" bar · "+format(r.airFlow,1)+" kg/s"))
            if let idle = p.idleFuel {
                rows.append(Readout("Idling fuel",grouped(idle*100)+" % of full load",
                                    warning:idle > 0.3 ? "Idles thirstily: it will drain its tanks standing still." : nil))
            }
        }
        rows += [
            Readout("Exhaust temperature",grouped(r.exhaustTemperature)+" °C",
                    warning:e.isPiston && r.exhaustTemperature > 680 ? "Hot enough to burn the exhaust valves." : nil),
            Readout("Exhaust",p.smoke.title,warning:p.smoke == .black ? "A black plume gives the tank away and fouls the engine." : nil),
            Readout("Fuel use",grouped(r.specificFuel)+" g/kWh · "+grouped(r.fuelFlow/e.fuel.density)+" L/h"),
        ]
        if e.isPiston {
            let fans = r.fanPower > 0.5 ? " · fans take "+grouped(r.fanPower*1.341)+" hp" : ""
            rows.append(Readout(e.isAirCooled ? "Heat to cooling air" : "Heat to coolant",grouped(r.heatToCoolant)+" kW"+fans))
        }
        rows += [
            Readout("Fire risk",p.fireRiskTitle,warning:p.fireRisk >= 0.7 ? "Petrol vapour: a hit in the engine bay will likely start a fire." : nil),
            Readout("Dry mass",grouped(p.mass)+" kg · "+format(r.power/p.mass,2)+" hp/kg"),
            Readout("Reliability",grouped(p.reliability*100)+" % · "+p.reliabilityTitle,
                    warning:p.reliability < 0.6 ? p.concerns.first : nil),
        ]
        if p.hardToStart {
            rows.append(Readout("Cold start","Needs heaters",warning:"Too little compression to start below freezing."))
        }
        rows.append(Readout("Envelope",format(box.max.y-box.min.y,2)+" × "+format(box.max.x-box.min.x,2)+" × "+format(box.max.z-box.min.z,2)+" m"))
        let along = e.position, side = e.lateral
        let alongText = abs(along) < 0.005 ? "Centred" : format(abs(along),2)+" m "+(along > 0 ? "forward" : "aft")
        let sideText = abs(side) < 0.005 ? "on centreline" : format(abs(side),2)+" m off centre"
        let place = alongText+" · "+sideText
        rows.append(Readout("Placement",place,warning:fit.fitsFloor ? nil : "Too big for the hull floor."))
        rows.append(Readout("Roof clearance",grouped(fit.roofClearance*1000)+" mm",
                            warning:fit.roofClearance < 0 ? "The engine stands through the roof." : nil))
        if !fit.fouledTurrets.isEmpty {
            rows.append(Readout("Turret basket","Fouled",warning:"The engine is in the way of a turret basket."))
        }
        return rows
    }
}
