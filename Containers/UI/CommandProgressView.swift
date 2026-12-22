import SwiftUI

/// How a command is going: a bar while it runs, what went wrong, or a check mark. Its log stays one click away.
struct CommandProgressView: View {
    let run: CommandRun
    /// Shown until the command says what it is doing.
    let startingTitle: LocalizedStringKey
    let finishedTitle: LocalizedStringKey
    var showsDetails = true
    @State private var showsLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // As tall as the bar needs, so that finishing moves nothing.
            ZStack(alignment: .topLeading) {
                if run.isRunning {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            title.font(.headline)
                            Spacer()
                            if let detail = run.progress?.detail {
                                Text(detail)
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        ProgressView(value: run.progress?.fraction)
                            .progressViewStyle(.linear)
                            .appAnimation(run.progress?.fraction)
                    }
                    .transition(NearbyTransition())
                } else if let error = run.error {
                    Label {
                        Text(error).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                    .transition(NearbyTransition())
                } else if run.hasSucceeded {
                    Label {
                        Text(finishedTitle).font(.headline)
                    } icon: {
                        SuccessMark()
                    }
                    .transition(NearbyTransition())
                }
            }
            .frame(minHeight: 34, alignment: .top)
            .fades(on: run.isRunning)
            if showsDetails {
                DisclosureGroup("Details", isExpanded: $showsLog) {
                    CommandLogView(lines: run.lines)
                        .frame(height: 170)
                        .padding(.top, 4)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .disabled(run.lines.isEmpty)
            }
        }
        .accessibilityElement(children: .contain)
        .onChange(of: run.isRunning) { _, isRunning in
            if let error = run.error {
                AccessibilityNotification.Announcement(error).post()
            } else if !isRunning, run.hasSucceeded {
                AccessibilityNotification.Announcement(String(localized: "Finished")).post()
            }
        }
    }

    private var title: Text {
        if let progress = run.progress { Text(progress.title) } else { Text(startingTitle) }
    }
}

private struct CommandLogView: View {
    let lines: [LogLine]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(lines) { line in
                    Text(line.text)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(8)
        }
        .defaultScrollAnchor(.bottom)
        .background(.background.secondary, in: .rect(cornerRadius: 8))
    }
}

/// Drawn stroke by stroke, because it stands for something that took a while.
struct SuccessMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.green)
            .symbolEffect(.drawOn, isActive: !isDrawn && !reduceMotion)
            .onAppear { isDrawn = true }
    }
}
