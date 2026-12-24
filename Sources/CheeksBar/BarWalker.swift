// Walks MenuBarAgent's Accessibility tree for the main display.
// The tree itself comes from MenuBarAgent; only an icon's identifier is answered by the app that owns it, so a hung app
// costs its identifier, never the read.
import AppKit
import CheeksModel
import Synchronization

struct BarWalk: Sendable {
    var snapshot: BarSnapshot
    /// Item id → the element that accepts AXPress. An icon we hid whose app has since relaunched is missing here.
    var pressable: [String: AXElementKey]
}

final class BarWalker: Sendable {
    static let shared = BarWalker()

    private static let agentBundleID = "com.apple.MenuBarAgent"
    private static let overflowPrefix = "menu-bar-overflow-indicator"
    private static let agentTimeout: Float = 1
    private static let appTimeout: Float = 0.25
    private static let hungAppPause: Duration = .seconds(5)

    private struct AppMemory {
        var identifiers: [AXElementKey: String] = [:]
        var silentUntil: [pid_t: ContinuousClock.Instant] = [:]
        var icons = IconMemory<AXElementKey>()
        var hiddenOwners: Set<String> = []
    }

    private let memory = Mutex(AppMemory())

    /// Whose icons to keep in the snapshot after macOS stops listing them.
    func setHiddenOwners(_ owners: Set<String>) { memory.withLock { $0.hiddenOwners = owners } }

    /// Throws when MenuBarAgent stops answering, rather than returning half a bar. An icon that vanishes mid-walk is skipped.
    func walk() throws(AXFailure) -> BarWalk {
        guard AccessibilityPermission.isGranted else { throw .notPermitted }
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: Self.agentBundleID).first else { throw .gone }

        let children = try mainBarChildren(agentPID: agent.processIdentifier)
        var found: [Piece] = []
        for child in children {
            if let piece = try Self.inspect(child, agentPID: agent.processIdentifier) { found.append(piece) }
        }
        let identifiers = appIdentifiers(of: found)

        var nodes: [RawNode] = []
        var keys: [AXElementKey] = []
        for (index, piece) in found.enumerated() {
            guard let role = Self.role(of: piece, identifier: identifiers[index], agentPID: agent.processIdentifier) else { continue }
            nodes.append(RawNode(role: role, frame: piece.frame))
            keys.append(AXElementKey(piece.pressable.element))
        }
        OwnerDirectory.shared.forget(everyoneExcept: Set(found.map(\.pressable.pid)))
        let isOverflowOpen = found.contains { if case .overflow(isOpen: true) = $0.kind { true } else { false } }
        let bar = RawBar(nodes: nodes, notchEdge: Self.notchEdge(), ownPID: getpid(), isOverflowOpen: isOverflowOpen)
        let gone = iconsGone(notListedIn: keys)
        let hidden = memory.withLock { $0.hiddenOwners }
        let idle = memory.withLock { $0.icons.ownersWithoutButton(gone: gone) }
        let running = OwnerDirectory.running(among: hidden.intersection(idle))
        let recollection = memory.withLock { $0.icons.recall(bar, keys: keys, gone: gone, hidden: hidden, running: running) }
        return BarWalk(snapshot: recollection.snapshot, pressable: recollection.keys)
    }

    /// Of the icons macOS no longer lists, those whose app quit or removed them. A hung app proves nothing, so it stays.
    private func iconsGone(notListedIn listed: [AXElementKey]) -> Set<AXElementKey> {
        let now = ContinuousClock.now
        let (missing, silent) = memory.withLock { ($0.icons.unlisted(in: listed), Set($0.silentUntil.filter { $0.value > now }.keys)) }
        let gone = Mutex<Set<AXElementKey>>([])
        let hung = Mutex<Set<pid_t>>([])
        DispatchQueue.concurrentPerform(iterations: missing.count) { position in
            let key = missing[position]
            let node = AXNode(key.element, timeout: Self.appTimeout)
            guard OwnerDirectory.isRunning(node.pid) else { return gone.withLock { _ = $0.insert(key) } }
            guard !silent.contains(node.pid) else { return }
            do throws(AXFailure) {
                if try node.string(kAXRoleAttribute) == nil { gone.withLock { _ = $0.insert(key) } }
            } catch .noAnswer {
                hung.withLock { _ = $0.insert(node.pid) }
            } catch .notPermitted {
                return
            } catch {
                gone.withLock { _ = $0.insert(key) }
            }
        }
        let newlyHung = hung.withLock { $0 }
        memory.withLock { memory in newlyHung.forEach { memory.silentUntil[$0] = now + Self.hungAppPause } }
        return gone.withLock { $0 }
    }

    /// Presses macOS's own overflow chevron if it isn't already as asked. Only MenuBarAgent is contacted, so it is quick.
    func setOverflowOpen(_ isOpen: Bool) throws(AXFailure) {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: Self.agentBundleID).first else { throw .gone }
        for child in try mainBarChildren(agentPID: agent.processIdentifier) {
            guard let identifier = try? child.string("AXIdentifier"), identifier.hasPrefix(Self.overflowPrefix) else { continue }
            if identifier.hasSuffix("-expanded") != isOpen { try child.press() }
            return
        }
    }

    private static func role(of piece: Piece, identifier: String?, agentPID: pid_t) -> RawNode.Role? {
        switch piece.kind {
        case .pill: return .pill
        case .overflow: return .overflow
        case .menuExtra(let identifier, let label): return .menuExtra(identifier: identifier, label: label, pid: agentPID)
        case .appIcon(let pid):
            let owner = OwnerDirectory.shared.owner(of: pid) { spokenName(of: piece.pressable) }
            return owner.map { .appIcon(owner: $0, identifier: identifier) }
        }
    }

    // MARK: - MenuBarAgent's tree

    private struct Piece: Sendable {
        enum Kind: Sendable {
            case pill, overflow(isOpen: Bool)
            case menuExtra(identifier: String, label: String?)
            case appIcon(pid: pid_t)
        }
        var kind: Kind
        var frame: CGRect
        var pressable: AXNode
    }

    private func mainBarChildren(agentPID: pid_t) throws(AXFailure) -> [AXNode] {
        let agent = AXNode.application(agentPID, timeout: Self.agentTimeout)
        let windows = try agent.nodes(kAXWindowsAttribute, timeout: Self.agentTimeout)
        // One window per display. The main display is the one at the origin.
        let main = windows.first { window in
            let frame = AXNode.rect(from: (try? window.values(["AXFrame"]))?["AXFrame"])
            return frame?.contains(CGPoint(x: 1, y: 1)) ?? false
        }
        guard let window = main ?? windows.first else { throw .gone }
        return try window.nodes(kAXChildrenAttribute, timeout: Self.agentTimeout)
    }

    private static func inspect(_ node: AXNode, agentPID: pid_t) throws(AXFailure) -> Piece? {
        let values: [String: CFTypeRef]
        do throws(AXFailure) {
            values = try node.values(["AXIdentifier", "AXFrame", "AXChildren", "AXDescription"])
        } catch {
            guard error == .noAnswer else { return nil }
            throw error
        }
        guard let frame = AXNode.rect(from: values["AXFrame"]) else { return nil }
        let identifier = values["AXIdentifier"] as? String ?? ""
        if identifier.hasPrefix("live-activity-") || identifier.hasPrefix("av-module-") {
            return Piece(kind: .pill, frame: frame, pressable: node)
        }
        // "…-expanded" while the user has opened macOS's own overflow.
        if identifier.hasPrefix(overflowPrefix) {
            return Piece(kind: .overflow(isOpen: identifier.hasSuffix("-expanded")), frame: frame, pressable: node)
        }
        if identifier.hasPrefix(SystemItems.menuExtraPrefix) {
            return Piece(kind: .menuExtra(identifier: identifier, label: values["AXDescription"] as? String), frame: frame, pressable: node)
        }
        let children = values["AXChildren"] as? [AXUIElement] ?? []
        for child in children {
            let childNode = AXNode(child, timeout: agentTimeout)
            if childNode.pid != agentPID {
                // For its first 20 ms or so in the bar, an icon is stood in for by its whole app.
                guard !childNode.isApplication else { return nil }
                return Piece(kind: .appIcon(pid: childNode.pid), frame: frame, pressable: AXNode(child, timeout: appTimeout))
            }
            // The slot's frame, whatever depth the icon was found at.
            if var inner = try inspect(childNode, agentPID: agentPID) {
                inner.frame = frame
                return inner
            }
        }
        return nil
    }

    // MARK: - Asking the apps

    /// Index in `pieces` → the identifier its app gave the button. All apps are asked at once.
    private func appIdentifiers(of pieces: [Piece]) -> [Int: String] {
        let now = ContinuousClock.now
        let (remembered, silent) = memory.withLock { memory in
            memory.silentUntil = memory.silentUntil.filter { $0.value > now }
            return (memory.identifiers, Set(memory.silentUntil.keys))
        }
        let asked: [(index: Int, node: AXNode)] = pieces.enumerated().compactMap { index, piece in
            // Asking ourselves would wait on our own main thread.
            guard case .appIcon(let pid) = piece.kind, pid != getpid() else { return nil }
            return (index, piece.pressable)
        }
        let answers = Mutex<[Int: Answer]>([:])
        DispatchQueue.concurrentPerform(iterations: asked.count) { position in
            let (index, node) = asked[position]
            let answer = silent.contains(node.pid) ? .silent : Self.askIdentifier(of: node)
            answers.withLock { $0[index] = answer }
        }

        var identifiers: [Int: String] = [:]
        var kept = remembered.filter { OwnerDirectory.isRunning($0.key.pid) }
        var hung: [pid_t: ContinuousClock.Instant] = [:]
        for (index, node) in asked {
            let key = AXElementKey(node.element)
            let answer = answers.withLock { $0[index] } ?? .silent
            // An app that stops answering keeps its last identifier, so its id (and its place in the shelf) holds.
            let identifier: String? = switch answer {
            case .identifier(let value): value
            case .silent: remembered[key]
            }
            if answer == .silent, !silent.contains(node.pid) { hung[node.pid] = now + Self.hungAppPause }
            identifiers[index] = identifier
            kept[key] = identifier
        }
        memory.withLock { memory in
            memory.identifiers = kept
            memory.silentUntil.merge(hung) { $1 }
        }
        return identifiers
    }

    private enum Answer: Equatable {
        case identifier(String?)
        case silent
    }

    private static func askIdentifier(of node: AXNode) -> Answer {
        do throws(AXFailure) {
            let identifier = try node.string(kAXIdentifierAttribute)
            // AppKit numbers unnamed nib views "_NS:12"; the number changes between builds.
            return .identifier(identifier?.hasPrefix("_NS:") == true ? nil : identifier)
        } catch {
            return error == .noAnswer ? .silent : .identifier(nil)
        }
    }

    private static func spokenName(of node: AXNode) -> String? {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].lazy
            .compactMap { try? node.string($0) }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func notchEdge() -> CGFloat {
        // The first screen is the one at the origin, so its x matches Accessibility's.
        NSScreen.screens.first?.auxiliaryTopRightArea?.minX ?? 0
    }
}

/// AXUIElement compares by CFEqual: two reads of the same icon give equal keys.
struct AXElementKey: Hashable, @unchecked Sendable {
    let element: AXUIElement
    init(_ element: AXUIElement) { self.element = element }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    static func == (a: Self, b: Self) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}
