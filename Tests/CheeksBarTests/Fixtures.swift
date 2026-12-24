// Bars built from frames measured on macOS 27.3 (a display with a notch, chevron 1031+18).
import CoreGraphics
import Foundation
@testable import CheeksBar

let ownPID: pid_t = 999
let chevron = RawNode(role: .overflow, frame: slot(1031, 18))

func slot(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: 0, width: width, height: 33) }

func app(_ name: String, _ x: CGFloat, _ width: CGFloat = 38, identifier: String? = nil, pid: pid_t = 100) -> RawNode {
    let owner = Owner(
        pid: pid, bundleID: "com.example.\(name)", executablePath: "/Applications/\(name).app/Contents/MacOS/\(name)",
        bundleURL: URL(filePath: "/Applications/\(name).app"), name: name
    )
    return RawNode(role: .appIcon(owner: owner, identifier: identifier), frame: slot(x, width))
}

func extra(_ key: String, _ x: CGFloat, _ width: CGFloat, label: String? = nil) -> RawNode {
    RawNode(role: .menuExtra(identifier: "com.apple.menuextra.\(key)", label: label, pid: 1), frame: slot(x, width))
}

func pill(_ x: CGFloat, _ width: CGFloat) -> RawNode { RawNode(role: .pill, frame: slot(x, width)) }

func bar(_ nodes: RawNode...) -> RawBar { RawBar(nodes: nodes, notchEdge: 848.5, ownPID: ownPID) }
