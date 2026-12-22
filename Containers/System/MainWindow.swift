import AppKit

/// Brings the one main window forward. Opening it through SwiftUI adds another each time.
@MainActor
enum MainWindow {
    static var current: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true && ($0.isVisible || $0.isMiniaturized) }
    }

    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let current {
            current.makeKeyAndOrderFront(nil)
        } else {
            // Like a click on the Dock icon, which opens the window again.
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
    }
}
