import Foundation
import Testing
@testable import Containers

/// Launches a real stack against the installed runtime. Off by default because it pulls images and
/// creates containers; run it with `TEST_RUNNER_CONTAINER_LIVE_TESTS=1 xcodebuild test …`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CONTAINER_LIVE_TESTS"] == "1"))
struct LiveStackTests {
    private let client = ContainerCLI()

    @Test(.timeLimit(.minutes(5))) func launchesAStackLikeDockerDoes() async throws {
        let project = try ComposeProject.parse("""
        name: container-desktop-live
        services:
          db:
            image: postgres:17-alpine
            environment: {POSTGRES_PASSWORD: example}
            volumes: ["data:/var/lib/postgresql/data"]
            networks: [back]
            healthcheck: {test: "pg_isready -U postgres", interval: 1s, retries: 60}
          migrate:
            image: postgres:17-alpine
            entrypoint: ["/bin/sh", "-c"]
            command: ["psql -h db -U postgres -c 'create table ready(id int)'"]
            environment: {PGPASSWORD: example}
            networks: [back]
            depends_on: {db: {condition: service_healthy}}
          web:
            image: alpine:3.21
            command: sleep 600
            secrets: [token]
            restart: always
            networks:
              default:
              back: {aliases: [www]}
            depends_on: {migrate: {condition: service_completed_successfully}}
          broken:
            image: alpine:3.21
            command: sh -c "echo no config; exit 3"
          unavailable:
            image: alpine:no-such-tag
            volumes: ["untouched:/data"]
        networks:
          back:
        volumes:
          data:
          untouched:
        secrets:
          token: {environment: TOKEN}
        """, defaultName: "x", environment: ["TOKEN": "s3cret"])

        let launcher = ComposeLauncher(client: client)
        await launcher.launch(project)
        let phases = Dictionary(uniqueKeysWithValues: launcher.progress.map { ($0.id, $0.phase) })
        #expect(phases["db"] == .running)
        #expect(phases["migrate"] == .completed)
        #expect(phases["web"] == .running)
        #expect(phases["broken"] == .failed("Ended with exit code 3. no config"))
        let volumes = try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"]).map(\.id)
        #expect(volumes.contains("container-desktop-live_data"))
        #expect(!volumes.contains("container-desktop-live_untouched"))

        func execute(_ service: String, _ script: String) async throws -> String {
            let data = try await client.data(for: ["exec", "container-desktop-live-\(service)-1", "sh", "-c", script])
            return String(decoding: data, as: UTF8.self)
        }
        if phases["web"] == .running {
            #expect(try await execute("web", "cat /run/secrets/token") == "s3cret")
            #expect(try await execute("web", "nc -z -w 2 db 5432 && echo reachable") == "reachable\n")
            let hosts = HostsFiles()
            hosts.sync(try await client.decode([Container].self, from: ["ls", "--all", "--format", "json"]))
            try await Task.sleep(for: .seconds(2))
            #expect(try await execute("db", "ping -c1 -W2 www >/dev/null && echo reachable") == "reachable\n")
            #expect(try await execute("web", "ping -c1 -W2 host.docker.internal >/dev/null && echo reachable") == "reachable\n")
        }

        for service in project.services { _ = try? await client.data(for: ["delete", "--force", service.containerIdentifier(in: project)]) }
        for network in project.usedNetworks { _ = try? await client.data(for: ["network", "delete", network.name]) }
        for volume in project.usedVolumes { _ = try? await client.data(for: ["volume", "delete", volume.name]) }
    }
}
