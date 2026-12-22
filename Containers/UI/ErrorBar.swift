import SwiftUI

extension View {
    /// Keeps an error in view below a form that is long enough to scroll.
    func errorBar(_ message: String?) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.bar)
                    .transition(NearbyTransition(y: 10))
            }
        }
        .appAnimation(message == nil)
        .onChange(of: message) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
    }
}

extension View {
    /// Keeps a command’s progress in view below the form that started it.
    func progressBar(_ run: CommandRun?, startingTitle: LocalizedStringKey, finishedTitle: LocalizedStringKey) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let run, run.hasStarted {
                CommandProgressView(run: run, startingTitle: startingTitle, finishedTitle: finishedTitle)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.bar)
                    .transition(NearbyTransition(y: 10))
            }
        }
        .appAnimation(run?.hasStarted == true)
    }
}
