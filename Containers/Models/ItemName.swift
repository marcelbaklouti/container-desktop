import Foundation

/// What the runtime accepts as a name, so that a sheet can say it while someone is typing.
nonisolated enum ItemName {
    case item
    case network
    case machine

    func problem(with name: String, existing: Set<String> = []) -> String? {
        if name.isEmpty { return nil }
        if existing.contains(name) { return String(localized: "This name is taken.") }
        switch self {
        case .item:
            return name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*/) == nil
                ? String(localized: "Use letters and numbers, with . _ or - after the first.") : nil
        case .network:
            return name.wholeMatch(of: /[a-z0-9]([a-z0-9_.-]*[a-z0-9])?/) == nil
                ? String(localized: "Use lowercase letters and numbers, with . _ or - in between.") : nil
        case .machine:
            return name.wholeMatch(of: /[a-z0-9]([a-z0-9-]*[a-z0-9])?/) == nil
                ? String(localized: "Use lowercase letters and numbers, with - in between.") : nil
        }
    }

    /// Left alone, the runtime names a machine after its image with the dots of the tag in it, and then refuses that name.
    static func suggestedMachineName(forImage image: String, existing: Set<String>) -> String {
        let last = ImageName.short(image).split(separator: "@").first?.split(separator: "/").last ?? ""
        let base = last.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
        guard !base.isEmpty, existing.contains(base) else { return base }
        var number = 2
        while existing.contains("\(base)-\(number)") { number += 1 }
        return "\(base)-\(number)"
    }
}
