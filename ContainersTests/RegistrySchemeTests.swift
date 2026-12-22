import Testing
@testable import Containers

struct RegistrySchemeTests {
    @Test(arguments: ["localhost:5000/app", "localhost/app:1", "127.0.0.1:5000/team/app", "[::1]:5000/app"])
    func loopbackRegistriesUseHTTP(reference: String) {
        #expect(RegistryScheme.arguments(forReference: reference) == ["--scheme", "http"])
    }

    @Test(arguments: ["nginx", "localhost:5000", "ghcr.io/owner/app", "192.168.1.5:5000/app", "localhost.example.com/app", "127.0.0.1.example.com/app"])
    func everythingElseKeepsTheSecureDefault(reference: String) {
        #expect(RegistryScheme.arguments(forReference: reference).isEmpty)
    }

    @Test func loginMatchesTheBareServer() {
        #expect(RegistryScheme.arguments(forServer: "localhost:5000") == ["--scheme", "http"])
        #expect(RegistryScheme.arguments(forServer: "ghcr.io").isEmpty)
    }
}
