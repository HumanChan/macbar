// Permissions, time zones and everything else.
import AppKit
import MacBarCore
import SwiftUI

struct GeneralPane: View {
    let manager: BarManager
    let recorder: ShortcutRecorder

    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var loginProblem: String?
    @State private var isAddingZone = false
    @State private var isConfirmingRestore = false

    private static let clockSettings = "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"

    var body: some View {
        Form {
            if !manager.isFullyAllowed { accessSection }
            Section {
                if manager.isFullyAllowed {
                    LabeledContent("授权") { Label("三项都已允许", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                }
                Toggle("管理图标", isOn: Binding { manager.settings.isManaging } set: { manager.setManaging($0) })
                Toggle("开机时启动", isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) })
                if let loginProblem { Text(loginProblem).foregroundStyle(.red) }
            }
            Section {
                LabeledContent {
                    Button("打开系统设置") { openClockSettings() }
                } label: {
                    Text("缩短系统时钟")
                    Text("选“指针”并关掉日期和星期，约腾出 130 pt")
                }
                LabeledContent {
                    Button("还原…") { isConfirmingRestore = true }
                } label: {
                    Text("还原状态栏")
                    Text("放回所有图标，恢复使用 MacBar 之前的顺序")
                }
            }
            Section {
                LabeledContent("打开面板的快捷键") { ShortcutField(recorder: recorder) }
                if case .taken(let key) = recorder.problem { Text("\(key.glyphs) 已被占用，请换一个。").foregroundStyle(.red) }
                if recorder.problem == .needsModifier { Text("快捷键要包含 ⌃、⌥ 或 ⌘。").foregroundStyle(.red) }
            }
            Section {
                LabeledContent("面板里的其他时区") { Button("添加…") { isAddingZone = true } }
                ForEach(manager.settings.zones, id: \.self) { zoneRow($0) }
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
        .font(.callout)
        .sheet(isPresented: $isAddingZone) { ZonePicker(chosen: manager.settings.zones) { manager.settings.zones += [$0] } }
        .confirmationDialog("还原状态栏？", isPresented: $isConfirmingRestore) {
            Button("还原") { manager.restoreEverything() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("所有图标会回到状态栏，图标管理会关闭。你设好的分组会保留。")
        }
    }

    private var accessSection: some View {
        Section("授权") {
            access("辅助功能", detail: "读取状态栏图标，并替你点开它们", isGranted: manager.hasAccessibility) { manager.grantAccessibility() }
            access("图标顺序文件", detail: "保存和恢复顺序", isGranted: manager.hasLayoutFile) { Task { await manager.pickLayoutFile() } }
            access("应用开关文件", detail: "收起和隐藏图标", isGranted: manager.hasSwitchFile) { Task { await manager.pickSwitchFile() } }
        }
    }

    private func access(_ title: String, detail: String, isGranted: Bool, grant: @escaping () -> Void) -> some View {
        LabeledContent {
            if isGranted {
                Label("已允许", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("授权…", action: grant)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }

    private func zoneRow(_ identifier: String) -> some View {
        let name = TimeZone(identifier: identifier).map(ZoneText.city) ?? identifier
        return LabeledContent(name) {
            Button { manager.settings.zones = manager.settings.zones.filter { $0 != identifier } } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .accessibilityLabel("移除\(name)")
        }
    }

    private func openClockSettings() {
        guard let url = URL(string: Self.clockSettings), NSWorkspace.shared.open(url) else {
            return Log.app.error("System Settings did not open")
        }
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        do {
            try LoginItem.setEnabled(isOn)
            loginProblem = nil
        } catch {
            loginProblem = "没能更改：\(error.localizedDescription)"
        }
        opensAtLogin = LoginItem.isEnabled
    }
}

private struct ZonePicker: View {
    let chosen: [String]
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private struct Zone: Identifiable {
        let id: String
        let city: String
    }

    private static let all: [Zone] = TimeZone.knownTimeZoneIdentifiers.compactMap { id in
        TimeZone(identifier: id).map { Zone(id: id, city: ZoneText.city(of: $0)) }
    }

    private var matches: [Zone] {
        Self.all.filter { zone in
            !chosen.contains(zone.id) && (query.isEmpty || zone.city.localizedStandardContains(query)
                || zone.id.replacing("_", with: " ").localizedStandardContains(query))
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            TextField("搜索城市，比如“伦敦”或“London”", text: $query).textFieldStyle(.roundedBorder)
            List(matches) { zone in
                Button {
                    onPick(zone.id)
                    dismiss()
                } label: {
                    LabeledContent(zone.city, value: zone.id).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 420, height: 440)
    }
}
