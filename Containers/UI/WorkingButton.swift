import SwiftUI

/// A button that says what it is doing while it works. It is always as wide as its longer title, so nothing beside
/// it moves under the pointer.
struct WorkingButton: View {
    let title: LocalizedStringKey
    let workingTitle: LocalizedStringKey
    let isWorking: Bool
    let role: ButtonRole?
    let action: () -> Void

    init(_ title: LocalizedStringKey, while workingTitle: LocalizedStringKey, isWorking: Bool, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.workingTitle = workingTitle
        self.isWorking = isWorking
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            ZStack {
                Text(title).opacity(isWorking ? 0 : 1)
                Text(workingTitle).opacity(isWorking ? 1 : 0)
            }
            .fades(on: isWorking)
        }
        .accessibilityLabel(isWorking ? workingTitle : title)
    }
}
