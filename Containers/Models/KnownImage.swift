import Foundation

nonisolated enum ImageKind: CaseIterable, Sendable {
    case mail, monitoring, storage, search, queue, cache, database, web, language, system, other

    private var keywords: [String] {
        switch self {
        case .mail: ["mailpit", "mailhog", "maildev", "mailcatcher"]
        case .monitoring: ["grafana", "prometheus", "jaeger", "loki", "exporter", "opentelemetry", "sentry", "uptime"]
        case .storage: ["minio", "rustfs", "seaweedfs", "localstack", "registry", "nextcloud"]
        case .search: ["elasticsearch", "opensearch", "meilisearch", "typesense", "solr", "qdrant"]
        case .queue: ["rabbitmq", "kafka", "nats", "mosquitto", "redpanda", "elasticmq"]
        case .cache: ["redis", "valkey", "memcached", "dragonfly"]
        case .database: ["postgres", "pgvector", "postgis", "timescale", "mysql", "mariadb", "mongo", "cassandra", "clickhouse", "cockroach", "couchdb", "influxdb", "neo4j", "mssql", "adminer", "pgadmin", "phpmyadmin"]
        case .web: ["nginx", "httpd", "caddy", "traefik", "haproxy", "envoy", "wordpress"]
        case .language: ["node", "python", "golang", "rust", "ruby", "php", "openjdk", "temurin", "deno", "bun", "dotnet", "swift"]
        case .system: ["alpine", "ubuntu", "debian", "fedora", "busybox", "archlinux", "rockylinux", "almalinux", "centos"]
        case .other: []
        }
    }

    init(reference: String) {
        self = ImageName.words(in: reference).lazy.compactMap(ImageKind.init(word:)).first ?? .other
    }

    init?(word: String) {
        guard let kind = Self.allCases.first(where: { $0.keywords.contains { word.hasPrefix($0) } }) else { return nil }
        self = kind
    }
}

/// An image people reach for often, with the settings it needs to be useful: a published port, a place
/// for its data, and the variables it refuses to start without.
nonisolated struct KnownImage: Identifiable, Hashable, Sendable {
    let repository: String
    let title: String
    let summary: String
    var ports: [Int: Int] = [:]
    var dataPath: String?
    var passwordVariable: String?
    /// Images that hold only tools end at once unless they are given something to do.
    var needsCommand = false

    var id: String { repository }

    static let popular: [KnownImage] = [
        KnownImage(repository: "postgres", title: "PostgreSQL", summary: String(localized: "Relational database"), ports: [5432: 5432], dataPath: "/var/lib/postgresql", passwordVariable: "POSTGRES_PASSWORD"),
        KnownImage(repository: "nginx", title: "nginx", summary: String(localized: "Web server and reverse proxy"), ports: [8080: 80]),
        KnownImage(repository: "redis", title: "Redis", summary: String(localized: "In-memory cache and data store"), ports: [6379: 6379], dataPath: "/data"),
        KnownImage(repository: "mysql", title: "MySQL", summary: String(localized: "Relational database"), ports: [3306: 3306], dataPath: "/var/lib/mysql", passwordVariable: "MYSQL_ROOT_PASSWORD"),
        KnownImage(repository: "node", title: "Node.js", summary: String(localized: "JavaScript runtime"), needsCommand: true),
        KnownImage(repository: "python", title: "Python", summary: String(localized: "Programming language"), needsCommand: true),
        KnownImage(repository: "mongo", title: "MongoDB", summary: String(localized: "Document database"), ports: [27017: 27017], dataPath: "/data/db"),
        KnownImage(repository: "rabbitmq", title: "RabbitMQ", summary: String(localized: "Message broker"), ports: [5672: 5672], dataPath: "/var/lib/rabbitmq"),
        KnownImage(repository: "ubuntu", title: "Ubuntu", summary: String(localized: "Linux distribution"), needsCommand: true),
        KnownImage(repository: "alpine", title: "Alpine Linux", summary: String(localized: "Tiny Linux distribution"), needsCommand: true),
        KnownImage(repository: "mariadb", title: "MariaDB", summary: String(localized: "Relational database"), ports: [3306: 3306], dataPath: "/var/lib/mysql", passwordVariable: "MARIADB_ROOT_PASSWORD"),
        KnownImage(repository: "valkey/valkey", title: "Valkey", summary: String(localized: "Open source Redis alternative"), ports: [6379: 6379], dataPath: "/data"),
        KnownImage(repository: "axllent/mailpit", title: "Mailpit", summary: String(localized: "Catches email while you develop"), ports: [8025: 8025, 1025: 1025]),
        KnownImage(repository: "getmeili/meilisearch", title: "Meilisearch", summary: String(localized: "Search engine"), ports: [7700: 7700], dataPath: "/meili_data"),
        KnownImage(repository: "grafana/grafana", title: "Grafana", summary: String(localized: "Dashboards for metrics and logs"), ports: [3000: 3000], dataPath: "/var/lib/grafana"),
        KnownImage(repository: "httpd", title: "Apache", summary: String(localized: "Web server"), ports: [8080: 80]),
        KnownImage(repository: "rustfs/rustfs", title: "RustFS", summary: String(localized: "S3-compatible file storage"), ports: [9000: 9000, 9001: 9001], dataPath: "/data"),
    ]

    static let starters = ["postgres", "redis", "nginx", "mysql"].compactMap(matching)

    /// The popular images by what people come for.
    static let shelves: [(title: String, images: [KnownImage])] = {
        let shelves: [(String, Set<ImageKind>)] = [
            (String(localized: "Databases and Caches"), [.database, .cache]),
            (String(localized: "Web and Tools"), [.web, .queue, .search, .mail, .monitoring, .storage]),
            (String(localized: "Languages and Linux"), [.language, .system]),
        ]
        return shelves.map { title, kinds in (title, popular.filter { kinds.contains(ImageKind(reference: $0.repository)) }) }
    }()

    private static let others: [KnownImage] = [
        KnownImage(repository: "memcached", title: "Memcached", summary: String(localized: "In-memory cache"), ports: [11211: 11211]),
        KnownImage(repository: "adminer", title: "Adminer", summary: String(localized: "Database manager"), ports: [8080: 8080]),
        KnownImage(repository: "pgvector/pgvector", title: "pgvector", summary: String(localized: "PostgreSQL with vector search"), ports: [5432: 5432], dataPath: "/var/lib/postgresql", passwordVariable: "POSTGRES_PASSWORD"),
        KnownImage(repository: "debian", title: "Debian", summary: String(localized: "Linux distribution"), needsCommand: true),
        KnownImage(repository: "busybox", title: "BusyBox", summary: String(localized: "Tiny set of Unix tools"), needsCommand: true),
    ]

    static func matching(_ reference: String) -> KnownImage? {
        let repository = ImageName.repository(ImageName.short(reference))
        return (popular + others).first { $0.repository == repository }
    }
}

extension RunConfiguration {
    /// Whether `apply` would overwrite something the person entered.
    var acceptsSuggestions: Bool {
        ports.allSatisfy(\.text.isEmpty) && volumes.allSatisfy(\.text.isEmpty) && environment.allSatisfy { $0.key.isEmpty || $0.key == "TZ" } && command.isEmpty
    }

    mutating func apply(_ known: KnownImage, isPortFree: (Int) -> Bool = LocalPort.isFree) {
        ports = known.ports.sorted { $0.key < $1.key }.map { host, container in
            TextItem(text: "\(LocalPort.next(from: host, isFree: isPortFree)):\(container)")
        }
        if let path = known.dataPath {
            let base = name.isEmpty ? (known.repository.split(separator: "/").last.map(String.init) ?? "app") : name
            volumes = [TextItem(text: "\(base)-data:\(path)")]
        }
        if let variable = known.passwordVariable {
            environment.removeAll { $0.key == variable }
            environment.append(KeyValue(key: variable, value: String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20)).lowercased()))
        }
        if known.needsCommand { command = "sleep infinity" }
    }

    /// Publishes what the image listens on: under the same number, or in the 8000s for the ones macOS and other servers like to have.
    mutating func publish(_ exposed: [Int], isPortFree: (Int) -> Bool = LocalPort.isFree) {
        var taken: Set<Int> = []
        ports = exposed.map { container in
            let host = LocalPort.next(from: container < 1024 ? 8000 + container : container) { !taken.contains($0) && isPortFree($0) }
            taken.insert(host)
            return TextItem(text: "\(host):\(container)")
        }
    }
}
