import SwiftUI
import AppKit
import Combine
import UserNotifications

enum SettingsTab: String, CaseIterable, Identifiable {
    case dictation = "Dictado"
    case whisper = "Motor IA"
    case meetings = "Reuniones & IA"
    case permissions = "Permisos"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dictation: return "mic.fill"
        case .whisper: return "cpu"
        case .meetings: return "sparkles"
        case .permissions: return "lock.shield"
        }
    }
}

@MainActor
final class AppController: ObservableObject {
    static let shared = AppController()

    @Published var lastDictatedText: String = ""
    @Published var selectedNoteID: UUID?
    @Published var selectedSettingsTab: SettingsTab = .dictation
    @Published var selectedHubSection: HubSection = .home

    /// Hook registered by HubWindowView/MenuBarView so clicking the Dock icon or launching via Spotlight reopens the Hub window
    var openHubWindowAction: (() -> Void)?

    let dictationRecorder = DictationRecorder()
    let meetingRecorder = MeetingRecorder()
    let meetingDetector = MeetingDetector()
    let hotkeyMonitor = HotkeyMonitor()

    private var cancellables = Set<AnyCancellable>()
    private var isStarted = false
    private var pendingTargetAppName: String = "macOS"
    private var currentMeetingWasAuto = false

    private init() {
        selectedNoteID = NoteStore.shared.notes.first?.id
        lastDictatedText = DictationStore.shared.entries.first?.text ?? ""
    }

    func bootstrap() {
        guard !isStarted else { return }
        isStarted = true

        // Forward mic audio levels to floating HUD
        dictationRecorder.$audioLevel
            .receive(on: RunLoop.main)
            .sink { level in
                FloatingHUDController.shared.audioLevel = level
            }
            .store(in: &cancellables)

        // Update floating HUD timer during meeting recording
        meetingRecorder.$elapsedSeconds
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.meetingRecorder.isRecording, !self.dictationRecorder.isRecording else { return }
                FloatingHUDController.shared.show(
                    .meetingRecording(
                        appName: self.meetingRecorder.currentAppName,
                        elapsed: self.meetingRecorder.formattedElapsed
                    )
                )
            }
            .store(in: &cancellables)

        FloatingHUDController.shared.onStopMeeting = { [weak self] in
            Task { @MainActor in
                await self?.stopCurrentMeeting()
            }
        }

        // Wire Hotkeys -> Dictation (Normal & Email AI mode)
        hotkeyMonitor.onStartDictation = { [weak self] handsFree, mode in
            self?.beginDictation(handsFree: handsFree, mode: mode)
        }
        hotkeyMonitor.onStopDictation = { [weak self] mode in
            Task { @MainActor in
                await self?.finishDictation(mode: mode)
            }
        }
        hotkeyMonitor.onCancelDictation = { [weak self] in
            self?.cancelDictation()
        }
        hotkeyMonitor.start()

        // Re-register global hotkey monitor automatically as soon as Accessibility permission is granted
        PermissionsManager.shared.$accessibilityGranted
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] granted in
                if granted {
                    self?.hotkeyMonitor.start()
                }
            }
            .store(in: &cancellables)

        // Wire Automatic Meeting Detection
        meetingDetector.onMeetingStarted = { [weak self] detected in
            Task { @MainActor in
                await self?.handleAutoMeetingStarted(detected)
            }
        }
        meetingDetector.onMeetingEnded = { [weak self] _ in
            Task { @MainActor in
                await self?.stopCurrentMeeting()
            }
        }
        meetingDetector.start()

        // Warm up active local transcription server (Whisper Metal or Cohere MLX) on startup
        Task {
            await TranscriptionManager.shared.startActiveEngine()
        }

        requestNotificationsIfBundled()
    }

    // MARK: - Fn / Email Dictation Flow

    private func beginDictation(handsFree: Bool, mode: DictationMode) {
        guard AppSettings.shared.isModelInstalled else {
            let msg = AppSettings.shared.transcriptionEngine.isCohere
                ? "Instala primero el entorno MLX de Cohere en Ajustes → Motor IA"
                : "Descarga primero el modelo Whisper en Ajustes → Motor IA"
            FloatingHUDController.shared.show(.error(message: msg), autoDismissAfter: 3.0)
            hotkeyMonitor.resetState()
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? "macOS"
        pendingTargetAppName = frontApp

        do {
            _ = try dictationRecorder.startRecording()
            FloatingHUDController.shared.show(.listening(handsFree: handsFree, isEmailMode: mode == .email))
        } catch {
            FloatingHUDController.shared.show(.error(message: error.localizedDescription), autoDismissAfter: 3.0)
            hotkeyMonitor.resetState()
        }
    }

    private func finishDictation(mode: DictationMode) async {
        guard let result = dictationRecorder.stopRecording() else {
            restoreHUDIfMeetingActive()
            return
        }
        defer { try? FileManager.default.removeItem(at: result.url) }

        if result.duration < 0.30 {
            restoreHUDIfMeetingActive()
            return
        }

        FloatingHUDController.shared.show(.transcribing)
        let targetApp = pendingTargetAppName

        do {
            let rawText = try await TranscriptionManager.shared.transcribeDictation(wavURL: result.url)
            let text = VocabularyStore.shared.applyPostProcessing(to: rawText)
            if text.isEmpty {
                restoreHUDIfMeetingActive()
                return
            }

            if mode == .email {
                let providerName = AppSettings.shared.aiProvider.shortName
                FloatingHUDController.shared.show(.formattingEmail(providerName: providerName))
                AntigravityEmailFormatter.shared.isFormattingLiveDictation = true
                defer { AntigravityEmailFormatter.shared.isFormattingLiveDictation = false }

                do {
                    let formattedEmail = try await AntigravityEmailFormatter.shared.formatEmail(
                        rawText: text,
                        targetAppName: targetApp
                    )
                    self.lastDictatedText = formattedEmail
                    DictationStore.shared.record(
                        text: formattedEmail,
                        durationSeconds: result.duration,
                        targetAppName: targetApp,
                        isEmailFormatted: true,
                        rawText: text
                    )
                    TextInjector.shared.inject(formattedEmail, keepInClipboard: AppSettings.shared.keepInClipboard)
                    FloatingHUDController.shared.show(.pasted(preview: "✉️ \(formattedEmail)"), autoDismissAfter: 2.2)
                } catch {
                    NSLog("[LocalFlow] Formateo de email con %@ falló: %@", providerName, error.localizedDescription)
                    // Graceful fallback: never lose the user's dictated text
                    self.lastDictatedText = text
                    DictationStore.shared.record(text: text, durationSeconds: result.duration, targetAppName: targetApp)
                    TextInjector.shared.inject(text, keepInClipboard: AppSettings.shared.keepInClipboard)
                    FloatingHUDController.shared.show(
                        .error(message: "Error \(providerName) (pegado original): \(error.localizedDescription)"),
                        autoDismissAfter: 4.0
                    )
                }
            } else {
                self.lastDictatedText = text
                DictationStore.shared.record(text: text, durationSeconds: result.duration, targetAppName: targetApp)
                TextInjector.shared.inject(text, keepInClipboard: AppSettings.shared.keepInClipboard)
                FloatingHUDController.shared.show(.pasted(preview: text), autoDismissAfter: 1.8)
            }

            if meetingRecorder.isRecording {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                    self?.restoreHUDIfMeetingActive()
                }
            }
        } catch {
            FloatingHUDController.shared.show(.error(message: error.localizedDescription), autoDismissAfter: 3.5)
        }
    }

    private func cancelDictation() {
        dictationRecorder.cancelRecording()
        restoreHUDIfMeetingActive()
    }

    // MARK: - Meeting Recording Flow

    private func handleAutoMeetingStarted(_ detected: DetectedMeeting) async {
        guard !meetingRecorder.isRecording && !meetingRecorder.isTranscribing else { return }
        guard AppSettings.shared.isModelInstalled else { return }

        do {
            currentMeetingWasAuto = true
            try await meetingRecorder.startMeeting(appName: detected.appName)
            FloatingHUDController.shared.show(.meetingRecording(appName: detected.appName, elapsed: "00:00"))
            sendNotification(title: "Grabando \(detected.appName)", body: "LocalFlow detectó la reunión y está grabando en local.")
        } catch {
            currentMeetingWasAuto = false
            FloatingHUDController.shared.show(.error(message: error.localizedDescription), autoDismissAfter: 3.5)
        }
    }

    func startManualMeeting() async {
        guard !meetingRecorder.isRecording else { return }
        do {
            currentMeetingWasAuto = false
            try await meetingRecorder.startMeeting(appName: "Reunión")
            FloatingHUDController.shared.show(.meetingRecording(appName: "Reunión", elapsed: "00:00"))
        } catch {
            FloatingHUDController.shared.show(.error(message: error.localizedDescription), autoDismissAfter: 3.5)
        }
    }

    func stopCurrentMeeting() async {
        guard meetingRecorder.isRecording else { return }
        let appName = meetingRecorder.currentAppName
        let wasAuto = currentMeetingWasAuto
        currentMeetingWasAuto = false
        FloatingHUDController.shared.show(.meetingTranscribing(appName: appName))

        do {
            let note = try await meetingRecorder.stopAndTranscribe(discardIfEmpty: wasAuto)
            if let note {
                self.selectedNoteID = note.id

                let hasTranscript = !note.transcriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if AppSettings.shared.autoSummarizeMeetings && hasTranscript {
                    if !dictationRecorder.isRecording {
                        FloatingHUDController.shared.show(.meetingSummarizing(appName: note.appName))
                    }
                    do {
                        _ = try await AntigravitySummarizer.shared.summarize(note: note)
                        if !dictationRecorder.isRecording {
                            FloatingHUDController.shared.show(.pasted(preview: "Resumen listo: \(note.title)"), autoDismissAfter: 3.0)
                        }
                        sendNotification(
                            title: "Resumen listo: \(note.appName)",
                            body: "La transcripción y el resumen de \(note.title) ya están guardados en Notas."
                        )
                    } catch {
                        NSLog("[LocalFlow] Auto-resumen falló: %@", error.localizedDescription)
                        if !dictationRecorder.isRecording {
                            FloatingHUDController.shared.show(.pasted(preview: "Nota guardada (sin resumen auto)"), autoDismissAfter: 3.0)
                        }
                        sendNotification(
                            title: "Reunión transcrita: \(note.appName)",
                            body: "Nota guardada, pero el resumen automático falló: \(error.localizedDescription)"
                        )
                    }
                } else {
                    if !dictationRecorder.isRecording {
                        FloatingHUDController.shared.show(.pasted(preview: "Nota guardada: \(note.title)"), autoDismissAfter: 3.0)
                    }
                    sendNotification(
                        title: "Reunión transcrita: \(note.appName)",
                        body: "Lista en Notas de LocalFlow para resumir con \(AppSettings.shared.aiProvider.shortName)."
                    )
                }
            } else {
                FloatingHUDController.shared.hide()
            }
        } catch {
            FloatingHUDController.shared.show(.error(message: error.localizedDescription), autoDismissAfter: 4.0)
        }
    }

    func cancelCurrentMeeting() async {
        meetingDetector.dismissCurrentMeeting()
        await meetingRecorder.cancelMeeting()
        FloatingHUDController.shared.hide()
    }

    private func restoreHUDIfMeetingActive() {
        if meetingRecorder.isRecording {
            FloatingHUDController.shared.show(
                .meetingRecording(appName: meetingRecorder.currentAppName, elapsed: meetingRecorder.formattedElapsed)
            )
        } else {
            FloatingHUDController.shared.hide()
        }
    }

    // MARK: - Notifications

    private func requestNotificationsIfBundled() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendNotification(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            AppController.shared.bootstrap()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            if !flag {
                AppController.shared.openHubWindowAction?()
            }
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.title == "LocalFlow" {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar for Fn dictation & automatic meeting recording when the Hub window is closed
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Must stop child servers synchronously before the app exits, otherwise they become orphans
        MainActor.assumeIsolated {
            TranscriptionManager.shared.stopAll()
        }
    }
}

@main
struct LocalFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @ObservedObject var controller = AppController.shared
    @ObservedObject var meetingRecorder = AppController.shared.meetingRecorder
    @ObservedObject var dictationRecorder = AppController.shared.dictationRecorder

    var body: some Scene {
        Window("LocalFlow", id: "hub") {
            HubWindowView(controller: controller)
        }
        .defaultSize(width: 1060, height: 680)

        MenuBarExtra {
            MenuBarView(controller: controller)
        } label: {
            if meetingRecorder.isRecording {
                Label("Grabando", systemImage: "record.circle.fill")
            } else if dictationRecorder.isRecording {
                Label("Escuchando", systemImage: "waveform")
            } else {
                Label("LocalFlow", systemImage: "waveform.circle")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
