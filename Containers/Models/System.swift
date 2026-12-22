import Foundation

nonisolated struct SystemStatus: Codable, Sendable, Hashable {
    let status: String
    let apiServerVersion: String?
    let apiServerCommit: String?
    let apiServerBuild: String?
    let apiServerAppName: String?
    let appRoot: String?
    let installRoot: String?
    var server: SystemServer? = nil

    var isRunning: Bool {
        status == "running"
    }

    /// Runtimes from 1.4.0 on report the daemon's version under `server`; earlier ones at the top level.
    var serverVersion: String? {
        server?.version ?? apiServerVersion
    }
}

nonisolated struct SystemServer: Codable, Sendable, Hashable {
    let version: String
}

nonisolated struct DiskUsage: Codable, Sendable, Hashable {
    let containers: DiskUsageEntry
    let images: DiskUsageEntry
    let volumes: DiskUsageEntry

    var totalBytes: Int { containers.sizeInBytes + images.sizeInBytes + volumes.sizeInBytes }
    var reclaimableBytes: Int { containers.reclaimable + images.reclaimable + volumes.reclaimable }
}

nonisolated struct DiskUsageEntry: Codable, Sendable, Hashable {
    let total: Int
    let active: Int
    let sizeInBytes: Int
    let reclaimable: Int
}
