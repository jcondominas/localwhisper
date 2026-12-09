import Foundation
import AppKit

/// Monitors the chosen modifier hotkey (Fn by default) for:
/// - Push-to-Talk: Hold key -> speak -> release to transcribe
/// - Hands-Free Toggle: Quick double-tap -> speak -> single tap to stop
/// - Combo protection: If another key is pressed while holding Fn (e.g. Fn+Delete), cancels dictation
/// - Escape key cancels active dictation
@MainActor
final class HotkeyMonitor {
    var onStartDictation: ((_ handsFree: Bool) -> Void)?
    var onStopDictation: (() -> Void)?
    var onCancelDictation: (() -> Void)?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyDownMonitor: Any?
    private var localKeyDownMonitor: Any?

    private var isHotkeyDown = false
    private var isRecording = false
    private var isHandsFree = false
    private var pressStartTime: Date?
    private var lastQuickTapTime: Date?
    private var usedAsCombo = false

    private let doubleTapWindow: TimeInterval = 0.38
    private let quickTapMaxDuration: TimeInterval = 0.28

    func start() {
        stop()

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor in
                self?.handleFlagsChanged(event)
            }
        }

        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor in
                self?.handleFlagsChanged(event)
            }
            return event
        }

        globalKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyDown(event)
            }
        }

        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyDown(event)
            }
            return event
        }
    }

    func stop() {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyDownMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyDownMonitor { NSEvent.removeMonitor(m) }
        globalFlagsMonitor = nil
        localFlagsMonitor = nil
        globalKeyDownMonitor = nil
        localKeyDownMonitor = nil
    }

    func resetState() {
        isRecording = false
        isHandsFree = false
        isHotkeyDown = false
        usedAsCombo = false
    }

    private func isTargetModifierActive(for option: HotkeyOption, flags: NSEvent.ModifierFlags) -> Bool {
        switch option {
        case .fnKey:
            return flags.contains(.function)
        case .rightOption:
            return flags.contains(.option)
        case .rightCommand:
            return flags.contains(.command)
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let option = AppSettings.shared.hotkey
        guard event.keyCode == option.keyCode else { return }

        let nowActive = isTargetModifierActive(for: option, flags: event.modifierFlags)

        if nowActive && !isHotkeyDown {
            // Key pressed down
            isHotkeyDown = true
            usedAsCombo = false
            pressStartTime = Date()

            if isRecording && isHandsFree {
                // Single tap stops hands-free dictation
                isRecording = false
                isHandsFree = false
                onStopDictation?()
                return
            }

            // Check for double-tap (starts hands-free)
            if let lastTap = lastQuickTapTime, Date().timeIntervalSince(lastTap) <= doubleTapWindow {
                lastQuickTapTime = nil
                isRecording = true
                isHandsFree = true
                onStartDictation?(true)
                return
            }

            // Start push-to-talk immediately for minimal latency
            isRecording = true
            isHandsFree = false
            onStartDictation?(false)

        } else if !nowActive && isHotkeyDown {
            // Key released
            isHotkeyDown = false
            let heldDuration = pressStartTime.map { Date().timeIntervalSince($0) } ?? 0
            pressStartTime = nil

            if usedAsCombo {
                usedAsCombo = false
                return
            }

            if isHandsFree {
                // Keep recording in hands-free mode after release
                return
            }

            if isRecording {
                isRecording = false
                if heldDuration < quickTapMaxDuration {
                    // Quick tap: cancel tiny capture and arm double-tap detection
                    lastQuickTapTime = Date()
                    onCancelDictation?()
                } else {
                    lastQuickTapTime = nil
                    onStopDictation?()
                }
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        // Escape cancels any active dictation
        if event.keyCode == 53 && isRecording {
            isRecording = false
            isHandsFree = false
            onCancelDictation?()
            return
        }

        // If user is holding Fn and presses another key (e.g. Fn+Delete, Fn+Arrow), cancel push-to-talk
        if isHotkeyDown && isRecording && !isHandsFree {
            usedAsCombo = true
            isRecording = false
            onCancelDictation?()
        }
    }
}
