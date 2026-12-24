// A typed handle on one Accessibility element.
// Every node carries its own messaging timeout: the system default is 6 s, long enough for one hung app to freeze a read.
import ApplicationServices

struct AXNode: @unchecked Sendable {
    // AXUIElement is an immutable, thread-safe CF token; it just isn't annotated Sendable.
    let element: AXUIElement

    init(_ element: AXUIElement, timeout: Float) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, timeout)
    }

    static func application(_ pid: pid_t, timeout: Float) -> AXNode {
        AXNode(AXUIElementCreateApplication(pid), timeout: timeout)
    }

    /// Answered locally from the token, without contacting the owning app.
    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    /// Whether this stands for a whole process rather than something in its interface. Answered locally.
    var isApplication: Bool { CFEqual(element, AXUIElementCreateApplication(pid)) }

    /// Nil when the element exists but has no such value. Throws only when nobody answered or the element is gone.
    func string(_ attribute: String) throws(AXFailure) -> String? {
        guard let text = try value(attribute) as? String, !text.isEmpty else { return nil }
        return text
    }

    func nodes(_ attribute: String, timeout: Float) throws(AXFailure) -> [AXNode] {
        let elements = try value(attribute) as? [AXUIElement] ?? []
        return elements.map { AXNode($0, timeout: timeout) }
    }

    /// Several attributes in one round trip. Missing ones are simply absent.
    func values(_ attributes: [String]) throws(AXFailure) -> [String: CFTypeRef] {
        var result: CFArray?
        try check(AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &result))
        let values = result as? [CFTypeRef] ?? []
        return Dictionary(uniqueKeysWithValues: zip(attributes, values).filter { !Self.isPlaceholder($0.1) })
    }

    func press() throws(AXFailure) {
        try check(AXUIElementPerformAction(element, kAXPressAction as CFString))
    }

    static func rect(from value: CFTypeRef?) -> CGRect? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &rect) ? rect : nil
    }

    // MARK: - Errors

    private func value(_ attribute: String) throws(AXFailure) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if status == .noValue || status == .attributeUnsupported { return nil }
        try check(status)
        return value
    }

    private func check(_ status: AXError) throws(AXFailure) {
        switch status {
        case .success: return
        case .cannotComplete: throw .noAnswer
        case .apiDisabled: throw .notPermitted
        case .invalidUIElement: throw .gone
        default: throw .refused(status.rawValue)
        }
    }

    /// The multi-attribute call marks a missing value with NSNull or an AXValue that wraps an error.
    private static func isPlaceholder(_ value: CFTypeRef) -> Bool {
        if CFGetTypeID(value) == CFNullGetTypeID() { return true }
        return CFGetTypeID(value) == AXValueGetTypeID() && AXValueGetType(value as! AXValue) == .axError
    }
}

enum AXFailure: Error, Equatable {
    case noAnswer, notPermitted, gone
    case refused(Int32)
}
