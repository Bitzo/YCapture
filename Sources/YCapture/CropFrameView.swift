import AppKit

final class CropFrameView: NSView {
    private struct Edge: OptionSet {
        let rawValue: Int
        static let left = Self(rawValue: 1 << 0)
        static let right = Self(rawValue: 1 << 1)
        static let bottom = Self(rawValue: 1 << 2)
        static let top = Self(rawValue: 1 << 3)
    }

    private struct Drag {
        let origin: CGPoint
        let region: CGRect
        let edge: Edge
    }

    private let hitWidth: CGFloat = 6
    private let minimum: CGFloat = 8
    private let imageSize: CGSize
    private let avoidedRect: () -> CGRect
    private let canMove: () -> Bool
    private let onChange: (CGRect) -> Void
    private var drag: Drag?
    private(set) var region: CGRect

    init(frame: CGRect, region: CGRect, imageSize: CGSize,
         avoidedRect: @escaping () -> CGRect = { .zero },
         canMove: @escaping () -> Bool, onChange: @escaping (CGRect) -> Void) {
        self.region = region
        self.imageSize = imageSize
        self.avoidedRect = avoidedRect
        self.canMove = canMove
        self.onChange = onChange
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    private var zones: [(rect: CGRect, edge: Edge, handle: CGPoint)] {
        let left = region.minX
        let right = region.maxX
        let bottom = region.minY
        let top = region.maxY
        let dx = min(hitWidth, region.width / 3)
        let dy = min(hitWidth, region.height / 3)
        var areas: [(CGRect, Edge, CGPoint)] = [
            (CGRect(x: left - dx, y: bottom + dy, width: 2 * dx, height: region.height - 2 * dy), .left,
             CGPoint(x: left, y: region.midY)),
            (CGRect(x: right - dx, y: bottom + dy, width: 2 * dx, height: region.height - 2 * dy), .right,
             CGPoint(x: right, y: region.midY)),
            (CGRect(x: left + dx, y: bottom - dy, width: region.width - 2 * dx, height: 2 * dy), .bottom,
             CGPoint(x: region.midX, y: bottom)),
            (CGRect(x: left + dx, y: top - dy, width: region.width - 2 * dx, height: 2 * dy), .top,
             CGPoint(x: region.midX, y: top))
        ]
        for (x, horizontal) in [(left, Edge.left), (right, Edge.right)] {
            for (y, vertical) in [(bottom, Edge.bottom), (top, Edge.top)] {
                areas.append((CGRect(x: x - dx, y: y - dy, width: 2 * dx, height: 2 * dy),
                              [horizontal, vertical], CGPoint(x: x, y: y)))
            }
        }
        return areas
    }

    private func interactiveEdge(at location: CGPoint) -> Edge? {
        if let zone = zones.first(where: { $0.rect.contains(location) }) { return zone.edge }
        if canMove() && region.contains(location) { return [] }
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        interactiveEdge(at: convert(point, from: superview)) == nil ? nil : self
    }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(rect: region)
        outline.lineWidth = 2
        NSColor.yuCapAccent.setStroke()
        outline.stroke()
        for zone in zones {
            let center = zone.handle
            let handle = NSBezierPath(ovalIn: CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7))
            NSColor.yuCapAccent.setFill()
            handle.fill()
            NSColor.white.setStroke()
            handle.lineWidth = 1.5
            handle.stroke()
        }
        SelectionMetricsBadge.draw(for: region, in: bounds, imageSize: imageSize, flipped: false, avoiding: avoidedRect())
    }

    override func resetCursorRects() {
        if canMove() {
            let interior = region.insetBy(dx: min(hitWidth, region.width / 3), dy: min(hitWidth, region.height / 3))
            addCursorRect(interior, cursor: .openHand)
        }
        for zone in zones {
            let rect = zone.rect.intersection(bounds)
            if !rect.isEmpty { addCursorRect(rect, cursor: cursor(for: zone.edge)) }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let edge = interactiveEdge(at: point) else { return }
        drag = Drag(origin: point, region: region, edge: edge)
        cursor(for: edge, moving: true).set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - drag.origin.x
        let dy = point.y - drag.origin.y
        let original = drag.region
        let edge = drag.edge
        if edge.isEmpty {
            region.origin = CGPoint(x: max(bounds.minX, min(bounds.maxX - original.width, original.minX + dx)),
                                    y: max(bounds.minY, min(bounds.maxY - original.height, original.minY + dy)))
        } else {
            let left = edge.contains(.left) ? max(bounds.minX, min(original.maxX - minimum, original.minX + dx)) : original.minX
            let right = edge.contains(.right) ? min(bounds.maxX, max(original.minX + minimum, original.maxX + dx)) : original.maxX
            let bottom = edge.contains(.bottom) ? max(bounds.minY, min(original.maxY - minimum, original.minY + dy)) : original.minY
            let top = edge.contains(.top) ? min(bounds.maxY, max(original.minY + minimum, original.maxY + dy)) : original.maxY
            region = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
        }
        onChange(region)
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        cursor(for: edge, moving: true).set()
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
        let point = convert(event.locationInWindow, from: nil)
        (interactiveEdge(at: point).map { cursor(for: $0) } ?? .arrow).set()
    }

    private func cursor(for edge: Edge, moving: Bool = false) -> NSCursor {
        if edge.isEmpty { return moving ? .closedHand : .openHand }
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch edge {
            case [.top, .left]: position = .topLeft
            case [.top, .right]: position = .topRight
            case [.bottom, .left]: position = .bottomLeft
            case [.bottom, .right]: position = .bottomRight
            case .left: position = .left
            case .right: position = .right
            case .bottom: position = .bottom
            default: position = .top
            }
            return .frameResize(position: position, directions: .all)
        }
        return edge.contains(.left) || edge.contains(.right) ? .resizeLeftRight : .resizeUpDown
    }
}
