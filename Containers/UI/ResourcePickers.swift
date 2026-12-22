import SwiftUI

/// How many processors something gets. The empty selection leaves the choice to `automatic`.
struct CPUPicker: View {
    var title: LocalizedStringKey = "CPU"
    @Binding var selection: String
    var automatic: LocalizedStringKey? = "Automatic"

    var body: some View {
        Picker(title, selection: $selection) {
            if let automatic {
                Text(automatic).tag("")
                Divider()
            }
            ForEach(ResourceChoices.processors(including: selection), id: \.self) { Text($0).tag($0) }
        }
    }
}

/// How much memory something gets, in amounts people think in rather than the runtime’s “1536mb”.
struct MemoryPicker: View {
    var title: LocalizedStringKey = "Memory"
    @Binding var selection: String
    var automatic: LocalizedStringKey? = "Automatic"

    var body: some View {
        Picker(title, selection: $selection) {
            if let automatic {
                Text(automatic).tag("")
                Divider()
            }
            ForEach(ResourceChoices.memory(including: selection), id: \.self) { Text(ResourceChoices.label($0)).tag($0) }
        }
    }
}

nonisolated enum ResourceChoices {
    static func processors(including current: String, available: Int = ProcessInfo.processInfo.processorCount) -> [String] {
        let usual = [1, 2, 3, 4, 6, 8, 10, 12, 16, 24, 32].filter { $0 <= available }.map(String.init)
        return current.isEmpty || usual.contains(current) ? usual : (usual + [current]).sorted { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    /// `current` keeps its own spelling and replaces the same amount in the list, so nothing changes until something is picked.
    static func memory(including current: String, available: Int = Int(ProcessInfo.processInfo.physicalMemory)) -> [String] {
        let usual = ["256M", "512M", "1G", "2G", "3G", "4G", "6G", "8G", "12G", "16G", "24G", "32G", "48G", "64G", "96G", "128G"]
            .filter { (MemoryText.bytes($0) ?? 0) <= available }
        guard !current.isEmpty else { return usual }
        guard let size = MemoryText.bytes(current) else { return usual + [current] }
        return (usual.filter { MemoryText.bytes($0) != size } + [current]).sorted { (MemoryText.bytes($0) ?? 0) < (MemoryText.bytes($1) ?? 0) }
    }

    static func label(_ amount: String) -> String {
        guard let bytes = MemoryText.bytes(amount) else { return amount }
        let gigabytes = Double(bytes) / 1_073_741_824
        return gigabytes >= 1
            ? String(localized: "\(gigabytes.formatted(.number.precision(.fractionLength(0...2)))) GB")
            : String(localized: "\((Double(bytes) / 1_048_576).formatted(.number.precision(.fractionLength(0)))) MB")
    }
}
