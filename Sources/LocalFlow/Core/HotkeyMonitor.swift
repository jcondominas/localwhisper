import Foundation
import AppKit

enum DictationMode: Equatable {
    case normal
    case email
}

/// Monitors the chosen modifier hotkeys (Fn for normal dictation, plus optional dedicated
/// hotkey like Right Option for AI-formatted Email dictation):
/// - Push-to-Talk: Hold key -> speak -> release to transcribe
/// - Hands-Free Toggle: Quick double-tap -> speak -> single tap to stop
/// - Combo protection: If another key is pressed while holding the hotkey (e.g. Fn+Delete, Option+2), cancels dictation
/// - Escape key cancels active dictation
@MainActor
final class HotkeyMonitor {
    var onStartDictation: ((_ handsFree: Bool, _ mode: DictationMode) -> Void)?
    var onStopDictation: ((_ mode: DictationMode) -> Void)?
    var onCancelDictation: (() -> Void)?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyDownMonitor: Any?
    private var localKeyDownMonitor: Any?

    private var isHotkeyDown = false
    private var activeHotkeyOption: HotkeyOption?
    private var activeMode: DictationMode = .normal
    private var isRecording = false
    private var isHandsFree = false
    private var pressStartTime: Date?
    private var lastQuickTapTime: Date?
    private var lastQuickTapMode: DictationMode?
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
        activeHotkeyOption = nil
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

    private func matchMonitoredKey(keyCode: UInt16) -> (mode: DictationMode, option: HotkeyOption)? {
        let settings = AppSettings.shared
        let primary = settings.hotkey
        if keyCode == primary.keyCode {
            return (.normal, primary)
        }
        if let emailOpt = settings.emailHotkey.hotkeyOption,
           emailOpt != primary,
           keyCode == emailOpt.keyCode {
            return (.email, emailOpt)
        }
        return nil
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        guard let matched = matchMonitoredKey(keyCode: event.keyCode) else { return }

        let nowActive = isTargetModifierActive(for: matched.option, flags: event.modifierFlags)

        if nowActive && !isHotkeyDown {
            // Key pressed down
            isHotkeyDown = true
            activeHotkeyOption = matched.option
            usedAsCombo = false
            pressStartTime = Date()

            if isRecording && isHandsFree {
                // Single tap stops hands-free dictation (preserving its mode)
                let modeToStop = activeMode
                isRecording = false
                isHandsFree = false
                onStopDictation?(modeToStop)
                return
            }

            // Check for double-tap on the same key (starts hands-free in that mode)
            if let lastTap = lastQuickTapTime,
               lastQuickTapMode == matched.mode,
               Date().timeIntervalSince(lastTap) <= doubleTapWindow {
                lastQuickTapTime = nil
                lastQuickTapMode = nil
                isRecording = true
                isHandsFree = true
                activeMode = matched.mode
                onStartDictation?(true, matched.mode)
                return
            }

            // Start push-to-talk immediately for minimal latency
            isRecording = true
            isHandsFree = false
            activeMode = matched.mode
            onStartDictation?(false, matched.mode)

        } else if !nowActive && isHotkeyDown && activeHotkeyOption == matched.option {
            // Key released
            isHotkeyDown = false
            activeHotkeyOption = nil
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
                let finishedMode = activeMode
                isRecording = false
                if heldDuration < quickTapMaxDuration {
                    // Quick tap: cancel tiny capture and arm double-tap detection
                    lastQuickTapTime = Date()
                    lastQuickTapMode = finishedMode
                    onCancelDictation?()
                } else {
                    lastQuickTapTime = nil
                    lastQuickTapMode = nil
                    onStopDictation?(finishedMode)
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

        // If user is holding a dictation modifier and presses another key (e.g. Fn+Delete, Option+2), cancel push-to-talk
        if isHotkeyDown && isRecording && !isHandsFree {
            usedAsCombo = true
            isRecording = false
            onCancelDictation?()
        }
    }
}
