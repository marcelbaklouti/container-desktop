import Foundation

nonisolated struct Machine: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let status: String
    let createdDate: String?
    let ipAddress: String?
    let cpus: Int
    let memory: Int
    let diskSize: Int?
    let isDefault: Bool

    var isRunning: Bool { status == "running" }

    enum CodingKeys: String, CodingKey {
        case id, status, createdDate, ipAddress, cpus, memory, diskSize
        case isDefault = "default"
    }
}

/// What only `machine inspect` knows.
nonisolated struct MachineDetails: Codable, Sendable, Hashable {
    let homeMount: String?
    let image: Image?
    let userSetup: UserSetup?

    struct Image: Codable, Sendable, Hashable { let reference: String }
    struct UserSetup: Codable, Sendable, Hashable { let username: String }

    static func homeAccessLabel(_ homeMount: String) -> String {
        switch homeMount {
        case "rw": String(localized: "Read/write")
        case "ro": String(localized: "Read-only")
        case "none": String(localized: "None")
        default: homeMount
        }
    }
}
