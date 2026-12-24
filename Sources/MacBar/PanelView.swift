// The panel under the clock: the icons that aren't in the bar, and the time elsewhere.
import AppKit
import CheeksModel
import MacBarCore
import SwiftUI

struct PanelView: View {
    let manager: BarManager
    let onOpen: (BarItem) -> Void
    let onShowCalendar: () -> Void
    let onShowSettings: () -> Void

    private static let width: CGFloat = 264

    var body: some View {
        GlassEffectContainer(spacing: GlassModule.gap) {
            VStack(spacing: GlassModule.gap) {
                icons.glassModule()
                if !manager.settings.zones.isEmpty { zones.glassModule() }
                HStack(spacing: GlassModule.gap) {
                    footerButton("日历", symbol: "calendar", action: onShowCalendar)
                    footerButton("设置", symbol: "gearshape", action: onShowSettings)
                }
            }
        }
        .frame(width: Self.width)
    }

    // MARK: - Icons

    @ViewBuilder private var icons: some View {
        let items = manager.panelItems
        if !manager.isFullyAllowed {
            message("还需要授权才能收起图标", detail: "在“设置 › 通用”里完成授权。")
        } else if items.isEmpty {
            message("没有收起的图标", detail: "在设置里把图标拖到“更多”，就会出现在这里。")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 5), spacing: 2) {
                    ForEach(items) { item in IconButton(item: item) { onOpen(item) } }
                }
                if let problem = manager.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func message(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.callout.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Time elsewhere

    private var zones: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 6) {
                ForEach(manager.settings.zones.compactMap(TimeZone.init(identifier:)), id: \.identifier) { zone in
                    ZoneRow(text: ZoneText(zone, at: context.date, comparedTo: ClockItem.zone))
                }
            }
        }
    }

    private func footerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).frame(maxWidth: .infinity) }
            .buttonStyle(.glass)
            .controlSize(.regular)
    }
}

private struct ZoneRow: View {
    let text: ZoneText

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(text.city).font(.callout.weight(.semibold))
            Text(text.difference).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(text.time).font(.system(size: 14)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct IconButton: View {
    let item: BarItem
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                IconArt(art: IconInfo(item).art, size: 24)
                Text(item.name).font(.system(size: 10)).lineLimit(1)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity)
            .background(.primary.opacity(isHovered ? 0.12 : 0), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .onHover { isHovered = $0 }
        .animation(.hover, value: isHovered)
        .help(item.name)
        .accessibilityLabel(item.name)
    }
}

// MARK: - How an icon looks

struct IconInfo {
    enum Art { case image(NSImage), symbol(String) }

    let name: String
    let art: Art
    /// False while its app isn't running.
    let isPresent: Bool

    private init(name: String, art: Art, isPresent: Bool) {
        self.name = name
        self.art = art
        self.isPresent = isPresent
    }

    @MainActor init(_ item: BarItem) {
        let art: Art = switch item.kind {
        case .system(let symbol): .symbol(symbol)
        case .app: item.bundleURL.map { .image(NSWorkspace.shared.icon(forFile: $0.path)) } ?? .symbol("app.dashed")
        }
        self.init(name: item.name, art: art, isPresent: true)
    }

    @MainActor init(id: String, in snapshot: BarSnapshot) {
        if id == BarManager.clockID {
            self.init(name: "北京时间", art: .symbol("clock"), isPresent: true)
        } else if let item = snapshot.items.first(where: { BarManager.id(of: $0) == id }) {
            self.init(item)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let file = FileManager.default.displayName(atPath: url.path)
            self.init(name: file.replacing(/\.app$/, with: ""), art: .image(NSWorkspace.shared.icon(forFile: url.path)), isPresent: false)
        } else {
            self.init(name: id.split(separator: ".").last.map(String.init) ?? id, art: .symbol("app.dashed"), isPresent: false)
        }
    }
}

struct IconArt: View {
    let art: IconInfo.Art
    let size: CGFloat

    var body: some View {
        switch art {
        case .image(let image): Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        case .symbol(let name): Image(systemName: name).font(.system(size: size * 0.62)).frame(width: size, height: size)
        }
    }
}

extension Animation {
    static let hover = Animation.easeOut(duration: 0.12)
}
