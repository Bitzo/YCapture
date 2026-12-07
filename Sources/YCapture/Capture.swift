import AppKit
import ScreenCaptureKit

struct CaptureSource {
    let screen: NSScreen
    private let display: SCDisplay
    private let visiblePinIDs: Set<CGWindowID>
    private let filter: SCContentFilter

    init?(screen: NSScreen, content: SCShareableContent, visiblePinIDs: Set<CGWindowID>) {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display = content.displays.first(where: { $0.displayID == id.uint32Value })
        else { return nil }
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let visiblePins = content.windows.filter { visiblePinIDs.contains($0.windowID) }
        self.init(screen: screen, display: display, visiblePinIDs: visiblePinIDs,
                  filter: SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: visiblePins))
    }

    private init(screen: NSScreen, display: SCDisplay, visiblePinIDs: Set<CGWindowID>, filter: SCContentFilter) {
        self.screen = screen
        self.display = display
        self.visiblePinIDs = visiblePinIDs
        self.filter = filter
    }

    func excludingScrollWindows(_ windowNumbers: [Int]) async throws -> CaptureSource {
        let windowIDs = Set(windowNumbers.compactMap { $0 > 0 ? CGWindowID(exactly: $0) : nil })
        guard windowIDs.count == windowNumbers.count else { throw CaptureSourceError.scrollWindowsUnavailable }
        // The initial desktop snapshot predates the scroll windows and may not list our accessory app.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let processID = ProcessInfo.processInfo.processIdentifier
        let excluded = content.windows.filter { window in
            windowIDs.contains(window.windowID) ||
                (window.owningApplication?.processID == processID && !visiblePinIDs.contains(window.windowID))
        }
        let liveFilter: SCContentFilter
        if windowIDs.isSubset(of: Set(excluded.map(\.windowID))) {
            liveFilter = SCContentFilter(display: display, excludingWindows: excluded)
        } else if let ownApp = content.applications.first(where: { $0.processID == processID }) ??
                    excluded.compactMap(\.owningApplication).first(where: { $0.processID == processID }) {
            let visiblePins = content.windows.filter { visiblePinIDs.contains($0.windowID) }
            liveFilter = SCContentFilter(display: display, excludingApplications: [ownApp], exceptingWindows: visiblePins)
        } else {
            throw CaptureSourceError.scrollWindowsUnavailable
        }
        return CaptureSource(screen: screen, display: display, visiblePinIDs: visiblePinIDs, filter: liveFilter)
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

private enum CaptureSourceError: Error {
    case scrollWindowsUnavailable
}

final class CaptureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { windowController?.close() }
}

final class SelectionView: NSView {
    private let preview: NSImage
    private let imageSize: CGSize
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
        imageSize = CGSize(width: image.width, height: image.height)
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
            SelectionMetricsBadge.draw(for: selection, in: bounds, imageSize: imageSize, flipped: true)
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

enum SelectionMetricsBadge {
    static func pixelSize(for rect: CGRect, in containerSize: CGSize, imageSize: CGSize) -> (width: Int, height: Int) {
        guard containerSize.width > 0, containerSize.height > 0 else {
            return (max(1, Int(rect.width.rounded())), max(1, Int(rect.height.rounded())))
        }
        let scaleX = imageSize.width / containerSize.width
        let scaleY = imageSize.height / containerSize.height
        return (max(1, Int((rect.width * scaleX).rounded())), max(1, Int((rect.height * scaleY).rounded())))
    }

    static func aspectRatioText(width: Int, height: Int) -> String {
        let w = max(1, width)
        let h = max(1, height)
        let divisor = gcd(w, h)
        let rw = w / divisor
        let rh = h / divisor
        if rw == 8 && rh == 5 { return "16:10" }
        if rw == 5 && rh == 8 { return "10:16" }
        if rw <= 21 && rh <= 21 { return "\(rw):\(rh)" }
        if w >= h {
            return "\(formatDecimal(Double(w) / Double(h))):1"
        }
        return "1:\(formatDecimal(Double(h) / Double(w)))"
    }

    static func draw(for rect: CGRect, in bounds: CGRect, imageSize: CGSize, flipped: Bool, avoiding: CGRect = .zero) {
        guard rect.width >= 1, rect.height >= 1, bounds.width > 0, bounds.height > 0 else { return }
        let pixels = pixelSize(for: rect, in: bounds.size, imageSize: imageSize)
        let ratio = aspectRatioText(width: pixels.width, height: pixels.height)

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        let label = NSMutableAttributedString(
            string: "\(pixels.width) × \(pixels.height)",
            attributes: [.font: font, .foregroundColor: NSColor.white]
        )
        label.append(NSAttributedString(
            string: "  ·  ",
            attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.55)]
        ))
        label.append(NSAttributedString(
            string: ratio,
            attributes: [.font: font, .foregroundColor: NSColor.white]
        ))

        let textSize = label.size()
        let pillWidth = ceil(textSize.width) + 16
        let pillHeight = ceil(textSize.height) + 8
        let margin: CGFloat = 6

        let outsideX = max(bounds.minX + margin, min(rect.minX, bounds.maxX - pillWidth - margin))
        let outsideY = flipped ? rect.minY - pillHeight - margin : rect.maxY + margin
        let outsideRect = CGRect(x: outsideX, y: outsideY, width: pillWidth, height: pillHeight)

        let fitsVertically = outsideRect.minY >= bounds.minY + margin && outsideRect.maxY <= bounds.maxY - margin
        let overlapsAvoided = !avoiding.isEmpty && outsideRect.intersects(avoiding)

        let pillRect: CGRect
        if fitsVertically && !overlapsAvoided {
            pillRect = outsideRect
        } else {
            let insideX = max(bounds.minX + margin, min(rect.minX + 8, bounds.maxX - pillWidth - margin))
            let rawInsideY = flipped ? rect.minY + 8 : rect.maxY - pillHeight - 8
            let insideY = max(bounds.minY + margin, min(rawInsideY, bounds.maxY - pillHeight - margin))
            pillRect = CGRect(x: insideX, y: insideY, width: pillWidth, height: pillHeight)
        }

        let pill = NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6)
        NSColor(srgbRed: 0.057, green: 0.066, blue: 0.084, alpha: 0.90).setFill()
        pill.fill()
        NSColor.white.withAlphaComponent(0.16).setStroke()
        pill.lineWidth = 0.65
        pill.stroke()

        let textY = pillRect.minY + (pillRect.height - textSize.height) / 2
        label.draw(at: CGPoint(x: pillRect.minX + 8, y: textY))
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var x = abs(a)
        var y = abs(b)
        while y != 0 {
            let remainder = x % y
            x = y
            y = remainder
        }
        return max(1, x)
    }

    private static func formatDecimal(_ value: Double) -> String {
        let formatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
        var trimmed = formatted
        while trimmed.contains(".") && (trimmed.hasSuffix("0") || trimmed.hasSuffix(".")) {
            trimmed.removeLast()
        }
        return trimmed
    }
}
