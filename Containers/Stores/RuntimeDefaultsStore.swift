import Foundation
import Observation

@Observable
@MainActor
final class RuntimeDefaultsStore {
    private(set) var properties: RuntimeProperties?
    private(set) var errorMessage: String?

    private let client: any RuntimeClient
    private let location: URL

    init(client: any RuntimeClient = ContainerCLI(), location: URL = RuntimeConfigFile.location) {
        self.client = client
        self.location = location
    }

    func load() async {
        do {
            properties = try await client.decode(RuntimeProperties.self, from: ["system", "property", "list", "--format", "json"])
            errorMessage = nil
        } catch {
            errorMessage = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
        }
    }

    /// Writes the changes, and puts the previous file back if the runtime can’t read the new one.
    func save(_ change: (inout RuntimeConfigFile) -> Void) async -> Bool {
        let manager = FileManager.default
        do {
            let previous = manager.fileExists(atPath: location.path) ? try Data(contentsOf: location) : nil
            var file = RuntimeConfigFile(text: previous.map { String(decoding: $0, as: UTF8.self) } ?? "")
            change(&file)
            try manager.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(file.text.utf8).write(to: location)
            await load()
            guard errorMessage == nil else {
                if let previous { try previous.write(to: location) } else { try manager.removeItem(at: location) }
                return false
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
