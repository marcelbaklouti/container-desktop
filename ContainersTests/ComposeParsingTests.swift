import Testing
import Foundation
@testable import Containers

struct ComposeParsingTests {
    static let sample = """
    name: multi-container-example
    services:
      postgres:
        image: pgvector/pgvector:pg16
        container_name: postgres
        environment:
          POSTGRES_PASSWORD: secret
          PGDATA: /var/lib/postgresql/data/pgdata
        ports:
          - "5432:5432"
        volumes:
          - pgdata:/var/lib/postgresql/data
      valkey:
        image: valkey/valkey:8-alpine
        ports:
          - "6379:6379"
      minio:
        image: minio/minio:latest
        command: server /data --console-address ":9001"
        environment:
          - MINIO_ROOT_USER=minioadmin
          - MINIO_ROOT_PASSWORD=minioadmin
        ports:
          - "9000:9000"
          - "9001:9001"
        depends_on:
          - postgres
      mailpit:
        image: axllent/mailpit:latest
        labels:
          - traefik.enable=true
        ports:
          - target: 8025
            published: 8025
    volumes:
      pgdata:
    """

    @Test func parsesProjectNameAndServices() throws {
        let project = try ComposeProject.parse(Self.sample, defaultName: "fallback")
        #expect(project.name == "multi-container-example")
        #expect(project.services.count == 4)
        #expect(project.usedVolumes.map(\.name) == ["multi-container-example_pgdata"])
    }

    @Test func parsesServiceFields() throws {
        let project = try ComposeProject.parse(Self.sample, defaultName: "x")
        let postgres = try #require(project.services.first { $0.name == "postgres" })
        #expect(postgres.image == "pgvector/pgvector:pg16")
        #expect(postgres.containerName == "postgres")
        #expect(postgres.ports == ["5432:5432"])
        #expect(postgres.mounts == [ComposeMount(source: .volume("pgdata"), target: "/var/lib/postgresql/data")])
        #expect(postgres.environment.sorted() == ["PGDATA=/var/lib/postgresql/data/pgdata", "POSTGRES_PASSWORD=secret"])
    }

    @Test func parsesCommandRespectingQuotes() throws {
        let project = try ComposeProject.parse(Self.sample, defaultName: "x")
        let minio = try #require(project.services.first { $0.name == "minio" })
        #expect(minio.command == ["server", "/data", "--console-address", ":9001"])
        #expect(minio.environment.contains("MINIO_ROOT_USER=minioadmin"))
        #expect(minio.ports == ["9000:9000", "9001:9001"])
        #expect(minio.dependsOn == [ComposeDependency(service: "postgres")])
    }

    @Test func parsesLongSyntaxPortsAndLabels() throws {
        let project = try ComposeProject.parse(Self.sample, defaultName: "x")
        let mailpit = try #require(project.services.first { $0.name == "mailpit" })
        #expect(mailpit.ports == ["8025:8025"])
        #expect(mailpit.labels["traefik.enable"] == "true")
    }

    @Test func normalizesPortsForContainerRun() throws {
        let source = """
        name: ports-demo
        services:
          web:
            image: nginx:latest
            ports:
              - "3000"
              - "5000/udp"
              - "8080:80"
          api:
            image: example/api:latest
            ports:
              - target: 9090
        """
        let project = try ComposeProject.parse(source, defaultName: "x")
        let web = try #require(project.services.first { $0.name == "web" })
        #expect(web.ports == ["3000:3000", "5000:5000/udp", "8080:80"])
        let api = try #require(project.services.first { $0.name == "api" })
        #expect(api.ports == [])
    }

    @Test func interpolatesEnvironmentVariables() throws {
        let source = """
        name: interp
        services:
          db:
            image: postgres:${PG_TAG:-16}
            environment:
              POSTGRES_USER: ${POSTGRES_USER:-container-desktop-test}
            ports:
              - '${POSTGRES_PORT:-5432}:5432'
              - '${EXTRA_PORT-7000}:7000'
        """
        let defaults = try ComposeProject.parse(source, defaultName: "x")
        let db = try #require(defaults.services.first { $0.name == "db" })
        #expect(db.image == "postgres:16")
        #expect(db.ports == ["5432:5432", "7000:7000"])
        #expect(db.environment == ["POSTGRES_USER=container-desktop-test"])

        let overridden = try ComposeProject.parse(
            source, defaultName: "x",
            environment: ["POSTGRES_PORT": "6000", "PG_TAG": "17"])
        let db2 = try #require(overridden.services.first { $0.name == "db" })
        #expect(db2.image == "postgres:17")
        #expect(db2.ports == ["6000:5432", "7000:7000"])
    }

    @Test func interpolationHandlesEscapesAndAlternates() throws {
        let env = ["SET": "yes", "EMPTY": ""]
        #expect(try ComposeInterpolation.expand("$$HOME", environment: env) == "$HOME")
        #expect(try ComposeInterpolation.expand("${SET:+on}", environment: env) == "on")
        #expect(try ComposeInterpolation.expand("${EMPTY:+on}", environment: env) == "")
        #expect(try ComposeInterpolation.expand("${EMPTY:-fallback}", environment: env) == "fallback")
        #expect(try ComposeInterpolation.expand("${EMPTY-keep}", environment: env) == "")
        #expect(try ComposeInterpolation.expand("${MISSING:-${SET}}", environment: env) == "yes")
    }

    @Test func runOrderRespectsDependsOn() throws {
        let project = try ComposeProject.parse(Self.sample, defaultName: "x")
        let order = project.runOrder().map(\.name)
        let postgresIndex = try #require(order.firstIndex(of: "postgres"))
        let minioIndex = try #require(order.firstIndex(of: "minio"))
        #expect(postgresIndex < minioIndex)
    }

    static let buildSample = """
    name: container-desktop-test-build
    services:
      api:
        build: ./api
        ports:
          - "3000:3000"
      worker:
        build:
          context: ./worker
          dockerfile: Dockerfile.worker
          target: runtime
          args:
            - VERSION=${VER:-1.2}
            - MODE=fast
        depends_on:
          - api
      cache:
        image: valkey/valkey:8-alpine
      tagged:
        image: registry.example.com/team/app:2
        build:
          context: .
    """

    @Test func parsesShorthandAndMappingBuild() throws {
        let project = try ComposeProject.parse(Self.buildSample, defaultName: "x", directory: URL(filePath: "/stack"))
        let api = try #require(project.services.first { $0.name == "api" })
        #expect(api.build == ComposeBuild(context: "/stack/api"))
        let worker = try #require(project.services.first { $0.name == "worker" })
        #expect(worker.build?.context == "/stack/worker")
        #expect(worker.build?.dockerfile == "Dockerfile.worker")
        #expect(worker.build?.target == "runtime")
        #expect(worker.build?.args == ["VERSION=1.2", "MODE=fast"])
        let cache = try #require(project.services.first { $0.name == "cache" })
        #expect(cache.build == nil)
    }

    @Test func buildArgsInterpolateFromEnvironment() throws {
        let project = try ComposeProject.parse(Self.buildSample, defaultName: "x", environment: ["VER": "9.9"])
        let worker = try #require(project.services.first { $0.name == "worker" })
        #expect(worker.build?.args.first == "VERSION=9.9")
    }

    @Test func imageTagFollowsComposeNamingConvention() throws {
        let project = try ComposeProject.parse(Self.buildSample, defaultName: "x")
        let api = try #require(project.services.first { $0.name == "api" })
        #expect(api.imageTag(in: project) == "container-desktop-test-build-api")
        let tagged = try #require(project.services.first { $0.name == "tagged" })
        #expect(tagged.imageTag(in: project) == "registry.example.com/team/app:2")
        let cache = try #require(project.services.first { $0.name == "cache" })
        #expect(cache.imageTag(in: project) == "valkey/valkey:8-alpine")
    }

    @Test func buildArgumentsResolvePathsAgainstComposeDirectory() throws {
        let directory = URL(fileURLWithPath: "/tmp/container-desktop-test-build", isDirectory: true)
        let project = try ComposeProject.parse(Self.buildSample, defaultName: "x", directory: directory)
        let worker = try #require(project.services.first { $0.name == "worker" })
        let args = try #require(worker.buildArguments(in: project))
        #expect(args.first == "build")
        #expect(args.contains("--progress"))
        let tagIndex = try #require(args.firstIndex(of: "-t"))
        #expect(args[tagIndex + 1] == "container-desktop-test-build-worker")
        let fileIndex = try #require(args.firstIndex(of: "-f"))
        #expect(args[fileIndex + 1] == "/tmp/container-desktop-test-build/worker/Dockerfile.worker")
        let targetIndex = try #require(args.firstIndex(of: "--target"))
        #expect(args[targetIndex + 1] == "runtime")
        #expect(args.last == "/tmp/container-desktop-test-build/worker")
        #expect(args.contains("--build-arg"))
    }

    @Test func builtServiceRunsItsBuiltTag() throws {
        let project = try ComposeProject.parse(Self.buildSample, defaultName: "x")
        let api = try #require(project.services.first { $0.name == "api" })
        let run = project.runArguments(for: api)
        #expect(run.contains("container-desktop-test-build-api"))
    }

    @Test func runArgumentsFillInTheTimeZoneOnlyWhereItIsMissing() throws {
        let project = try ComposeProject.parse("""
        services:
          own: { image: redis, environment: { TZ: UTC } }
          other: { image: redis }
        """, defaultName: "x")
        var context = ComposeRunContext()
        context.defaultTimeZone = "Europe/Berlin"
        let zones = project.services.sorted { $0.name < $1.name }.map { service in
            project.runArguments(for: service, context: context).filter { $0.hasPrefix("TZ=") }
        }
        #expect(zones == [["TZ=Europe/Berlin"], ["TZ=UTC"]])
    }

    @Test func runArgumentsCarryStackIdentityLabels() throws {
        var project = try ComposeProject.parse(Self.sample, defaultName: "x")
        project.configFiles = [URL(fileURLWithPath: "/Users/dev/shop/docker-compose.yml")]
        let service = try #require(project.services.first { $0.name == "valkey" })
        let args = project.runArguments(for: service)
        #expect(args.contains("com.docker.compose.project.config_files=/Users/dev/shop/docker-compose.yml"))
        #expect(args.contains("com.docker.compose.project.working_dir=/Users/dev/shop"))
    }

    @Test func runArgumentsOmitStackLabelsWithoutConfigFile() throws {
        let project = try ComposeProject.parse(Self.sample, defaultName: "x")
        let service = try #require(project.services.first { $0.name == "valkey" })
        let args = project.runArguments(for: service)
        #expect(!args.contains { $0.hasPrefix("com.docker.compose.project.config_files=") })
    }

    @Test func parsesCommentsFlowListsAndUnindentedSequences() throws {
        let source = """
        ---
        services:
          web:
            image: nginx:1 # pinned
            command: ["sh", "-c", "echo a, b # kept"]
            environment:
              NOTE: don't # trailing
              QUOTED: "say \\"hi\\" # kept"
            ports:
            - "80:80"
            depends_on: [db]
          db:
            image: postgres:16
        """
        for text in [source, source.replacingOccurrences(of: "\n", with: "\r\n")] {
            let project = try ComposeProject.parse(text, defaultName: "x")
            let web = try #require(project.services.first { $0.name == "web" })
            #expect(web.image == "nginx:1")
            #expect(web.command == ["sh", "-c", "echo a, b # kept"])
            #expect(web.environment.contains("NOTE=don't"))
            #expect(web.environment.contains { $0.hasPrefix("QUOTED=") && $0.hasSuffix("# kept") })
            #expect(web.ports == ["80:80"])
            #expect(web.dependsOn == [ComposeDependency(service: "db")])
            #expect(project.services.count == 2)
        }
    }

    @Test func parsesLongSyntaxVolumesAndPorts() throws {
        let source = """
        services:
          web:
            image: nginx
            ports:
              - target: 53
                published: 5353
                protocol: udp
                host_ip: 127.0.0.1
            volumes:
              - ./site:/srv:ro
              - ../shared:/shared
              - data:/data
              - type: bind
                source: ./conf
                target: /etc/conf
                read_only: true
              - type: tmpfs
                target: /scratch
        volumes:
          data:
        """
        let directory = URL(fileURLWithPath: "/tmp/stack", isDirectory: true)
        let project = try ComposeProject.parse(source, defaultName: "x", directory: directory)
        let web = try #require(project.services.first)
        #expect(web.ports == ["127.0.0.1:5353:53/udp"])
        let arguments = project.runArguments(for: web)
        let volumes = arguments.indices.filter { arguments[$0] == "-v" }.map { arguments[$0 + 1] }
        #expect(volumes == ["/tmp/stack/site:/srv:ro", "/tmp/shared:/shared", "x_data:/data", "/tmp/stack/conf:/etc/conf:ro"])
        #expect(arguments.contains("--tmpfs") && arguments.contains("/scratch"))
    }

    @Test func duplicateServiceNamesDoNotCrash() throws {
        let project = try ComposeProject.parse("services:\n  a:\n    image: x\n  a:\n    image: y", defaultName: "x")
        #expect(project.runOrder().map(\.name) == ["a"])
    }

    @Test func readsTheFullServiceVocabulary() throws {
        let project = try ComposeProject.parse("""
        name: Shop
        x-env: &env
          LOG: info
        services:
          api:
            image: app:1
            entrypoint: ["/entry.sh", "--flag"]
            command: serve
            user: "1000:1000"
            working_dir: /srv
            environment: {<<: *env, EMPTY: "", FROM_SHELL: , UNSET: }
            restart: on-failure:3
            init: true
            read_only: true
            cap_drop: [ALL]
            mem_limit: 64m
            cpus: 0.5
            shm_size: 128m
            platform: linux/amd64
            ulimits: {nofile: {soft: 1024, hard: 2048}}
            networks:
              front:
                aliases: [api.local]
            healthcheck:
              test: curl -f http://localhost || exit 1
              interval: 1m30s
              retries: 5
            secrets: [token]
            depends_on:
              db: {condition: service_healthy}
          db:
            image: postgres
            healthcheck: {test: [CMD, pg_isready], start_period: 10s}
            sysctls: {net.core.somaxconn: 1024}
          tools:
            image: busybox
            profiles: [debug]
        networks:
          front:
            internal: true
        secrets:
          token: {environment: FROM_SHELL}
        """, defaultName: "x", environment: ["FROM_SHELL": "abc"])
        #expect(project.name == "shop")
        let api = try #require(project.services.first { $0.name == "api" })
        #expect(api.environment == ["EMPTY=", "FROM_SHELL=abc", "LOG=info"])
        #expect(api.restart == .onFailure(maximumRetries: 3))
        #expect(api.memory == MemoryText.minimumBytes)
        #expect(api.cpus == 1)
        #expect(api.healthCheck == HealthCheck(command: HealthCheck.shell("curl -f http://localhost || exit 1"), interval: 90, retries: 5))
        #expect(api.dependsOn == [ComposeDependency(service: "db", condition: .healthy)])
        #expect(api.grants == [ComposeFileGrant(name: "secrets/token", source: .content("abc"), target: "/run/secrets/token")])

        let arguments = project.runArguments(for: api)
        #expect(arguments.suffix(4) == ["--", "app:1", "--flag", "serve"])
        for pair in [["--entrypoint", "/entry.sh"], ["--user", "1000:1000"], ["--ulimit", "nofile=1024:2048"], ["--network", "shop_front"], ["--name", "shop-api-1"]] {
            let index = try #require(arguments.firstIndex(of: pair[1]))
            #expect(arguments[index - 1] == pair[0])
        }
        #expect(project.enabledServices.map(\.name) == ["api", "db"])
        #expect(project.networks.first { $0.key == "front" }?.isInternal == true)
        #expect(Set(project.notices.map(\.setting)) == ["memory", "cpus", "sysctls"])
    }

    @Test func mergesOverrideIncludeAndExtends() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory.appending(path: "sub"), withIntermediateDirectories: true)
        let files = [
            ".env": "TAG=2\nQUOTED=\"a b\" # note\n",
            "app.env": "ONE=1\nTWO=${TAG}\n",
            "compose.yaml": """
            include: [sub/extra.yaml]
            services:
              web:
                extends: {file: sub/base.yaml, service: base}
                image: web:${TAG}
                env_file: app.env
                environment: [TWO=override]
                ports: ["80:80"]
            """,
            "compose.override.yaml": """
            services:
              web:
                command: dev
                environment: {THREE: "${QUOTED}"}
                ports: !override ["8080:80"]
            """,
            "sub/base.yaml": "services:\n  base:\n    command: prod\n    volumes: [./data:/data]\n",
            "sub/extra.yaml": "services:\n  cache:\n    image: valkey\n",
        ]
        for (name, text) in files { try text.write(to: directory.appending(path: name), atomically: true, encoding: .utf8) }

        let project = try ComposeProject.load(from: directory.appending(path: "compose.yaml"))
        #expect(project.services.map(\.name) == ["cache", "web"])
        #expect(project.configFiles.count == 2)
        let web = try #require(project.services.last)
        #expect(web.image == "web:2")
        #expect(web.command == ["dev"])
        #expect(web.ports == ["8080:80"])
        #expect(web.environment == ["ONE=1", "TWO=override", "THREE=a b"])
        #expect(web.mounts == [ComposeMount(source: .bind(directory.standardizedFileURL.path + "/sub/data"), target: "/data")])
    }

    @Test(arguments: [
        ("services:\n  a:\n    image: ${TAG:?choose one}", "choose one"),
        ("services:\n  a:\n    image: x\n    depends_on: [b]", "“b”"),
        ("services:\n  a:\n    image: x\n    volumes: [data:/d]", "“data”"),
        ("services:\n  a:\n    image: [x", "line 3"),
        ("volumes:\n  a:", "services"),
    ])
    func explainsWhatIsWrong(source: String, expected: String) {
        #expect { try ComposeProject.parse(source, defaultName: "x") } throws: { $0.localizedDescription.contains(expected) }
    }

    @Test(arguments: [("1m30s", 90.0), ("500ms", 0.5), ("2h", 7200), ("15", 15)])
    func readsDurations(text: String, seconds: Double) {
        #expect(DurationText.seconds(text) == seconds)
        #expect(DurationText.seconds("soon") == nil)
    }
}
