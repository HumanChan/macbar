// Since macOS 27.3 this permission is listed under "System & App Protection Override"; the pane still called
// "Accessibility" now holds only screen readers and the like. The trust API and the pane's URL are unchanged.
import AppKit
import ApplicationServices

public enum AccessibilityPermission {
    /// The URL tccd itself uses for kTCCServiceAccessibility.
    private static let settingsPane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"

    public static var isGranted: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own prompt.
    @MainActor public static func request() {
        // kAXTrustedCheckOptionPrompt is a mutable global, which Swift 6 refuses to read.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @MainActor public static func openSystemSettings() {
        guard let url = URL(string: settingsPane), NSWorkspace.shared.open(url) else {
            NSLog("[AccessibilityPermission] System Settings did not open")
            return
        }
    }
}
