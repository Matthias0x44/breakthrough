import Foundation

/// Multipliers for a fixed set of cross-sections. Shape proportions survive changes
/// to the host hull or turret ring. The two flanks share a width.
public struct FormSection: Codable, Equatable {
    public var front = 1.0, rear = 1.0, width = 1.0
    public init() {}
}
public struct BodyForm: Codable, Equatable {
    public var grid: PanelGrid?
    public var innerBeltWidth:Double?
    public var shoulderHeight:Double?
    public var foot = FormSection(), belt = FormSection(), crown = FormSection()
    public init() {}
    public subscript(_ level: Int) -> FormSection {
        get { level == 0 ? foot : level == 1 ? belt : crown }
        set { switch level { case 0: foot = newValue; case 1: belt = newValue; default: crown = newValue } }
    }
}
