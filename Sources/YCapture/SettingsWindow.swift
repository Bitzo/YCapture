import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    private let model: SettingsModel
    func handleRecordedHotkey(_ action: ShortcutAction) -> Bool {
        guard let target = model.recording else { return false }
        if window?.isKeyWindow == true, let value = action.shortcut {
            model.stopRecording()
            model.applyShortcut(value, to: target)
        }
        return true
    }

    init(updateShortcut: @escaping (ShortcutAction, CaptureShortcut?) -> Bool, onMenuBarIconChange: @escaping (Bool) -> Void,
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

    func windowDidResignKey(_ notification: Notification) { stopKeyboardCapture() }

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
    @Published private(set) var recording: ShortcutAction?
    @Published private(set) var historyShortcut = AppPreferences.historyShortcut
    @Published var showsRetention = false
    @Published var message: String?
    @Published var page = SettingsPage.general
    @Published var showsTemplate = false
    weak var window: NSWindow?
    private let updateShortcut: (ShortcutAction, CaptureShortcut?) -> Bool
    private let onMenuBarIconChange: (Bool) -> Void
    private let onAutoUpdateChange: (Bool) -> Void
    private var monitor: Any?

    init(updateShortcut: @escaping (ShortcutAction, CaptureShortcut?) -> Bool, onMenuBarIconChange: @escaping (Bool) -> Void,
         onAutoUpdateChange: @escaping (Bool) -> Void) {
        self.updateShortcut = updateShortcut
        self.onMenuBarIconChange = onMenuBarIconChange
        self.onAutoUpdateChange = onAutoUpdateChange
    }

    func recordShortcut(_ action: ShortcutAction) {
        if recording != nil { stopRecording(); return }
        window?.makeFirstResponder(nil)
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.keyCode == 53 {
                self.stopRecording()
                return nil
            }
            guard let shortcut = CaptureShortcut(event: event) else { NSSound.beep(); return nil }
            self.stopRecording()
            self.applyShortcut(shortcut, to: action)
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    func clearHistoryShortcut() {
        stopRecording()
        if updateShortcut(.history, nil) { historyShortcut = nil }
    }

    func applyShortcut(_ value: CaptureShortcut, to action: ShortcutAction) {
        let other = action == .capture ? historyShortcut : shortcut
        if other?.keyCode == value.keyCode && other?.modifiers == value.modifiers {
            message = "截图和历史记录不能使用相同的快捷键"
            return
        }
        guard updateShortcut(action, value) else {
            message = "无法注册 \(value.title)。它可能已被其他应用或系统使用。"
            return
        }
        if action == .capture { shortcut = value }
        else { historyShortcut = value }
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
    case general, tools, history, about

    var title: String {
        switch self {
        case .general: "通用"
        case .tools: "工具"
        case .history: "截图历史"
        case .about: "关于"
        }
    }

    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .tools: "wrench.and.screwdriver"
        case .history: "clock.arrow.circlepath"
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

private struct HistoryNumberField: View {
    let title: String
    let unit: String
    let range: ClosedRange<Int>
    @Binding var value: Int

    // Never prune history for the intermediate "1" or "10" while typing "100".
    private final class Draft: ObservableObject {
        @Published var text: String?
    }
    @StateObject private var draft = Draft()
    @FocusState private var editing: Bool

    var body: some View {
        TextField(title, text: Binding(
            get: { draft.text ?? String(value) },
            set: { draft.text = $0 }
        ))
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .frame(width: 54)
        .focused($editing)
        .onSubmit { commit() }
        .onChange(of: editing) { _, active in
            if !active { commit() }
        }
        .onExitCommand { draft.text = nil; editing = false }
        .help("输入 \(range.lowerBound)–\(range.upperBound) \(unit)")
        Text(unit)
        Stepper(title, value: $value, in: range)
            .labelsHidden()
            .onChange(of: value) { _, _ in draft.text = nil }
    }

    private func commit() {
        guard let text = draft.text else { return }
        draft.text = nil
        guard let number = Int(text.trimmingCharacters(in: .whitespaces)), range.contains(number) else {
            NSSound.beep()
            return
        }
        if value != number { value = number }
    }
}

private struct HistoryDisplayOption: View {
    let notch: Bool
    @Binding var selection: Bool
    private var selected: Bool { selection == notch }
    private var title: String { notch ? "刘海" : "窗口" }

    var body: some View {
        Button { selection = notch } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(LinearGradient(colors: [Color.indigo, Color.cyan.opacity(0.78)],
                                             startPoint: .bottomLeading, endPoint: .topTrailing))
                    Rectangle().fill(.white.opacity(0.32)).frame(height: 5)
                    if !notch {
                        Circle().fill(.white).frame(width: 3, height: 3).offset(x: 28, y: 1)
                    }
                    VStack(spacing: 2) {
                        if !notch {
                            HStack(spacing: 1.5) {
                                ForEach([Color.red, .orange, .green], id: \.self) { color in
                                    Circle().fill(color).frame(width: 2.5, height: 2.5)
                                }
                                Spacer()
                            }.frame(width: 42)
                        }
                        ForEach(0..<(notch ? 1 : 2), id: \.self) { row in
                            HStack(spacing: 2) {
                                ForEach(0..<3, id: \.self) { column in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill([Color.teal, .orange, .indigo, .pink][row + column].gradient)
                                        .frame(width: notch ? 15 : 13, height: notch ? 11 : 7)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, notch ? 6 : 3)
                    .padding(.bottom, 4)
                    .background(notch ? Color.black : Color.white,
                                in: UnevenRoundedRectangle(topLeadingRadius: notch ? 0 : 3,
                                                           bottomLeadingRadius: 4, bottomTrailingRadius: 4,
                                                           topTrailingRadius: notch ? 0 : 3))
                    .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                    .offset(y: notch ? 0 : 8)
                }
                .frame(width: 76, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityHidden(true)
                HStack(spacing: 4) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    Text(title)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(selected ? SettingsPalette.accent : SettingsPalette.secondaryText)
            }
            .padding(6)
            .background(selected ? SettingsPalette.selection : SettingsPalette.window, in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(selected ? SettingsPalette.accent : SettingsPalette.divider, lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SettingsView: View {
    static let size = CGSize(width: 560, height: 500)
    @ObservedObject var model: SettingsModel
    @ObservedObject private var history = ScreenshotHistory.shared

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
                case .history:
                    ScrollView { historySettings }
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
        .sheet(isPresented: $model.showsRetention) {
            RetentionSettings(history: history)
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

    private var historySettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup(title: "浮动缩略图") {
                toggleRow("截图后显示缩略图", isOn: $history.previewEnabled)
                if history.previewEnabled {
                    SettingsDivider()
                    SettingsRow(title: "显示位置") {
                        Picker("显示位置", selection: $history.corner) {
                            ForEach(PreviewCorner.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.labelsHidden()
                    }
                    SettingsDivider()
                    SettingsRow(title: "持续时间") {
                        HistoryNumberField(title: "持续时间", unit: "秒", range: 1...30, value: $history.seconds)
                    }
                }
            }
            SettingsGroup(title: "截图历史") {
                SettingsRow(title: "历史记录快捷键") {
                    Button(model.recording == .history ? "按下新快捷键…" : model.historyShortcut?.title ?? "设置快捷键") {
                        model.recordShortcut(.history)
                    }.monospaced()
                    if model.historyShortcut != nil {
                        Button("清除") { model.clearHistoryShortcut() }.buttonStyle(.borderless)
                    }
                }
                SettingsDivider()
                toggleRow("缓存截图", detail: history.enabled ? "仅缓存在本机" : "已停止新增，已有截图仍按原规则清理", isOn: $history.enabled)
                if history.enabled {
                    SettingsDivider()
                    SettingsRow(title: "缓存数量", detail: "超过上限时自动删除最早的截图") {
                        HistoryNumberField(title: "缓存数量", unit: "张", range: 1...200, value: $history.limit)
                    }
                    SettingsDivider()
                    SettingsRow(title: "自动清理") {
                        Text(history.retention.enabled ? "保留 \(history.retention.amount) \(history.retention.unit.label)" : "已关闭")
                            .foregroundStyle(SettingsPalette.secondaryText)
                        Button("设置…") {
                            model.stopRecording()
                            model.showsRetention = true
                        }
                    }
                    SettingsDivider()
                    SettingsRow(title: "展示方式", detail: history.notch
                                ? "在屏幕顶部展开，无刘海时可从菜单栏打开"
                                : "从菜单栏的「历史记录」打开独立窗口") {
                        HistoryDisplayOption(notch: false, selection: $history.notch)
                        HistoryDisplayOption(notch: true, selection: $history.notch)
                    }
                    if history.notch {
                        SettingsDivider()
                        SettingsRow(title: "刘海展开方式") {
                            Picker("刘海展开方式", selection: $history.hover) {
                                Text("悬停").tag(true)
                                Text("单击").tag(false)
                            }.labelsHidden().pickerStyle(.segmented).fixedSize()
                        }
                    }
                    SettingsDivider()
                    SettingsRow(title: "已缓存 \(history.entries.count) 张", detail: history.failure) {
                        Button("查看历史记录") { history.showWindow() }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup(title: "截图") {
                SettingsRow(title: "截图快捷键") {
                    Button(model.recording == .capture ? "按下新快捷键…" : model.shortcut.title) { model.recordShortcut(.capture) }
                        .monospaced()
                    Button("恢复默认") { model.applyShortcut(.standard, to: .capture) }
                        .buttonStyle(.borderless)
                        .disabled(model.shortcut == .standard || model.recording != nil)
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

private struct RetentionSettings: View {
    private final class Draft: ObservableObject {
        @Published var enabled: Bool
        @Published var amount: String
        @Published var unit: HistoryRetention.Unit

        init(_ rule: HistoryRetention) {
            enabled = rule.enabled
            amount = String(rule.amount)
            unit = rule.unit
        }

        var rule: HistoryRetention? {
            guard let value = Int(amount.trimmingCharacters(in: .whitespaces)), value > 0 else { return nil }
            return HistoryRetention(enabled: enabled, amount: value, unit: unit)
        }
    }

    @ObservedObject var history: ScreenshotHistory
    @StateObject private var draft: Draft
    @Environment(\.dismiss) private var dismiss

    init(history: ScreenshotHistory) {
        self.history = history
        _draft = StateObject(wrappedValue: Draft(history.retention))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("自动清理").font(.headline)
            SettingsRow(title: "自动清理过期截图") {
                Toggle("自动清理", isOn: $draft.enabled).labelsHidden().toggleStyle(SettingsSwitchStyle())
            }
            SettingsDivider()
            SettingsRow(title: "保留时长") {
                TextField("时长", text: $draft.amount)
                    .multilineTextAlignment(.trailing).frame(width: 64).monospacedDigit()
                Picker("单位", selection: $draft.unit) {
                    Text("小时").tag(HistoryRetention.Unit.hours)
                    Text("天").tag(HistoryRetention.Unit.days)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }.disabled(!draft.enabled)
            if draft.enabled {
                if let rule = draft.rule {
                    let now = Date()
                    let count = history.entries.filter { rule.expired($0, at: now) }.count
                    Text("保存后将立即清理 \(count) 张到期截图")
                        .foregroundStyle(count > 0 ? Color.orange : SettingsPalette.secondaryText)
                } else {
                    Text("请输入大于 0 的整数").foregroundStyle(.orange)
                }
            }
            Text("按截图时间计算，1 天为 24 小时。暂停缓存后仍会清理到期截图，不影响另行保存的文件")
                .font(.caption).foregroundStyle(SettingsPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    var rule = draft.rule ?? history.retention
                    rule.enabled = draft.enabled
                    history.retention = rule
                    dismiss()
                }.disabled(draft.enabled && draft.rule == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 390)
    }
}
