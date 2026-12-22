import Darwin

nonisolated enum LocalPort {
    /// Whether nothing on this Mac listens on the TCP port yet.
    static func isFree(_ port: Int) -> Bool {
        guard let number = in_port_t(exactly: port), number > 0 else { return false }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return true }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = number.bigEndian
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        // Ports below 1024 may be refused for lack of permission, which says nothing about their use.
        return result == 0 || errno != EADDRINUSE
    }

    static func next(from port: Int, isFree: (Int) -> Bool = isFree) -> Int {
        (port..<port + 100).first(where: isFree) ?? port
    }
}
