import Foundation
import simd

extension Readouts {
    static func drivetrainRows(_ component: Component,_ d: VehicleDesign) -> [Readout] {
        let p = d.powertrain, perf = DrivetrainPerformance(d), layout = d.drivetrainLayout
        let peak = perf.engine.peakTorque.torque
        func kg(_ v: Double) -> String { grouped(v)+" kg" }
        switch component {
        case .gearbox:
            // One assembly: the clutch's figures first, then the gears', then what the two pass and weigh together.
            let c = p.clutch, g = p.gearbox, set = perf.gears
            var rows: [Readout] = []
            if c.isFriction {
                rows.append(Readout("Torque capacity",grouped(c.torqueCapacity)+" N·m · "+format(perf.clutchMargin,2)+" × peak",
                                    warning:perf.clutchMargin < 1.1 ? "The clutch slips at full torque and will burn out on the first hill." : nil))
                rows.append(Readout("Pedal effort",format(c.pedalForce,0)+" kgf",
                                    warning:c.pedalForce > 35 ? "Too heavy to hold down: the driver tires and every change is slow." : nil))
            } else {
                rows.append(Readout("Slip at full load",format((1-c.speedRatio)*100,0)+" %"))
                rows.append(Readout("Pedal effort","No clutch pedal"))
                if c.stallMultiplication > 1 { rows.append(Readout("Torque at stall",format(c.stallMultiplication,1)+" × the engine's")) }
            }
            rows.append(Readout(c.isFriction ? "Clutch bell" : "Housing",format(layout.bellLength*1000,0)+" mm long, "+format(layout.bellRadius*2000,0)+" mm across"))
            let ratios = set.forward.map { format($0.ratio,2) }.joined(separator:" · ")+(set.reverse.map { " · R "+format($0.ratio,2) } ?? "")
            let teeth = set.all.map { "\($0.input):\($0.output)" }.joined(separator:" ")
            let speeds = perf.speeds.map { format($0,0) }.joined(separator:" · ")+" km/h"
            let length = format((-layout.apex+layout.barrelRadius)*1000,0), width = format(layout.caseHalf*2000,0)
            let caseText = length+" mm long with the clutch, "+width+" mm wide"
            rows += [
                Readout("Ratios",ratios),
                Readout("Teeth",teeth),
                Readout("Speed in each gear",speeds+(perf.reverseSpeed.map { " · R "+format($0,0) } ?? ""),
                        warning:set.reverse == nil ? "No reverse: the tank cannot back out of a ditch or a dead end." : nil),
                Readout("After an upshift",grouped(perf.shiftDrop.rpm)+" rpm, "+format(perf.shiftDrop.power*100,0)+" % of full power",
                        warning:perf.shiftDrop.power < 0.65 ? "The steps are too wide for this engine: it bogs down after every change." : nil),
                Readout("Tooth strength",format(perf.gearMargin,2)+" × the input torque",
                        warning:perf.gearMargin < 1 ? "First-gear teeth will break under full torque. Use bigger gears." : nil),
                Readout("Shift time",format(g.shiftTime,1)+" s with the drive cut"),
                Readout("Power passed",format(c.efficiency*g.efficiency*100,1)+" % through the clutch and gears"),
                Readout("Case",caseText),
                Readout("Mass",kg(perf.masses.clutch+perf.masses.gearbox)+" with the clutch"),
            ]
            if p.isConnected(.propeller) {
                rows.append(Readout("Propeller shaft",format(layout.shaftLength,2)+" m, "+format(layout.shaftAngle,1)+"° at the joints",
                                    warning:layout.shaftAngle > 12 ? "The universal joints run at too steep an angle and will shake themselves apart." : nil))
            }
            if let gap = d.drivetrainFit().shaftUnderBasket {
                rows.append(Readout("Under the turret basket",format(gap*1000,0)+" mm clear",
                                    warning:gap < 0 ? "The propeller shaft runs through the turret basket. Raise the basket floor or the hull." : nil))
            }
            return rows

        case .steering:
            let s = p.steering, station = layout.driver
            var rows = [
                Readout("Controls",station.controls == .wheel ? "Steering wheel" : "Two steering levers"),
                Readout("Power lost in a turn",format(s.turnLoss*100,0)+" %"),
                Readout("Pivot turn",s.neutralSteer && s.canNeutralSteer ? "Neutral steer" : "Brake one track",
                        warning:s.neutralSteer && !s.canNeutralSteer ? "Neutral steer needs a double or triple differential, or hydrostatic steering." : nil),
            ]
            if s.hasGearedRadius {
                rows.append(Readout("Turn radius to gauge",format(s.fixedRadius/(Double(TrackLayout(d).offset)*2),1)+" ×"))
            }
            rows.append(Readout(station.controls == .wheel ? "Effort at the rim" : "Effort on a lever",format(perf.steeringEffort,0)+" kgf",
                                warning:perf.steeringEffort > 25 ? "The driver cannot hold a turn for long. Fit bigger brake drums." : nil))
            rows.append(Readout("Room for the units",layout.steeringShortfall > 0 ? format(layout.steeringShortfall*1000,0)+" mm short" : "Fits",
                                warning:layout.steeringShortfall > 0 ? "The steering units do not fit between the bevel housing and the final drives. Widen the hull, pick a simpler unit or a slimmer final drive." : nil))
            if layout.steeringFloorClearance < 0 {
                rows.append(Readout("Under the units",format(-layout.steeringFloorClearance*1000,0)+" mm through the floor",
                                    warning:"The steering drums are too big to clear the floor plate under the cross shaft. Use smaller drums or a larger gear module, which raises the shaft."))
            }
            rows.append(Readout("Driver's seat",format(station.seatPan*1000,0)+" mm off the floor, "+format(station.headroom*1000,0)+" mm headroom",
                                warning:station.headroom < 0 ? "The driver's head is through the roof. The hull needs more height." :
                                    station.seatPan < 0.18 ? "The driver sits almost on the floor, legs straight out." : nil))
            if !station.fitsBeside {
                rows.append(Readout("Beside the gearbox","No room",warning:"The driver's seat does not fit between the gearbox and the hull side."))
            }
            rows.append(Readout("Gear lever",!p.isFitted(.gearbox) ? "No gearbox to work" : station.remoteGearLever ? "Remote lever with linkage" : "On the gearbox"))
            rows.append(Readout("Mass",kg(perf.masses.steering)))
            return rows

        case .finalDrive:
            let f = p.finalDrive
            let span = simd_distance(layout.finalInput,layout.finalOutput)
            // Speed and pull only mean something once the engine turns the sprockets.
            let driven: [Readout] = p.driveGap.map { [Readout("Sprockets","Not driven",warning:$0)] } ?? [
                Readout("Top speed",format(perf.speeds.last ?? 0,1)+" km/h"),
                Readout("Tractive effort, first",format(perf.tractiveEffort/1000,0)+" kN"),
                Readout("Torque at each sprocket",format(perf.sprocketTorque/1000,1)+" kN·m"),
            ]
            return driven+[
                Readout("Reduction",(f.stages > 1 ? "Two stages" : "One stage")+", "+format(span*1000,0)+" mm from cross shaft to sprocket",
                        warning:f.type == .chain && span < 0.25 ? "Too little room between the shafts for a chain." : nil),
                Readout("Under the housings",layout.finalFloorClearance >= 0 ? format(layout.finalFloorClearance*1000,0)+" mm above the floor" : format(-layout.finalFloorClearance*1000,0)+" mm through the floor",
                        warning:layout.finalFloorClearance < 0 ? "The final drive's driven wheel reaches through the floor plate. Lower the ratio, add a stage or use bigger sprockets." : nil),
                Readout("Engine to sprockets",format(perf.efficiency*100,0)+" % of the power arrives"+(p.driveGap == nil ? "" : " once joined up")),
                Readout("Mass, both sides",kg(perf.masses.finalDrives)),
                Readout("Peak torque in",grouped(peak)+" N·m"),
            ]
        default: return []
        }
    }

    /// How a part joins the rest of the train, one row per joint, each a warning while it is open. The steering units bolt
    /// onto the gearbox's cross shaft and the final drives onto the hull sides; the player runs every shaft.
    static func connectionRows(_ component: Component,_ d: VehicleDesign) -> [Readout] {
        let p = d.powertrain
        func sides(_ title: String,joined: String,missing: Component,missingTitle: String,run: String) -> Readout {
            let open = [ShaftLink.left,.right].filter { !p.isConnected($0) }
            if open.isEmpty { return Readout(title,joined) }
            let value = open.count == 2 ? "Not connected" : (open[0] == .left ? "Left" : "Right")+" not connected"
            return Readout(title,value,warning:p.isFitted(missing) ? run : "Fit the "+missingTitle+", then "+run.prefix(1).lowercased()+run.dropFirst())
        }
        switch component {
        case .engine:
            if p.isConnected(.propeller) { return [Readout("Output","Shaft to the gearbox")] }
            return [Readout("Output","Not connected",warning:p.isFitted(.gearbox) ? "Run a shaft from the engine's output flange to the gearbox." :
                                "Fit the gearbox, then run a shaft to it from the engine's output flange.")]
        case .gearbox:
            if p.isConnected(.propeller) { return [Readout("Input","Shaft from the engine")] }
            return [Readout("Input","Not connected",warning:p.isFitted(.engine) ? "Run a shaft from the engine's output flange to the gearbox." :
                                "No engine to drive it. Fit the engine, then run a shaft to the gearbox.")]
        case .steering:
            return [
                p.isFitted(.gearbox) ? Readout("Mounting","On the gearbox's cross shaft") :
                    Readout("Mounting","Nothing to bolt to",warning:"The steering units bolt onto the gearbox's cross shaft. Fit the gearbox."),
                sides("Outputs",joined:"Shafts to both final drives",missing:.finalDrive,missingTitle:"final drives",
                      run:"Run a shaft from each steering unit to its final drive."),
            ]
        case .finalDrive:
            return [sides("Inputs",joined:"Shafts from both steering units",missing:.steering,missingTitle:"steering",
                          run:"Run a shaft from each steering unit to its final drive.")]
        default: return []
        }
    }
}
