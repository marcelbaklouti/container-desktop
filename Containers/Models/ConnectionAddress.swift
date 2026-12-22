import Foundation

/// The address a database client or an app’s settings ask for, put together from a container’s port and variables.
nonisolated struct ConnectionAddress: Equatable, Sendable {
    let scheme: String
    var user = ""
    var password = ""
    let port: Int
    var database = ""

    var text: String { build(password: Self.escaped(password)) }
    /// For showing on screen: the password stays hidden.
    var masked: String { build(password: password.isEmpty ? "" : "••••••") }

    private func build(password: String) -> String {
        let login = user.isEmpty && password.isEmpty ? "" : "\(Self.escaped(user))\(password.isEmpty ? "" : ":\(password)")@"
        return "\(scheme)://\(login)localhost:\(port)\(database.isEmpty ? "" : "/\(Self.escaped(database))")"
    }

    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? text
    }

    init?(image: String, environment: [String], ports: [Int: Int]) {
        let values = Dictionary(environment.compactMap { line -> (String, String)? in
            guard let equals = line.firstIndex(of: "=") else { return nil }
            return (String(line[..<equals]), String(line[line.index(after: equals)...]))
        }, uniquingKeysWith: { $1 })
        func value(_ name: String, _ fallback: String = "") -> String {
            values[name].flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        }
        let words = ImageName.words(in: image)
        func isImage(_ names: String...) -> Bool { words.contains { word in names.contains { word.hasPrefix($0) } } }

        if isImage("postgres", "pgvector", "postgis", "timescale"), let port = ports[5432] {
            self.init(scheme: "postgresql", user: value("POSTGRES_USER", "postgres"), password: value("POSTGRES_PASSWORD"), port: port)
            database = value("POSTGRES_DB", user)
        } else if isImage("mysql", "mariadb"), let port = ports[3306] {
            let prefix = values.keys.contains { $0.hasPrefix("MARIADB_") } ? "MARIADB" : "MYSQL"
            let user = value("\(prefix)_USER", "root")
            self.init(scheme: "mysql", user: user, password: value(user == "root" ? "\(prefix)_ROOT_PASSWORD" : "\(prefix)_PASSWORD"), port: port)
            database = value("\(prefix)_DATABASE")
        } else if isImage("mongo"), let port = ports[27017] {
            self.init(scheme: "mongodb", user: value("MONGO_INITDB_ROOT_USERNAME"), password: value("MONGO_INITDB_ROOT_PASSWORD"), port: port)
        } else if isImage("redis", "valkey"), let port = ports[6379] {
            self.init(scheme: "redis", port: port)
        } else if isImage("rabbitmq"), let port = ports[5672] {
            self.init(scheme: "amqp", user: value("RABBITMQ_DEFAULT_USER", "guest"), password: value("RABBITMQ_DEFAULT_PASS", "guest"), port: port)
        } else {
            return nil
        }
    }

    private init(scheme: String, user: String = "", password: String = "", port: Int) {
        self.scheme = scheme
        self.user = user
        self.password = password
        self.port = port
    }
}
