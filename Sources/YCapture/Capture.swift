import AppKit
import ScreenCaptureKit

struct CaptureSource {
    let screen: NSScreen
    private let display: SCDisplay
    private let includedOwnWindowIDs: Set<CGWindowID>
    private let filter: SCContentFilter

    init?(screen: NSScreen, content: SCShareableContent, includedOwnWindowIDs: Set<CGWindowID>) {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display = content.displays.first(where: { $0.displayID == id.uint32Value })
        else { return nil }
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let includedWindows = content.windows.filter { includedOwnWindowIDs.contains($0.windowID) }
        self.init(screen: screen, display: display, includedOwnWindowIDs: includedOwnWindowIDs,
                  filter: SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: includedWindows))
    }

    func windowTargets(in content: SCShareableContent, notchID: CGWindowID? = nil) -> [WindowCaptureTarget] {
        let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let displayBounds = CGDisplayBounds(display.displayID)
        let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        guard let windowList = windowList as? [[String: Any]] else { return [] }

        // Quartz lists on-screen windows front to back in the same coordinate space as the display bounds.
        return windowList.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let window = windows[id],
                  window.windowLayer == 0 || id == notchID,
                  let owner = window.owningApplication,
                  owner.processID != ProcessInfo.processInfo.processIdentifier || includedOwnWindowIDs.contains(id),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.intersects(displayBounds)
            else { return nil }
            let region = frame.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY)
            return WindowCaptureTarget(window: window, region: region)
        }
    }

    private init(screen: NSScreen, display: SCDisplay, includedOwnWindowIDs: Set<CGWindowID>, filter: SCContentFilter) {
        self.screen = screen
        self.display = display
        self.includedOwnWindowIDs = includedOwnWindowIDs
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
                (window.owningApplication?.processID == processID && !includedOwnWindowIDs.contains(window.windowID))
        }
        let liveFilter: SCContentFilter
        if windowIDs.isSubset(of: Set(excluded.map(\.windowID))) {
            liveFilter = SCContentFilter(display: display, excludingWindows: excluded)
        } else if let ownApp = content.applications.first(where: { $0.processID == processID }) ??
                    excluded.compactMap(\.owningApplication).first(where: { $0.processID == processID }) {
            let includedWindows = content.windows.filter { includedOwnWindowIDs.contains($0.windowID) }
            liveFilter = SCContentFilter(display: display, excludingApplications: [ownApp], exceptingWindows: includedWindows)
        } else {
            throw CaptureSourceError.scrollWindowsUnavailable
        }
        return CaptureSource(screen: screen, display: display, includedOwnWindowIDs: includedOwnWindowIDs, filter: liveFilter)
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

struct WindowCaptureTarget {
    let window: SCWindow
    let region: CGRect

    func image(shadow: WindowShadowSettings, desktop: CGImage, screenSize: CGSize) async throws -> (image: CGImage, region: CGRect) {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let size = filter.contentRect.size
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        // A sheet can yield its entire parent fitted into the sheet's output buffer.
        // Only substitute a snapshot when the whole selection is on this display.
        if CGRect(origin: .zero, size: screenSize).contains(region),
           abs(size.width - region.width) > 1 || abs(size.height - region.height) > 1 ||
            hasEmptyWindowMargin(image) {
            let sx = CGFloat(desktop.width) / screenSize.width
            let sy = CGFloat(desktop.height) / screenSize.height
            let pixels = region.applying(CGAffineTransform(scaleX: sx, y: sy))
            if let crop = desktop.cropping(to: pixels) {
                return renderWindowShadow(image: crop, region: region, scale: sx, settings: shadow)
            }
        }
        return renderWindowShadow(image: image, region: region, scale: scale, settings: shadow)
    }
}

// With shadows disabled, a large transparent trailing strip indicates letterboxing.
// Check both orientations without copying the whole window into a bitmap.
func hasEmptyWindowMargin(_ image: CGImage) -> Bool {
    let width = image.width, height = image.height
    guard width >= 16, height >= 16 else { return false }
    let right = CGRect(x: width - width / 8, y: 0, width: width / 8, height: height)
    let bottom = CGRect(x: 0, y: height - height / 8, width: width, height: height / 8)
    return [right, bottom].contains { rect in
        guard let strip = image.cropping(to: rect),
              let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
                                      bytesPerRow: 32, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = context.data else { return false }
        context.setBlendMode(.copy)
        context.draw(strip, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        return UnsafeRawBufferPointer(start: data, count: 1024).allSatisfy { $0 == 0 }
    }
}

func renderWindowShadow(image: CGImage, region: CGRect, scale: CGFloat, settings: WindowShadowSettings)
    -> (image: CGImage, region: CGRect) {
    guard settings.enabled else { return (image, region) }

    let blur = CGFloat(settings.blur) * scale
    let offset = CGFloat(settings.offset) * scale
    // Leave transparent padding beyond the soft edge of the shadow.
    let padding = Int(ceil(blur * 1.5))
    let upperPadding = max(0, padding - Int(floor(offset)))
    let lowerPadding = padding + Int(ceil(offset))
    guard let context = makeBitmap(width: image.width + padding * 2,
                                   height: image.height + upperPadding + lowerPadding) else { return (image, region) }
    context.setShadow(offset: CGSize(width: 0, height: -offset), blur: blur,
                      color: CGColor(gray: 0, alpha: CGFloat(settings.opacity) / 100))
    context.draw(image, in: CGRect(x: padding, y: lowerPadding, width: image.width, height: image.height))
    guard let result = context.makeImage() else { return (image, region) }

    // Convert the padding to overlay coordinates so the captured window stays in place.
    let xScale = region.width / CGFloat(image.width)
    let yScale = region.height / CGFloat(image.height)
    let expanded = CGRect(x: region.minX - CGFloat(padding) * xScale,
                          y: region.minY - CGFloat(upperPadding) * yScale,
                          width: CGFloat(result.width) * xScale, height: CGFloat(result.height) * yScale)
    return (result, expanded)
}

enum CaptureSelection {
    case region(CGRect)
    case window(WindowCaptureTarget)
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
    private let windowTargets: [WindowCaptureTarget]
    private let completion: (CaptureSelection?) -> Void
    private var pointer: CGPoint?
    private var hoveredWindow: WindowCaptureTarget?
    private var mouseTracking: NSTrackingArea?
    private var didDrag = false
    private var start: CGPoint?
    private var selection = CGRect.zero
    private var previous = CGRect.zero
    private var handle: NSPoint?
    private var moving = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(frame: CGRect, image: CGImage, windowTargets: [WindowCaptureTarget],
         completion: @escaping (CaptureSelection?) -> Void) {
        preview = NSImage(cgImage: image, size: frame.size)
        imageSize = CGSize(width: image.width, height: image.height)
        self.windowTargets = windowTargets
        self.completion = completion
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseTracking { removeTrackingArea(mouseTracking) }
        let tracking = NSTrackingArea(rect: .zero,
            options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self, userInfo: nil)
        addTrackingArea(tracking)
        mouseTracking = tracking
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { updatePointer(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updatePointer(point)
        selectionCursor(at: point).set()
    }

    override func mouseExited(with event: NSEvent) { updatePointer(nil) }

    override func draw(_ dirtyRect: NSRect) {
        preview.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        let highlightedWindow = selection.isEmpty && !didDrag ? hoveredWindow?.region : nil
        let shade = NSBezierPath(rect: bounds)
        let opening = (highlightedWindow ?? selection).intersection(bounds)
        if !opening.isEmpty { shade.appendRect(opening) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.52).setFill()
        shade.fill()
        if let highlightedWindow {
            NSColor.yuCapAccent.setStroke()
            let outline = NSBezierPath(rect: highlightedWindow)
            outline.lineWidth = 2
            outline.stroke()
        }
        if let pointer { drawGuides(at: pointer) }
        if !selection.isEmpty {
            NSColor.yuCapAccent.setStroke()
            NSBezierPath(rect: selection).stroke()
            NSColor.white.setFill()
            for point in corners {
                NSBezierPath(ovalIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)).fill()
            }
            SelectionMetricsBadge.draw(for: selection, in: bounds, imageSize: imageSize, flipped: true)
        }
        let help: String
        if didDrag {
            help = L10n.text("capture.hint.release")
        } else if windowTargets.isEmpty {
            help = L10n.text("capture.hint.region")
        } else {
            help = L10n.text("capture.hint.window")
        }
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

    private func updatePointer(_ point: CGPoint?) {
        let next = point.flatMap { bounds.contains($0) ? $0 : nil }
        let target = selection.isEmpty && !didDrag
            ? next.flatMap { point in windowTargets.first { $0.region.contains(point) } }
            : nil
        if target?.window.windowID != hoveredWindow?.window.windowID {
            hoveredWindow = target
            needsDisplay = true
        } else if pointer != next {
            for point in [pointer, next].compactMap({ $0 }) {
                setNeedsDisplay(CGRect(x: bounds.minX, y: point.y - 7, width: bounds.width, height: 14))
                setNeedsDisplay(CGRect(x: point.x - 7, y: bounds.minY, width: 14, height: bounds.height))
            }
        }
        pointer = next
    }

    private func drawGuides(at point: CGPoint) {
        let guides = NSBezierPath()
        guides.move(to: CGPoint(x: bounds.minX, y: point.y))
        guides.line(to: CGPoint(x: bounds.maxX, y: point.y))
        guides.move(to: CGPoint(x: point.x, y: bounds.minY))
        guides.line(to: CGPoint(x: point.x, y: bounds.maxY))
        guides.lineWidth = 1.5
        NSColor.black.withAlphaComponent(0.23).setStroke()
        guides.stroke()
        guides.lineWidth = 1
        NSColor.white.withAlphaComponent(0.34).setStroke()
        guides.stroke()
    }

    private func corner(at point: CGPoint) -> CGPoint? {
        selection.isEmpty ? nil : corners.first { hypot($0.x - point.x, $0.y - point.y) <= 8 }
    }

    private func selectionCursor(at point: CGPoint) -> NSCursor {
        if let corner = corner(at: point) {
            // The selection view is flipped.
            return .resizeDirection(dx: corner.x == selection.minX ? -1 : 1,
                                    dy: corner.y == selection.minY ? 1 : -1)
        }
        if selection.contains(point) { return start == nil ? .openHand : .closedHand }
        return .crosshair
    }

    private var corners: [CGPoint] {
        [CGPoint(x: selection.minX, y: selection.minY), CGPoint(x: selection.maxX, y: selection.minY),
         CGPoint(x: selection.minX, y: selection.maxY), CGPoint(x: selection.maxX, y: selection.maxY)]
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2 && selection.contains(point) { confirm(); return }
        didDrag = false
        updatePointer(point)
        previous = selection
        handle = corner(at: point)
        moving = handle == nil && selection.contains(point)
        start = point
        selectionCursor(at: point).set()
    }

    override func mouseDragged(with event: NSEvent) {
        updateDrag(to: convert(event.locationInWindow, from: nil))
    }

    private func updateDrag(to raw: CGPoint) {
        guard let start else { return }
        guard didDrag || hypot(raw.x - start.x, raw.y - start.y) >= 4 else {
            updatePointer(raw)
            return
        }
        didDrag = true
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
        updatePointer(point)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        updateDrag(to: point)
        start = nil
        selectionCursor(at: point).set()
        if didDrag {
            if !confirm() {
                selection = previous
                didDrag = false
                updatePointer(point)
                needsDisplay = true
            }
        } else if let hoveredWindow {
            completion(.window(hoveredWindow))
        }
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

    @discardableResult
    private func confirm() -> Bool {
        let region = selection.integral.intersection(bounds)
        guard region.width >= 8, region.height >= 8 else { return false }
        completion(.region(region))
        return true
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
