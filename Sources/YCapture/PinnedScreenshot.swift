import AppKit
import CoreText

enum PinnedSizing {
    static let minimumUsableSize = CGSize(width: 120, height: 60)

    static func resized(_ frame: CGRect, factor requested: CGFloat, anchor: CGPoint, available: CGSize) -> CGRect {
        let fit = min(available.width / frame.width, available.height / frame.height)
        let usable = max(minimumUsableSize.width / frame.width, minimumUsableSize.height / frame.height)
        // Keep existing small pins in place, and keep an extreme aspect ratio within the display.
        let minimum = min(1, usable, fit)
        let maximum = max(1, fit * 1.5)
        let factor = max(minimum, min(maximum, requested))
        let size = CGSize(width: frame.width * factor, height: frame.height * factor)
        let x = frame.minX + (frame.width - size.width) * anchor.x
        let y = frame.minY + (frame.height - size.height) * anchor.y
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

final class PinnedScreenshot: NSPanel {
    private static let shadowInset: CGFloat = 7
    private(set) var document: ScreenshotDocument
    private let pinView: PinnedImageView
    var onEdit: (() -> Void)?
    override var canBecomeKey: Bool { true }
    var imageFrame: CGRect { frame.insetBy(dx: Self.shadowInset, dy: Self.shadowInset) }

    init(snapshot: PinSnapshot, frame: CGRect) {
        document = snapshot.document
        let inset = Self.shadowInset
        let windowFrame = frame.insetBy(dx: -inset, dy: -inset)
        let imageBounds = CGRect(x: inset, y: inset, width: frame.width, height: frame.height)
        pinView = PinnedImageView(image: snapshot.preview, frame: imageBounds)
        super.init(contentRect: windowFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(windowFrame, display: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        acceptsMouseMovedEvents = true
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let surface = NSView(frame: CGRect(origin: .zero, size: windowFrame.size))
        let shadow = PinShadowView(frame: surface.bounds, inset: inset)
        shadow.autoresizingMask = [.width, .height]
        surface.addSubview(shadow)
        surface.addSubview(pinView)
        contentView = surface
        pinView.onEdit = { [weak self] in self?.onEdit?() }
        pinView.onClose = { [weak self] in self?.close() }
    }

    func setImageFrame(_ rect: CGRect) {
        setFrame(rect.insetBy(dx: -Self.shadowInset, dy: -Self.shadowInset), display: true)
        pinView.positionToolbar()
    }

    override func orderOut(_ sender: Any?) {
        pinView.dismissControls()
        super.orderOut(sender)
    }

    override func close() {
        pinView.dismissControls()
        super.close()
    }

    func setCaptureInProgress(_ capture: Bool) {
        pinView.isCapturing = capture
    }

    func refreshLocalization() { pinView.refreshLocalization() }

    func replace(with snapshot: PinSnapshot) {
        document = snapshot.document
        pinView.setImage(snapshot.preview)
    }
}

private final class PinShadowView: NSView {
    init(frame: CGRect, inset: CGFloat) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contents = Self.shadowImage(inset: inset)
        layer?.contentsScale = 2
        layer?.contentsCenter = CGRect(x: 1.0 / 3, y: 1.0 / 3, width: 1.0 / 3, height: 1.0 / 3)
        layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private static func shadowImage(inset: CGFloat) -> CGImage? {
        let radius = Int(inset * 2)
        let side = radius * 3
        guard let bitmap = makeBitmap(width: side, height: side),
              let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let inner = CGFloat(radius)...CGFloat(radius * 2)

        func distanceFromImage(_ pixel: Int) -> CGFloat {
            let center = CGFloat(pixel) + 0.5
            return max(inner.lowerBound - center, center - inner.upperBound, 0)
        }

        for row in 0..<side {
            for column in 0..<side {
                let distance = hypot(distanceFromImage(column), distanceFromImage(row))
                guard distance > 0, distance < CGFloat(radius) else { continue }
                let falloff = 1 - distance / CGFloat(radius)
                pixels[row * bitmap.bytesPerRow + column * 4 + 3] = UInt8((41 * falloff * falloff).rounded())
            }
        }
        return bitmap.makeImage()
    }
}

private final class PinnedImageView: NSView {
    private struct Drag {
        let initialFrame: CGRect
        let start: CGPoint
        let horizontal: CGFloat
        let vertical: CGFloat
    }

    private var image: NSImage
    private var tracking: NSTrackingArea?
    private var drag: Drag?
    private var pinch: (frame: CGRect, anchor: CGPoint)?
    private var hovered = false
    private var toolbar: NSPanel?
    private var pendingHide: DispatchWorkItem?
    private var needsExternalControls: Bool { bounds.width < 44 || bounds.height < 44 }
    private var opacity: CGFloat = 1
    private var scrollRemainder: CGFloat = 0
    private let editBadge = NSView()
    private let opacityBadge = NSView()
    private let closeBadge = NSView()
    private let readout = PinOpacityReadout()
    private lazy var edit = control(.edit, action: #selector(editPin))
    private lazy var close = control(.close, action: #selector(closePin))
    var isCapturing = false {
        didSet {
            needsLayout = true
            layoutSubtreeIfNeeded()
            displayIfNeeded()
        }
    }
    var onEdit: (() -> Void)?
    var onClose: (() -> Void)?

    init(image: CGImage, frame: CGRect) {
        self.image = NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        super.init(frame: frame)
        wantsLayer = true
        autoresizingMask = [.width, .height]
        configureBadge(editBadge, radius: 9)
        configureBadge(opacityBadge, radius: 9)
        configureBadge(closeBadge, radius: 9)
        addGestureRecognizer(NSMagnificationGestureRecognizer(target: self, action: #selector(magnifyPin(_:))))

        edit.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        editBadge.addSubview(edit)
        opacityBadge.addSubview(readout)

        close.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        closeBadge.addSubview(close)
        refreshLocalization()
        updateOpacity()
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setImage(_ updated: CGImage) {
        image = NSImage(cgImage: updated, size: CGSize(width: updated.width, height: updated.height))
        showControls(false)
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        if hovered && !isCapturing && needsExternalControls, let pin = window as? PinnedScreenshot {
            showToolbar(for: pin)
            return
        }
        hideToolbar()
        let top = max(0, bounds.height - 36)
        let opacityWidth = max(32, min(52, bounds.width - 76))
        closeBadge.frame = CGRect(x: 8, y: top, width: 28, height: 28)
        opacityBadge.frame = CGRect(x: (bounds.width - opacityWidth) / 2, y: top, width: opacityWidth, height: 28)
        readout.frame = opacityBadge.bounds
        editBadge.frame = CGRect(x: max(0, bounds.width - 36), y: 8, width: 28, height: 28)

        let show = hovered && !isCapturing
        closeBadge.isHidden = !show
        opacityBadge.isHidden = !show || bounds.width < 108
        editBadge.isHidden = !show || editBadge.frame.intersects(closeBadge.frame)
    }

    private func showToolbar(for pin: PinnedScreenshot) {
        guard toolbar == nil else {
            positionToolbar()
            return
        }
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 108, height: 32),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.acceptsMouseMovedEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = pin.level
        panel.isReleasedWhenClosed = false
        let surface = PinToolbarSurface(frame: CGRect(origin: .zero, size: panel.frame.size))
        surface.pin = self
        panel.contentView = surface
        // Include the transparent 4 pt gap in the hover area.
        surface.addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect,
            .mouseEnteredAndExited], owner: self, userInfo: nil))
        let bar = NSView(frame: CGRect(x: 0, y: 0, width: 108, height: 28))
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 9
        bar.layer?.backgroundColor = NSColor(srgbRed: 0.1, green: 0.13, blue: 0.17, alpha: 0.78).cgColor
        surface.addSubview(bar)
        for badge in [closeBadge, opacityBadge, editBadge] { badge.isHidden = true }
        bar.addSubview(close)
        bar.addSubview(readout)
        bar.addSubview(edit)
        readout.frame = CGRect(x: 28, y: 0, width: 52, height: 28)
        edit.setFrameOrigin(CGPoint(x: 80, y: 0))
        toolbar = panel
        positionToolbar()
        pin.addChildWindow(panel, ordered: .above)
    }

    func positionToolbar() {
        guard let panel = toolbar, let pin = window as? PinnedScreenshot,
              let screen = pin.screen ?? NSScreen.main else { return }
        let image = pin.imageFrame
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let above = image.maxY + size.height <= visible.maxY
        var x = image.minX
        var y = above ? image.maxY : image.minY - size.height
        if !above && y < visible.minY {
            // A tall, narrow pin may only have space beside it.
            x = image.maxX + size.width <= visible.maxX ? image.maxX : image.minX - size.width
            y = image.maxY - size.height
        }
        panel.contentView?.subviews.first?.setFrameOrigin(CGPoint(x: 0, y: above ? 4 : 0))
        panel.setFrameOrigin(CGPoint(x: max(visible.minX, min(x, visible.maxX - size.width)),
                                     y: max(visible.minY, min(y, visible.maxY - size.height))))
    }

    private func hideToolbar() {
        guard let panel = toolbar else { return }
        toolbar = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        closeBadge.addSubview(close)
        opacityBadge.addSubview(readout)
        editBadge.addSubview(edit)
        edit.setFrameOrigin(.zero)
    }

    func dismissControls() {
        showControls(false)
        hideToolbar()
    }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: opacity)
        let pixel = 1 / (window?.backingScaleFactor ?? 1)
        let inner = bounds.insetBy(dx: pixel, dy: pixel)
        let border = NSBezierPath(rect: bounds)
        if !inner.isEmpty { border.appendRect(inner) }
        border.windingRule = .evenOdd
        NSColor.white.withAlphaComponent(0.25 * opacity).setFill()
        border.fill()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        if event.window === toolbar { showControls(true) }
        else { mouseMoved(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        guard drag == nil else { return }
        guard toolbar != nil else { return showControls(false) }
        pendingHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in
            guard let self, let pin = self.window as? PinnedScreenshot else { return }
            let point = NSEvent.mouseLocation
            if pin.imageFrame.contains(point) || self.toolbar?.frame.contains(point) == true { return }
            self.showControls(false)
        }
        pendingHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: hide)
    }

    override func mouseMoved(with event: NSEvent) {
        showControls(true)
        let point = convert(event.locationInWindow, from: nil)
        if toolbar == nil, let badge = [closeBadge, opacityBadge, editBadge].first(where: {
            !$0.isHidden && $0.frame.contains(point)
        }) {
            (badge === opacityBadge ? NSCursor.arrow : .pointingHand).set()
            return
        }
        let edge = edges(at: point)
        cursor(horizontal: edge.0, vertical: edge.1).set()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window = window as? PinnedScreenshot else { return }
        let point = convert(event.locationInWindow, from: nil)
        let edge = edges(at: point)
        drag = Drag(initialFrame: window.imageFrame, start: window.convertPoint(toScreen: event.locationInWindow),
                    horizontal: edge.0, vertical: edge.1)
        (edge == (0, 0) ? NSCursor.closedHand : cursor(horizontal: edge.0, vertical: edge.1)).set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag, let window = window as? PinnedScreenshot else { return }
        let pointer = window.convertPoint(toScreen: event.locationInWindow)
        let dx = pointer.x - drag.start.x
        let dy = pointer.y - drag.start.y
        let initial = drag.initialFrame
        if drag.horizontal == 0 && drag.vertical == 0 {
            window.setImageFrame(initial.offsetBy(dx: dx, dy: dy))
            return
        }
        let horizontalScale = dx * drag.horizontal / initial.width
        let verticalScale = dy * drag.vertical / initial.height
        let change = abs(horizontalScale) >= abs(verticalScale) ? horizontalScale : verticalScale
        let anchor = CGPoint(x: (1 - drag.horizontal) / 2, y: (1 - drag.vertical) / 2)
        resize(from: initial, factor: 1 + change, anchor: anchor)
    }

    @objc private func magnifyPin(_ gesture: NSMagnificationGestureRecognizer) {
        guard let window = window as? PinnedScreenshot else { return }
        switch gesture.state {
        case .began:
            let location = gesture.location(in: self)
            let anchor = CGPoint(x: max(0, min(1, location.x / bounds.width)),
                                 y: max(0, min(1, location.y / bounds.height)))
            let frame = window.imageFrame
            pinch = (frame, anchor)
            resize(from: frame, factor: 1 + gesture.magnification, anchor: anchor)
            showControls(true)
        case .changed, .ended:
            if let pinch { resize(from: pinch.frame, factor: 1 + gesture.magnification, anchor: pinch.anchor) }
            if gesture.state == .ended { pinch = nil }
        case .cancelled, .failed:
            if let pinch { window.setImageFrame(pinch.frame) }
            pinch = nil
        default:
            break
        }
    }

    private func resize(from frame: CGRect, factor: CGFloat, anchor: CGPoint) {
        guard let window = window as? PinnedScreenshot else { return }
        let available = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? frame.size
        let resized = PinnedSizing.resized(frame, factor: factor, anchor: anchor, available: available)
        window.setImageFrame(resized)
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
        let point = convert(event.locationInWindow, from: nil)
        showControls(bounds.contains(point))
        let edge = edges(at: point)
        cursor(horizontal: edge.0, vertical: edge.1).set()
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard delta != 0, abs(delta) >= abs(event.scrollingDeltaX), event.momentumPhase == [] else { return }
        let change: CGFloat
        if event.hasPreciseScrollingDeltas {
            if event.phase == .began { scrollRemainder = 0 }
            scrollRemainder += delta / 7
            change = scrollRemainder.rounded(.towardZero)
            scrollRemainder -= change
        } else {
            change = delta > 0 ? 1 : -1
        }
        opacity = max(0.2, min(1, opacity + change * 0.05))
        showControls(true)
        updateOpacity()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: L10n.text("pin.annotate"), action: #selector(editPin), keyEquivalent: "").target = self
        menu.addItem(withTitle: L10n.text("pin.close"), action: #selector(closePin), keyEquivalent: "").target = self
        return menu
    }

    private func showControls(_ show: Bool) {
        pendingHide?.cancel()
        pendingHide = nil
        guard hovered != show else { return }
        hovered = show
        needsLayout = true
        needsDisplay = true
    }

    private func updateOpacity() {
        readout.stringValue = "\(Int((opacity * 100).rounded()))%"
        needsDisplay = true
    }

    private func configureBadge(_ badge: NSView, radius: CGFloat) {
        badge.wantsLayer = true
        badge.layer?.cornerRadius = radius
        badge.layer?.masksToBounds = true
        badge.layer?.backgroundColor = NSColor(srgbRed: 0.1, green: 0.13, blue: 0.17, alpha: 0.5).cgColor
        badge.isHidden = true
        addSubview(badge)
    }

    func refreshLocalization() {
        for (button, key) in [(edit, "pin.annotate"), (close, "pin.close")] {
            let label = L10n.text(key)
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
        readout.toolTip = L10n.text("pin.scrollOpacity")
        readout.setAccessibilityLabel(L10n.text("style.opacity"))
    }

    private func control(_ icon: ToolbarIcon, action: Selector) -> NSButton {
        let button = PinButton(image: icon.image, target: self, action: action)
        button.isBordered = false
        button.contentTintColor = .white
        return button
    }

    private func edges(at point: CGPoint) -> (CGFloat, CGFloat) {
        let x = min(8, bounds.width / 3)
        let y = min(8, bounds.height / 3)
        return (point.x < x ? -1 : point.x > bounds.maxX - x ? 1 : 0,
                point.y < y ? -1 : point.y > bounds.maxY - y ? 1 : 0)
    }

    private func cursor(horizontal: CGFloat, vertical: CGFloat) -> NSCursor {
        if #available(macOS 15, *), horizontal != 0 && vertical != 0 {
            let position: NSCursor.FrameResizePosition = vertical > 0
                ? (horizontal < 0 ? .topLeft : .topRight)
                : (horizontal < 0 ? .bottomLeft : .bottomRight)
            return .frameResize(position: position, directions: .all)
        }
        if horizontal != 0 { return .resizeLeftRight }
        if vertical != 0 { return .resizeUpDown }
        return .openHand
    }

    @objc private func editPin() { onEdit?() }
    @objc private func closePin() { onClose?() }
}

private final class PinToolbarSurface: ToolbarHoverView {
    weak var pin: NSView?

    override func scrollWheel(with event: NSEvent) {
        pin?.scrollWheel(with: event)
    }
}

private final class PinOpacityReadout: NSView {
    var stringValue = "" {
        didSet {
            setAccessibilityValue(stringValue)
            needsDisplay = true
        }
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let content = NSAttributedString(string: stringValue, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white
        ])
        let line = CTLineCreateWithAttributedString(content)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: bounds.midX - ink.midX, y: bounds.midY - ink.midY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

private final class PinButton: PointingButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
