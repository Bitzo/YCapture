import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    private let model: SettingsModel
    var isRecordingShortcut: Bool { model.recording }

    init(updateShortcut: @escaping (CaptureShortcut) -> Bool, onAutoUpdateChange: @escaping (Bool) -> Void) {
        model = SettingsModel(updateShortcut: updateShortcut, onAutoUpdateChange: onAutoUpdateChange)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 385),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "YCapture 设置"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.delegate = self
        model.window = window
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        let wasVisible = window?.isVisible == true
        if !wasVisible { window?.centerOnActiveScreen() }
        super.showWindow(sender)
        model.refreshLoginStatus()
        window?.makeKeyAndOrderFront(nil)
    }

    func stopKeyboardCapture() { model.stopRecording() }

    func windowWillClose(_ notification: Notification) { stopKeyboardCapture() }
}

@MainActor
private final class SettingsModel: ObservableObject {
    @Published private(set) var shortcut = AppPreferences.shortcut
    @Published private(set) var folder = AppPreferences.saveFolder
    @Published private(set) var template = AppPreferences.nameTemplate
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var autoDownloadUpdates = AppPreferences.autoDownloadUpdates
    @Published private(set) var recording = false
    @Published var message: String?
    @Published var page = SettingsPage.general
    @Published var showsTemplate = false
    weak var window: NSWindow?
    private let updateShortcut: (CaptureShortcut) -> Bool
    private let onAutoUpdateChange: (Bool) -> Void
    private var monitor: Any?

    init(updateShortcut: @escaping (CaptureShortcut) -> Bool, onAutoUpdateChange: @escaping (Bool) -> Void) {
        self.updateShortcut = updateShortcut
        self.onAutoUpdateChange = onAutoUpdateChange
    }

    func recordShortcut() {
        if recording { stopRecording(); return }
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.keyCode == 53 {
                self.stopRecording()
                return nil
            }
            guard let shortcut = CaptureShortcut(event: event) else { NSSound.beep(); return nil }
            self.stopRecording()
            self.applyShortcut(shortcut)
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    func applyShortcut(_ value: CaptureShortcut) {
        guard updateShortcut(value) else {
            message = "无法注册 \(value.title)。它可能已被其他应用或系统使用。"
            return
        }
        shortcut = value
    }

    func chooseFolder() {
        guard let window else { return }
        stopRecording()
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = "选择"
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, let url = panel.url else { return }
            AppPreferences.saveFolder = url
            self.folder = url
        }
    }

    func saveTemplate(_ value: NameTemplate) {
        AppPreferences.nameTemplate = value
        template = value
    }

    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }

    func setLoginItem(_ enable: Bool) {
        do {
            if enable { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            message = error.localizedDescription
        }
        refreshLoginStatus()
    }

    func setAutoDownloadUpdates(_ enable: Bool) {
        AppPreferences.autoDownloadUpdates = enable
        autoDownloadUpdates = enable
        onAutoUpdateChange(enable)
    }
}

private enum SettingsPage { case general, tools, about }

private struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("设置页面", selection: $model.page) {
                Label("通用", systemImage: "gearshape").tag(SettingsPage.general)
                Label("工具", systemImage: "wrench.and.screwdriver").tag(SettingsPage.tools)
                Label("关于", systemImage: "info.circle").tag(SettingsPage.about)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 300)
            .padding(.vertical, 14)
            Divider()

            Group {
                switch model.page {
                case .general: general
                case .tools: tools
                case .about: about
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 560, height: 380)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(Color(nsColor: .yuCapAccent))
        .onChange(of: model.page) { _, _ in model.stopRecording() }
        .sheet(isPresented: $model.showsTemplate) {
            NameTemplateView(template: model.template, save: model.saveTemplate)
        }
        .alert("无法应用设置", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("好", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }

    private var general: some View {
        VStack(spacing: 15) {
            HStack {
                Toggle("登录时启动", isOn: Binding(
                    get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                    set: { model.setLoginItem($0) }
                ))
                .toggleStyle(.checkbox)
                Spacer()
                if model.loginStatus == .requiresApproval {
                    Button("前往系统设置") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            HStack {
                Toggle("自动下载更新", isOn: Binding(
                    get: { model.autoDownloadUpdates },
                    set: { model.setAutoDownloadUpdates($0) }
                ))
                .toggleStyle(.checkbox)
                Spacer()
                Text("每小时检查一次")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("截图快捷键")
                Spacer()
                Button(model.recording ? "按下新快捷键…" : model.shortcut.title) { model.recordShortcut() }
                    .monospaced()
                    .frame(minWidth: 100)
                Button("恢复默认") { model.applyShortcut(.standard) }
                    .disabled(model.shortcut == .standard || model.recording)
            }
            Divider().padding(.vertical, 3)
            HStack {
                Text("默认保存位置")
                Spacer()
                Text(model.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~", options: [.anchored]))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(model.folder.path)
                Button("选择…") { model.chooseFolder() }
            }
            HStack(alignment: .top) {
                Text("文件名称")
                Spacer()
                Text(model.template.baseName(for: Date()) + ".png")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .monospaced()
                Button("自定义…") {
                    model.stopRecording()
                    model.showsTemplate = true
                }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
    }

    private var tools: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(DrawingTool.allCases, id: \.self) { tool in
                    toolRow(image: tool.toolbarImage, name: tool.label, summary: tool.summary,
                            shortcut: tool.shortcut.uppercased())
                    Divider().padding(.leading, 40)
                }
                toolRow(image: ToolbarIcon.scrollCapture.image, name: "滚动截图",
                        summary: "纵向或横向滚动，将选区内的画面拼接成长图")
                Divider().padding(.leading, 40)
                toolRow(image: ToolbarIcon.airDrop.image, name: "隔空投送",
                        summary: "将截图发送给附近的 Apple 设备")

                Text("标注时按 V 或再次点击当前工具退出绘制 · ⌘Z 撤销 · ⇧⌘Z 重做")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
    }

    private func toolRow(image: NSImage, name: String, summary: String, shortcut: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 13, weight: .medium))
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            if let shortcut {
                Text(shortcut)
                    .font(.system(.callout, design: .monospaced).weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 24, minHeight: 22)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
            }
        }
        .padding(.vertical, 8)
    }

    private var about: some View {
        VStack(spacing: 8) {
            Image(nsImage: AppInfo.logo)
                .resizable()
                .interpolation(.high)
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)
            Text(AppInfo.name)
                .font(.system(size: 24, weight: .semibold))
            Text(AppInfo.versionLabel)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text("macOS 截图与标注")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 3)
            Link(destination: AppInfo.repositoryURL) {
                Label("支持与反馈", systemImage: "arrow.up.right.square")
            }
            .padding(.top, 8)
        }
    }
}

private enum NameDrag { case existing(UUID), token(NameToken) }

private final class EditableNameTemplate: ObservableObject {
    @Published var draft: NameTemplate
    var drag: NameDrag?

    init(_ draft: NameTemplate) { self.draft = draft }
}

private struct NameTemplateView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var editor: EditableNameTemplate
    private let save: (NameTemplate) -> Void

    private var draft: NameTemplate {
        get { editor.draft }
        nonmutating set { editor.draft = newValue }
    }

    init(template: NameTemplate, save: @escaping (NameTemplate) -> Void) {
        _editor = StateObject(wrappedValue: EditableNameTemplate(template))
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("自定义文件名称").font(.headline)
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach($editor.draft.parts) { $part in
                        HStack(spacing: 3) {
                            if part.token == .text {
                                TextField("文本", text: $part.text)
                                    .textFieldStyle(.plain)
                                    .frame(width: CGFloat(max(12, min(135, part.text.count * 8 + 4))))
                            } else {
                                Text(sample(part.token)).monospacedDigit()
                            }
                            if part.token != .text {
                                Button {
                                    draft.parts.removeAll { $0.id == part.id }
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 7, weight: .semibold))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("移除\(part.token.label)")
                            }
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, part.token == .text ? 2 : 6)
                        .foregroundStyle(part.token == .text ? Color.primary : Color.white)
                        .background(part.token == .text ? Color.clear : Color(nsColor: .yuCapAccent),
                                    in: RoundedRectangle(cornerRadius: 5))
                        .help(part.token.label)
                        .contextMenu {
                            Button("移除", role: .destructive) { draft.parts.removeAll { $0.id == part.id } }
                        }
                        .onDrag { provider(.existing(part.id)) }
                        .onDrop(of: [.plainText], isTargeted: nil) { _ in receive(before: part.id) }
                    }
                    if draft.parts.isEmpty { Text("添加文本或日期元素").foregroundStyle(.secondary) }
                    Spacer(minLength: 10)
                }
                .padding(9)
            }
            .frame(height: 44)
            .onDrop(of: [.plainText], isTargeted: nil) { _ in receive(before: nil) }
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))

            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("预览  \(draft.baseName(for: context.date)).png")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Divider()
            Text("点击添加，也可拖动元素或调整顺序").font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7, alignment: .leading), count: 4),
                      alignment: .leading, spacing: 7) {
                ForEach(NameToken.allCases, id: \.self) { token in
                    Button(token.label) { insert(token, before: nil) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .onDrag { provider(.token(token)) }
                }
            }

            if draft.parts.contains(where: { $0.token.isMonthName }) {
                HStack(spacing: 18) {
                    Picker("月份名称", selection: Binding(
                        get: { draft.monthLanguage ?? .english }, set: { draft.monthLanguage = $0 }
                    )) {
                        ForEach(MonthLanguage.allCases, id: \.self) { language in
                            Text(language.label).tag(language)
                        }
                    }
                    Picker("大小写", selection: Binding(
                        get: { draft.monthLetterCase ?? .natural }, set: { draft.monthLetterCase = $0 }
                    )) {
                        ForEach(MonthLetterCase.allCases, id: \.self) { casing in
                            Text(casing.label).tag(casing)
                        }
                    }
                }
            }
            Divider()
            Picker("重名时追加序号", selection: $editor.draft.duplicate) {
                ForEach(DuplicateName.allCases, id: \.self) { value in
                    Text(value.suffix(1).trimmingCharacters(in: .whitespaces)).tag(value)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Button("重置") { draft = .standard }
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                Button("保存") {
                    save(draft.parts.isEmpty ? .standard : draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 507)
        .padding(22)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sample(_ token: NameToken) -> String {
        NameTemplate(parts: [.init(token: token)], monthLanguage: draft.monthLanguage,
                     monthLetterCase: draft.monthLetterCase).baseName(for: Date())
    }

    private func provider(_ value: NameDrag) -> NSItemProvider {
        editor.drag = value
        return NSItemProvider(object: "YCapture.filename" as NSString)
    }

    private func insert(_ token: NameToken, before: UUID?) {
        let index = before.flatMap { id in draft.parts.firstIndex { $0.id == id } } ?? draft.parts.count
        draft.parts.insert(NamePart(token: token, text: token == .text ? "_" : ""), at: index)
    }

    private func receive(before target: UUID?) -> Bool {
        guard let drag = editor.drag else { return false }
        editor.drag = nil
        switch drag {
        case .token(let token): insert(token, before: target)
        case .existing(let id):
            if id != target, let source = draft.parts.firstIndex(where: { $0.id == id }) {
                let value = draft.parts.remove(at: source)
                let destination = target.flatMap { id in draft.parts.firstIndex { $0.id == id } } ?? draft.parts.count
                draft.parts.insert(value, at: destination)
            }
        }
        return true
    }
}
