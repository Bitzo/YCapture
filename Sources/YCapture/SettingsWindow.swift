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
         onAutoUpdateChange: @escaping (Bool) -> Void, onLanguageChange: @escaping () -> Void) {
        model = SettingsModel(updateShortcut: updateShortcut, onMenuBarIconChange: onMenuBarIconChange,
                              onAutoUpdateChange: onAutoUpdateChange, onLanguageChange: onLanguageChange)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsView.size),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = L10n.text("settings.title")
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

    func refreshLocalization() { window?.title = L10n.text("settings.title") }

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
    @Published var language = L10n.selection {
        didSet {
            guard language != oldValue else { return }
            stopRecording()
            L10n.select(language)
            onLanguageChange()
        }
    }
    @Published private(set) var confirmSaveLocation = AppPreferences.confirmSaveLocation
    @Published var windowShadow = AppPreferences.windowShadow {
        didSet { AppPreferences.windowShadow = windowShadow }
    }
    @Published private(set) var hasScreenCaptureAccess = CGPreflightScreenCaptureAccess()
    @Published private(set) var screenCaptureHintKey: String?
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
    private let onLanguageChange: () -> Void
    private var monitor: Any?

    init(updateShortcut: @escaping (ShortcutAction, CaptureShortcut?) -> Bool, onMenuBarIconChange: @escaping (Bool) -> Void,
         onAutoUpdateChange: @escaping (Bool) -> Void, onLanguageChange: @escaping () -> Void) {
        self.updateShortcut = updateShortcut
        self.onMenuBarIconChange = onMenuBarIconChange
        self.onAutoUpdateChange = onAutoUpdateChange
        self.onLanguageChange = onLanguageChange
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
            message = L10n.text("settings.shortcut.conflict")
            return
        }
        guard updateShortcut(action, value) else {
            message = L10n.text("settings.shortcut.failed", value.title)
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
        panel.prompt = L10n.text("common.choose")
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
        if hasScreenCaptureAccess { screenCaptureHintKey = nil }
    }

    func requestScreenCaptureAccess() {
        stopRecording()
        let accessGranted = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        refreshScreenCaptureAccess()
        guard !hasScreenCaptureAccess else { return }
        if accessGranted {
            screenCaptureHintKey = "settings.permission.reopen"
        } else {
            openScreenCaptureSettings()
        }
    }

    func openScreenCaptureSettings() {
        stopRecording()
        screenCaptureHintKey = "settings.permission.enable"
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        if !NSWorkspace.shared.open(url) {
            message = L10n.text("settings.permission.find")
        }
    }

    func setAutoDownloadUpdates(_ enable: Bool) {
        AppPreferences.autoDownloadUpdates = enable
        autoDownloadUpdates = enable
        onAutoUpdateChange(enable)
    }
}

private enum SettingsPage: CaseIterable {
    case general, capture, history, shortcuts, about

    var title: String {
        switch self {
        case .general: L10n.text("settings.general")
        case .capture: L10n.text("capture.title")
        case .history: L10n.text("app.history")
        case .shortcuts: L10n.text("settings.shortcuts")
        case .about: L10n.text("settings.about")
        }
    }

    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .capture: "viewfinder"
        case .history: "clock.arrow.circlepath"
        case .shortcuts: "keyboard"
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

private struct SettingsNumberField: View {
    let title: String
    let unit: String
    let range: ClosedRange<Int>
    @Binding var value: Int
    var showsStepper = true

    // Apply the final value on commit, including settings that prune history.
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
        .onChange(of: value) { _, _ in draft.text = nil }
        .onExitCommand { draft.text = nil; editing = false }
        .help(L10n.text("settings.number.help", range.lowerBound, range.upperBound, unit))
        Text(unit)
        if showsStepper {
            Stepper(title, value: $value, in: range)
                .labelsHidden()
        }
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
    private var title: String { notch ? L10n.text("history.mode.notch") : L10n.text("history.mode.window") }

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
    static let size = CGSize(width: 560, height: 590)
    @ObservedObject var model: SettingsModel
    @ObservedObject private var history = ScreenshotHistory.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    Button { model.page = page } label: {
                        VStack(spacing: 4) {
                            Image(systemName: page.icon)
                                .font(.system(size: 17))
                                .accessibilityHidden(true)
                            Text(page.title)
                                .font(.callout.weight(.medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(model.page == page ? SettingsPalette.accent : SettingsPalette.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(
                            model.page == page ? SettingsPalette.selection : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.page == page ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(SettingsPalette.toolbar)
            SettingsDivider()

            if model.page == .about {
                about
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch model.page {
                        case .general: general
                        case .capture: capture
                        case .history: historySettings
                        case .shortcuts: shortcuts
                        case .about: EmptyView()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                }
                .id(model.page)
            }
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
        .alert(L10n.text("settings.error"), isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button(L10n.text("common.ok"), role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }

    @ViewBuilder private var general: some View {
        SettingsGroup(title: L10n.text("settings.app")) {
            SettingsRow(title: L10n.text("settings.language")) {
                Picker(L10n.text("settings.language"), selection: $model.language) {
                    Text(L10n.text("settings.language.system")).tag(nil as String?)
                    ForEach(L10n.availableLanguages, id: \.code) { language in
                        Text(language.name).tag(language.code as String?)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            SettingsDivider()
            SettingsRow(title: L10n.text("settings.login")) {
                if model.loginStatus == .requiresApproval {
                    Button(L10n.text("settings.login.open")) { SMAppService.openSystemSettingsLoginItems() }
                }
                settingsSwitch(L10n.text("settings.login"), isOn: Binding(
                    get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                    set: { model.setLoginItem($0) }
                ))
            }
            SettingsDivider()
            toggleRow(L10n.text("settings.menuBarIcon"),
                      detail: model.showMenuBarIcon ? nil : L10n.text("settings.menuBarIcon.help"),
                      isOn: Binding(get: { model.showMenuBarIcon }, set: model.setMenuBarIcon))
        }
        SettingsGroup(title: L10n.text("settings.permissions")) {
            screenCapturePermission
        }
        SettingsGroup(title: L10n.text("update.title")) {
            toggleRow(L10n.text("settings.updates.auto"), detail: L10n.text("settings.updates.auto.help"), isOn: Binding(
                get: { model.autoDownloadUpdates }, set: model.setAutoDownloadUpdates
            ))
        }
    }

    @ViewBuilder private var capture: some View {
        SettingsGroup(title: L10n.text("common.save")) {
            SettingsRow(title: L10n.text("settings.save.location"),
                        detail: model.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~", options: [.anchored]),
                        isFileValue: true) {
                Button(L10n.text("common.choose.ellipsis")) { model.chooseFolder() }
            }
            SettingsDivider()
            toggleRow(L10n.text("settings.save.confirm"), isOn: Binding(
                get: { model.confirmSaveLocation }, set: model.setConfirmSaveLocation
            ))
            SettingsDivider()
            SettingsRow(title: L10n.text("settings.filename"), detail: model.template.baseName(for: Date()) + ".png", isFileValue: true) {
                Button(L10n.text("common.customize.ellipsis")) {
                    model.stopRecording()
                    model.showsTemplate = true
                }
            }
        }
        windowShadowSettings
    }

    @ViewBuilder private var historySettings: some View {
        SettingsGroup(title: L10n.text("settings.preview")) {
            toggleRow(L10n.text("settings.preview.enabled"), isOn: $history.previewEnabled)
            if history.previewEnabled {
                SettingsDivider()
                SettingsRow(title: L10n.text("settings.preview.position")) {
                    Picker(L10n.text("settings.preview.position"), selection: $history.corner) {
                        ForEach(PreviewCorner.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.labelsHidden()
                }
                SettingsDivider()
                SettingsRow(title: L10n.text("settings.preview.duration")) {
                    SettingsNumberField(title: L10n.text("settings.preview.duration"), unit: L10n.text("unit.seconds"), range: 1...30, value: $history.seconds)
                }
            }
        }
        SettingsGroup(title: L10n.text("settings.history.access")) {
            SettingsRow(title: L10n.text("history.mode"), detail: history.notch
                        ? L10n.text("history.mode.notch.help")
                        : L10n.text("history.mode.window.help")) {
                HistoryDisplayOption(notch: false, selection: $history.notch)
                HistoryDisplayOption(notch: true, selection: $history.notch)
            }
            if history.notch {
                SettingsDivider()
                SettingsRow(title: L10n.text("history.notch.trigger")) {
                    Picker(L10n.text("history.notch.trigger"), selection: $history.hover) {
                        Text(L10n.text("history.notch.hover")).tag(true)
                        Text(L10n.text("history.notch.click")).tag(false)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                }
            }
        }
        SettingsGroup(title: L10n.text("settings.history.cache")) {
            toggleRow(L10n.text("settings.history.enabled"), detail: history.enabled ? L10n.text("settings.history.localOnly") : L10n.text("settings.history.paused.help"), isOn: $history.enabled)
            if history.enabled {
                SettingsDivider()
                SettingsRow(title: L10n.text("settings.history.limit"), detail: L10n.text("settings.history.limit.help")) {
                    SettingsNumberField(title: L10n.text("settings.history.limit"), unit: L10n.text("unit.screenshots"), range: 1...200, value: $history.limit)
                }
                SettingsDivider()
                SettingsRow(title: L10n.text("history.retention")) {
                    Text(history.retention.enabled ? L10n.text("history.retention.summary", history.retention.amount, history.retention.unit.shortLabel) : L10n.text("common.off"))
                        .foregroundStyle(SettingsPalette.secondaryText)
                    Button(L10n.text("common.settings.ellipsis")) {
                        model.stopRecording()
                        model.showsRetention = true
                    }
                }
            }
            SettingsDivider()
            SettingsRow(title: L10n.text("history.cachedCount", history.entries.count), detail: history.failure) {
                Button(L10n.text("history.open")) { history.showWindow() }
            }
        }
    }

    private var windowShadowSettings: some View {
        SettingsGroup(title: L10n.text("settings.windowCapture")) {
            toggleRow(L10n.text("settings.shadow.enabled"), detail: L10n.text("settings.shadow.enabled.help"), isOn: $model.windowShadow.enabled)
            if model.windowShadow.enabled {
                SettingsDivider()
                shadowRow(L10n.text("settings.shadow.opacity"), unit: "%", range: WindowShadowSettings.opacityRange, value: $model.windowShadow.opacity)
                SettingsDivider()
                shadowRow(L10n.text("settings.shadow.blur"), unit: L10n.text("unit.points"), range: WindowShadowSettings.blurRange, value: $model.windowShadow.blur)
                SettingsDivider()
                shadowRow(L10n.text("settings.shadow.offset"), unit: L10n.text("unit.points"), range: WindowShadowSettings.offsetRange, value: $model.windowShadow.offset)
                SettingsDivider()
                SettingsRow(title: L10n.text("settings.shadow.preview")) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(SettingsPalette.group)
                        .overlay(alignment: .top) {
                            Capsule().fill(SettingsPalette.divider)
                                .frame(width: 26, height: 3)
                                .padding(.top, 6)
                        }
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(SettingsPalette.divider) }
                        .frame(width: 92, height: 46)
                        .shadow(color: .black.opacity(Double(model.windowShadow.opacity) / 100),
                                radius: CGFloat(model.windowShadow.blur) / 2, y: CGFloat(model.windowShadow.offset) / 2)
                        .frame(width: 218, height: 96)
                        .background(SettingsPalette.window, in: RoundedRectangle(cornerRadius: 7))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .accessibilityHidden(true)
                    Button(L10n.text("common.restoreDefaults")) { model.windowShadow = .init() }
                        .buttonStyle(.borderless)
                        .disabled(model.windowShadow == .init())
                }
            }
        }
    }

    private func shadowRow(_ title: String, unit: String, range: ClosedRange<Int>, value: Binding<Int>) -> some View {
        SettingsRow(title: title) {
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: Double(range.lowerBound)...Double(range.upperBound)) { Text(title) }
                .labelsHidden()
                .frame(width: 136)
            SettingsNumberField(title: title, unit: unit, range: range, value: value, showsStepper: false)
        }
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
        let detail = L10n.text(model.screenCaptureHintKey ?? "settings.permission.missing")
        return SettingsRow(title: L10n.text("settings.permission"), detail: model.hasScreenCaptureAccess ? nil : detail) {
            if model.hasScreenCaptureAccess {
                Label(L10n.text("settings.permission.granted"), systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(SettingsPalette.authorized)
            } else {
                Button(L10n.text("settings.permission.request")) { model.requestScreenCaptureAccess() }
                Button(L10n.text("settings.system.open")) { model.openScreenCaptureSettings() }
                    .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        SettingsGroup(title: L10n.text("settings.shortcuts.global")) {
            SettingsRow(title: L10n.text("settings.shortcut.capture")) {
                Button(model.recording == .capture ? L10n.text("settings.shortcut.record") : model.shortcut.title) { model.recordShortcut(.capture) }
                    .monospaced()
                Button(L10n.text("common.restoreDefaults")) { model.applyShortcut(.standard, to: .capture) }
                    .buttonStyle(.borderless)
                    .disabled(model.shortcut == .standard || model.recording != nil)
            }
            SettingsDivider()
            SettingsRow(title: L10n.text("settings.shortcut.history")) {
                Button(model.recording == .history ? L10n.text("settings.shortcut.record") : model.historyShortcut?.title ?? L10n.text("settings.shortcut.set")) {
                    model.recordShortcut(.history)
                }.monospaced()
                if model.historyShortcut != nil {
                    Button(L10n.text("settings.shortcut.clear")) { model.clearHistoryShortcut() }.buttonStyle(.borderless)
                }
            }
        }
        SettingsGroup(title: L10n.text("settings.tools.sharing")) {
            toolRow(image: ToolbarIcon.complete.image, name: L10n.text("editor.done"),
                    summary: L10n.text("settings.tools.done.help"), shortcut: "↩")
            SettingsDivider()
            toolRow(image: ToolbarIcon.scrollCapture.image, name: L10n.text("scroll.title"),
                    summary: L10n.text("settings.tools.scroll.help"),
                    shortcut: EditorActionShortcut.scrollCapture.label)
            SettingsDivider()
            toolRow(image: ToolbarIcon.airDrop.image, name: L10n.text("editor.airDrop"),
                    summary: L10n.text("settings.tools.airDrop.help"),
                    shortcut: EditorActionShortcut.airDrop.label)
        }
        SettingsGroup(title: L10n.text("settings.tools.annotation")) {
            ForEach(DrawingTool.allCases, id: \.self) { tool in
                if tool != DrawingTool.allCases.first { SettingsDivider() }
                toolRow(image: tool.toolbarImage, name: tool.label, summary: tool.summary,
                        shortcut: tool.shortcut.uppercased())
            }
        }
        Text(L10n.text("settings.tools.shortcuts.help"))
            .font(.caption)
            .foregroundStyle(SettingsPalette.secondaryText)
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
            Link(destination: AppInfo.websiteURL) {
                Label(L10n.text("app.website"), systemImage: "globe")
            }
            .padding(.top, 8)
            Link(destination: AppInfo.repositoryURL) {
                Label(L10n.text("app.support"), systemImage: "arrow.up.right.square")
            }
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

private extension HistoryRetention.Unit {
    var label: String { self == .hours ? L10n.text("unit.hours") : L10n.text("unit.days") }
    var shortLabel: String { self == .hours ? L10n.text("unit.hour.short") : L10n.text("unit.day.short") }
}

private enum NameTokenGroup: CaseIterable {
    case date, time

    var label: String {
        switch self {
        case .date: L10n.text("filename.group.date")
        case .time: L10n.text("filename.group.time")
        }
    }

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
            Text(L10n.text("filename.customize"))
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
                Button(L10n.text("common.reset")) {
                    draft = .standard
                    editor.tokenGroup = .date
                }
                .buttonStyle(.borderless)
                Spacer()
                Button(L10n.text("common.cancel"), role: .cancel) { dismiss() }
                Button(L10n.text("common.save")) {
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
        SettingsGroup(title: L10n.text("filename.preview")) {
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
        SettingsGroup(title: L10n.text("filename.template")) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach($editor.draft.parts) { $part in
                            templatePart($part)
                                .id(part.id)
                        }
                        if draft.parts.isEmpty {
                            Text(L10n.text("filename.template.empty"))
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
                TextField(L10n.text("common.text"), text: binding.text)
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
            .accessibilityLabel(part.token == .text ? L10n.text("filename.removeText") : L10n.text("filename.removeToken", part.token.label))
        }
        .padding(.vertical, 4)
        .padding(.leading, 7)
        .padding(.trailing, 3)
        .background(Color.primary.opacity(part.token == .text ? 0.05 : 0.075),
                    in: RoundedRectangle(cornerRadius: 5))
        .help(part.token.label)
        .contextMenu {
            Button(L10n.text("common.remove"), role: .destructive) { draft.parts.removeAll { $0.id == part.id } }
        }
        .onDrag { provider(.existing(part.id)) }
        .onDrop(of: [.plainText], isTargeted: nil) { _ in receive(before: part.id) }
    }

    private var palette: some View {
        SettingsGroup(title: L10n.text("filename.add")) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    tokenButton(.text)
                    Spacer(minLength: 8)
                    Picker(L10n.text("filename.category"), selection: $editor.tokenGroup) {
                        ForEach(NameTokenGroup.allCases, id: \.self) { group in
                            Text(group.label).tag(group)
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

                Text(L10n.text("filename.drag.help"))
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
        SettingsGroup(title: L10n.text("filename.format")) {
            if draft.parts.contains(where: { $0.token.isMonthName }) {
                SettingsRow(title: L10n.text("filename.month")) {
                    Picker(L10n.text("filename.month"), selection: Binding(
                        get: { draft.monthLanguage ?? .english }, set: { draft.monthLanguage = $0 }
                    )) {
                        ForEach(MonthLanguage.allCases, id: \.self) { language in
                            Text(language.label).tag(language)
                        }
                    }
                    .labelsHidden()
                    Picker(L10n.text("filename.case"), selection: Binding(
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
            SettingsRow(title: L10n.text("filename.duplicate")) {
                Picker(L10n.text("filename.duplicate"), selection: $editor.draft.duplicate) {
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
            Text(L10n.text("history.retention")).font(.headline)
            SettingsRow(title: L10n.text("history.retention.enabled")) {
                Toggle(L10n.text("history.retention"), isOn: $draft.enabled).labelsHidden().toggleStyle(SettingsSwitchStyle())
            }
            SettingsDivider()
            SettingsRow(title: L10n.text("history.retention.duration")) {
                TextField(L10n.text("history.retention.amount"), text: $draft.amount)
                    .multilineTextAlignment(.trailing).frame(width: 64).monospacedDigit()
                Picker(L10n.text("history.retention.unit"), selection: $draft.unit) {
                    Text(HistoryRetention.Unit.hours.label).tag(HistoryRetention.Unit.hours)
                    Text(HistoryRetention.Unit.days.label).tag(HistoryRetention.Unit.days)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }.disabled(!draft.enabled)
            if draft.enabled {
                if let rule = draft.rule {
                    let now = Date()
                    let count = history.entries.filter { rule.expired($0, at: now) }.count
                    Text(L10n.text("history.retention.cleanup", count))
                        .foregroundStyle(count > 0 ? Color.orange : SettingsPalette.secondaryText)
                } else {
                    Text(L10n.text("history.retention.invalid")).foregroundStyle(.orange)
                }
            }
            Text(L10n.text("history.retention.help"))
                .font(.caption).foregroundStyle(SettingsPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L10n.text("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L10n.text("common.save")) {
                    var rule = draft.rule ?? history.retention
                    rule.enabled = draft.enabled
                    history.retention = rule
                    dismiss()
                }.disabled(draft.enabled && draft.rule == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 390)
    }
}
