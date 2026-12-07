import AppKit

@MainActor final class ScrollCapture: NSObject, NSWindowDelegate {
    private let source: CaptureSource
    private let region: CGRect
    private var stitcher: ScrollStitcher
    private let panel: NSPanel
    private let outline: NSWindow
    private let status = NSTextField(wrappingLabelWithString: "在选区内向下缓慢滚动")
    private var sampling: Task<Void, Never>?
    private var finishing = false
    private var completion: ((CGImage?) -> Void)?

    init?(source: CaptureSource, region: CGRect, first: CGImage, completion: @escaping (CGImage?) -> Void) {
        guard let stitcher = ScrollStitcher(first: first) else { return nil }
        self.source = source
        self.region = region
        self.stitcher = stitcher
        self.completion = completion
        let screen = source.screen
        let absolute = CGRect(x: screen.frame.minX + region.minX, y: screen.frame.maxY - region.maxY,
                              width: region.width, height: region.height)
        outline = NSWindow(contentRect: absolute, styleMask: .borderless, backing: .buffered, defer: false)
        panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 246, height: 84),
                        styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        let border = NSView(frame: CGRect(origin: .zero, size: absolute.size))
        border.wantsLayer = true
        border.layer?.borderColor = NSColor.yuCapAccent.cgColor
        border.layer?.borderWidth = 2
        outline.contentView = border
        outline.backgroundColor = .clear
        outline.isOpaque = false
        outline.hasShadow = false
        outline.ignoresMouseEvents = true
        outline.isReleasedWhenClosed = false
        outline.level = .floating
        outline.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        panel.title = "滚动截图"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        status.font = .systemFont(ofSize: 12)
        status.frame = CGRect(x: 12, y: 43, width: 222, height: 33)
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelCapture))
        let finish = NSButton(title: "完成", target: self, action: #selector(finishCapture))
        cancel.frame = CGRect(x: 91, y: 9, width: 68, height: 27)
        finish.frame = CGRect(x: 164, y: 9, width: 68, height: 27)
        finish.bezelStyle = .rounded
        finish.keyEquivalent = "\r"
        panel.contentView?.addSubview(status)
        panel.contentView?.addSubview(cancel)
        panel.contentView?.addSubview(finish)
        let usable = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let size = panel.frame.size
        let centeredX = min(max(usable.minX, absolute.midX - size.width / 2), usable.maxX - size.width)
        let centeredY = min(max(usable.minY, absolute.midY - size.height / 2), usable.maxY - size.height)
        let candidates = [
            CGPoint(x: centeredX, y: absolute.minY - size.height - 8),
            CGPoint(x: centeredX, y: absolute.maxY + 8),
            CGPoint(x: absolute.maxX + 8, y: centeredY),
            CGPoint(x: absolute.minX - size.width - 8, y: centeredY)
        ]
        let origin = candidates.first { usable.contains(CGRect(origin: $0, size: size)) }
            ?? CGPoint(x: usable.maxX - size.width, y: usable.minY)
        panel.setFrameOrigin(origin)
    }

    func start() {
        outline.orderFrontRegardless()
        panel.orderFrontRegardless()
        sampling = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(180))
                    guard let self else { return }
                    let frame = try await self.source.image(region: self.region)
                    guard !Task.isCancelled else { return }
                    switch self.stitcher.append(frame) {
                    case .appended: self.status.stringValue = "已拼接 \(self.stitcher.height) 像素，可继续向下滚动"
                    case .unchanged: break
                    case .unmatched: self.status.stringValue = "未找到重叠，请返回一点再向下慢滚"
                    case .full:
                        self.status.stringValue = "已达到长度上限，点击完成"
                        return
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.status.stringValue = "读取画面失败，可点击完成保留已拼接内容"
                    return
                }
            }
        }
    }

    @objc private func finishCapture() {
        guard !finishing else { return }
        finishing = true
        sampling?.cancel()
        status.stringValue = "正在生成长图…"
        sampling = Task { [weak self] in
            guard let self else { return }
            // Include the last position even when Finish is clicked between samples.
            let lastFrame = try? await self.source.image(region: self.region)
            guard !Task.isCancelled else { return }
            if let lastFrame { _ = self.stitcher.append(lastFrame) }
            self.stop(with: self.stitcher.image())
        }
    }
    @objc private func cancelCapture() { stop(with: nil) }
    func windowWillClose(_ notification: Notification) { stop(with: nil) }

    private func stop(with image: CGImage?) {
        guard let callback = completion else { return }
        completion = nil
        sampling?.cancel()
        sampling = nil
        panel.orderOut(nil)
        outline.orderOut(nil)
        callback(image)
    }
}
