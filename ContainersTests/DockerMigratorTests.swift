import Foundation
import Testing
@testable import Containers

/// Runs a migration against stand-ins for both tools and looks at what they were asked to do, in order.
@MainActor
struct DockerMigratorTests {
    private final class Journal: RuntimeClient, @unchecked Sendable {
        private let lock = NSLock()
        private var commands: [String] = []
        let file: URL
        let volumes: [String]
        let failing: String?

        init(file: URL, volumes: [String], failing: String?) {
            self.file = file
            self.volumes = volumes
            self.failing = failing
        }

        func data(for arguments: [String], input: Data?) async throws -> Data {
            let command = arguments.joined(separator: " ")
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("here \(command)\n".utf8))
            try handle.close()
            if let failing, command.hasPrefix(failing) {
                throw RuntimeError.commandFailed(arguments: arguments, exitCode: 1, message: "port in use")
            }
            return Data()
        }

        func decode<Value>(_ type: Value.Type, from arguments: [String]) async throws -> Value where Value: Decodable & Sendable {
            let json = arguments.first == "volume"
                ? "[" + volumes.map { #"{"id":"\#($0)","configuration":{"name":"\#($0)","driver":"local","format":"ext4","source":"/x","creationDate":"2026-12-22T00:00:00Z","labels":{},"options":{}}}"# }.joined(separator: ",") + "]"
                : "[]"
            return try JSONDecoder().decode(Value.self, from: Data(json.utf8))
        }

        func lines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish() } }
    }

    private let directory: URL
    private let journal: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        journal = directory.appending(path: "journal")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: journal)
        let script = directory.appending(path: "docker")
        try Data("#!/bin/sh\necho \"docker $*\" >> '\(journal.path)'\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    private func container(_ name: String, volume: String = "db-data", dependsOn: String? = nil) throws -> DockerContainer {
        let depends = dependsOn.map { #","com.docker.compose.depends_on":"\#($0):service_started:false""# } ?? ""
        return try JSONDecoder().decode(DockerContainer.self, from: Data("""
        {"Id":"id-\(name)","Name":"/\(name)","State":{"Status":"running","Running":true},
        "Config":{"Image":"postgres:17","Labels":{"com.docker.compose.project":"shop","com.docker.compose.service":"\(name)"\(depends)}},
        "HostConfig":{},"Mounts":[{"Type":"volume","Name":"\(volume)","Destination":"/data","RW":true}]}
        """.utf8))
    }

    private func migrate(_ containers: [DockerContainer], volumes: [String] = [], failing: String? = nil) async throws -> (DockerMigrator, [String]) {
        let client = Journal(file: journal, volumes: volumes, failing: failing)
        let migrator = DockerMigrator(client: client, docker: DockerCLI(searchDirectories: [directory.path]))
        await migrator.migrate(containers)
        return (migrator, try String(contentsOf: journal, encoding: .utf8).split(separator: "\n").map(String.init))
    }

    private func position(_ prefix: String, in log: [String]) throws -> Int {
        try #require(log.firstIndex { $0.hasPrefix(prefix) }, "\(prefix) is missing in \(log)")
    }

    @Test("The original stops before its data is copied")
    func stopsBeforeCopying() async throws {
        let (migrator, log) = try await migrate([container("db")])
        #expect(migrator.doneCount == 1)
        #expect(try position("docker stop id-db", in: log) < position("docker run --rm -v db-data", in: log))
        #expect(try position("docker run --rm -v db-data", in: log) < position("here start db", in: log))
    }

    @Test("A failed start leaves nothing behind and brings the original back")
    func rollsBack() async throws {
        let (migrator, log) = try await migrate([container("db")], failing: "start")
        #expect(migrator.failedCount == 1)
        #expect(log.contains("here delete --force db"))
        #expect(log.contains("here volume delete db-data"))
        #expect(log.last == "docker start id-db")
    }

    @Test("Data that is already here is never overwritten or deleted")
    func keepsExistingVolumes() async throws {
        let (migrator, log) = try await migrate([container("db")], volumes: ["db-data"])
        #expect(migrator.failedCount == 1)
        #expect(!log.contains { $0.hasPrefix("docker stop") || $0.hasPrefix("here volume") || $0.hasPrefix("here delete") })
    }

    @Test("A volume that can’t be created isn’t deleted either, because someone else may have made it")
    func leavesForeignVolumesAlone() async throws {
        let (_, log) = try await migrate([container("db")], failing: "volume create")
        #expect(!log.contains { $0.hasPrefix("here volume delete") || $0.hasPrefix("here delete") })
        #expect(log.last == "docker start id-db")
    }

    @Test("Dependencies move first, and a shared volume is copied once")
    func ordersAndShares() async throws {
        let (migrator, log) = try await migrate([container("api", dependsOn: "db"), container("db")])
        #expect(migrator.items.map(\.name) == ["db", "api"])
        #expect(log.count { $0.hasPrefix("docker run --rm -v db-data") } == 1)
    }

    @Test("Docker's own size texts are understood, and anything else is left alone")
    func readsDockerSizes() {
        #expect(DockerSize.bytes("1.24GB") == 1_240_000_000)
        #expect(DockerSize.bytes("88.5kB") == 88_500)
        #expect(DockerSize.bytes("0B") == 0)
        #expect(DockerSize.bytes("N/A") == nil)
        #expect(DockerSize.localized("N/A") == "N/A")
    }
}
