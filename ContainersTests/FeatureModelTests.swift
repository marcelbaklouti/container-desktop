import Foundation
import Testing
@testable import Containers

struct FileEntryTests {
    @Test func readsBusyBoxAndGNUListings() {
        let entries = FileEntry.parse(listing: """
        total 24
        -rw-r--r--    1 0        0                3 Dec 22 02:40 a b.txt
        drwxr-xr-x    2 0        0             4096 Dec 22 02:40 dir
        lrwxrwxrwx    1 0        0                1 Dec 22 02:40 l -> x y
        crw-------    1 0        0           5,   1 Jan  1  1970 console
        drwxrwxrwt.  3 1000 1000 4096 Jan  5  2026 tmp
        lrwxrwxrwx    1 0        0                1 Dec 22 02:40 bin -> usr/bin
        /bin
        """)
        #expect(entries.map(\.name) == ["bin", "dir", "tmp", "a b.txt", "console", "l"])
        #expect(entries[0].leadsToFolder)
        #expect(entries[3].size == 3)
        #expect(entries[3].kind == .file)
        #expect(entries[4].kind == .special)
        #expect(entries[5].linkTarget == "x y")
        #expect(!entries[5].leadsToFolder)
        #expect(entries[4].modified == Date(timeIntervalSince1970: 0))
    }

    @Test func sortsByWhatTheColumnSays() {
        let entries = FileEntry.parse(listing: """
        -rw-r--r-- 1 0 0 9 2026-12-22 03:00:00 +0000 b.txt
        -rwxr-xr-x 1 0 0 5 2026-12-20 03:00:00 +0000 a.txt
        drwxr-xr-x 1 0 0 4096 2026-12-21 03:00:00 +0000 z
        """)
        #expect(FileEntry.sorted(entries, by: .name, ascending: false).map(\.name) == ["z", "b.txt", "a.txt"])
        #expect(FileEntry.sorted(entries, by: .size, ascending: false).map(\.name) == ["b.txt", "a.txt", "z"])
        #expect(FileEntry.sorted(entries, by: .modified, ascending: true).map(\.name) == ["a.txt", "z", "b.txt"])
        #expect(entries.filter(\.isExecutable).map(\.name) == ["a.txt"])
    }

    @Test func aChangedFileMarksTheFoldersAroundIt() {
        #expect(FileEntry.withEnclosingFolders(["/etc/nginx/conf.d/a.conf", "/x"]) == ["/etc", "/etc/nginx", "/etc/nginx/conf.d", "/etc/nginx/conf.d/a.conf", "/x"])
    }

    @Test func readsTimesAsUTC() {
        let entries = FileEntry.parse(listing: """
        -rw-r--r-- 1 0 0 6 2026-12-22 03:55:41 +0000 busybox note.txt
        -rw-r--r-- 1 0 0 6 2026-12-22 03:55:41.123456789 +0000 gnu.txt
        """)
        #expect(entries.map(\.name) == ["busybox note.txt", "gnu.txt"])
        #expect(entries.allSatisfy { $0.modified == Date(timeIntervalSince1970: 1_797_911_741) })
    }
}

@MainActor
struct TimeZoneChoiceTests {
    @Test func replacesAnyOtherZoneAndLeavesTheRestAlone() {
        var configuration = RunConfiguration()
        configuration.environment = [KeyValue(key: "A", value: "1"), KeyValue(key: "TZ", value: "Mars/Olympus")]
        #expect(!configuration.usesMacTimeZone)
        configuration.usesMacTimeZone = true
        #expect(configuration.environment.map(\.key) == ["A", "TZ"])
        #expect(configuration.usesMacTimeZone)
        configuration.usesMacTimeZone = false
        #expect(configuration.environment.map(\.key) == ["A"])
    }
}

@MainActor
struct ImageListEntryTests {
    @Test func isInOrderWithoutImages() {
        let downloads = ["redis:8"].map { ImageDownload(reference: $0, platform: .automatic, run: CommandRun()) }
        #expect(ImageListEntry.sorted(images: [], downloads: downloads).map(\.id) == ["redis:8"])
    }

    @Test func tagsOfTheSameImageAreSeparateRows() throws {
        let digest = String(repeating: "a", count: 64)
        let images = try ["alpine:3", "alpine:latest"].map { name in
            try JSONDecoder().decode(ContainerImage.self, from: Data("""
            {"id":"\(digest)","variants":[],"configuration":{"name":"docker.io/library/\(name)","creationDate":"",\
            "descriptor":{"digest":"sha256:\(digest)","mediaType":"","size":1}}}
            """.utf8))
        }
        let update = ImageDownload(reference: "alpine:3", platform: .automatic, run: CommandRun())
        #expect(Set(images.map(\.id)).count == 2)
        #expect(ImageListEntry.sorted(images: images, downloads: [update]).map(\.id) == ["download:alpine:3", "alpine:3", "alpine:latest"])
    }
}

struct RuntimeConfigFileTests {
    @Test func changesOnlyWhatItIsAskedTo() {
        var file = RuntimeConfigFile(text: """
        # mine
        [container]
        memory = "1gb" # default
        cpus = 4

        [plugin.demo]
        cpus = 9
        """)
        file.set("memory", in: "container", to: .text("2gb"))
        file.set("cpus", in: "container", to: nil)
        file.set("domain", in: "dns", to: .text("te\"st"))
        file.set("subnet", in: "network", to: nil)
        #expect(file.text == """
        # mine
        [container]
        memory = "2gb"

        [plugin.demo]
        cpus = 9

        [dns]
        domain = "te\\"st"

        """)
    }

    @Test func startsAnEmptyFile() {
        var file = RuntimeConfigFile()
        file.set("cpus", in: "container", to: .number(2))
        file.set("rosetta", in: "build", to: .flag(false))
        #expect(file.text == "[container]\ncpus = 2\n\n[build]\nrosetta = false\n")
    }

    @MainActor @Test func putsTheOldFileBackWhenTheRuntimeRejectsTheNewOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let location = directory.appending(path: "config.toml")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("[container]\ncpus = 4\n".utf8).write(to: location)
        let store = RuntimeDefaultsStore(client: FailingClient(), location: location)
        #expect(await store.save { $0.set("memory", in: "container", to: .text("lots")) } == false)
        #expect(try String(contentsOf: location, encoding: .utf8) == "[container]\ncpus = 4\n")
        #expect(store.errorMessage == "bad value")
    }

    private struct FailingClient: RuntimeClient {
        func data(for arguments: [String], input: Data?) async throws -> Data {
            throw RuntimeError.commandFailed(arguments: arguments, exitCode: 1, message: "bad value")
        }
        func decode<Value>(_ type: Value.Type, from arguments: [String]) async throws -> Value where Value: Decodable & Sendable {
            throw RuntimeError.commandFailed(arguments: arguments, exitCode: 1, message: "bad value")
        }
        func lines(for arguments: [String]) async throws -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish() } }
    }
}

struct KubernetesClusterTests {
    @Test func decodesTheRuntimesList() throws {
        let clusters = try JSONDecoder().decode([KubernetesCluster].self, from: Data("""
        [{"id":"dev","configuration":{"name":"dev","kubernetesVersion":"v1.35.5","cni":null,"fqdn":null,"remove":false,
        "sharedImageStore":true,"nodes":[{"name":"dev","kind":"linux","roles":["control-plane"]},{"name":"dev-worker-1","kind":"linux","roles":["worker"]}],
        "creationDate":"2026-12-22T02:40:22Z","labels":{}},
        "status":{"state":"degraded","nodes":[{"name":"dev","status":"running","addresses":["192.168.64.3"]},{"name":"dev-worker-1","status":"stopped"}]}}]
        """.utf8))
        #expect(clusters.first?.configuration.nodes.count == 2)
        #expect(clusters.first?.status.nodes.first?.addresses == ["192.168.64.3"])
        #expect(clusters.first?.isRunning == false)
    }

    @Test func buildsTheCreateCommand() {
        var options = ClusterOptions(name: "dev", workers: 2, cpus: "2", memory: "4g", sharesImages: true)
        #expect(options.arguments == ["cluster", "create", "--name", "dev", "--cpus", "2", "--memory", "4g",
                                      "--workers", "count=2,cpus=2,memory=4g", "--shared-image-store"])
        #expect(options.isValid)
        options.name = "-rm"
        #expect(!options.isValid)
    }
}

struct DockerHubTests {
    @Test func decodesSearchResultsAndTags() throws {
        let repositories: [DockerHub.Repository] = try DockerHub.decode(Data("""
        {"count":1,"results":[{"repo_name":"nginx","short_description":"Official","star_count":2,"pull_count":13753555081,"repo_owner":"","is_automated":false,"is_official":true}]}
        """.utf8))
        #expect(repositories.first?.isOfficial == true)
        let tags: [DockerHub.Tag] = try DockerHub.decode(Data("""
        {"results":[{"name":"latest","full_size":10,"images":[{"architecture":"amd64"},{"architecture":"arm64"}]},{"name":"old","full_size":null,"images":[{"architecture":"amd64"}]}]}
        """.utf8))
        #expect(tags.map(\.isIntelOnly) == [false, true])
    }
}

@MainActor
struct DockerRunCommandTests {
    @Test func readsATypicalCommand() throws {
        let (configuration, _) = try #require(DockerRunCommand.parse("""
        docker run -d --name web -p 8080:80 -p 127.0.0.1:9000:90/udp \\
          -e "GREETING=hello world" -v data:/var/lib -v "$PWD/site:/srv:ro" --restart unless-stopped \\
          --memory=512m --cpus 2 --network back --health-cmd 'curl -f localhost' --add-host db:10.0.0.2 nginx:1.27 nginx -g 'daemon off;'
        """))
        #expect(configuration.name == "web")
        #expect(configuration.image == "nginx:1.27")
        #expect(configuration.memory == "512M")
        #expect(configuration.cpus == "2")
        #expect(configuration.network == "back")
        #expect(configuration.restartPolicy == .unlessStopped)
        let arguments = configuration.arguments(hostsFile: nil)
        #expect(arguments.contains("GREETING=hello world"))
        #expect(arguments.contains("127.0.0.1:9000:90/udp"))
        #expect(arguments.suffix(3) == ["nginx", "-g", "daemon off;"])
    }

    @Test func rejectsOtherText() {
        #expect(DockerRunCommand.parse("nginx:latest") == nil)
        #expect(!DockerRunCommand.looksLikeCommand("nginx:latest"))
    }
}

struct CommandRunTests {
    @Test func recognizesRepeatedProgressSteps() {
        #expect(CommandRun.step(of: "[1/2] Fetching image 6% (3 of 4 blobs)") == CommandRun.step(of: "[1/2] Fetching image [1s]"))
        #expect(CommandRun.step(of: "[1/2] Fetching image") != CommandRun.step(of: "[2/2] Unpacking image"))
        #expect(CommandRun.step(of: "#5 DONE 0.1s") == nil)
    }
}

@MainActor
struct RunFormTests {
    @Test func halfFilledRowsBlockTheRun() {
        var configuration = RunConfiguration()
        configuration.image = "nginx"
        #expect(configuration.isValid)
        configuration.ports = [TextItem()]
        #expect(configuration.isValid)
        configuration.ports[0].hostPort = "8080"
        #expect(!configuration.isValid)
        configuration.ports[0].containerPort = "80"
        #expect(configuration.isValid)
        configuration.volumes = [TextItem()]
        configuration.volumes[0].volumeTarget = "/data"
        #expect(!configuration.isValid)
        configuration.volumes[0].volumeSource = "data"
        #expect(configuration.isValid)
    }
}

struct ReadableErrorTests {
    @Test(arguments: [
        ("Error: HTTP request to https://registry-1.docker.io/v2/library/alpine/manifests/nosuchtag9 failed with response: 404 Not Found. Reason: Unknown", "“alpine” has no version “nosuchtag9” on Docker Hub."),
        ("Error: container with id postgres already exists", "There’s already a container named “postgres”. Choose another name."),
        ("Error: failed to resolve either repository hostname nohost.invalid", "nohost.invalid can’t be reached. Check the name and your internet connection."),
        ("Error: something else", "something else"),
    ])
    func saysWhatToDo(raw: String, expected: String) {
        #expect(ContainerCLI.readableError(raw) == expected)
    }

    @Test(arguments: [
        (#"RUN /bin/sh -c echo hi > /a # buildkit"#, "RUN echo hi > /a"),
        ("/bin/sh -c apk add curl", "RUN apk add curl"),
        (#"/bin/sh -c #(nop)  CMD ["nginx"]"#, #"CMD ["nginx"]"#),
        ("EXPOSE [80/tcp]", "EXPOSE [80/tcp]")
    ])
    func showsBuildStepsAsWritten(raw: String, expected: String) throws {
        let entry = try JSONDecoder().decode(ImageHistoryEntry.self, from: JSONEncoder().encode(["created_by": raw]))
        #expect(entry.instruction == expected)
    }

    @Test(arguments: [
        ("EXPOSE map[443/tcp:{} 80/tcp:{}]", [80, 443]), ("EXPOSE 1025/tcp 1110/tcp 53/udp", [1025, 1110]),
        ("/bin/sh -c #(nop)  EXPOSE 8080", [8080]), ("EXPOSE &{[{{73 0} {73 0}}] 0xc000123}", []), ("RUN echo EXPOSE 80", []),
    ])
    func findsThePortsAnImageListensOn(step: String, expected: [Int]) throws {
        let json = """
        {"configuration":{"name":"a:1","descriptor":{"digest":"sha256:1","mediaType":"x","size":1},"creationDate":"2026-01-01"},
        "variants":[{"digest":"sha256:2","platform":{"architecture":"arm64","os":"linux"},"size":1,"config":{"history":[{"created_by":"\(step)"}]}}]}
        """
        #expect(try JSONDecoder().decode(ContainerImage.self, from: Data(json.utf8)).exposedPorts == expected)
    }

    @MainActor @Test func publishesOnFreePorts() {
        var configuration = RunConfiguration()
        configuration.publish([80, 5000, 8080]) { $0 != 5000 }
        #expect(configuration.ports.map(\.text) == ["8080:80", "5001:5000", "8081:8080"])
    }

    @Test func goesToTheBestMatchFirst() {
        #expect(QuickOpenMatch.score("post", title: "postgres", detail: "") == 3)
        #expect(QuickOpenMatch.score("post", title: "meridian-postgres-1", detail: "") == 2)
        #expect(QuickOpenMatch.score("mer post", title: "meridian-postgres-1", detail: "") == 5)
        #expect(QuickOpenMatch.score("nginx", title: "web", detail: "nginx:latest") == 0)
        #expect(QuickOpenMatch.score("redis", title: "web", detail: "nginx:latest") == nil)
    }

    @Test func sortsTheLargestAndNewestFirst() {
        let items = [("b10", 1, "2026-01"), ("b9", 5, "2026-03"), ("a", 5, "2026-02")]
        func names(_ order: ListOrder) -> [String] { order.sorted(items, name: \.0, size: \.1, date: \.2).map(\.0) }
        #expect(names(.name) == ["a", "b9", "b10"])
        #expect(names(.size) == ["a", "b9", "b10"])
        #expect(names(.date) == ["b9", "a", "b10"])
    }

    @MainActor @Test func namesACopyAfterItsSource() {
        let existing: Set = ["data", "my.db"]
        #expect(VolumeStore.Source.volume("my.db").suggestedName(existing: existing) == "my.db-2")
        #expect(VolumeStore.Source.backup(URL(filePath: "/tmp/data.tar.gz")).suggestedName(existing: existing) == "data-2")
        #expect(VolumeStore.Source.backup(URL(filePath: "/tmp/old shop.tgz")).suggestedName(existing: existing) == "old-shop")
    }

    @Test func acceptsTheNamesTheRuntimeAccepts() {
        for name in ["", "web", "Good.One", "a_b-"] { #expect(ItemName.item.problem(with: name) == nil) }
        for name in ["bad name", ".x", "-a"] { #expect(ItemName.item.problem(with: name) != nil) }
        for name in ["a.b", "a_b", "x"] { #expect(ItemName.network.problem(with: name) == nil) }
        for name in ["Bad", "ab-"] { #expect(ItemName.network.problem(with: name) != nil) }
        #expect(ItemName.item.problem(with: "web", existing: ["web"]) != nil)
    }

    @Test func readsSystemLogLines() throws {
        let line = "2026-12-22 05:23:58.793218+0100 0x21e57d   Error       0x0                  82762  0    container-core-images: [com.apple.container:ImagesHelper] connection error [error=Connection invalid]"
        let time = try #require(DateText.date("2026-12-22T04:23:58Z")).formatted(date: .omitted, time: .standard)
        #expect(SystemLogLine.readable(line) == "\(time)  core-images  Error: connection error [error=Connection invalid]")
        #expect(SystemLogLine.readable("Timestamp                       Thread     Type") == nil)
        #expect(SystemLogLine.readable("something else") == "something else")
    }

    @Test func namesAMachineSoThatTheRuntimeTakesIt() {
        for (image, name) in [("alpine:3.22", "alpine-3-22"), ("docker.io/library/ubuntu", "ubuntu"), ("ghcr.io/a/My_Box:1.0@sha256:ab", "my-box-1-0")] {
            #expect(ItemName.suggestedMachineName(forImage: image, existing: []) == name)
            #expect(ItemName.machine.problem(with: name) == nil)
        }
        #expect(ItemName.suggestedMachineName(forImage: "alpine:3.22", existing: ["alpine-3-22"]) == "alpine-3-22-2")
        #expect(ItemName.machine.problem(with: "alpine-3.22") != nil)
    }

    @Test func knowsWhichVolumesACommandNeeds() {
        #expect(VolumeUse(["start", "db"]) == .ofContainer("db"))
        #expect(VolumeUse(["volume", "delete", "db-data"]) == .named(["db-data"]))
        #expect(VolumeUse(["volume", "prune"]) == .all)
        #expect(VolumeUse(["ls", "--all"]) == nil)
        #expect(VolumeUse(["volume", "create", "db-data"]) == nil)
        guard case let .named(names) = VolumeUse(["run", "--detach", "--volume", "db-data:/var/lib/postgresql", "postgres:17"]) else {
            Issue.record("A run names its volumes")
            return
        }
        #expect(names.contains("db-data"))
    }
}
