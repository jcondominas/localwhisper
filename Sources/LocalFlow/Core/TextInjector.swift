import Foundation
import AppKit
import CoreGraphics

@MainActor
final class TextInjector {
    static let shared = TextInjector()

    /// Copies text to clipboard and pastes it into the currently focused input via Cmd+V.
    func inject(_ text: String, keepInClipboard: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        let previousString = keepInClipboard ? nil : pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.setString(trimmed, forType: .string)

        // Small delay so pasteboard settles before Cmd+V is synthesized
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            Self.sendCommandV()

            if !keepInClipboard, let prev = previousString {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                    pasteboard.clearContents()
                    pasteboard.setString(prev, forType: .string)
                }
            }
        }
    }

    private static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKeyCode: CGKeyCode = 9 // kVK_ANSI_V

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cgAnnotatedSessionEventTap)
        keyUp.post(tap: .cgAnnotatedSessionEventTap)
    }
}
