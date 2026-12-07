import Cocoa

/// Plain monospaced readout, pinned to the top-left of the view unless placed elsewhere.
/// It ignores the pointer so dragging over it still orbits.
public final class DebugOverlay: NSView {
    private let label = NSTextField(labelWithString: "")
    private let inset = NSSize(width: 9, height: 7)
    /// Where the readout's bottom-left corner goes, given the container's size and the readout's size.
    public var placement: (_ container: NSSize, _ size: NSSize) -> NSPoint = { c, s in NSPoint(x: 10, y: c.height-s.height-10) }

    public init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.02, alpha: 0.55).cgColor
        layer?.cornerRadius = 3
        label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        label.textColor = NSColor(calibratedRed: 0.86, green: 0.90, blue: 0.86, alpha: 1)
        label.maximumNumberOfLines = 0
        addSubview(label)
        autoresizingMask = [.maxXMargin, .minYMargin]
    }
    public required init?(coder: NSCoder) { fatalError("DebugOverlay is built in code.") }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public func show(_ text: String) {
        guard text != label.stringValue else { return }
        label.stringValue = text
        label.sizeToFit()
        label.setFrameOrigin(NSPoint(x: inset.width, y: inset.height))
        let size = NSSize(width: label.frame.width+inset.width*2, height: label.frame.height+inset.height*2)
        frame = NSRect(origin: placement(superview?.bounds.size ?? size, size), size: size)
    }
}
