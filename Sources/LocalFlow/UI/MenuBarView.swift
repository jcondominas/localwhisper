import SwiftUI

struct MenuBarView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var transcription = TranscriptionManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var noteStore = NoteStore.shared
    @ObservedObject var dictationStore = DictationStore.shared
    @ObservedObject var emailFormatter = AntigravityEmailFormatter.shared

    @Environment(\.openWindow) private var openWindow
    @State private var copiedID: UUID?
    @State private var formattedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                    Text("LocalFlow")
                        .font(.headline)
                }
                Spacer()
                statusBadge
            }

            // Prominent button to open full Hub window
            Button {
                openHub(section: .home)
            } label: {
                HStack {
                    Label("Abrir panel de LocalFlow", systemImage: "macwindow")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(dictationStore.wordsToday) pal. hoy")
                        .font(.caption2)
                        .opacity(0.85)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

            // Permissions / model alert if missing
            if !settings.isModelInstalled || !permissions.microphoneGranted || !permissions.accessibilityGranted {
                VStack(alignment: .leading, spacing: 6) {
                    if !settings.isModelInstalled {
                        HStack {
                            Label(
                                settings.transcriptionEngine.isCohere
                                    ? "Falta entorno MLX (Cohere 2.0)"
                                    : "Falta modelo Whisper local",
                                systemImage: "arrow.down.circle.fill"
                            )
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Ajustes") {
                                openHubSettings(tab: .whisper)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    if !permissions.microphoneGranted {
                        HStack {
                            Label("Falta permiso de Micrófono", systemImage: "mic.slash.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Activar") {
                                permissions.requestMicrophone()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }
                    if !permissions.accessibilityGranted {
                        HStack {
                            Label("Falta Accesibilidad (Fn y pegado)", systemImage: "hand.raised.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Activar") {
                                permissions.requestAccessibility()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            // Dictation quick info + recent 3 dictations
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label("Últimos dictados", systemImage: "mic.fill")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(settings.hotkey.shortBadge)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                        .help("Dictado normal: \(settings.hotkey.displayName)")
                    if settings.emailHotkey != .disabled {
                        HStack(spacing: 2) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 8.5))
                            Text(settings.emailHotkey.shortBadge)
                                .font(.caption2.monospaced())
                        }
                        .foregroundStyle(.purple)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                        .help("Dictado Email IA: \(settings.emailHotkey.displayName)")
                    }
                }

                // Quick email tone switcher
                HStack(spacing: 6) {
                    Label("Tono email:", systemImage: "envelope.badge")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Tono email", selection: $settings.emailTone) {
                        ForEach(EmailTone.allCases) { tone in
                            Text(tone.shortName).tag(tone)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 132)
                }

                if dictationStore.entries.isEmpty {
                    Text(
                        settings.emailHotkey != .disabled
                            ? "\(settings.hotkey.shortBadge) para dictar · \(settings.emailHotkey.shortBadge) para dictar email ✨"
                            : "Mantén pulsado \(settings.hotkey.displayName) para dictar · Doble toque manos libres"
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 4) {
                        ForEach(dictationStore.entries.prefix(3)) { entry in
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.text)
                                        .font(.caption)
                                        .lineLimit(1)
                                    HStack(spacing: 4) {
                                        Text("\(entry.formattedTime) · \(entry.targetAppName)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        if entry.formattedAsEmail {
                                            Text("✨ Email")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.purple)
                                        }
                                    }
                                }
                                Spacer()
                                if emailFormatter.formattingEntryID == entry.id {
                                    ProgressView()
                                        .controlSize(.mini)
                                } else {
                                    Button {
                                        Task {
                                            do {
                                                _ = try await emailFormatter.formatHistoryEntry(entry, tone: settings.emailTone)
                                                formattedID = entry.id
                                                FloatingHUDController.shared.show(
                                                    .pasted(preview: "✉️ Email formateado y copiado"),
                                                    autoDismissAfter: 2.0
                                                )
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                                    if formattedID == entry.id { formattedID = nil }
                                                }
                                            } catch {
                                                FloatingHUDController.shared.show(
                                                    .error(message: error.localizedDescription),
                                                    autoDismissAfter: 3.5
                                                )
                                            }
                                        }
                                    } label: {
                                        Image(systemName: formattedID == entry.id ? "checkmark" : "sparkles")
                                            .font(.caption)
                                            .foregroundStyle(formattedID == entry.id ? .green : .purple)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(emailFormatter.formattingEntryID != nil)
                                    .help("Formatear como email (\(settings.emailTone.shortName)) y copiar")
                                }
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(entry.text, forType: .string)
                                    copiedID = entry.id
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                        if copiedID == entry.id { copiedID = nil }
                                    }
                                } label: {
                                    Image(systemName: copiedID == entry.id ? "checkmark" : "doc.on.doc")
                                        .font(.caption)
                                        .foregroundStyle(copiedID == entry.id ? .green : .secondary)
                                }
                                .buttonStyle(.borderless)
                                .help("Copiar dictado")
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 7)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }

            Divider()

            // Meeting recorder section
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Reuniones", systemImage: "person.2.wave.2.fill")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Toggle("Auto", isOn: $settings.autoRecordMeetings)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .help("Detectar automáticamente Slack, Google Meet, Zoom, Teams...")
                }

                if controller.meetingRecorder.isRecording {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Circle()
                                .fill(.red)
                                .frame(width: 8, height: 8)
                            Text("Grabando \(controller.meetingRecorder.currentAppName)")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(controller.meetingRecorder.formattedElapsed)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let warn = controller.meetingRecorder.statusWarning {
                            Text(warn)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        HStack {
                            Button("Detener y transcribir") {
                                Task { await controller.stopCurrentMeeting() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .controlSize(.small)

                            Button("Descartar") {
                                Task { await controller.cancelCurrentMeeting() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                } else if controller.meetingRecorder.isTranscribing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Transcribiendo reunión en local...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        Task { await controller.startManualMeeting() }
                    } label: {
                        Label("Grabar reunión manualmente", systemImage: "record.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !noteStore.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(noteStore.notes.prefix(2)) { note in
                            Button {
                                controller.selectedNoteID = note.id
                                openHub(section: .meetings)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(note.title)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                        Text("\(note.formattedDuration) · \(note.appName)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if note.summary != nil {
                                        Image(systemName: "sparkles")
                                            .font(.caption2)
                                            .foregroundStyle(.purple)
                                    }
                                }
                                .padding(.vertical, 3)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
            }

            Divider()

            // Footer quick links
            HStack(spacing: 6) {
                Button {
                    openHub(section: .meetings)
                } label: {
                    Label("Reuniones (\(noteStore.notes.count))", systemImage: "doc.text")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    openHubSettings(tab: .dictation)
                } label: {
                    Label("Ajustes", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Salir") {
                    TranscriptionManager.shared.stopAll()
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private var statusBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(transcription.isRunning ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(transcription.statusMessage)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func openHub(section: HubSection) {
        controller.selectedHubSection = section
        openWindow(id: "hub")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func openHubSettings(tab: SettingsTab) {
        controller.selectedSettingsTab = tab
        controller.selectedHubSection = .settings
        openWindow(id: "hub")
        NSApp.activate(ignoringOtherApps: true)
    }
}
