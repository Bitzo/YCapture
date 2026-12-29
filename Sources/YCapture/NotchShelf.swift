import AppKit
import SwiftUI
import Combine

// Keep the top edge flush with the physical display even when the menu bar is visible.
private final class ShelfPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private struct ShelfOutline: Shape {
    let gap: CGSize
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let half = (gap.width + (rect.width - gap.width) * progress) / 2
        let h = gap.height + (rect.height - gap.height) * progress
        let shoulder = 6 + 6 * progress
        let radius = min(h / 2, 10 + 16 * progress)
        let left = rect.midX - half + shoulder
        let right = rect.midX + half - shoulder
        var path = Path()
        path.move(to: CGPoint(x: left - shoulder, y: 0))
        path.addQuadCurve(to: CGPoint(x: left, y: shoulder), control: CGPoint(x: left, y: 0))
        path.addLine(to: CGPoint(x: left, y: h - radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: h), control: CGPoint(x: left, y: h))
        path.addLine(to: CGPoint(x: right - radius, y: h))
        path.addQuadCurve(to: CGPoint(x: right, y: h - radius), control: CGPoint(x: right, y: h))
        path.addLine(to: CGPoint(x: right, y: shoulder))
        path.addQuadCurve(to: CGPoint(x: right + shoulder, y: 0), control: CGPoint(x: right, y: 0))
        path.closeSubpath()
        return path
    }
}

private struct ShelfContent: View {
    let history: ScreenshotHistory
    let gap: CGSize
    let dismiss: () -> Void
    private final class Opening: ObservableObject {
        @Published var progress: CGFloat = 0
    }
    @StateObject private var opening = Opening()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HistoryView(history: history, notchSize: gap, dismiss: dismiss)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(opening.progress)
            .background(.black)
            .clipShape(ShelfOutline(gap: gap, progress: opening.progress))
            .environment(\.colorScheme, .dark)
            .onAppear {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                    opening.progress = 1
                }
            }
    }
}

// A non-activating hit target confined to the gap between the two menu bar areas.
final class NotchShelf: NSView {
    private let trigger: NSPanel
    private let gap: NSRect
    private var resize: AnyCancellable?
    private weak var history: ScreenshotHistory?
    private var expanded: NSPanel?
    private var pending: Task<Void, Never>?
    private var monitors: [Any] = []

    init?(screen: NSScreen, history: ScreenshotHistory) {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
              right.minX > left.maxX else { return nil }
        let gap = NSRect(x: left.maxX, y: screen.frame.maxY - screen.safeAreaInsets.top,
                         width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        self.gap = gap
        self.history = history
        trigger = ShelfPanel(contentRect: gap, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        super.init(frame: CGRect(origin: .zero, size: gap.size))
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .cursorUpdate],
                                      owner: self, userInfo: nil))
        trigger.contentView = self
        trigger.backgroundColor = NSColor.black.withAlphaComponent(0.01)
        prepare(trigger, frame: gap)
    }

    required init?(coder: NSCoder) { nil }

    private func prepare(_ panel: NSPanel, frame: NSRect) {
        panel.isOpaque = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if expanded == nil { expand() } else { collapse() }
    }

    override func mouseEntered(with event: NSEvent) {
        guard history?.hover == true, expanded == nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            self?.expand()
        }
    }

    override func mouseExited(with event: NSEvent) { pending?.cancel() }

    private func frameForHistory(count: Int) -> NSRect {
        let width = max(550, gap.width + 324)
        let height = gap.height + (count == 0 ? 116 : count <= 3 ? 166 : 308)
        return NSRect(x: gap.midX - width / 2, y: gap.maxY - height, width: width, height: height)
    }

    private func expand() {
        pending?.cancel()
        guard expanded == nil, let history else { return }
        let rect = frameForHistory(count: history.entries.count)
        let panel = ShelfPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.hasShadow = false
        let host = NSHostingView(rootView: ShelfContent(history: history, gap: gap.size,
                                                       dismiss: { [weak self] in self?.collapse() }))
        host.sizingOptions = []
        panel.contentView = host
        expanded = panel
        prepare(panel, frame: rect)
        trigger.orderFrontRegardless()
        resize = history.$entries.map { $0.count }.removeDuplicates().dropFirst().sink { [weak self] count in
            guard let self else { return }
            self.expanded?.setFrame(self.frameForHistory(count: count), display: true)
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            self?.collapse()
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown), handler: { [weak self] event in
            guard let self, self.expanded?.attachedSheet == nil else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.collapse(); return nil }
            } else if event.window !== self.trigger, event.window !== self.expanded,
                      event.window?.level == .normal { self.collapse() }
            return event
        }) { monitors.append(local) }
    }

    // Keep the real window available for ScreenCaptureKit's single-window pass.
    // Selection clicks must not reach the outside-click monitor and dismiss it.
    func prepareForSnapshot() -> NSWindow? {
        trigger.orderOut(nil)
        stopTracking()
        expanded?.ignoresMouseEvents = true
        return expanded
    }

    private func stopTracking() {
        pending?.cancel()
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        resize = nil
    }

    func collapse() {
        stopTracking()
        expanded?.orderOut(nil)
        expanded = nil
    }

    func close() {
        collapse()
        trigger.orderOut(nil)
        trigger.contentView = nil
    }
}
