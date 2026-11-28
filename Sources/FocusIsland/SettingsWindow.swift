import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let state: AppState
    private var window: NSWindow?

    init(state: AppState) {
        self.state = state
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(state: state)))
            window.title = "FocusIsland 设置"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 480, height: 640))
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    @Bindable var state: AppState
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("通用") {
                Picker("展开方式", selection: $state.expandTrigger) {
                    ForEach(ExpandTrigger.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("展开快捷键") {
                    ShortcutRecorderField(state: state)
                }
                Toggle("开机自动启动", isOn: launchAtLogin)
                if loginStatus == .requiresApproval {
                    Button("需要在“登录项”中允许 FocusIsland") { SMAppService.openSystemSettingsLoginItems() }
                        .buttonStyle(.link)
                }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section("显示") {
                Picker("显示器", selection: $state.displayID) {
                    Text("主屏幕（带菜单栏）").tag(String?.none)
                    ForEach(Displays.all) { display in
                        Text(display.name).tag(Optional(display.id))
                    }
                    if let id = state.displayID, !Displays.all.contains(where: { $0.id == id }) {
                        Text("未连接的显示器（暂用主屏幕）").tag(Optional(id))
                    }
                }
            }

            Section("识别当前活动") {
                Picker("方式", selection: $state.mode) {
                    ForEach(ActivityMonitor.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("OCR 间隔", selection: $state.ocrInterval) {
                    ForEach(AppState.ocrIntervals, id: \.self) { Text("\(Int($0)) 秒").tag($0) }
                }
                .disabled(state.mode != .ocr)
            }

            Section {
                Picker("范围", selection: scopeBinding) {
                    ForEach(ReminderScope.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if state.reminders.lists.isEmpty {
                    Text(state.reminders.access == .granted ? "没有提醒事项列表" : "未获得“提醒事项”访问权限")
                        .foregroundStyle(.secondary)
                }
                ForEach(state.reminders.lists) { list in
                    Toggle(isOn: listBinding(list.id)) {
                        Label {
                            Text(list.title)
                        } icon: {
                            Circle().fill(list.color).frame(width: 10, height: 10)
                        }
                    }
                }
            } header: {
                Text("显示的提醒事项")
            } footer: {
                Text("“今天”包含今天到期和已过期的提醒，“已计划”包含所有设了日期的提醒，和“提醒事项”App 里的同名智能列表规则一致。范围和下面的列表开关同时生效；新建的列表默认显示。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 420)
        .onAppear { loginStatus = SMAppService.mainApp.status }
    }

    private var scopeBinding: Binding<ReminderScope> {
        Binding { state.reminders.scope } set: { state.reminders.scope = $0 }
    }

    private var launchAtLogin: Binding<Bool> {
        Binding {
            loginStatus == .enabled || loginStatus == .requiresApproval
        } set: { on in
            do {
                if on {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                loginError = nil
            } catch {
                loginError = error.localizedDescription
            }
            loginStatus = SMAppService.mainApp.status
        }
    }

    private func listBinding(_ id: String) -> Binding<Bool> {
        Binding {
            !state.reminders.excludedListIDs.contains(id)
        } set: { shown in
            if shown {
                state.reminders.excludedListIDs.remove(id)
            } else {
                state.reminders.excludedListIDs.insert(id)
            }
        }
    }
}

/// Click, then press a combination containing ⌃, ⌥ or ⌘. Esc cancels.
private struct ShortcutRecorderField: View {
    let state: AppState
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            if !state.shortcutRegistered {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("该快捷键被其他应用占用")
            }
            Button(recording ? "按下新组合…" : state.shortcut.display) {
                recording ? stop() : start()
            }
            .monospaced()
            if state.shortcut != .default && !recording {
                Button("恢复默认") { state.shortcut = .default }
                    .buttonStyle(.link)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        state.pauseShortcut()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stop()
            } else if let shortcut = Shortcut(event: event) {
                recording = false
                removeMonitor()
                state.shortcut = shortcut  // didSet re-registers
            }
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        removeMonitor()
        state.registerShortcut()
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
