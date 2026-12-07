import Foundation

/// The sub-categories of the parts library.
public enum PartCategory: String, CaseIterable, Titled {
    case exterior, mantlets, machineGuns, turrets
    public var title: String { ["External parts","Mantlets","Machine guns","Turrets"][Self.allCases.firstIndex(of:self)!] }
}

public struct PartSpec: Identifiable, Equatable {
    public struct Figure: Equatable { public let label: String, value: String }
    /// Stable identifier, also used to pick the part's icon.
    public let id: String
    public let category: PartCategory
    public let name: String, summary: String
    public let figures: [Figure]
    init(_ id: String,_ category: PartCategory,_ name: String,_ summary: String,_ figures: [(String,String)]) {
        self.id = id; self.category = category; self.name = name; self.summary = summary
        self.figures = figures.map { Figure(label:$0.0,value:$0.1) }
    }
}

/// Every part the library offers. Placing parts on a hull comes with the vehicle editor.
public enum PartCatalog {
    public static func parts(in category: PartCategory) -> [PartSpec] { all.filter { $0.category == category } }
    public static func part(_ id: String) -> PartSpec? { all.first { $0.id == id } }

    public static let all: [PartSpec] = [
        PartSpec("headlight",.exterior,"Headlight","Hooded driving lamp on a bracket. Shatters under small-arms fire.",[("Mass","6 kg"),("Mount","Glacis or track guard")]),
        PartSpec("stowageBin",.exterior,"Stowage bin","Sheet-steel box for crew kit. Adds a little spaced protection where it hangs.",[("Mass","28 kg"),("Size","900 × 400 × 350 mm")]),
        PartSpec("fuelCans",.exterior,"Fuel cans","Rack of jerrycans for extra range. Burns if hit.",[("Mass","4 × 22 kg"),("Fuel","80 L")]),
        PartSpec("spareLinks",.exterior,"Spare track links","Links hung on the plate for field repairs. Also adds spaced steel.",[("Mass","12 kg each"),("Matches","Running gear link pitch")]),
        PartSpec("smokeDischargers",.exterior,"Smoke dischargers","Cluster of cups that throw a screen ahead of the vehicle.",[("Barrels","3"),("Reload","From outside")]),
        PartSpec("towCable",.exterior,"Tow cable","Steel rope with eyes, coiled on brackets for recovery.",[("Mass","40 kg"),("Length","8 m")]),
        PartSpec("visionBlock",.exterior,"Vision block","Armoured glass periscope head. A weak spot, but the crew needs to see.",[("Glass","Laminated"),("Field","40°")]),
        PartSpec("antenna",.exterior,"Antenna","Whip aerial on a sprung base for the vehicle radio.",[("Height","2.4 m"),("Base","Insulated, sprung")]),
        PartSpec("trackGuard",.exterior,"Track guard","Mudguard plate over the upper track run. Keeps mud off the hull top.",[("Mass","35 kg per side"),("Thickness","4 mm")]),

        PartSpec("flatMantlet",.mantlets,"Flat plate","Bolted plate with a slot for the gun. Simple, light, and shot-traps at the edges.",[("Face","40 mm"),("Mass","180 kg"),("Elevation","−8° to +20°")]),
        PartSpec("boxMantlet",.mantlets,"Box mantlet","Welded box around the trunnions. Square faces are easy to armour thickly.",[("Face","60 mm"),("Mass","420 kg"),("Elevation","−8° to +18°")]),
        PartSpec("roundedMantlet",.mantlets,"Rounded cast","Curved casting that deflects hits glancing off the face.",[("Face","75 mm, cast"),("Mass","540 kg"),("Elevation","−10° to +20°")]),
        PartSpec("internalMantlet",.mantlets,"Internal","Gun cradle behind the turret front. Small opening, cramped inside.",[("Face","Turret plate"),("Mass","210 kg"),("Elevation","−6° to +15°")]),
        PartSpec("pigsHeadMantlet",.mantlets,"Pig's-head","Thick cast bell that sheds shot downward and away from the ring.",[("Face","100 mm, cast"),("Mass","780 kg"),("Elevation","−8° to +20°")]),
        PartSpec("rotorShield",.mantlets,"Rotor shield","Wide curved shield that turns with the gun across the turret face.",[("Face","50 mm"),("Mass","460 kg"),("Elevation","−10° to +25°")]),

        PartSpec("coaxialMG",.machineGuns,"Coaxial","Rifle-calibre gun beside the main armament, aimed with it.",[("Calibre","7.7 mm"),("Rate","600 rounds/min"),("Belt","250")]),
        PartSpec("ballMountMG",.machineGuns,"Ball mount","Bow or hull gun in an armoured ball, worked by a crew member.",[("Calibre","7.7 mm"),("Arc","±15°"),("Belt","250")]),
        PartSpec("pintleMG",.machineGuns,"Pintle","Open mount on the roof or cupola. Flexible, but the gunner is exposed.",[("Calibre","7.7 mm"),("Arc","360°"),("Belt","100")]),
        PartSpec("cupolaAA",.machineGuns,"Cupola AA","Ring mount on the commander's cupola for high-angle fire.",[("Calibre","7.7 mm"),("Elevation","to +80°"),("Belt","100")]),
        PartSpec("heavyMG",.machineGuns,"Heavy 12.7 mm","Heavy gun on a roof mount. Holes light armour and low aircraft.",[("Calibre","12.7 mm"),("Rate","500 rounds/min"),("Belt","100")]),
        PartSpec("twinAA",.machineGuns,"Twin AA","Paired guns on a powered mount, the basis of an anti-aircraft variant.",[("Calibre","2 × 12.7 mm"),("Elevation","−5° to +85°"),("Traverse","Powered")]),
    ]
}
