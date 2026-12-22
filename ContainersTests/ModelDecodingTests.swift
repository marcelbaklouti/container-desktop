import Testing
import Foundation
@testable import Containers

struct ModelDecodingTests {

    @Test func networkDecodesFromRealJSON() throws {
        let json = """
        [{"configuration":{"creationDate":"2026-06-27T09:37:06Z","labels":{"com.apple.container.resource.role":"builtin"},"mode":"nat","name":"default","options":{},"plugin":"container-network-vmnet"},"id":"default","status":{"ipv4Gateway":"192.168.64.1","ipv4Subnet":"192.168.64.0/24","ipv6Subnet":"fde5:97ab:e9f1:c58::/64"}}]
        """
        let networks = try JSONDecoder().decode([Network].self, from: Data(json.utf8))
        let network = try #require(networks.first)
        #expect(network.id == "default")
        #expect(network.configuration.mode == "nat")
        #expect(network.configuration.plugin == "container-network-vmnet")
        #expect(network.status?.ipv4Subnet == "192.168.64.0/24")
    }

    @Test func containerDecodesFromLiveDaemon() async throws {
        let client = ContainerCLI()
        do {
            let containers = try await client.decode([Container].self, from: ["ls", "--all", "--format", "json"])
            if let demo = containers.first(where: { $0.id == "containers-demo" }) {
                #expect(demo.configuration.image.reference.contains("alpine"))
                #expect(demo.configuration.resources.cpus >= 1)
                #expect(demo.configuration.platform.os == "linux")
            }
        } catch RuntimeError.binaryNotFound, RuntimeError.daemonNotRunning {
        }
    }

    @Test func imageDecodesFromLiveDaemon() async throws {
        let client = ContainerCLI()
        do {
            let images = try await client.decode([ContainerImage].self, from: ["image", "ls", "--format", "json"])
            if let alpine = images.first(where: { $0.configuration.name.contains("alpine") }) {
                #expect(!alpine.configuration.descriptor.digest.isEmpty)
                #expect(!alpine.variants.isEmpty)
            }
        } catch RuntimeError.binaryNotFound, RuntimeError.daemonNotRunning {
        }
    }

    @Test func volumeDecodesFromLiveDaemon() async throws {
        let client = ContainerCLI()
        do {
            let volumes = try await client.decode([Volume].self, from: ["volume", "ls", "--format", "json"])
            for volume in volumes {
                #expect(!volume.configuration.format.isEmpty)
                #expect(volume.configuration.sizeInBytes != 0)
            }
        } catch RuntimeError.binaryNotFound, RuntimeError.daemonNotRunning {
        }
    }

    private func containerJSON(user: String, mounts: String = "[]") -> Data {
        Data("""
        [{"id":"web","configuration":{"id":"web","creationDate":"2026-12-22T00:00:00Z","image":{"reference":"docker.io/library/node:22","descriptor":{"digest":"sha256:x","mediaType":"application/vnd.oci.image.index.v1+json","size":1}},"initProcess":{"executable":"node","arguments":[],"environment":[],"workingDirectory":"/","terminal":false,"user":\(user)},"resources":{"cpus":1,"memoryInBytes":1073741824,"cpuOverhead":1},"networks":[],"publishedPorts":[],"mounts":\(mounts),"labels":{},"platform":{"architecture":"arm64","os":"linux"},"runtimeHandler":"container-runtime-linux","readOnly":false,"rosetta":false},"status":{"state":"running","networks":[]}}]
        """.utf8)
    }

    @Test(arguments: [
        (#"{"raw":{"userString":"node"}}"#, "node"),
        (#"{"raw":{"userString":""}}"#, nil),
        (#"{"id":{"uid":999,"gid":999}}"#, "999:999"),
        (#"{"id":{"uid":0,"gid":0}}"#, nil),
    ] as [(String, String?)])
    func containerDecodesEveryUserForm(user: String, expected: String?) throws {
        let containers = try JSONDecoder().decode([Container].self, from: containerJSON(user: user))
        #expect(containers.first?.configuration.initProcess.user.runArgument == expected)
    }

    @Test func bindMountDecodesUnderItsRuntimeName() throws {
        let mounts = #"[{"type":{"virtiofs":{}},"source":"/host/cfg","destination":"/etc/cfg","options":["ro"]}]"#
        let containers = try JSONDecoder().decode([Container].self, from: containerJSON(user: #"{"id":{"uid":0,"gid":0}}"#, mounts: mounts))
        #expect(containers.first?.configuration.mounts.first?.type.virtiofs != nil)
    }

    @Test func machineAndVolumeDecodeWithoutOptionalFields() throws {
        let machines = try JSONDecoder().decode([Machine].self, from: Data(#"[{"id":"m","status":"stopped","default":true,"cpus":4,"memory":1024}]"#.utf8))
        #expect(machines.first?.diskSize == nil)
        let volumes = try JSONDecoder().decode([Volume].self, from: Data(#"[{"id":"v","configuration":{"name":"v","driver":"local","format":"ext4","source":"/x","creationDate":"2026-12-22T00:00:00Z","labels":{}}}]"#.utf8))
        #expect(volumes.first?.configuration.sizeInBytes == nil)
    }

    @MainActor
    @Test func statsKeepReportingWhenOneContainerOmitsFields() {
        let store = ContainerStatsStore()
        store.ingest(#"[{"id":"full","cpuUsageUsec":10,"memoryUsageBytes":2048},{"id":"partial"}]"#)
        #expect(store.memory(for: "full") == 2048)
        #expect(store.samples["partial"] != nil)
        #expect(store.memory(for: "partial") == nil)
    }
}
