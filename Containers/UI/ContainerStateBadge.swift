import SwiftUI

/// A container’s state in one word. A working container is always “Running”: whether it has a health check only
/// matters once the check fails.
struct ContainerStateBadge: View {
    let container: Container
    @Environment(AppModel.self) private var appModel
    @Environment(ContainerStore.self) private var store

    var body: some View {
        let state = Self.state(of: container, appModel: appModel, transition: store.pendingTransitions[container.id])
        StatusBadge(text: LocalizedStringKey(state.text), tint: state.tint, isBusy: state.isBusy)
    }

    struct State {
        let text: String
        let tint: Color
        var isBusy = false
    }

    static func state(of container: Container, appModel: AppModel, transition: ContainerTransition?) -> State {
        switch transition {
        case .starting: return State(text: String(localized: "Starting…"), tint: .blue, isBusy: true)
        case .stopping: return State(text: String(localized: "Stopping…"), tint: .orange, isBusy: true)
        case .restarting: return State(text: String(localized: "Restarting…"), tint: .blue, isBusy: true)
        case nil: break
        }
        if appModel.restarts.isRestarting(container.id) {
            return State(text: String(localized: "Restarting…"), tint: .orange, isBusy: true)
        }
        guard container.isRunning else {
            let state = container.status?.state ?? "stopped"
            guard state == "stopped" else { return State(text: state.capitalized, tint: .orange) }
            if let exit = appModel.restarts.exits[container.id], !exit.wasRequested, exit.code != 0 {
                return State(text: String(localized: "Failed"), tint: .red)
            }
            if appModel.restarts.exits[container.id]?.isFinished == true {
                return State(text: String(localized: "Finished"), tint: .gray)
            }
            return State(text: String(localized: "Stopped"), tint: .gray)
        }
        switch appModel.health.states[container.id] {
        case .unhealthy: return State(text: String(localized: "Not Responding"), tint: .red)
        case .starting where isNew(container): return State(text: String(localized: "Starting…"), tint: .blue, isBusy: true)
        case .healthy, .starting, nil: return State(text: String(localized: "Running"), tint: .green)
        }
    }

    /// Checks start over with the app, so a container that has been up for long isn’t starting just because its first check is still out.
    private static func isNew(_ container: Container) -> Bool {
        guard let started = container.status?.startedDate.flatMap(DateText.date) else { return false }
        return Date.now.timeIntervalSince(started) < max(container.healthCheck?.startPeriod ?? 0, 60)
    }
}
