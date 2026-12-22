import Foundation
import Testing
@testable import Containers

struct CommandProgressTests {
    @Test func readsPullProgress() throws {
        let download = try #require(CommandProgress(line: "[1/2] Fetching image 50% (8 of 10 blobs, 56,4/59,1 MB, 11,5 MB/s) [7s]"))
        #expect(download.title == "Downloading")
        #expect(download.detail == "56,4 of 59,1 MB · 11,5 MB/s")
        #expect(download.fraction == 0.25)
        let unpack = try #require(CommandProgress(line: "[2/2] Unpacking image for platform linux/arm64 [9s]"))
        #expect(unpack.title == "Unpacking")
        #expect(unpack.fraction == 0.5)
    }

    @Test func readsBuildSteps() throws {
        let step = try #require(CommandProgress(line: "#7 [builder 2/5] RUN npm ci"))
        #expect(step.detail == "RUN npm ci")
        #expect(step.fraction == nil)
        #expect(CommandProgress(line: "#7 0.334 added 12 packages") == nil)
    }
}

@MainActor
struct KnownImageTests {
    @Test(arguments: [
        ("docker.io/library/postgres:17", ImageKind.database), ("pgvector/pgvector:pg17", .database), ("valkey/valkey:8-alpine", .cache),
        ("rabbitmq:4-management-alpine", .queue), ("prom/node-exporter", .monitoring), ("rustfs/rustfs", .storage),
        ("ghcr.io/acme/billing:1", .other), ("localhost:5000/alpine", .system),
    ])
    func recognizesKinds(reference: String, kind: ImageKind) {
        #expect(ImageKind(reference: reference) == kind)
    }

    @Test func fillsInWhatAnImageNeeds() throws {
        var configuration = RunConfiguration()
        configuration.image = "postgres:17"
        try configuration.apply(#require(KnownImage.matching("docker.io/library/postgres:17")), isPortFree: { $0 != 5432 })
        #expect(configuration.ports.map(\.text) == ["5433:5432"])
        #expect(configuration.volumes.map(\.text) == ["postgres-data:/var/lib/postgresql"])
        #expect(configuration.environment.first?.key == "POSTGRES_PASSWORD")
        #expect(configuration.environment.first?.value.count == 20)
        #expect(!configuration.acceptsSuggestions)
    }

    @Test func splitsMappings() {
        var port = TextItem(text: "127.0.0.1:8080:80/udp")
        #expect(port.hostPort == "127.0.0.1:8080")
        #expect(port.containerPort == "80/udp")
        port.hostPort = "9000"
        #expect(port.text == "9000:80/udp")
        var volume = TextItem()
        volume.volumeSource = "/Users/me/site"
        volume.volumeTarget = "/usr/share/nginx/html:ro"
        #expect(volume.text == "/Users/me/site:/usr/share/nginx/html:ro")
        #expect(volume.volumeTarget == "/usr/share/nginx/html:ro")
    }

    @Test(arguments: [("ghcr.io/a/b:1", "ghcr.io/a/b"), ("localhost:5000/app", "localhost:5000/app"), ("nginx@sha256:abc", "nginx"), ("nginx:1@sha256:abc", "nginx")])
    func dropsTags(reference: String, repository: String) {
        #expect(ImageName.repository(reference) == repository)
    }

    @Test func namesContainersAfterTheirImage() {
        #expect(RunConfiguration.suggestedName(forImage: "docker.io/library/nginx:1.27", existing: []) == "nginx")
        #expect(RunConfiguration.suggestedName(forImage: "nginx", existing: ["nginx", "nginx-2"]) == "nginx-3")
    }

    @Test func masksOnlySecrets() {
        #expect(SecretName.matches("POSTGRES_PASSWORD"))
        #expect(SecretName.matches("API_KEY"))
        #expect(!SecretName.matches("PWD"))
        #expect(!SecretName.matches("KEYBOARD_LAYOUT"))
    }

    @Test func namesImagesAfterTheirFolder() {
        #expect(BuildFolder.imageName(URL(filePath: "/tmp/My Café App_2")) == "my-caf-app-2")
    }

    @Test("Images carry the logo of their software, not of a word in passing")
    func imageLogos() {
        func logo(_ reference: String) -> String? { ImageLogo(reference: reference)?.asset }
        #expect(logo("docker.io/library/postgres:17-alpine") == "postgresql")
        #expect(logo("bitnami/postgresql") == "postgresql")
        #expect(logo("pgvector/pgvector:pg17") == "postgresql")
        #expect(logo("mongo:8") == "mongodb")
        #expect(logo("python3") == "python")
        #expect(logo("prom/node-exporter") == nil)
        #expect(logo("kindest/node:v1.35.0") == "kubernetes")
        #expect(logo("me/my-app") == nil)
        #expect(ImageKind(reference: "prom/node-exporter") == .monitoring)
        #expect(ImageLogo(reference: "clickhouse")?.needsDarkMark == true)
        #expect(ImageLogo(reference: "postgres")?.needsDarkMark == false)
        #expect(KnownImage.shelves.flatMap(\.images).count == KnownImage.popular.count)
        #expect(KnownImage.starters.count == 4)
    }

    @Test("Only the makers of a software get its logo in the search")
    func makers() {
        for repository in ["postgres", "ollama/ollama", "grafana/grafana", "apache/kafka", "clickhouse/clickhouse-server", "getmeili/meilisearch", "pgvector/pgvector"] {
            #expect(ImageLogo.isFromMaker(repository), "\(repository)")
        }
        for repository in ["tmvdl/ollama", "someone/postgres", "r/redis", "alpine/ollama"] {
            #expect(!ImageLogo.isFromMaker(repository), "\(repository)")
        }
    }

    @Test("Versions list plain numbers before variants")
    func versionOrder() {
        let tags = ["16-alpine3.24", "9.6", "18", "latest", "17.2", "trixie"].map { DockerHub.Tag(name: $0, fullSize: nil, images: nil, lastUpdated: nil) }
        #expect(DockerHub.ordered(tags, first: "latest").map(\.name) == ["latest", "18", "17.2", "9.6", "16-alpine3.24", "trixie"])
    }

    @Test("Memory choices keep the current spelling and read as whole amounts")
    func memoryChoices() {
        let gigabyte = 1_073_741_824
        #expect(ResourceChoices.memory(including: "2048mb", available: 4 * gigabyte) == ["256M", "512M", "1G", "2048mb", "3G", "4G"])
        #expect(ResourceChoices.memory(including: "1536mb", available: 2 * gigabyte) == ["256M", "512M", "1G", "1536mb", "2G"])
        #expect(ResourceChoices.label("2048mb").hasPrefix("2 "))
        #expect(ResourceChoices.processors(including: "5", available: 6) == ["1", "2", "3", "4", "5", "6"])
    }

    @Test("Databases offer the address a client asks for")
    func connectionAddresses() {
        let postgres = ConnectionAddress(image: "docker.io/library/postgres:17", environment: ["POSTGRES_PASSWORD=p@ss", "POSTGRES_DB=shop"], ports: [5432: 5434])
        #expect(postgres?.text == "postgresql://postgres:p%40ss@localhost:5434/shop")
        #expect(postgres?.masked == "postgresql://postgres:••••••@localhost:5434/shop")
        let mariadb = ConnectionAddress(image: "mariadb:11", environment: ["MARIADB_ROOT_PASSWORD=secret"], ports: [3306: 3306])
        #expect(mariadb?.text == "mysql://root:secret@localhost:3306")
        #expect(ConnectionAddress(image: "valkey/valkey:8", environment: [], ports: [6379: 6380])?.text == "redis://localhost:6380")
        #expect(ConnectionAddress(image: "mongo", environment: [], ports: [:]) == nil)
        #expect(ConnectionAddress(image: "nginx", environment: [], ports: [80: 8080]) == nil)
    }

    @Test("A task that ended well is finished, one that was stopped isn’t")
    func exitMeanings() {
        #expect(ContainerExit(code: 0, wasRequested: false).isFinished)
        #expect(!ContainerExit(code: 0, wasRequested: true).isFinished)
        #expect(ContainerExit(code: 127, wasRequested: false).explanation != nil)
        #expect(ContainerExit(code: 143, wasRequested: true).explanation == nil)
    }
}
