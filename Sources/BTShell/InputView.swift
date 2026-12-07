import Cocoa
import MetalKit

/// Physical key positions on an ANSI keyboard, so the controls stay in place on other layouts.
public enum Key: UInt16, CaseIterable {
    case a = 0, s = 1, d = 2, f = 3, q = 12, w = 13, e = 14, r = 15
    case left = 123, right = 124, down = 125, up = 126
}

/// Pointer movement gathered between frames, in points. Zoom is positive towards the target.
public struct PointerInput {
    public var orbit = SIMD2<Float>(0,0)
    public var pan = SIMD2<Float>(0,0)
    public var zoom: Float = 0
    public init() {}
}

/// A Metal view that also collects keyboard and pointer input for a frame loop.
/// Drag orbits; right-drag, middle-drag, Shift-drag or Option-drag pans; scroll and pinch zoom.
open class InputView: MTKView {
    private var held = Set<UInt16>()
    public var pointer = PointerInput()

    open override var acceptsFirstResponder: Bool { true }
    public func isHeld(_ key: Key) -> Bool { held.contains(key.rawValue) }
    /// −1, 0 or +1 from a pair of opposing keys.
    public func axis(_ positive: Key,_ negative: Key) -> Float { (isHeld(positive) ? 1 : 0)-(isHeld(negative) ? 1 : 0) }
    /// Returns the pointer movement since the last call.
    public func takePointer() -> PointerInput { let p = pointer; pointer = PointerInput(); return p }

    /// Keys released while another window had focus never send keyUp, so forget them.
    public func releaseKeysIfInactive() { if window?.isKeyWindow != true { held.removeAll() } }

    open override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command,.control,.option]).isEmpty, Key(rawValue:event.keyCode) != nil else {
            super.keyDown(with:event); return
        }
        held.insert(event.keyCode)
    }
    open override func keyUp(with event: NSEvent) {
        if held.remove(event.keyCode) == nil { super.keyUp(with:event) }
    }
    open override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    open override func mouseDragged(with event: NSEvent) {
        let delta = SIMD2(Float(event.deltaX),Float(event.deltaY))
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) { pointer.pan += delta }
        else { pointer.orbit += delta }
    }
    open override func rightMouseDragged(with event: NSEvent) { pointer.pan += SIMD2(Float(event.deltaX),Float(event.deltaY)) }
    open override func otherMouseDragged(with event: NSEvent) { pointer.pan += SIMD2(Float(event.deltaX),Float(event.deltaY)) }
    open override func scrollWheel(with event: NSEvent) {
        pointer.zoom += Float(event.scrollingDeltaY)*(event.hasPreciseScrollingDeltas ? 0.006 : 0.08)
    }
    open override func magnify(with event: NSEvent) { pointer.zoom += Float(event.magnification)*1.6 }
}
