import Foundation

/// Player commands for one simulation step, each in −1…1.
public struct ControlInput: Equatable {
    /// Positive traverses the turret left (anticlockwise seen from above).
    public var traverse: Float
    /// Positive raises the gun.
    public var elevate: Float
    /// Positive runs the tracks forward.
    public var throttle: Float
    public init(traverse: Float = 0, elevate: Float = 0, throttle: Float = 0) {
        self.traverse = traverse; self.elevate = elevate; self.throttle = throttle
    }
}

/// A vehicle held on a test stand: the hull stays put while the turret, gun and tracks move.
/// Track speed is commanded directly for now. Milestone 2 drives it through the drivetrain
/// and puts the hull on a physics body.
public struct TestStand {
    public static let rate: Double = 120

    public struct Limits {
        /// Peak traverse and elevation rates in radians per second.
        public var traverseRate: Float = 24 * .pi/180
        public var elevationRate: Float = 6 * .pi/180
        public var gunElevation: ClosedRange<Float>
        /// Seconds for the traverse and elevation drives to approach a commanded rate.
        public var driveResponse: Float = 0.18
        /// Track surface speeds in metres per second, and how quickly they change.
        public var forwardSpeed: Float = 9
        public var reverseSpeed: Float = 3
        public var acceleration: Float = 2.2
        public var braking: Float = 4.5
        public init(gunElevation: ClosedRange<Float>) { self.gunElevation = gunElevation }
    }
    public struct State: Equatable {
        /// Unwrapped, so blending across ±π never spins the long way round.
        public var turretYaw: Float = 0
        public var turretRate: Float = 0
        public var gunPitch: Float = 0
        public var gunRate: Float = 0
        public var trackSpeed: Float = 0
        /// Metres each track has run, left then right.
        public var trackTravel = SIMD2<Double>(0,0)
        public var ticks: UInt64 = 0
        public init() {}
    }

    public let limits: Limits
    public private(set) var state = State()
    public private(set) var previous = State()
    public init(limits: Limits) { self.limits = limits }

    public mutating func step(_ input: ControlInput, dt: Float) {
        previous = state
        var s = state
        func clamped(_ v: Float) -> Float { min(1,max(-1,v)) }
        let follow = 1-exp(-dt/limits.driveResponse)

        s.turretRate += (clamped(input.traverse)*limits.traverseRate-s.turretRate)*follow
        s.turretYaw += s.turretRate*dt

        s.gunRate += (clamped(input.elevate)*limits.elevationRate-s.gunRate)*follow
        let pitch = s.gunPitch+s.gunRate*dt
        s.gunPitch = min(limits.gunElevation.upperBound,max(limits.gunElevation.lowerBound,pitch))
        if s.gunPitch != pitch { s.gunRate = 0 }

        let throttle = clamped(input.throttle)
        let target = throttle>=0 ? throttle*limits.forwardSpeed : throttle*limits.reverseSpeed
        let speedingUp = target != 0 && (target>0) == (s.trackSpeed>=0) && abs(target)>abs(s.trackSpeed)
        let change = (speedingUp ? limits.acceleration : limits.braking)*dt
        s.trackSpeed += min(change,max(-change,target-s.trackSpeed))
        s.trackTravel += SIMD2(repeating: Double(s.trackSpeed*dt))

        s.ticks += 1
        state = s
    }

    /// The state `alpha` of the way from the previous step to the latest one.
    public func interpolated(_ alpha: Float) -> State {
        let a = min(1,max(0,alpha))
        func blend(_ x: Float,_ y: Float) -> Float { x+(y-x)*a }
        var s = state
        s.turretYaw = blend(previous.turretYaw,state.turretYaw)
        s.turretRate = blend(previous.turretRate,state.turretRate)
        s.gunPitch = blend(previous.gunPitch,state.gunPitch)
        s.gunRate = blend(previous.gunRate,state.gunRate)
        s.trackSpeed = blend(previous.trackSpeed,state.trackSpeed)
        s.trackTravel = previous.trackTravel+(state.trackTravel-previous.trackTravel)*Double(a)
        return s
    }
}
