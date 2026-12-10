import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    private let model: SettingsModel
    var isRecordingShortcut: Bool { model.recording }

    init(updateShortcut: @escaping (CaptureShortcut) -> Bool, onMenuBarIconChange: @escaping (Bool) -> Void,
         onAutoUpdateChange: @escaping (Bool) -> Void) {
        model = SettingsModel(updateShortcut: updateShortcut, onMenuBarIconChange: onMenuBarIconChange,
                              onAutoUpdateChange: onAutoUpdateChange)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsView.size),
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
        model.refreshScreenCaptureAccess()
        window?.makeKeyAndOrderFront(nil)
    }

    func stopKeyboardCapture() { model.stopRecording() }

    func windowDidBecomeKey(_ notification: Notification) { model.refreshScreenCaptureAccess() }

    func windowWillClose(_ notification: Notification) { stopKeyboardCapture() }
}

@MainActor
private final class SettingsModel: ObservableObject {
    @Published private(set) var shortcut = AppPreferences.shortcut
    @Published private(set) var folder = AppPreferences.saveFolder
    @Published private(set) var template = AppPreferences.nameTemplate
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var showMenuBarIcon = AppPreferences.showMenuBarIcon
    @Published private(set) var confirmSaveLocation = AppPreferences.confirmSaveLocation
    @Published private(set) var hasScreenCaptureAccess = CGPreflightScreenCaptureAccess()
    @Published private(set) var screenCaptureHint: String?
    @Published private(set) var autoDownloadUpdates = AppPreferences.autoDownloadUpdates
    @Published private(set) var recording = false
    @Published var message: String?
    @Published var page = SettingsPage.general
    @Published var showsTemplate = false
    weak var window: NSWindow?
    private let updateShortcut: (CaptureShortcut) -> Bool
    private let onMenuBarIconChange: (Bool) -> Void
    private let onAutoUpdateChange: (Bool) -> Void
    private var monitor: Any?

    init(updateShortcut: @escaping (CaptureShortcut) -> Bool, onMenuBarIconChange: @escaping (Bool) -> Void,
         onAutoUpdateChange: @escaping (Bool) -> Void) {
        self.updateShortcut = updateShortcut
        self.onMenuBarIconChange = onMenuBarIconChange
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

    func setMenuBarIcon(_ visible: Bool) {
        AppPreferences.showMenuBarIcon = visible
        showMenuBarIcon = visible
        onMenuBarIconChange(visible)
    }

    func setConfirmSaveLocation(_ enable: Bool) {
        AppPreferences.confirmSaveLocation = enable
        confirmSaveLocation = enable
    }

    func refreshScreenCaptureAccess() {
        hasScreenCaptureAccess = CGPreflightScreenCaptureAccess()
        if hasScreenCaptureAccess { screenCaptureHint = nil }
    }

    func requestScreenCaptureAccess() {
        stopRecording()
        let accessGranted = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        refreshScreenCaptureAccess()
        guard !hasScreenCaptureAccess else { return }
        if accessGranted {
            screenCaptureHint = "请重新打开 YCapture，让屏幕录制权限生效。"
        } else {
            openScreenCaptureSettings()
        }
    }

    func openScreenCaptureSettings() {
        stopRecording()
        screenCaptureHint = "请在系统设置中为 YCapture 开启屏幕录制权限，再按系统提示重新打开应用。"
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        if !NSWorkspace.shared.open(url) {
            message = "请在系统设置的「隐私与安全性」中找到「屏幕录制」或「屏幕与系统音频录制」，为 YCapture 开启权限。"
        }
    }

    func setAutoDownloadUpdates(_ enable: Bool) {
        AppPreferences.autoDownloadUpdates = enable
        autoDownloadUpdates = enable
        onAutoUpdateChange(enable)
    }
}

private enum SettingsPage: CaseIterable {
    case general, tools, about

    var title: String {
        switch self {
        case .general: "通用"
        case .tools: "工具"
        case .about: "关于"
        }
    }

    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .tools: "wrench.and.screwdriver"
        case .about: "info.circle"
        }
    }
}

private enum SettingsPalette {
    static let window = adaptive(light: 0xf2f2f5, dark: 0x1e1e21)
    static let toolbar = adaptive(light: 0xebebef, dark: 0x262629)
    static let group = adaptive(light: 0xffffff, dark: 0x28282c)
    static let divider = adaptive(light: 0xe2e2e8, dark: 0x3a3a3f)
    static let text = adaptive(light: 0x222328, dark: 0xf3f3f6)
    static let secondaryText = adaptive(light: 0x5d6069, dark: 0xaaaab4)
    static let accent = adaptive(light: 0x1666c0, dark: 0x70b2fb)
    static let selection = adaptive(light: 0xdce9f8, dark: 0x263a53)
    static let switchOn = adaptive(light: 0x126bcf, dark: 0x338be8)
    static let switchOff = adaptive(light: 0x9b9da7, dark: 0x5b5d66)
    static let authorized = adaptive(light: 0x237444, dark: 0x8bd6a6)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 0xff) / 255,
                           green: CGFloat((value >> 8) & 0xff) / 255,
                           blue: CGFloat(value & 0xff) / 255, alpha: 1)
        })
    }
}

private struct SettingsDivider: View {
    var body: some View { Divider().overlay(SettingsPalette.divider) }
}

private struct SettingsSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? SettingsPalette.switchOn : SettingsPalette.switchOff)
                .frame(width: 44, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: 25, height: 16)
                        .padding(2)
                }
                .opacity(isEnabled ? 1 : 0.45)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SettingsPalette.secondaryText)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 2)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 11)
                .background(SettingsPalette.group, in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(SettingsPalette.divider)
                        .allowsHitTesting(false)
                }
        }
    }
}

private struct SettingsRow<Controls: View>: View {
    let title: String
    var detail: String? = nil
    var isFileValue = false
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout)
                if let detail {
                    Text(detail)
                        .font(isFileValue ? .system(.caption, design: .monospaced) : .caption)
                        .foregroundStyle(SettingsPalette.secondaryText)
                        .lineLimit(isFileValue ? 1 : nil)
                        .truncationMode(.middle)
                        .help(detail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { controls }
                .fixedSize(horizontal: true, vertical: false)
                .controlSize(.small)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 36)
    }
}

private struct SettingsView: View {
    static let size = CGSize(width: 560, height: 500)
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    Button { model.page = page } label: {
                        Label(page.title, systemImage: page.icon)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(model.page == page ? SettingsPalette.accent : SettingsPalette.secondaryText)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                model.page == page ? SettingsPalette.selection : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.page == page ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(SettingsPalette.toolbar)
            SettingsDivider()

            Group {
                switch model.page {
                case .general:
                    ScrollView { general }
                case .tools:
                    ScrollView { tools }
                case .about:
                    about
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(SettingsPalette.text)
        .background(SettingsPalette.window)
        .tint(SettingsPalette.accent)
        .onChange(of: model.page) { _, _ in model.stopRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshScreenCaptureAccess()
        }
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
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup(title: "截图") {
                SettingsRow(title: "截图快捷键") {
                    Button(model.recording ? "按下新快捷键…" : model.shortcut.title) { model.recordShortcut() }
                        .monospaced()
                    Button("恢复默认") { model.applyShortcut(.standard) }
                        .buttonStyle(.borderless)
                        .disabled(model.shortcut == .standard || model.recording)
                }
                SettingsDivider()
                screenCapturePermission
            }
            SettingsGroup(title: "保存") {
                SettingsRow(title: "默认保存位置",
                            detail: model.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~", options: [.anchored]),
                            isFileValue: true) {
                    Button("选择…") { model.chooseFolder() }
                }
                SettingsDivider()
                toggleRow("每次询问保存位置", isOn: Binding(
                    get: { model.confirmSaveLocation }, set: model.setConfirmSaveLocation
                ))
                SettingsDivider()
                SettingsRow(title: "文件名称", detail: model.template.baseName(for: Date()) + ".png", isFileValue: true) {
                    Button("自定义…") {
                        model.stopRecording()
                        model.showsTemplate = true
                    }
                }
            }
            SettingsGroup(title: "应用") {
                SettingsRow(title: "登录时启动") {
                    if model.loginStatus == .requiresApproval {
                        Button("前往系统设置") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    settingsSwitch("登录时启动", isOn: Binding(
                        get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                        set: { model.setLoginItem($0) }
                    ))
                }
                SettingsDivider()
                toggleRow("显示菜单栏图标", detail: model.showMenuBarIcon ? nil : "从「应用程序」再次打开 YCapture 可进入设置。",
                          isOn: Binding(get: { model.showMenuBarIcon }, set: model.setMenuBarIcon))
                SettingsDivider()
                toggleRow("自动下载更新", detail: "每小时检查一次", isOn: Binding(
                    get: { model.autoDownloadUpdates }, set: model.setAutoDownloadUpdates
                ))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func toggleRow(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        SettingsRow(title: title, detail: detail) { settingsSwitch(title, isOn: isOn) }
    }

    private func settingsSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(SettingsSwitchStyle())
            .accessibilityLabel(Text(title))
            .labelsHidden()
    }

    private var screenCapturePermission: some View {
        let detail = model.screenCaptureHint ?? "未授权 · 区域、窗口和滚动截图需要读取屏幕画面。"
        return SettingsRow(title: "屏幕录制权限", detail: model.hasScreenCaptureAccess ? nil : detail) {
            if model.hasScreenCaptureAccess {
                Label("已授权", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(SettingsPalette.authorized)
            } else {
                Button("请求授权") { model.requestScreenCaptureAccess() }
                Button("打开系统设置…") { model.openScreenCaptureSettings() }
                    .buttonStyle(.borderless)
            }
        }
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup(title: "绘制与标注") {
                ForEach(DrawingTool.allCases, id: \.self) { tool in
                    if tool != DrawingTool.allCases.first { SettingsDivider() }
                    toolRow(image: tool.toolbarImage, name: tool.label, summary: tool.summary,
                            shortcut: tool.shortcut.uppercased())
                }
            }
            SettingsGroup(title: "截图与分享") {
                toolRow(image: ToolbarIcon.scrollCapture.image, name: "滚动截图",
                        summary: "纵向或横向滚动，将选区内的画面拼接成长图",
                        shortcut: EditorActionShortcut.scrollCapture.label)
                SettingsDivider()
                toolRow(image: ToolbarIcon.airDrop.image, name: "隔空投送",
                        summary: "将截图发送给附近的 Apple 设备",
                        shortcut: EditorActionShortcut.airDrop.label)
            }
            Text("按 V 或再次点击当前工具退出绘制 · ⌘Z 撤销 · ⇧⌘Z 重做")
                .font(.caption)
                .foregroundStyle(SettingsPalette.secondaryText)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func toolRow(image: NSImage, name: String, summary: String, shortcut: String) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)
                .foregroundStyle(SettingsPalette.secondaryText)
                .frame(width: 22)
                .accessibilityHidden(true)

            SettingsRow(title: name, detail: summary) {
                Text(shortcut)
                    .font(.system(.callout, design: .monospaced).weight(.medium))
                    .padding(.horizontal, 6)
                    .frame(minWidth: 24, minHeight: 22)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            }
        }
    }

    private var about: some View {
        VStack(spacing: 8) {
            Image(nsImage: AppInfo.logo)
                .resizable()
                .interpolation(.high)
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text(AppInfo.name)
                .font(.system(size: 22, weight: .semibold))
            Text(AppInfo.versionLabel)
                .foregroundStyle(SettingsPalette.secondaryText)
                .monospacedDigit()
            Link(destination: AppInfo.repositoryURL) {
                Label("支持与反馈", systemImage: "arrow.up.right.square")
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private enum NameDrag { case existing(UUID), token(NameToken) }

private final class EditableNameTemplate: ObservableObject {
    @Published var draft: NameTemplate
    @Published var tokenGroup = NameTokenGroup.date
    @Published var appendedPart: UUID?
    var drag: NameDrag?

    init(_ draft: NameTemplate) { self.draft = draft }
}

private enum NameTokenGroup: String, CaseIterable {
    case date = "日期"
    case time = "时间"

    var tokens: [NameToken] {
        switch self {
        case .date: [.year, .shortYear, .month, .unpaddedMonth, .monthName, .shortMonthName, .day, .unpaddedDay]
        case .time: [.hour, .unpaddedHour, .minute, .unpaddedMinute, .second, .unpaddedSecond]
        }
    }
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
        VStack(spacing: 0) {
            Text("自定义文件名称")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            SettingsDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    preview
                    template
                    palette
                    fileOptions
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }

            SettingsDivider()
            HStack(spacing: 8) {
                Button("重置") {
                    draft = .standard
                    editor.tokenGroup = .date
                }
                .buttonStyle(.borderless)
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                Button("保存") {
                    save(templateForSave)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .frame(width: 540, height: 480)
        .foregroundStyle(SettingsPalette.text)
        .background(SettingsPalette.window)
        .tint(SettingsPalette.accent)
    }

    private var templateForSave: NameTemplate { draft.parts.isEmpty ? .standard : draft }

    private var preview: some View {
        SettingsGroup(title: "文件名预览") {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let filename = templateForSave.baseName(for: context.date) + ".png"
                Text(filename)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(filename)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 9)
            }
        }
    }

    private var template: some View {
        SettingsGroup(title: "文件名模板") {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach($editor.draft.parts) { $part in
                            templatePart($part)
                                .id(part.id)
                        }
                        if draft.parts.isEmpty {
                            Text("添加文本、日期或时间")
                                .font(.caption)
                                .foregroundStyle(SettingsPalette.secondaryText)
                        }
                        Spacer(minLength: 12)
                    }
                    .padding(.vertical, 7)
                }
                .onChange(of: editor.appendedPart) { _, part in
                    if let part { proxy.scrollTo(part, anchor: .trailing) }
                }
            }
            .frame(minHeight: 40)
            .onDrop(of: [.plainText], isTargeted: nil) { _ in receive(before: nil) }
        }
    }

    private func templatePart(_ binding: Binding<NamePart>) -> some View {
        let part = binding.wrappedValue
        return HStack(spacing: 4) {
            if part.token == .text {
                TextField("文本", text: binding.text)
                    .textFieldStyle(.plain)
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: CGFloat(max(18, min(135, part.text.count * 8 + 4))))
            } else {
                Text(part.token.label)
                    .font(.caption.weight(.medium))
                    .fixedSize()
            }
            Button { draft.parts.removeAll { $0.id == part.id } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(SettingsPalette.secondaryText)
            .accessibilityLabel(part.token == .text ? "移除文本" : "移除\(part.token.label)")
        }
        .padding(.vertical, 4)
        .padding(.leading, 7)
        .padding(.trailing, 3)
        .background(Color.primary.opacity(part.token == .text ? 0.05 : 0.075),
                    in: RoundedRectangle(cornerRadius: 5))
        .help(part.token.label)
        .contextMenu {
            Button("移除", role: .destructive) { draft.parts.removeAll { $0.id == part.id } }
        }
        .onDrag { provider(.existing(part.id)) }
        .onDrop(of: [.plainText], isTargeted: nil) { _ in receive(before: part.id) }
    }

    private var palette: some View {
        SettingsGroup(title: "添加元素") {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    tokenButton(.text)
                    Spacer(minLength: 8)
                    Picker("元素类别", selection: $editor.tokenGroup) {
                        ForEach(NameTokenGroup.allCases, id: \.self) { group in
                            Text(group.rawValue).tag(group)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 128)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 4),
                          alignment: .leading, spacing: 5) {
                    ForEach(editor.tokenGroup.tokens, id: \.self) { token in tokenButton(token) }
                }
                .frame(minHeight: 45, alignment: .top)

                Text("点击或拖入模板添加，拖动模板内的元素可调整顺序。")
                    .font(.caption)
                    .foregroundStyle(SettingsPalette.secondaryText)
            }
            .controlSize(.small)
            .padding(.vertical, 8)
        }
    }

    private func tokenButton(_ token: NameToken) -> some View {
        Button(token.label) { insert(token, before: nil) }
            .buttonStyle(.bordered)
            .onDrag { provider(.token(token)) }
    }

    private var fileOptions: some View {
        SettingsGroup(title: "格式选项") {
            if draft.parts.contains(where: { $0.token.isMonthName }) {
                SettingsRow(title: "月份名称") {
                    Picker("月份名称", selection: Binding(
                        get: { draft.monthLanguage ?? .english }, set: { draft.monthLanguage = $0 }
                    )) {
                        ForEach(MonthLanguage.allCases, id: \.self) { language in
                            Text(language.label).tag(language)
                        }
                    }
                    .labelsHidden()
                    Picker("大小写", selection: Binding(
                        get: { draft.monthLetterCase ?? .natural }, set: { draft.monthLetterCase = $0 }
                    )) {
                        ForEach(MonthLetterCase.allCases, id: \.self) { casing in
                            Text(casing.label).tag(casing)
                        }
                    }
                    .labelsHidden()
                }
                SettingsDivider()
            }
            SettingsRow(title: "重名时追加序号") {
                Picker("重名时追加序号", selection: $editor.draft.duplicate) {
                    ForEach(DuplicateName.allCases, id: \.self) { value in
                        Text(value.suffix(1).trimmingCharacters(in: .whitespaces)).tag(value)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        }
    }

    private func provider(_ value: NameDrag) -> NSItemProvider {
        editor.drag = value
        return NSItemProvider(object: "YCapture.filename" as NSString)
    }

    private func insert(_ token: NameToken, before: UUID?) {
        let index = before.flatMap { id in draft.parts.firstIndex { $0.id == id } } ?? draft.parts.count
        let part = NamePart(token: token, text: token == .text ? "_" : "")
        draft.parts.insert(part, at: index)
        if before == nil { editor.appendedPart = part.id }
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
