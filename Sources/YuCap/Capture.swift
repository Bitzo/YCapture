import AppKit
import ScreenCaptureKit

struct CaptureSource {
    let screen: NSScreen
    let filter: SCContentFilter

    init?(screen: NSScreen, content: SCShareableContent, visiblePinIDs: Set<CGWindowID>) {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display = content.displays.first(where: { $0.displayID == id.uint32Value })
        else { return nil }
        self.screen = screen
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let visiblePins = content.windows.filter { visiblePinIDs.contains($0.windowID) }
        filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: visiblePins)
    }

    func image(region: CGRect? = nil) async throws -> CGImage {
        let rect = region ?? CGRect(origin: .zero, size: screen.frame.size)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        if let region { config.sourceRect = region }
        config.width = max(1, Int((rect.width * scale).rounded()))
        config.height = max(1, Int((rect.height * scale).rounded()))
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

final class CaptureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { windowController?.close() }
}

final class SelectionView: NSView {
    private let preview: NSImage
    private let completion: (CGRect?) -> Void
    private var didDrag = false
    private var start: CGPoint?
    private var selection = CGRect.zero
    private var previous = CGRect.zero
    private var handle: NSPoint?
    private var moving = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(frame: CGRect, image: CGImage,
         completion: @escaping (CGRect?) -> Void) {
        preview = NSImage(cgImage: image, size: frame.size)
        self.completion = completion
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        preview.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        let shade = NSBezierPath(rect: bounds)
        shade.appendRect(selection)
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.52).setFill()
        shade.fill()
        if !selection.isEmpty {
            NSColor.yuCapAccent.setStroke()
            NSBezierPath(rect: selection).stroke()
            NSColor.white.setFill()
            for point in corners {
                NSBezierPath(ovalIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)).fill()
            }
        }
        let help = selection.isEmpty ? "拖动框选  ·  F 当前屏幕  ·  Esc 取消" : "松开鼠标开始标注  ·  Esc 取消"
        let text = NSAttributedString(string: help, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white
        ])
        let size = text.size()
        let label = CGRect(x: max(8, (bounds.width - size.width) / 2 - 12), y: bounds.height - size.height - 34,
                           width: size.width + 24, height: size.height + 12)
        NSColor.black.withAlphaComponent(0.83).setFill()
        NSBezierPath(roundedRect: label, xRadius: 8, yRadius: 8).fill()
        text.draw(at: CGPoint(x: label.minX + 12, y: label.minY + 6))
    }

    private var corners: [CGPoint] {
        [CGPoint(x: selection.minX, y: selection.minY), CGPoint(x: selection.maxX, y: selection.minY),
         CGPoint(x: selection.minX, y: selection.maxY), CGPoint(x: selection.maxX, y: selection.maxY)]
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2 && selection.contains(point) { confirm(); return }
        didDrag = false
        previous = selection
        handle = selection.isEmpty ? nil : corners.first { hypot($0.x - point.x, $0.y - point.y) <= 8 }
        moving = handle == nil && selection.contains(point)
        start = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        didDrag = true
        let raw = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: max(0, min(bounds.width, raw.x)), y: max(0, min(bounds.height, raw.y)))
        if let handle {
            let opposite = CGPoint(x: handle.x == previous.minX ? previous.maxX : previous.minX,
                                   y: handle.y == previous.minY ? previous.maxY : previous.minY)
            selection = rectBetween(opposite, point)
        } else if moving {
            selection.origin = CGPoint(x: max(0, min(bounds.width - previous.width, previous.minX + raw.x - start.x)),
                                       y: max(0, min(bounds.height - previous.height, previous.minY + raw.y - start.y)))
        } else {
            selection = rectBetween(start, point)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        if didDrag { confirm() }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: completion(nil)
        case 36, 76: confirm()
        default:
            if event.charactersIgnoringModifiers?.lowercased() == "f" {
                selection = bounds
                needsDisplay = true
                confirm()
            } else { super.keyDown(with: event) }
        }
    }

    private func confirm() {
        let region = selection.integral.intersection(bounds)
        guard region.width >= 8, region.height >= 8 else { return }
        completion(region)
    }
}

func rectBetween(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}
