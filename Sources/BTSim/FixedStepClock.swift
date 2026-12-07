/// Turns irregular frame intervals into a whole number of fixed simulation steps.
/// The remainder becomes `alpha`, the blend between the last two states for drawing.
public struct FixedStepClock {
    public let step: Double
    /// Beyond this many steps in one frame the extra time is dropped, so a stall slows the
    /// simulation briefly instead of snowballing into ever longer catch-up frames.
    public let maxStepsPerFrame: Int
    public private(set) var accumulator: Double = 0

    public init(rate: Double, maxStepsPerFrame: Int = 12) {
        step = 1/rate; self.maxStepsPerFrame = maxStepsPerFrame
    }
    /// Adds real elapsed seconds and returns how many steps to run now.
    public mutating func advance(_ elapsed: Double) -> Int {
        accumulator += max(0,elapsed)
        let steps = min(Int(accumulator/step),maxStepsPerFrame)
        accumulator -= Double(steps)*step
        if steps==maxStepsPerFrame { accumulator = min(accumulator,step) }
        return steps
    }
    public var alpha: Float { Float(min(1,accumulator/step)) }
}
