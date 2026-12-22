import Foundation

/// The mark of the software an image holds. The artwork comes from Simple Icons and stands in the asset
/// catalog under “Logos”; images without one keep the symbol of their `ImageKind`.
nonisolated struct ImageLogo: Hashable, Sendable {
    let asset: String
    let brandColor: UInt32

    /// White disappears on pale brand colors such as ClickHouse’s yellow.
    var needsDarkMark: Bool {
        func linear(_ shift: UInt32) -> Double { pow(Double((brandColor >> shift) & 0xFF) / 255, 2.2) }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0) > 0.3
    }

    /// Words are read from the right, so “bitnami/postgresql” is PostgreSQL. Whole words only, and a word that
    /// says what else the image is ends the search: “node-exporter” isn’t Node.js.
    init?(reference: String) {
        // The image local Kubernetes clusters run on, by far the best known “node” that isn’t Node.js.
        let words = ImageName.words(in: reference)
        for word in words.last == "kindest" ? ["kindest"] : words {
            let name = String(word.reversed().drop(while: \.isNumber).reversed())
            if let logo = Self.byName[word] ?? Self.byName[name] {
                self = logo
                return
            }
            if ImageKind(word: word) != nil { return nil }
        }
        return nil
    }

    /// Whether an image comes from the makers of its software. Anyone can upload “someone/postgres” to Docker Hub,
    /// and a real logo on it would vouch for a stranger.
    static func isFromMaker(_ repository: String) -> Bool {
        guard let slash = repository.firstIndex(of: "/") else { return true }
        let publisher = repository[..<slash].lowercased()
        if KnownImage.matching(repository) != nil { return true }
        guard publisher.count > 3, let logo = ImageLogo(reference: repository) else { return false }
        return byName[publisher] == logo || logo.asset.hasPrefix(publisher)
    }

    private init(asset: String, brandColor: UInt32) {
        self.asset = asset
        self.brandColor = brandColor
    }

    private static let byName: [String: ImageLogo] = [
        "adminer": ImageLogo(asset: "adminer", brandColor: 0x34567C),
        "airflow": ImageLogo(asset: "apacheairflow", brandColor: 0x017CEE),
        "almalinux": ImageLogo(asset: "almalinux", brandColor: 0x000000),
        "alpine": ImageLogo(asset: "alpinelinux", brandColor: 0x0D597F),
        "arangodb": ImageLogo(asset: "arangodb", brandColor: 0xDDDF72),
        "archlinux": ImageLogo(asset: "archlinux", brandColor: 0x1793D1),
        "aspnet": ImageLogo(asset: "dotnet", brandColor: 0x512BD4),
        "bun": ImageLogo(asset: "bun", brandColor: 0x000000),
        "caddy": ImageLogo(asset: "caddy", brandColor: 0x1F88C0),
        "cassandra": ImageLogo(asset: "apachecassandra", brandColor: 0x1287B1),
        "centos": ImageLogo(asset: "centos", brandColor: 0x262577),
        "clickhouse": ImageLogo(asset: "clickhouse", brandColor: 0xFFCC01),
        "cockroach": ImageLogo(asset: "cockroachlabs", brandColor: 0x6933FF),
        "cockroachdb": ImageLogo(asset: "cockroachlabs", brandColor: 0x6933FF),
        "consul": ImageLogo(asset: "consul", brandColor: 0xF24C53),
        "couchdb": ImageLogo(asset: "apachecouchdb", brandColor: 0xE42528),
        "debian": ImageLogo(asset: "debian", brandColor: 0xA81D33),
        "deno": ImageLogo(asset: "deno", brandColor: 0x000000),
        "directus": ImageLogo(asset: "directus", brandColor: 0x263238),
        "dotnet": ImageLogo(asset: "dotnet", brandColor: 0x512BD4),
        "elasticsearch": ImageLogo(asset: "elasticsearch", brandColor: 0x005571),
        "elixir": ImageLogo(asset: "elixir", brandColor: 0x8847B9),
        "envoy": ImageLogo(asset: "envoyproxy", brandColor: 0xAC6199),
        "erlang": ImageLogo(asset: "erlang", brandColor: 0xA90533),
        "etcd": ImageLogo(asset: "etcd", brandColor: 0x419EDA),
        "fedora": ImageLogo(asset: "fedora", brandColor: 0x51A2DA),
        "forgejo": ImageLogo(asset: "forgejo", brandColor: 0xFB923C),
        "ghost": ImageLogo(asset: "ghost", brandColor: 0x15171A),
        "gitea": ImageLogo(asset: "gitea", brandColor: 0x609926),
        "gitlab": ImageLogo(asset: "gitlab", brandColor: 0xFC6D26),
        "golang": ImageLogo(asset: "go", brandColor: 0x00ADD8),
        "gradle": ImageLogo(asset: "gradle", brandColor: 0x02303A),
        "grafana": ImageLogo(asset: "grafana", brandColor: 0xF46800),
        "haproxy": ImageLogo(asset: "haproxy", brandColor: 0x169BD6),
        "haskell": ImageLogo(asset: "haskell", brandColor: 0x5D4F85),
        "homeassistant": ImageLogo(asset: "homeassistant", brandColor: 0x18BCF2),
        "httpd": ImageLogo(asset: "apache", brandColor: 0x7C297D),
        "influxdb": ImageLogo(asset: "influxdb", brandColor: 0x22ADF6),
        "jaeger": ImageLogo(asset: "jaeger", brandColor: 0x66CFE3),
        "jaegertracing": ImageLogo(asset: "jaeger", brandColor: 0x66CFE3),
        "java": ImageLogo(asset: "openjdk", brandColor: 0x000000),
        "jellyfin": ImageLogo(asset: "jellyfin", brandColor: 0x00A4DC),
        "jenkins": ImageLogo(asset: "jenkins", brandColor: 0xD24939),
        "julia": ImageLogo(asset: "julia", brandColor: 0x9558B2),
        "jupyter": ImageLogo(asset: "jupyter", brandColor: 0xF37626),
        "kafka": ImageLogo(asset: "apachekafka", brandColor: 0x231F20),
        "keycloak": ImageLogo(asset: "keycloak", brandColor: 0x4D4D4D),
        "kibana": ImageLogo(asset: "kibana", brandColor: 0x005571),
        "kindest": ImageLogo(asset: "kubernetes", brandColor: 0x326CE5),
        "kuma": ImageLogo(asset: "uptimekuma", brandColor: 0x5CDD8B),
        "logstash": ImageLogo(asset: "logstash", brandColor: 0x005571),
        "loki": ImageLogo(asset: "grafana", brandColor: 0xF46800),
        "mariadb": ImageLogo(asset: "mariadb", brandColor: 0x003545),
        "matomo": ImageLogo(asset: "matomo", brandColor: 0x3152A0),
        "maven": ImageLogo(asset: "apachemaven", brandColor: 0xC71A36),
        "meilisearch": ImageLogo(asset: "meilisearch", brandColor: 0xFF5CAA),
        "metabase": ImageLogo(asset: "metabase", brandColor: 0x509EE3),
        "minio": ImageLogo(asset: "minio", brandColor: 0xC72E49),
        "mongo": ImageLogo(asset: "mongodb", brandColor: 0x47A248),
        "mongodb": ImageLogo(asset: "mongodb", brandColor: 0x47A248),
        "mosquitto": ImageLogo(asset: "eclipsemosquitto", brandColor: 0x3C5280),
        "mysql": ImageLogo(asset: "mysql", brandColor: 0x4479A1),
        "n8n": ImageLogo(asset: "n8n", brandColor: 0xFF91AC),
        "nats": ImageLogo(asset: "natsdotio", brandColor: 0x27AAE1),
        "neo4j": ImageLogo(asset: "neo4j", brandColor: 0x4581C3),
        "nextcloud": ImageLogo(asset: "nextcloud", brandColor: 0x0082C9),
        "nginx": ImageLogo(asset: "nginx", brandColor: 0x009639),
        "node": ImageLogo(asset: "nodedotjs", brandColor: 0x5FA04E),
        "nodejs": ImageLogo(asset: "nodedotjs", brandColor: 0x5FA04E),
        "ollama": ImageLogo(asset: "ollama", brandColor: 0x000000),
        "openjdk": ImageLogo(asset: "openjdk", brandColor: 0x000000),
        "opensearch": ImageLogo(asset: "opensearch", brandColor: 0x005EB8),
        "opentelemetry": ImageLogo(asset: "opentelemetry", brandColor: 0x000000),
        "otel": ImageLogo(asset: "opentelemetry", brandColor: 0x000000),
        "perl": ImageLogo(asset: "perl", brandColor: 0x0073A1),
        "pgbouncer": ImageLogo(asset: "postgresql", brandColor: 0x4169E1),
        "pgvector": ImageLogo(asset: "postgresql", brandColor: 0x4169E1),
        "php": ImageLogo(asset: "php", brandColor: 0x777BB4),
        "phpmyadmin": ImageLogo(asset: "phpmyadmin", brandColor: 0x6C78AF),
        "pihole": ImageLogo(asset: "pihole", brandColor: 0x96060C),
        "plausible": ImageLogo(asset: "plausibleanalytics", brandColor: 0x5850EC),
        "portainer": ImageLogo(asset: "portainer", brandColor: 0x13BEF9),
        "postgis": ImageLogo(asset: "postgresql", brandColor: 0x4169E1),
        "postgres": ImageLogo(asset: "postgresql", brandColor: 0x4169E1),
        "postgresql": ImageLogo(asset: "postgresql", brandColor: 0x4169E1),
        "prometheus": ImageLogo(asset: "prometheus", brandColor: 0xE6522C),
        "python": ImageLogo(asset: "python", brandColor: 0x3776AB),
        "qdrant": ImageLogo(asset: "qdrant", brandColor: 0xDC244C),
        "rabbitmq": ImageLogo(asset: "rabbitmq", brandColor: 0xFF6600),
        "redis": ImageLogo(asset: "redis", brandColor: 0xFF4438),
        "rockylinux": ImageLogo(asset: "rockylinux", brandColor: 0x10B981),
        "ruby": ImageLogo(asset: "ruby", brandColor: 0xCC342D),
        "rust": ImageLogo(asset: "rust", brandColor: 0x000000),
        "scylla": ImageLogo(asset: "scylladb", brandColor: 0x6CD5E7),
        "sentry": ImageLogo(asset: "sentry", brandColor: 0x362D59),
        "solr": ImageLogo(asset: "apachesolr", brandColor: 0xD9411E),
        "sonarqube": ImageLogo(asset: "sonarqubeserver", brandColor: 0x126ED3),
        "spark": ImageLogo(asset: "apachespark", brandColor: 0xE25A1C),
        "strapi": ImageLogo(asset: "strapi", brandColor: 0x4945FF),
        "supabase": ImageLogo(asset: "supabase", brandColor: 0x3FCF8E),
        "superset": ImageLogo(asset: "apachesuperset", brandColor: 0x20A6C9),
        "surrealdb": ImageLogo(asset: "surrealdb", brandColor: 0xFF00A0),
        "tempo": ImageLogo(asset: "grafana", brandColor: 0xF46800),
        "temporal": ImageLogo(asset: "temporal", brandColor: 0x000000),
        "temporalio": ImageLogo(asset: "temporal", brandColor: 0x000000),
        "temurin": ImageLogo(asset: "openjdk", brandColor: 0x000000),
        "timescale": ImageLogo(asset: "timescale", brandColor: 0xFDB515),
        "timescaledb": ImageLogo(asset: "timescale", brandColor: 0xFDB515),
        "tomcat": ImageLogo(asset: "apachetomcat", brandColor: 0xF8DC75),
        "traefik": ImageLogo(asset: "traefikproxy", brandColor: 0x24A1C1),
        "trino": ImageLogo(asset: "trino", brandColor: 0xDD00A1),
        "ubuntu": ImageLogo(asset: "ubuntu", brandColor: 0xE95420),
        "umami": ImageLogo(asset: "umami", brandColor: 0x000000),
        "vault": ImageLogo(asset: "vault", brandColor: 0xFFEC6E),
        "wordpress": ImageLogo(asset: "wordpress", brandColor: 0x21759B),
    ]
}
