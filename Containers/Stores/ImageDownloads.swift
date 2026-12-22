import Foundation
import Observation

enum PullPlatform: String, CaseIterable, Identifiable {
    case automatic
    case intel
    case all

    var id: String { rawValue }
}

extension CommandRun {
    /// Pulls an image; one published only for Intel is pulled as such when the platform is automatic.
    @discardableResult
    func pull(_ reference: String, platform: PullPlatform = .automatic) async -> Bool {
        let base = ["image", "pull", "--progress", "plain"] + RegistryScheme.arguments(forReference: reference)
        let intel = base + ["--platform", "linux/amd64", reference]
        switch platform {
        case .automatic:
            return await run(base + ["--platform", "linux/arm64", reference], fallback: intel) {
                $0.localizedCaseInsensitiveContains("unsupported platform")
            }
        case .intel: return await run(intel)
        case .all: return await run(base + [reference])
        }
    }
}

struct ImageDownload: Identifiable {
    let reference: String
    let platform: PullPlatform
    let run: CommandRun

    var id: String { reference }
}

/// Images being pulled. They keep going, and stay visible, after the sheet that started them closes.
@Observable
@MainActor
final class ImageDownloads {
    private(set) var items: [ImageDownload] = []

    subscript(reference: String) -> ImageDownload? {
        items.first { $0.reference == reference }
    }

    func start(_ reference: String, platform: PullPlatform) {
        if self[reference]?.run.isRunning == true { return }
        let download = ImageDownload(reference: reference, platform: platform, run: CommandRun())
        items.removeAll { $0.reference == reference || $0.run.hasSucceeded }
        items.append(download)
        Task {
            await download.run.pull(reference, platform: platform)
            if !download.run.hasSucceeded, download.run.error == nil { dismiss(download) }
        }
    }

    func dismiss(_ download: ImageDownload) {
        download.run.cancel()
        items.removeAll { $0.run === download.run }
    }
}
