import SwiftUI

/// One button for the whole life of an image, like in the App Store: Get, then a ring that fills and stops
/// the download when clicked, then Run.
struct GetImageButton: View {
    @Environment(AppModel.self) private var appModel
    let reference: String
    let isLocal: Bool
    var platform = PullPlatform.automatic
    var isProminent = false
    let run: () -> Void

    private var download: ImageDownload? { appModel.downloads[reference] }

    var body: some View {
        // On top of each other, or the two would stand side by side while they change places.
        ZStack {
            if let download, download.run.isRunning {
                Button { appModel.downloads.dismiss(download) } label: { ring(download.run.progress?.fraction) }
                    .buttonStyle(PressableStyle())
                    .transition(NearbyTransition(scale: 0.9))
                    .help("Stop Downloading")
                    .accessibilityLabel("Stop Downloading \(reference)")
                    .accessibilityValue(download.run.progress?.fraction?.formatted(.percent.precision(.fractionLength(0))) ?? "")
            } else if isLocal || download?.run.hasSucceeded == true {
                capsule("Run", action: run)
                    .transition(NearbyTransition(scale: 0.9))
                    .accessibilityLabel("Run \(reference)")
            } else {
                capsule(download?.run.error == nil ? "Get" : "Try Again") { appModel.downloads.start(reference, platform: platform) }
                    .transition(NearbyTransition(scale: 0.9))
                    .accessibilityLabel("Get \(reference)")
            }
        }
        // The ring takes no less room than the word it replaces, so the text beside it doesn’t wrap differently.
        .frame(minWidth: isProminent ? 68 : 56, minHeight: isProminent ? 32 : 26)
        .fades(on: download?.run.isRunning)
        // Another version is another button. Stepping through the versions with the arrow keys changes it at once.
        .id(reference)
    }

    @ViewBuilder
    private func capsule(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        if isProminent {
            Button(action: action) { Text(title).fontWeight(.semibold).padding(.horizontal, 12) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        } else {
            Button(action: action) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func ring(_ fraction: Double?) -> some View {
        ZStack {
            if let fraction {
                Circle().stroke(.quaternary, lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .appAnimation(fraction)
                RoundedRectangle(cornerRadius: 1.5).fill(.tint).frame(width: 8, height: 8)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 24, height: 24)
        .contentShape(.circle)
    }
}
