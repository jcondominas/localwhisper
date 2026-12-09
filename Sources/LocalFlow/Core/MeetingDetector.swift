import Foundation
import AppKit
import CoreAudio
import CoreGraphics
import ApplicationServices

struct DetectedMeeting: Equatable {
    let appName: String
    let detail: String
    let sourceKey: String
}

/// Automatically detects when the user joins ANY meeting (spontaneous or scheduled) in:
/// Google Meet, Chrome/Arc/Safari/Brave/Edge web calls, Slack Huddle, Zoom, Teams, FaceTime, Discord, Webex, WhatsApp, Telegram.
///
/// Uses three native macOS signals with zero browser extensions:
/// 1. CoreAudio per-process audio activity (`kAudioHardwarePropertyProcessObjectList` + `kAudioProcessPropertyIsRunningInput`)
///    -> Knows the EXACT app (including `.helper` subprocesses like `com.google.Chrome.helper` and `com.tinyspeck.slackmacgap.helper`)
///    -> Excludes LocalFlow itself so recording/dictating NEVER blinds detection
///    -> Works even if Google Meet is in a background browser tab or Screen Recording permission is off!
/// 2. Accessibility window titles (`AXUIElement` — works without Screen Recording permission)
/// 3. On-screen window titles (`CGWindowListCopyWindowInfo`) + Zoom `CptHost`
@MainActor
final class MeetingDetector: ObservableObject {
    @Published var currentMeeting: DetectedMeeting?

    var onMeetingStarted: ((DetectedMeeting) -> Void)?
    var onMeetingEnded: ((DetectedMeeting) -> Void)?

    private var timer: Timer?
    private var activeMeeting: DetectedMeeting?
    private var candidateMeeting: DetectedMeeting?
    private var candidateHits = 0
    private var absenceHits = 0
    private var dismissedSourceKey: String?

    private struct AudioProcessInfo {
        let pid: pid_t
        let bundleID: String
        let isRunningInput: Bool
        let isRunningOutput: Bool
    }

    private struct WindowInfo {
        let ownerName: String
        let title: String
        let bundleID: String?
    }

    private let browserPrefixes: [(prefix: String, label: String)] = [
        ("com.google.Chrome", "Chrome"),
        ("org.chromium.Chromium", "Chromium"),
        ("com.apple.Safari", "Safari"),
        ("com.apple.WebKit", "Safari"),
        ("company.thebrowser.Browser", "Arc"),
        ("company.thebrowser.dia", "Dia"),
        ("com.brave.Browser", "Brave"),
        ("com.microsoft.edgemac", "Edge"),
        ("org.mozilla.firefox", "Firefox"),
        ("app.zen-browser.zen", "Zen"),
        ("com.operasoftware.Opera", "Opera"),
        ("com.vivaldi.Vivaldi", "Vivaldi")
    ]

    private let directMeetingApps: [(prefix: String, name: String)] = [
        ("com.tinyspeck.slackmacgap", "Slack Huddle"),
        ("us.zoom.xos", "Zoom"),
        ("com.microsoft.teams", "Microsoft Teams"),
        ("com.apple.FaceTime", "FaceTime"),
        ("com.apple.avconferenced", "FaceTime"),
        ("com.hnc.Discord", "Discord"),
        ("Cisco-Systems.Spark", "Webex"),
        ("net.whatsapp.WhatsApp", "WhatsApp"),
        ("ru.keepcoder.Telegram", "Telegram")
    ]

    func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Call when user manually cancels an auto-started meeting so we don't immediately re-trigger for the same call.
    func dismissCurrentMeeting() {
        if let m = activeMeeting ?? currentMeeting {
            dismissedSourceKey = m.sourceKey
        }
        activeMeeting = nil
        currentMeeting = nil
        candidateMeeting = nil
        candidateHits = 0
        absenceHits = 0
    }

    private func poll() {
        guard AppSettings.shared.autoRecordMeetings else {
            if activeMeeting != nil {
                activeMeeting = nil
                currentMeeting = nil
            }
            return
        }

        let detected = detectNow()

        if let detected {
            if dismissedSourceKey == detected.sourceKey {
                return
            }
            absenceHits = 0

            if activeMeeting == nil {
                if candidateMeeting?.sourceKey == detected.sourceKey {
                    candidateHits += 1
                } else {
                    candidateMeeting = detected
                    candidateHits = 1
                }

                // Require 2 consecutive polls (~4 seconds) to avoid brief accidental mic triggers
                if candidateHits >= 2 {
                    activeMeeting = detected
                    currentMeeting = detected
                    candidateMeeting = nil
                    candidateHits = 0
                    NSLog("[LocalFlow] Auto-detected meeting started: %@ (%@)", detected.appName, detected.detail)
                    onMeetingStarted?(detected)
                }
            }
        } else {
            candidateMeeting = nil
            candidateHits = 0

            if let running = activeMeeting {
                absenceHits += 1
                // Wait ~12 seconds (6 polls) of continuous absence before ending the meeting
                if absenceHits >= 6 {
                    activeMeeting = nil
                    currentMeeting = nil
                    absenceHits = 0
                    dismissedSourceKey = nil
                    NSLog("[LocalFlow] Auto-detected meeting ended: %@", running.appName)
                    onMeetingEnded?(running)
                }
            } else {
                dismissedSourceKey = nil
            }
        }
    }

    private func detectNow() -> DetectedMeeting? {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let audioProcesses = Self.queryAudioProcesses().filter { proc in
            proc.pid != myPID &&
            !proc.bundleID.hasPrefix("com.localflow.app")
        }

        let micProcesses = audioProcesses.filter { $0.isRunningInput }
        let windows = Self.allBrowserAndMeetingWindows()
        let runningApps = NSWorkspace.shared.runningApplications

        // 1. Direct meeting apps actively using the microphone (exact per-process match!)
        for proc in micProcesses {
            for app in directMeetingApps {
                if proc.bundleID.hasPrefix(app.prefix) {
                    return DetectedMeeting(
                        appName: app.name,
                        detail: "Micrófono activo en \(app.name)",
                        sourceKey: app.prefix
                    )
                }
            }
        }

        // 2. Browser actively using the microphone (Google Meet, Zoom Web, Teams Web, Whereby, Slack Web, etc.)
        // Works even for spontaneous Google Meets, background tabs, or without Screen Recording permission!
        // Note: We NEVER trigger on a browser window title alone when mic is inactive (prevents false triggers on
        // pre-join lobbies, "You left the meeting" tabs, or unrelated tab titles).
        for proc in micProcesses {
            if let browser = browserPrefixes.first(where: { proc.bundleID.hasPrefix($0.prefix) }) {
                let browserWindows = windows.filter { win in
                    win.bundleID.map { $0.hasPrefix(browser.prefix) } ?? false
                }
                let webName = Self.inferWebMeetingName(from: browserWindows, fallbackBrowser: browser.label)
                return DetectedMeeting(
                    appName: webName,
                    detail: "Llamada activa en \(browser.label)",
                    sourceKey: "browser:\(browser.label)"
                )
            }
        }

        // 3. Fallback window-based detection ONLY for native dedicated apps (Zoom CptHost & explicit Slack Huddle window)
        let runningBundleIDs = Set(runningApps.compactMap(\.bundleIdentifier))
        if runningBundleIDs.contains("us.zoom.xos") {
            let hasCptHost = runningApps.contains { ($0.localizedName ?? "").lowercased().contains("cpthost") }
            if hasCptHost {
                return DetectedMeeting(appName: "Zoom", detail: "Reunión de Zoom", sourceKey: "us.zoom.xos")
            }
            if let zoomWin = windows.first(where: {
                $0.ownerName.lowercased().contains("zoom") &&
                ($0.title.localizedCaseInsensitiveContains("zoom meeting") ||
                 $0.title.localizedCaseInsensitiveContains("zoom webinar"))
            }) {
                return DetectedMeeting(appName: "Zoom", detail: zoomWin.title, sourceKey: "us.zoom.xos")
            }
        }

        if runningBundleIDs.contains("com.tinyspeck.slackmacgap") {
            if let huddleWin = windows.first(where: {
                $0.ownerName.lowercased().contains("slack") &&
                ($0.title.localizedCaseInsensitiveContains("huddle") ||
                 $0.title.localizedCaseInsensitiveContains("junta"))
            }) {
                return DetectedMeeting(appName: "Slack Huddle", detail: huddleWin.title, sourceKey: "com.tinyspeck.slackmacgap")
            }
        }

        return nil
    }

    private static func inferWebMeetingName(from windows: [WindowInfo], fallbackBrowser: String) -> String {
        for win in windows {
            let lower = win.title.lowercased()
            if lower.contains("google meet") ||
               lower.contains("meet - ") ||
               lower.contains("meet – ") ||
               lower.contains("meet:") ||
               lower.range(of: #"\b[a-z]{3}-[a-z]{4}-[a-z]{3}\b"#, options: .regularExpression) != nil {
                return "Google Meet"
            }
            if lower.contains("zoom") { return "Zoom Web" }
            if lower.contains("microsoft teams") || lower.contains("teams") { return "Microsoft Teams" }
            if lower.contains("huddle") || lower.contains("slack") { return "Slack Huddle" }
            if lower.contains("whereby") { return "Whereby" }
            if lower.contains("jitsi") { return "Jitsi Meet" }
            if lower.contains("discord") { return "Discord" }
            if lower.contains("gather") { return "Gather" }
        }
        return "Llamada (\(fallbackBrowser))"
    }

    // MARK: - CoreAudio Per-Process API (macOS 14.2+)

    private static func queryAudioProcesses() -> [AudioProcessInfo] {
        var listAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddr, 0, nil, &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddr, 0, nil, &dataSize, &objects
        ) == noErr else {
            return []
        }

        var results: [AudioProcessInfo] = []
        results.reserveCapacity(count)

        for obj in objects {
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(obj, &pidAddr, 0, nil, &pidSize, &pid)

            var bidRef: Unmanaged<CFString>?
            var bidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(obj, &bidAddr, 0, nil, &bidSize, &bidRef)
            let bundleID = (bidRef?.takeRetainedValue() as String?) ?? ""

            var isInput: UInt32 = 0
            var inSize = UInt32(MemoryLayout<UInt32>.size)
            var inAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(obj, &inAddr, 0, nil, &inSize, &isInput)

            var isOutput: UInt32 = 0
            var outSize = UInt32(MemoryLayout<UInt32>.size)
            var outAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(obj, &outAddr, 0, nil, &outSize, &isOutput)

            results.append(AudioProcessInfo(
                pid: pid,
                bundleID: bundleID,
                isRunningInput: isInput != 0,
                isRunningOutput: isOutput != 0
            ))
        }

        return results
    }

    // MARK: - Window Titles (CGWindow + Accessibility AXUIElement fallback)

    private static func allBrowserAndMeetingWindows() -> [WindowInfo] {
        var collected: [WindowInfo] = []

        var pidToBundle: [pid_t: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let bid = app.bundleIdentifier {
                pidToBundle[app.processIdentifier] = bid
            }
        }

        // 1. CGWindowList (fast; populated when Screen Recording is granted)
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for dict in list {
                let owner = (dict[kCGWindowOwnerName as String] as? String) ?? ""
                let title = (dict[kCGWindowName as String] as? String) ?? ""
                let pid = (dict[kCGWindowOwnerPID as String] as? pid_t) ?? 0
                if !title.isEmpty {
                    collected.append(WindowInfo(ownerName: owner, title: title, bundleID: pidToBundle[pid]))
                }
            }
        }

        // 2. Accessibility AXUIElement titles for running browsers/Slack/Zoom (works even WITHOUT Screen Recording!)
        if AXIsProcessTrusted() {
            let interestedPrefixes = [
                "com.google.Chrome", "com.apple.Safari", "company.thebrowser",
                "com.brave.Browser", "com.microsoft.edgemac", "org.mozilla.firefox",
                "com.tinyspeck.slackmacgap", "us.zoom.xos"
            ]
            for app in NSWorkspace.shared.runningApplications {
                guard let bid = app.bundleIdentifier,
                      interestedPrefixes.contains(where: { bid.hasPrefix($0) }) else { continue }
                let axApp = AXUIElementCreateApplication(app.processIdentifier)
                var windowsRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                      let axWindows = windowsRef as? [AXUIElement] else { continue }

                for win in axWindows.prefix(6) {
                    var titleRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
                       let title = titleRef as? String, !title.isEmpty {
                        collected.append(WindowInfo(
                            ownerName: app.localizedName ?? "",
                            title: title,
                            bundleID: bid
                        ))
                    }
                }
            }
        }

        return collected
    }
}
