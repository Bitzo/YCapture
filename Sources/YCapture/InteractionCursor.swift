import AppKit

extension NSCursor {
    // Input uses AppKit coordinates, with positive y pointing up.
    static func resizeDirection(dx: CGFloat, dy: CGFloat) -> NSCursor {
        let threshold = sqrt(CGFloat(2)) - 1
        if abs(dy) <= abs(dx) * threshold { return .resizeLeftRight }
        if abs(dx) <= abs(dy) * threshold { return .resizeUpDown }
        if #available(macOS 15, *) {
            return .frameResize(position: dx.sign == dy.sign ? .topRight : .topLeft, directions: .all)
        }
        return .resizeLeftRight
    }
}

class PointingButton: NSButton {
    override var isEnabled: Bool {
        didSet { window?.invalidateCursorRects(for: self) }
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: isEnabled ? .pointingHand : .arrow)
    }
}

protocol ToolbarClickTarget {}

// Cursor rects alone are unreliable for non-key panels and rebuilt option rows.
class ToolbarHoverView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect,
            .mouseEnteredAndExited, .mouseMoved, .cursorUpdate], owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { updateCursor(event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(event) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }

    private func updateCursor(_ event: NSEvent) {
        toolbarCursor(at: event.locationInWindow).set()
    }

    func toolbarCursor(at windowPoint: CGPoint) -> NSCursor {
        var view = hitTest(superview?.convert(windowPoint, from: nil) ?? windowPoint)
        while let target = view, target !== self {
            if let control = target as? NSControl, !control.isEnabled { break }
            if target is NSButton || target is NSSegmentedControl || target is ToolbarClickTarget {
                return .pointingHand
            }
            if target is NSSlider { return .resizeLeftRight }
            view = target.superview
        }
        return .arrow
    }
}
