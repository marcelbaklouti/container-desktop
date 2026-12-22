import Foundation

/// A share of the CPU, where 100 is one whole core, as this Mac writes percentages.
nonisolated enum CPUText {
    static func whole(_ percent: Double) -> String { (percent / 100).formatted(.percent.precision(.fractionLength(0))) }
}

nonisolated struct ContainerStatsSample: Codable, Sendable, Hashable {
    let id: String
    let cpuUsageUsec: Int?
    let memoryUsageBytes: Int?
    let memoryLimitBytes: Int?
    let blockReadBytes: Int?
    let blockWriteBytes: Int?
    let networkRxBytes: Int?
    let networkTxBytes: Int?
    let numProcesses: Int?
}
