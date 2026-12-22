import SwiftUI

/// The app's three ways to move. All are over before anyone has to wait for them, and all can turn around halfway.
extension Animation {
    /// Words and symbols that take each other's place. Fast at first, so a click is answered at once.
    static let swap = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.18)
    /// Rows, bars and numbers that go from one place or value to another.
    static let settle = Animation.smooth(duration: 0.25)
    /// One page that gives way to another.
    static let page = Animation.smooth(duration: 0.3)
    /// What leaves is gone before what arrives can be read, so the two never show through each other.
    fileprivate static let leave = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
    fileprivate static let arrive = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22).delay(0.05)
}

extension View {
    /// Moves to the new state. With Reduce Motion on, it is simply there.
    func appAnimation<V: Equatable>(_ value: V, _ animation: Animation = .settle) -> some View {
        modifier(AppAnimationModifier(value: value, animation: animation))
    }

    /// Fades between two states in the same place. Nothing moves, so Reduce Motion keeps it.
    func fades<V: Equatable>(on value: V) -> some View {
        animation(.swap, value: value)
    }

    /// Animates changes to a list, but not its first content: rows that slide in one by one move those below them,
    /// and the list can end up scrolled.
    func listAnimation<V: Equatable>(_ value: V, hasLoaded: Bool) -> some View {
        id(hasLoaded).transition(.identity).appAnimation(value)
    }
}

private struct AppAnimationModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: V
    let animation: Animation

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

/// Arrives from close by while it fades in, and leaves the same way. With Reduce Motion on, it only fades.
struct NearbyTransition: Transition {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(NearbyModifier(isAway: !phase.isIdentity, x: x, y: y, scale: scale))
    }
}

/// The two ends of a `NearbyTransition`, for what stays in place while something else covers it.
struct NearbyModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isAway: Bool
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1

    func body(content: Content) -> some View {
        let moves = isAway && !reduceMotion
        content
            .scaleEffect(moves ? scale : 1)
            .offset(x: moves ? x : 0, y: moves ? y : 0)
            .animation(isAway ? .leave : .arrive) { $0.opacity(isAway ? 0 : 1) }
    }
}

/// Gives a little under the pointer, so a press is felt before anything has happened.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(configuration.isPressed ? .leave : .swap, value: configuration.isPressed)
    }
}

extension View {
    /// Brings the one selected item of a list into view, so an item chosen elsewhere (Go To, a link, a new item)
    /// is never selected out of sight. A row that is already visible stays where it is.
    func showsSelection(_ selection: Set<String>, hasLoaded: Bool) -> some View {
        ScrollViewReader { proxy in
            onChange(of: hasLoaded && selection.count == 1 ? selection.first : nil, initial: true) { _, id in
                guard let id else { return }
                Task { proxy.scrollTo(id) }
            }
        }
    }
}
