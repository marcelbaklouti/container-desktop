import SwiftUI

/// Names a container elsewhere in the app and leads to it.
struct ContainerLink: View {
    let container: Container
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Button {
            appModel.navigator.showContainer(container.id)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(container.isRunning ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(container.id)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show \(container.id) in Containers")
        .accessibilityValue(container.isRunning ? "Running" : "Stopped")
    }
}
