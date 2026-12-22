import SwiftUI
import SwiftTerm

/// A shell that the `container` command opens, with a way to start over and one to go on in Terminal.
struct ShellView: View {
    let arguments: [String]
    @State private var session = 0
    @State private var hasEnded = false

    static func container(_ id: String) -> ShellView {
        ShellView(arguments: ["exec", "--interactive", "--tty", id, "sh", "-c", "command -v bash >/dev/null 2>&1 && exec bash || exec sh"])
    }

    static func machine(_ id: String) -> ShellView {
        ShellView(arguments: ["machine", "run", "--name", id])
    }

    var body: some View {
        VStack(spacing: 0) {
            ShellTerminal(arguments: arguments) { hasEnded = true }
                .id(session)
                // In line with what stands above it, and the scroller at the edge.
                .padding(.leading, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background(Color(nsColor: .textBackgroundColor))
            Divider()
            HStack(spacing: 14) {
                Text(hasEnded ? "The shell has ended" : "Shell").foregroundStyle(.secondary)
                Spacer()
                Button("Start Over", systemImage: "arrow.clockwise") {
                    hasEnded = false
                    session += 1
                }
                .help("Start a New Shell")
                Button("Open in Terminal", systemImage: "arrow.up.forward.app", action: openInTerminal)
                    .help("Open in Terminal")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: 38)
        }
    }

    /// A `.command` file opens in the terminal app the person has chosen for them. It removes itself first.
    private func openInTerminal() {
        guard let binary = ContainerCLI.locateBinary() else { return }
        let command = ShellQuoting.joined([binary.path] + arguments)
        let file = FileManager.default.temporaryDirectory.appending(path: "Shell-\(UUID().uuidString.prefix(8)).command")
        do {
            try "#!/bin/sh\nrm -f -- \"$0\"\nclear\nexec \(command)\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            NSApp.presentError(error)
        }
    }
}

private struct ShellTerminal: NSViewRepresentable {
    let arguments: [String]
    let onEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEnd: onEnd) }

    func makeNSView(context: Context) -> AdaptiveTerminalView {
        let terminal = AdaptiveTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        terminal.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        terminal.applyColors()
        terminal.processDelegate = context.coordinator
        guard let binary = ContainerCLI.locateBinary() else { return terminal }
        terminal.startProcess(executable: binary.path, args: arguments, environment: nil, execName: nil)
        terminal.focusWhenShown()
        return terminal
    }

    func updateNSView(_ nsView: AdaptiveTerminalView, context: Context) {}

    /// SwiftTerm's pending read keeps the process alive after the view is gone unless it is ended here.
    static func dismantleNSView(_ nsView: AdaptiveTerminalView, coordinator: Coordinator) {
        nsView.processDelegate = nil
        nsView.terminate()
    }

    final class Coordinator: LocalProcessTerminalViewDelegate {
        private let onEnd: () -> Void

        init(onEnd: @escaping () -> Void) { self.onEnd = onEnd }

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func processTerminated(source: TerminalView, exitCode: Int32?) { onEnd() }
    }
}

/// Light in light mode and dark in dark mode, with colors that can be read on either.
final class AdaptiveTerminalView: LocalProcessTerminalView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    func applyColors() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        effectiveAppearance.performAsCurrentDrawingAppearance {
            nativeBackgroundColor = Self.fixed(.textBackgroundColor)
            nativeForegroundColor = Self.fixed(.textColor)
            caretColor = Self.fixed(.systemGray)
            selectedTextBackgroundColor = Self.fixed(.selectedTextBackgroundColor)
        }
        installColors((isDark ? Self.darkPalette : Self.lightPalette).map { hex in
            Color(red: UInt16(hex >> 16 & 0xFF) * 257, green: UInt16(hex >> 8 & 0xFF) * 257, blue: UInt16(hex & 0xFF) * 257)
        })
    }

    /// SwiftTerm reads a color once, so it needs what the color is right now.
    private static func fixed(_ color: NSColor) -> NSColor { NSColor(cgColor: color.cgColor) ?? color }

    private static let lightPalette = [
        0x000000, 0xC41A16, 0x1E7F34, 0x8A6A00, 0x0B57D0, 0x9B2393, 0x0B7285, 0x8E8E93,
        0x6E6E73, 0xD70015, 0x248A3D, 0xA05A00, 0x0040DD, 0xAD3DA4, 0x0071A4, 0x1D1D1F,
    ]
    private static let darkPalette = [
        0x48484A, 0xFF6961, 0x5BD778, 0xFFD426, 0x409CFF, 0xDA8FFF, 0x5DE6FF, 0xC7C7CC,
        0x8E8E93, 0xFF8A80, 0x7CE38B, 0xFFE066, 0x70B7FF, 0xE3A9FF, 0x8BEFFF, 0xFFFFFF,
    ]

    /// Ready to type at once, unless someone is moving through a list with the keyboard.
    func focusWhenShown() {
        guard NSApp.currentEvent?.type != .keyDown else { return }
        Task { window?.makeFirstResponder(self) }
    }
}

struct MachineTerminalSheet: View {
    @Environment(\.dismiss) private var dismiss
    let machineID: String

    var body: some View {
        TitledSheet(Text("Shell"), subtitle: machineID) {
            ShellView.machine(machineID)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } }
                }
        }
        .frame(minWidth: 640, minHeight: 420)
    }
}
