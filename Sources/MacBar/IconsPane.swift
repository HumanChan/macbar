// Three trays to drag icons between. Within a tray, left to right is the order in the menu bar.
import CheeksModel
import MacBarCore
import SwiftUI

struct IconsPane: View {
    let manager: BarManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !manager.isFullyAllowed {
                    notice("完成“通用”里的三项授权后，才能管理图标。", symbol: "lock")
                } else if !manager.settings.isManaging {
                    notice("图标管理已关闭，可以在“通用”里打开。", symbol: "pause.circle")
                }
                if let problem = manager.problem { notice(problem, symbol: "exclamationmark.triangle") }
                if !manager.squeezedOut.isEmpty { notice(squeezedMessage, symbol: "arrow.left.and.right") }
                TierTray(manager: manager, tier: .pinned, title: "常驻", detail: "一直显示在状态栏。顺序和这里一样。")
                TierTray(manager: manager, tier: .more, title: "更多", detail: "点北京时间，在面板里打开。")
                TierTray(manager: manager, tier: .hidden, title: "隐藏", detail: "哪里都不显示。应用照常运行。")
                Text("拖动图标可以换位置，也可以点右键移动。系统时钟和控制中心固定在最右边。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }

    /// About the width of the analog clock with nothing beside it, and some room to spare.
    private static let shortClockWidth: CGFloat = 60

    private var squeezedMessage: String {
        let clock = manager.snapshot.items.first { $0.id == "com.apple.menuextra.clock" }
        let advice = (clock?.frame.width ?? 0) > Self.shortClockWidth ? "可以缩短系统时钟，或把一些移到“更多”。" : "可以把一些移到“更多”。"
        let excess = manager.excessWidth.map { "，大约超出 \(Int($0.rounded(.up))) pt" } ?? ""
        return "状态栏放不下靠左的 \(manager.squeezedOut.count) 个常驻图标\(excess)。\(advice)"
    }

    private func notice(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .fixedSize(horizontal: false, vertical: true)
            .font(.callout)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.14), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

private struct TierTray: View {
    let manager: BarManager
    let tier: Tier
    let title: String
    let detail: String

    @State private var isTargeted = false

    var body: some View {
        let ids = manager.settings.arrangement.ids(in: tier)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: IconChip.width, maximum: IconChip.width), spacing: 2)], alignment: .leading, spacing: 2) {
                ForEach(ids, id: \.self) { IconChip(manager: manager, id: $0, tier: tier) }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: ids.isEmpty ? 32 : 60, alignment: .topLeading)
            .overlay { if ids.isEmpty { Text("把图标拖到这里").font(.caption).foregroundStyle(.tertiary) } }
            .background(.primary.opacity(isTargeted ? 0.1 : 0.045), in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
            .dropDestination(for: String.self) { dropped, _ in
                guard let id = dropped.first, manager.canMove(id, to: tier) else { return false }
                withAnimation(.snappy) { manager.move(id, to: tier) }
                return true
            } isTargeted: { isTargeted = $0 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

private struct IconChip: View {
    let manager: BarManager
    let id: String
    let tier: Tier

    @State private var isTargeted = false

    static let width: CGFloat = 60
    private static let tierNames: [(tier: Tier, name: String)] = [(.pinned, "常驻"), (.more, "更多"), (.hidden, "隐藏")]

    var body: some View {
        let info = IconInfo(id: id, in: manager.snapshot)
        VStack(spacing: 2) {
            IconArt(art: info.art, size: 24)
            Text(info.name).font(.system(size: 10)).lineLimit(1)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 2)
        .frame(width: Self.width)
        .opacity(info.isPresent ? 1 : 0.45)
        .overlay(alignment: .topTrailing) {
            if manager.stubborn.contains(id) {
                Image(systemName: "exclamationmark.circle.fill").font(.caption).foregroundStyle(.orange).padding(2)
            }
        }
        .overlay(alignment: .leading) { if isTargeted { Capsule().fill(Color.accentColor).frame(width: 2).padding(.vertical, 4) } }
        .contentShape(.rect)
        .help(help(info))
        .draggable(id)
        .dropDestination(for: String.self) { dropped, _ in
            guard let moved = dropped.first, manager.canMove(moved, to: tier) else { return false }
            withAnimation(.snappy) { manager.move(moved, to: tier, before: id) }
            return true
        } isTargeted: { isTargeted = $0 }
        .contextMenu { actions }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(info.name)
        .accessibilityHint(help(info))
        .accessibilityActions { actions }
    }

    @ViewBuilder private var actions: some View {
        Button("向左移") { withAnimation(.snappy) { manager.step(id, by: -1) } }
        Button("向右移") { withAnimation(.snappy) { manager.step(id, by: 1) } }
        ForEach(Self.tierNames.filter { $0.tier != tier && manager.canMove(id, to: $0.tier) }, id: \.tier) { other in
            Button("移到“\(other.name)”") { withAnimation(.snappy) { manager.move(id, to: other.tier) } }
        }
    }

    private func help(_ info: IconInfo) -> String {
        if manager.stubborn.contains(id) { return "\(info.name)收不起来：系统没有给它单独的开关，或它和一个常驻图标共用开关。" }
        if !info.isPresent { return "\(info.name)没有运行" }
        return manager.canMove(id, to: .more) ? info.name : "\(info.name)只能常驻"
    }
}
