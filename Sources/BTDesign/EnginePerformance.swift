import Foundation

// What an engine delivers, worked out from its parts. Piston engines run a simple cycle: air in, fuel to match, heat to work,
// friction and pumping out; two-strokes fire every turn but trap less air, petrol knocks when the charge is squeezed too hard
// for its fuel, and air-cooled engines spend some of their power on their fans. Gas turbines follow a Brayton cycle with a
// free power turbine, so their torque climbs as the output slows.

// MARK: - Results

/// One full-load operating point.
public struct EnginePoint: Equatable {
    public let rpm: Double
    /// Brake horsepower and newton metres at the output.
    public let power: Double, torque: Double
    /// Mean effective pressures in bar: brake, indicated, friction.
    public let bmep: Double, imep: Double, fmep: Double
    public let pistonSpeed: Double
    /// Peak cylinder pressure; for a turbine, compressor delivery pressure.
    public let peakPressure: Double
    public let exhaustTemperature: Double
    public let volumetricEfficiency: Double
    public let boost: Double
    /// Kilograms of fuel an hour, and grams per kilowatt hour.
    public let fuelFlow: Double, specificFuel: Double
    /// Heat rejected to the coolant or the cooling air, in kilowatts.
    public let heatToCoolant: Double
    /// Kilowatts the engine's own cooling fans take, already out of `power`.
    public let fanPower: Double
    /// Kilograms of air a second through the engine.
    public let airFlow: Double
}

public enum SmokeLevel: Int, Comparable {
    case clean, haze, black
    public var title: String { ["Clean","Light haze","Black smoke"][rawValue] }
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// How the engine's firing strokes fall round the crank.
public struct FiringOrder: Equatable {
    /// The even gap and the shortest and longest gaps the best firing order leaves, in crank degrees.
    public let ideal: Double, shortest: Double, longest: Double
    public var isEven: Bool { longest-shortest < 1 }
    /// 0 when even; 1 when pairs of cylinders fire together.
    public var spread: Double { min(1,max(0,longest/ideal-1)) }
}

public struct EnginePerformance {
    public let engine: Engine
    public let rated: EnginePoint
    /// Full-load points from 600 rpm to the governed speed.
    public let curve: [EnginePoint]
    public let peakTorque: EnginePoint
    public let mass: Double
    /// 0…1; below about 0.6 the engine will fail often.
    public let reliability: Double
    /// Why reliability is lost, worst first.
    public let concerns: [String]
    public let smoke: SmokeLevel
    public let hardToStart: Bool
    /// Nil for turbines.
    public let firing: FiringOrder?
    /// 1 for an engine whose moving parts balance; lower ones shake.
    public let balance: Double
    /// Petrol only: octane to spare, negative when the engine knocks.
    public let knockMargin: Double?
    /// 0…1: how readily a hit sets the fuel system alight.
    public let fireRisk: Double
    /// Turbines: fuel burnt idling, as a share of full load.
    public let idleFuel: Double?

    public var torqueRise: Double { peakTorque.torque/max(1,rated.torque) }
    public var specificOutput: Double { rated.power/max(0.1,engine.displacement) }
    public var reliabilityTitle: String {
        reliability >= 0.85 ? "Robust" : reliability >= 0.7 ? "Sound" : reliability >= 0.5 ? "Temperamental" : "Fragile"
    }
    public var balanceTitle: String {
        balance >= 0.97 ? "Smooth" : balance >= 0.85 ? "Some vibration" : balance >= 0.65 ? "Rough" : "Violent shaking"
    }
    public var fireRiskTitle: String { fireRisk >= 0.7 ? "High" : fireRisk >= 0.4 ? "Moderate" : "Low" }

    static let ambientPressure = 101_325.0, ambientTemperature = 298.0, gasConstant = 287.0

    public init(_ e: Engine) {
        engine = e
        let r = Self.point(e,rpm:e.ratedSpeed)
        rated = r
        var points: [EnginePoint] = []
        var rpm = 600.0
        while rpm < e.ratedSpeed-1 { points.append(Self.point(e,rpm:rpm)); rpm += 100 }
        points.append(r)
        curve = points
        peakTorque = points.max { $0.torque < $1.torque } ?? r
        if e.isPiston {
            let piston = Self.pistonTraits(e,rated:r)
            mass = piston.mass; firing = piston.firing; balance = piston.balance; knockMargin = piston.knock
            smoke = piston.smoke; hardToStart = piston.hardToStart
            fireRisk = e.isSpark ? (e.petrolFeed == .carburettor ? 0.9 : 0.75) : e.fuel == .multifuel ? 0.35 : 0.25
            idleFuel = nil
            (reliability,concerns) = Self.rank(piston.losses)
        } else {
            let turbine = Self.turbineTraits(e)
            mass = turbine.mass; firing = nil; balance = 1; knockMargin = nil; smoke = .clean; hardToStart = false
            fireRisk = 0.3; idleFuel = turbine.idle
            (reliability,concerns) = Self.rank(turbine.losses)
        }
    }

    private static func rank(_ losses: [(Double,String)]) -> (Double,[String]) {
        let kept = losses.filter { $0.0 > 0.001 }.sorted { $0.0 > $1.0 }
        return (max(0,1-kept.reduce(0) { $0+$1.0 }),kept.map(\.1))
    }

    public static func point(_ e: Engine,rpm: Double) -> EnginePoint {
        e.isPiston ? pistonPoint(e,rpm:rpm) : turbinePoint(e,rpm:rpm)
    }

    // MARK: - Piston engines

    /// Below this air-fuel ratio diesel stops burning cleanly. Pre-chambers mix better and tolerate richer settings.
    static func smokeLimit(_ e: Engine) -> Double { (e.combustion == .direct ? 22 : 19)+(e.isTwoStroke ? 1 : 0) }

    /// Charge pressure above the atmosphere at a given speed. A turbo needs exhaust flow; a geared blower does not.
    static func boost(_ e: Engine,rpm: Double) -> Double {
        let f = rpm/e.ratedSpeed
        switch e.aspiration {
        case .natural: return 0
        case .supercharged: return e.boost*(0.78+0.22*f)
        case .turbocharged, .intercooled: return e.boost*min(1.05,pow(f,2.2))
        }
    }

    /// How fully the cylinders fill at low piston speed, and the piston speed beyond which the ports and valves choke.
    static func breathing(_ e: Engine) -> (base: Double, knee: Double) {
        if e.arrangement == .opposedPiston { return (0.80,9.0) }
        if e.isTwoStroke { return e.scavenging == .loop ? (0.66,7.5) : (0.76,8.5) }
        let four = e.valves == .four
        switch e.valvetrain {
        case .sideValve: return (0.80,8.0)
        case .sleeve: return (0.90,9.0)
        case .pushrod: return four ? (0.89,9.0) : (0.85,8.0)
        case .overheadCam: return four ? (0.91,9.5) : (0.86,8.0)
        case .twinCam: return four ? (0.92,10.0) : (0.87,8.5)
        }
    }

    /// Speed above which the valves stop following their cams. Big valves are heavy, so it falls as the bore grows.
    public static func valveFloat(_ e: Engine) -> Double {
        guard let gear = e.effectiveValvetrain else { return .infinity }
        let base: Double
        switch gear {
        case .sideValve: base = 2900
        case .sleeve: base = 3000
        case .pushrod: base = 3100
        case .overheadCam: base = 3800
        case .twinCam: base = 4400
        }
        return base*(gear.hasHeadValves && e.valves == .four ? 1.1 : 1)*pow(0.150/e.bore,0.6)
    }

    /// The share of the fuel's heat the cycle turns into indicated work, from the shape of the engine rather than its tune.
    static func designEfficiency(_ e: Engine) -> Double {
        var f = 1.0
        if e.arrangement == .opposedPiston { f *= 1.04 }
        else if e.isTwoStroke { f *= e.scavenging == .loop ? 0.95 : 0.97 }
        if e.fuel == .multifuel { f *= 0.97 }
        switch e.effectiveValvetrain {
        case .sideValve?: f *= 0.92
        case .sleeve?: f *= 1.02
        default: break
        }
        if e.isAirCooled { f *= 0.99 }
        return f
    }

    /// Octane the engine needs: squeeze, bore, charge heat and a hot head raise it; rich mixtures cool the charge and lower it.
    public static func octaneNeeded(_ e: Engine,boost: Double,intake: Double) -> Double {
        var need = 16+8*e.compression+0.10*(e.bore*1000-100)
        need += max(0,intake-310)*0.15+boost*6
        need -= 1.5*max(0,14.7-e.mixture)
        if e.effectiveValvetrain == .sideValve { need += 4 }
        if e.isAirCooled { need += 3 }
        return need
    }

    static func pistonPoint(_ e: Engine,rpm: Double) -> EnginePoint {
        let swept = e.displacement/1000
        // Working cycles per revolution: every turn for a two-stroke, every other for a four-stroke.
        let cycles = e.isTwoStroke ? 1.0 : 0.5
        let pistonSpeed = 2*e.stroke*rpm/60
        let boost = Self.boost(e,rpm:rpm)
        let ratio = 1+boost/1.01325
        // Compressed air arrives hot; an intercooler takes most of that back out. Hot air-cooled cylinders warm the charge.
        var afterCompressor = ambientTemperature
        if e.aspiration.isCharged {
            let efficiency = e.aspiration == .supercharged ? 0.62 : 0.68
            afterCompressor = ambientTemperature*(1+(pow(ratio,0.2857)-1)/efficiency)
        }
        var intake = afterCompressor
        if e.aspiration == .intercooled { intake -= 0.75*(afterCompressor-(ambientTemperature+12)) }
        intake += e.isAirCooled ? 20 : 12
        let density = ratio*ambientPressure/(gasConstant*intake)
        // Breathing: better ports and valves keep filling the cylinders at higher piston speeds; floating valves stop it.
        let (base,knee) = Self.breathing(e)
        let over = max(0,pistonSpeed-knee)
        var filling = max(0.3,base*(1-0.0052*over*over)-0.022*max(0,6.5-pistonSpeed))
        let float = Self.valveFloat(e)
        if rpm > float { filling *= max(0.4,1-0.45*(rpm-float)/1000) }
        let air = density*filling*swept
        let heating = e.fuel.heatingValue
        let late = max(0,pistonSpeed-(e.isSpark ? 12 : 11))*0.008

        var fuel: Double, imep: Double, peak: Double, exhaust: Double, coolantShare: Double
        if e.isSpark {
            // Petrol burns only as much fuel as the air allows; a little richness cools the charge and adds power.
            fuel = air/e.mixture
            let burnt = min(fuel,air/14.7)*0.97
            let rich = max(0,14.7-e.mixture)
            var charge = 1+0.05*min(1,rich/2.2)
            if e.mixture < 10.5 { charge *= max(0.5,1-0.06*(10.5-e.mixture)) }
            if e.mixture > 16 { charge *= max(0.6,1-0.03*(e.mixture-16)) }
            var indicated = (1-pow(e.compression,-0.30))*0.80*(1-late)*Self.designEfficiency(e)*(1+0.004*max(0,e.mixture-14.7))
            // Knock: the ignition is retarded until it stops, at a cost in power and heat.
            let margin = e.octane-Self.octaneNeeded(e,boost:boost,intake:intake)
            if margin < 0 { indicated *= max(0.6,1+0.012*margin) }
            imep = indicated*charge*burnt*heating/swept
            peak = ratio*ambientPressure*pow(e.compression,1.30)+2.4*imep
            exhaust = intake+0.33*heating*(burnt/max(1e-9,fuel))*(1+2.5*late)*(margin < 0 ? 1-0.004*margin : 1)/((e.mixture+1)*1150)-273.15
            coolantShare = 0.30
        } else {
            fuel = air/e.fuelling
            let direct = e.combustion == .direct
            let smokeLimit = Self.smokeLimit(e)
            let burnt = e.fuelling >= smokeLimit ? 0.985 : max(0.7,0.985-0.03*(smokeLimit-e.fuelling))
            // Indicated efficiency follows the compression ratio; pre-chambers lose heat through their throat.
            let cycle = 1-pow(e.compression,-0.33)
            let indicated = cycle*(direct ? 0.76 : 0.68)*(1+0.0035*(e.fuelling-24))*(1-late)*Self.designEfficiency(e)
            imep = indicated*burnt*fuel*heating/swept
            peak = ratio*ambientPressure*pow(e.compression,1.33)+(direct ? 3.0 : 2.2)*imep
            exhaust = intake+0.36*heating*burnt*(1+2.5*late)/((e.fuelling+1)*1150)-273.15
            coolantShare = direct ? 0.26 : 0.32
        }
        // Scavenging air dilutes a two-stroke's exhaust.
        if e.isTwoStroke { exhaust = 25+(exhaust-25)*0.85 }

        // Friction per working cycle, so a two-stroke's is spread over one turn rather than two.
        var friction = 0.55+0.004*peak/1e5+0.085*pistonSpeed+0.0012*pistonSpeed*pistonSpeed
        switch e.effectiveValvetrain {
        case .pushrod?: friction += 0.06
        case .twinCam?: friction += 0.05
        case .sleeve?: friction += 0.22
        default: break
        }
        if e.hasHeadValves && e.valves == .four { friction += 0.08 }
        if !e.isSpark && e.combustion == .prechamber { friction += 0.35 }
        if e.arrangement == .radial { friction *= 0.92 }
        if e.arrangement == .opposedPiston { friction += 0.10 }
        if e.isTwoStroke { friction *= 0.5 }
        var pumping = 0.0
        if e.aspiration == .supercharged { pumping = air*1005*(afterCompressor-ambientTemperature)/0.92/swept/1e5 }
        if e.aspiration.isTurbo { pumping = 0.12*boost }
        // A two-stroke's Roots blower pushes the scavenging air through; a supercharger does that job as well as charging.
        if e.isTwoStroke && e.aspiration != .supercharged { pumping += 0.45 }
        let fuelPower = fuel*heating*rpm/60*cycles/1000
        let heatToCoolant = fuelPower*coolantShare
        // Air cooling: the fans move about ten kilowatts of air for every hundred of heat they carry away.
        let fanPower = e.isAirCooled ? 0.10*heatToCoolant : 0
        let fan = fanPower*1000/max(1e-9,swept*rpm/60*cycles)/1e5
        let bmep = imep/1e5-friction-pumping-fan
        let watts = bmep*1e5*swept*rpm/60*cycles
        let fuelPerHour = fuel*rpm/60*cycles*3600
        return EnginePoint(rpm:rpm,power:watts/745.7,torque:bmep*1e5*swept*cycles/(2 * .pi),bmep:bmep,imep:imep/1e5,fmep:friction,
                           pistonSpeed:pistonSpeed,peakPressure:peak/1e5,exhaustTemperature:exhaust,volumetricEfficiency:filling,boost:boost,
                           fuelFlow:fuelPerHour,specificFuel:watts > 1 ? fuelPerHour*1000/(watts/1000) : 0,
                           heatToCoolant:heatToCoolant,fanPower:fanPower,airFlow:air*rpm/60*cycles)
    }

    /// The firing order that spaces the power strokes most evenly, given where each bank stands round the crank.
    public static func firing(_ e: Engine) -> FiringOrder? {
        guard e.isPiston else { return nil }
        let cycle = e.isTwoStroke ? 360.0 : 720.0
        let total = e.cylinders, ideal = cycle/Double(max(1,total))
        if e.arrangement == .radial {
            // A four-stroke radial fires every other cylinder round each row, which comes out even only with an odd count.
            let even = e.isTwoStroke || e.perBank%2 == 1
            return FiringOrder(ideal:ideal,shortest:even ? ideal : 0,longest:even ? ideal : 2*ideal)
        }
        // Each bank fires evenly by itself; its offset is where it stands round the crank. A boxer's opposite pistons
        // reach the top together, so its banks start in step.
        let a = e.bankAngle
        let offsets: [Double]
        switch e.arrangement {
        case .vee: offsets = [0,a]
        case .broadArrow: offsets = [0,a,2*a]
        case .x: offsets = [0,a,180,180+a]
        case .flat: offsets = [0,0]
        default: offsets = [0]
        }
        let n = e.perBank, interval = cycle/Double(n)
        var best = (Double.infinity,0.0)
        // A four-stroke can time any bank a whole turn later.
        let shifts = e.isTwoStroke ? 1 : 1 << (offsets.count-1)
        for mask in 0..<shifts {
            var angles: [Double] = []
            for (b,o) in offsets.enumerated() {
                let late = b > 0 && (mask >> (b-1)) & 1 == 1 ? 360.0 : 0
                for j in 0..<n { angles.append((o+late+Double(j)*interval).truncatingRemainder(dividingBy:cycle)) }
            }
            angles.sort()
            var gaps: [Double] = []
            for i in angles.indices { gaps.append(i+1 < angles.count ? angles[i+1]-angles[i] : angles[0]+cycle-angles[i]) }
            let longest = gaps.max() ?? cycle, shortest = gaps.min() ?? cycle
            if longest < best.0-1e-9 { best = (longest,shortest) }
        }
        return FiringOrder(ideal:ideal,shortest:best.1,longest:best.0)
    }

    /// How well the reciprocating parts cancel one another out.
    public static func balance(_ e: Engine) -> Double {
        let n = e.perBank
        switch e.arrangement {
        case .inline: return [0.30,0.45,0.65,0.70,0.85,1.0,0.92,0.97][min(7,max(0,n-1))]
        case .vee: return [0.65,0.80,0.95,0.90,1.0,0.95,1.0][min(6,max(0,n-2))]
        case .flat: return [0.60,0.80,1.0,0.97,0.97,1.0][min(5,max(0,n-1))]
        case .broadArrow: return n >= 4 ? 0.95 : 0.90
        case .x: return 0.95
        case .radial: return e.rows > 1 ? 0.94 : 0.88
        case .opposedPiston: return n <= 2 ? 0.75 : n == 3 ? 0.88 : 0.95
        case .turbine: return 1
        }
    }

    struct PistonTraits {
        let mass: Double, firing: FiringOrder?, balance: Double, knock: Double?
        let smoke: SmokeLevel, hardToStart: Bool, losses: [(Double,String)]
    }

    static func pistonTraits(_ e: Engine,rated r: EnginePoint) -> PistonTraits {
        let d = e.displacement/Double(e.units)
        // A block, its heads and its valve gear weigh roughly in proportion to the swept volume; each cylinder adds its own
        // piston, rod and bearings. The stock aluminium V12 comes to about 860 kg dry.
        var perLitre = e.block == .aluminium ? 18.5 : 30
        perLitre *= [1.10,1.0,1.0,0.97,0.95,0.75,0.72,1][EngineArrangement.allCases.firstIndex(of:e.arrangement)!]
        if e.isAirCooled { perLitre *= 0.88 }
        if e.isSpark { perLitre *= 0.78 } else if e.fuel == .multifuel { perLitre *= 1.08 }
        if e.isTwoStroke && e.arrangement != .opposedPiston { perLitre *= 0.9 }
        var unit = 10+10*Double(e.cylinders)+d*perLitre
        switch e.effectiveValvetrain {
        case .sideValve?: unit *= 0.94
        case .sleeve?: unit *= 1.05
        case .pushrod?: unit *= 0.98
        case .twinCam?: unit *= 1.04
        default: break
        }
        if e.hasHeadValves && e.valves == .four { unit *= 1.03 }
        if !e.isSpark && e.combustion == .prechamber { unit *= 1.02 }
        if e.isAirCooled { unit += 15+1.2*d }
        if e.isTwoStroke && e.aspiration != .supercharged { unit += 25+1.2*d }
        switch e.aspiration {
        case .natural: break
        case .supercharged: unit += 30+1.0*d
        case .turbocharged: unit += 20+0.8*d
        case .intercooled: unit += 40+1.7*d
        }
        let mass = unit*Double(e.units)+(e.twin ? 90+2*d : 0)

        let firing = Self.firing(e), balance = Self.balance(e)
        var knock: Double? = nil
        if e.isSpark {
            let ratio = 1+r.boost/1.01325
            var intake = ambientTemperature
            if e.aspiration.isCharged { intake = ambientTemperature*(1+(pow(ratio,0.2857)-1)/(e.aspiration == .supercharged ? 0.62 : 0.68)) }
            if e.aspiration == .intercooled { intake -= 0.75*(intake-(ambientTemperature+12)) }
            intake += e.isAirCooled ? 20 : 12
            knock = e.octane-Self.octaneNeeded(e,boost:r.boost,intake:intake)
        }
        var smoke = SmokeLevel.clean
        if e.isSpark { smoke = e.mixture < 11 ? .black : e.mixture < 12 ? .haze : .clean }
        else {
            let limit = Self.smokeLimit(e)
            // Clean down to the smoke limit, a haze just past it as unburnt fuel starts to show, then black.
            smoke = e.fuelling < limit-2 ? .black : e.fuelling < limit ? .haze : .clean
        }
        var hard = false
        if !e.isSpark {
            hard = e.compression < (e.combustion == .direct ? 14 : 18) || e.effectiveValvetrain == .sideValve
            if e.fuel == .multifuel { hard = hard || e.compression < 18 }
        }

        var losses: [(Double,String)] = []
        func lose(_ amount: Double,_ why: String) { losses.append((amount,why)) }
        lose(max(0,r.pistonSpeed-11)*0.05+max(0,r.pistonSpeed-14)*0.08,"Piston speed wears rings and bores")
        let limit = e.block.pressureLimit+(e.arrangement == .opposedPiston ? 15 : 0)
        lose(min(0.6,max(0,r.peakPressure-limit)*0.025),"Peak pressure lifts heads and blows gaskets")
        let hot = e.isSpark ? 880.0 : 650
        lose(min(0.4,max(0,r.exhaustTemperature-hot)*0.004),"Exhaust heat burns valves"+(e.aspiration.isTurbo ? " and turbines" : ""))
        lose(0.06*(firing?.spread ?? 0),"Uneven firing shakes fittings loose")
        lose(0.15*(1-balance),"Unbalanced pistons shake the engine and its mounts")
        lose([0,0.05,0.10,0.12][Aspiration.allCases.firstIndex(of:e.aspiration)!],e.aspiration.isTurbo ? "Turbochargers are delicate" : "The supercharger drive needs care")
        lose(e.block == .aluminium ? 0.04 : 0,"Aluminium castings crack with heat")
        lose(e.hasHeadValves && e.valves == .four ? 0.03 : 0,"Four valves mean more parts to fail")
        if !e.isSpark {
            lose(e.combustion == .direct ? 0.02 : 0,"Injector nozzles clog")
            lose(max(0,Self.smokeLimit(e)-e.fuelling)*0.02,"Rich running fouls the bores with carbon")
        } else {
            lose(max(0,12-e.mixture)*0.03,"Rich running fouls the plugs")
            if let k = knock { lose(min(0.5,max(0,-k)*0.025),"Detonation hammers the pistons") }
        }
        let float = Self.valveFloat(e)
        lose(min(0.4,max(0,r.rpm-float)*0.0006),"Valves float and strike the pistons")
        switch e.effectiveValvetrain {
        case .sleeve?: lose(0.03,"Sleeves seize when the oil runs short")
        default: break
        }
        if e.isTwoStroke { lose(e.arrangement == .opposedPiston ? 0.04 : 0.05,"Two-stroke pistons run hot") }
        if e.arrangement == .opposedPiston { lose(0.05,"The gears joining the crankshafts are heavily loaded") }
        if e.fuel == .multifuel { lose(0.03,"Multi-fuel injection is temperamental") }
        if e.arrangement == .radial { lose(0.03,"Oil pools in the lower cylinders and locks them") }
        if e.isAirCooled {
            // Heat each square metre of piston crown must shed through fins rather than water.
            let load = r.power*0.7457/max(1e-6,Double(e.totalCylinders*e.pistonsPerCylinder) * .pi/4*e.bore*e.bore)/1000
            lose(min(0.4,max(0,load-2.6)*0.15),"Fins cannot shed this much heat")
            lose(min(0.3,max(0,e.bore-0.160)*4),"Big air-cooled cylinders crack their heads")
            if e.arrangement == .radial && e.rows > 1 { lose(0.02,"The rear row runs hot behind the front") }
        }
        if e.twin { lose(0.03,"Two engines must be kept in step") }
        return PistonTraits(mass:mass,firing:firing,balance:balance,knock:knock,smoke:smoke,hardToStart:hard,losses:losses)
    }

    // MARK: - Gas turbines

    /// Full gas-generator output: shaft power in watts, fuel in kilograms a second, exhaust in kelvin, compressor delivery
    /// temperature, and the turbine inlet temperature.
    static func turbineCycle(_ e: Engine) -> (power: Double, fuel: Double, exhaust: Double, delivery: Double) {
        let cp = 1005.0, cpg = 1150.0, compressor = 0.80, turbine = 0.85
        let t1 = ambientTemperature, t4 = e.turbineTemperature+273.15
        let t2 = t1*(1+(pow(e.pressureRatio,0.2857)-1)/compressor)
        // Ducts and the recuperator's matrix cost some of the pressure the turbines could expand through.
        let expansion = e.pressureRatio*(e.recuperator ? 0.92 : 0.95)
        let t5 = t4*(1-turbine*(1-pow(expansion,-0.2481)))
        let work = (cpg*(t4-t5)-cp*(t2-t1))*0.97
        let t3 = e.recuperator && t5 > t2 ? t2+0.7*(t5-t2) : t2
        let fuel = e.airflow*cpg*(t4-t3)/(e.fuel.heatingValue*0.98)
        let exhaust = t5-(t3-t2)*cp/cpg
        return (e.airflow*work,fuel,exhaust,t2)
    }

    /// A free power turbine: torque climbs as the output slows, to over twice its rated value at stall.
    static func turbinePoint(_ e: Engine,rpm: Double) -> EnginePoint {
        let c = turbineCycle(e)
        let stall = 2.2, n = rpm/e.ratedSpeed
        let ratedTorque = c.power/(2 * .pi*e.ratedSpeed/60)
        let torque = ratedTorque*max(0,stall-(stall-1)*n)
        let watts = torque*2 * .pi*rpm/60
        let fuelPerHour = c.fuel*3600
        return EnginePoint(rpm:rpm,power:watts/745.7,torque:torque,bmep:0,imep:0,fmep:0,pistonSpeed:0,
                           peakPressure:e.pressureRatio*1.01325,exhaustTemperature:c.exhaust-273.15,volumetricEfficiency:1,
                           boost:(e.pressureRatio-1)*1.01325,fuelFlow:fuelPerHour,specificFuel:watts > 1 ? fuelPerHour*1000/(watts/1000) : 0,
                           heatToCoolant:c.fuel*e.fuel.heatingValue*0.03/1000,fanPower:0,airFlow:e.airflow)
    }

    static func turbineTraits(_ e: Engine) -> (mass: Double, idle: Double, losses: [(Double,String)]) {
        let mass = 250+120*e.airflow+(e.recuperator ? 60*e.airflow : 0)+100
        var losses: [(Double,String)] = []
        losses.append((0.08,"Dust erodes the compressor blades"))
        losses.append((min(0.5,max(0,e.turbineTemperature-1080)*0.002),"Turbine blades creep at this heat"))
        losses.append((max(0,e.pressureRatio-12)*0.015,"A high-pressure compressor surges"))
        if e.recuperator { losses.append((0.03,"The recuperator's matrix cracks")) }
        // An idling gas generator still turns at half speed; a recuperator recovers some of that.
        return (mass,e.recuperator ? 0.30 : 0.45,losses)
    }
}
