// Two languages, side by side at the call site, so no string can exist in only one of them.
import Foundation

public enum Language: Sendable {
    case chinese, english
    public static let current: Language = (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? .chinese : .english
}

public func tr(_ chinese: String, _ english: String) -> String {
    Language.current == .chinese ? chinese : english
}
