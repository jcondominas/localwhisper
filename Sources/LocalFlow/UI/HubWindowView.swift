import SwiftUI
import AppKit

enum HubSection: String, CaseIterable, Identifiable {
    case home = "Inicio"
    case meetings = "Reuniones"
    case dictionary = "Diccionario"
    case snippets = "Snippets"
    case insights = "Estadísticas"
    case settings = "Ajustes"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .meetings: return "person.2.wave.2.fill"
        case .dictionary: return "character.book.closed.fill"
        case .snippets: return "text.badge.plus"
        case .insights: return "chart.bar.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Main desktop Hub window.
struct HubWindowView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var transcription = TranscriptionManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var noteStore = NoteStore.shared
    @ObservedObject var dictationStore = DictationStore.shared
    @ObservedObject var vocabStore = VocabularyStore.shared
    @Environment(\.openWindow) private var openWindow

    private let primarySections: [HubSection] = [.home, .meetings, .dictionary, .snippets, .insights]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 960, minHeight: 620)
        .onAppear {
            controller.openHubWindowAction = {
                openWindow(id: "hub")
            }
        }
    }

    // MARK: - Left Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand header
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("LocalFlow")
                            .font(.system(size: 16, weight: .bold))
                        HStack(spacing: 5) {
                            Circle()
                                .fill(transcription.isRunning ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(transcription.statusMessage)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 16)

            // Primary navigation
            VStack(spacing: 3) {
                ForEach(primarySections) { section in
                    sidebarButton(for: section)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Live meeting control card
            VStack(alignment: .leading, spacing: 8) {
                if controller.meetingRecorder.isRecording {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle().fill(.red).frame(width: 8, height: 8)
                            Text(controller.meetingRecorder.currentAppName)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            Text(controller.meetingRecorder.formattedElapsed)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            Task { await controller.stopCurrentMeeting() }
                        } label: {
                            Label("Detener y transcribir", systemImage: "stop.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Button {
                        Task { await controller.startManualMeeting() }
                    } label: {
                        Label("Grabar reunión", systemImage: "record.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }

                // Local unlimited badge
                HStack(spacing: 6) {
                    Image(systemName: "bolt.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("100% Local · Sin límites")
                            .font(.caption2.weight(.semibold))
                        Text("\(dictationStore.wordsThisWeek) palabras esta semana")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            Divider()
                .padding(.horizontal, 12)

            // Bottom Settings button
            VStack(spacing: 2) {
                sidebarButton(for: .settings)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
        .frame(width: 228)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func sidebarButton(for section: HubSection) -> some View {
        let isSelected = controller.selectedHubSection == section
        let badge = badgeCount(for: section)
        let hasWarning = section == .settings && (!permissions.microphoneGranted || !permissions.accessibilityGranted || !AppSettings.shared.isModelInstalled)

        return Button {
            controller.selectedHubSection = section
        } label: {
            HStack(spacing: 9) {
                Image(systemName: section.icon)
                    .font(.system(size: 13.5))
                    .frame(width: 18)
                Text(section.rawValue)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                Spacer()
                if section == .meetings && controller.meetingRecorder.isRecording {
                    Circle().fill(.red).frame(width: 7, height: 7)
                } else if hasWarning {
                    Circle().fill(.orange).frame(width: 7, height: 7)
                } else if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.16), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                isSelected ? Color.accentColor.opacity(0.15) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func badgeCount(for section: HubSection) -> Int? {
        switch section {
        case .home: return dictationStore.entries.count
        case .meetings: return noteStore.notes.count
        case .dictionary: return vocabStore.dictionary.count
        case .snippets: return vocabStore.snippets.count
        default: return nil
        }
    }

    // MARK: - Detail Pane

    @ViewBuilder
    private var detailContent: some View {
        switch controller.selectedHubSection {
        case .home:
            HomeHubView(controller: controller)
        case .meetings:
            NotesWindowView(controller: controller)
        case .dictionary:
            DictionaryHubView()
        case .snippets:
            SnippetsHubView()
        case .insights:
            InsightsHubView()
        case .settings:
            SettingsView(embeddedInHub: true)
        }
    }
}

// MARK: - 1. Home Dashboard + Dictation History

struct HomeHubView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var store = DictationStore.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var cohere = CohereServerManager.shared
    @ObservedObject var emailFormatter = AntigravityEmailFormatter.shared

    @State private var searchText = ""
    @State private var onlyStarred = false
    @State private var copiedID: UUID?
    @State private var formattedCopiedID: UUID?

    private var filteredEntries: [DictationEntry] {
        store.entries.filter { entry in
            if onlyStarred && !entry.isStarred { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return entry.text.localizedCaseInsensitiveContains(q) ||
                   entry.targetAppName.localizedCaseInsensitiveContains(q)
        }
    }

    private var groupedEntries: [(title: String, items: [DictationEntry])] {
        let cal = Calendar.current
        var today: [DictationEntry] = []
        var yesterday: [DictationEntry] = []
        var thisWeek: [DictationEntry] = []
        var older: [DictationEntry] = []

        let weekCutoff = cal.date(byAdding: .day, value: -7, to: Date()) ?? Date()

        for item in filteredEntries {
            if cal.isDateInToday(item.date) {
                today.append(item)
            } else if cal.isDateInYesterday(item.date) {
                yesterday.append(item)
            } else if item.date >= weekCutoff {
                thisWeek.append(item)
            } else {
                older.append(item)
            }
        }

        var groups: [(String, [DictationEntry])] = []
        if !today.isEmpty { groups.append(("Hoy", today)) }
        if !yesterday.isEmpty { groups.append(("Ayer", yesterday)) }
        if !thisWeek.isEmpty { groups.append(("Últimos 7 días", thisWeek)) }
        if !older.isEmpty { groups.append(("Anteriores", older)) }
        return groups
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Top greeting + hotkey banner
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bienvenido a LocalFlow")
                            .font(.system(size: 26, weight: .bold))
                        if settings.emailHotkey != .disabled {
                            Text("Mantén **\(settings.hotkey.displayName)** para dictar · **\(settings.emailHotkey.displayName)** para dictar y formatear como email ✨")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Mantén **\(settings.hotkey.displayName)** en cualquier app para dictar · Doble toque para manos libres")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()

                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "keyboard")
                                .foregroundStyle(.secondary)
                            Text(settings.hotkey.shortBadge)
                                .font(.callout.monospaced().weight(.semibold))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.2)))
                        .help("Dictado rápido local (\(settings.hotkey.displayName))")

                        if settings.emailHotkey != .disabled {
                            Button {
                                controller.selectedSettingsTab = .dictation
                                controller.selectedHubSection = .settings
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(.purple)
                                    Text("\(settings.emailHotkey.shortBadge) Email")
                                        .font(.callout.monospaced().weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(Color.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.purple.opacity(0.35)))
                            }
                            .buttonStyle(.plain)
                            .help("Modo Email con \(settings.aiProvider.shortName) (\(settings.emailHotkey.displayName)) · Tono: \(settings.emailTone.displayName)")
                        }
                    }
                }

                // Permissions warning banner (if anything missing)
                if !permissions.microphoneGranted || !permissions.accessibilityGranted || !settings.isModelInstalled {
                    permissionsBanner
                }

                // KPI stat cards row
                HStack(spacing: 12) {
                    StatCard(
                        icon: "text.word.spacing",
                        iconColor: .blue,
                        title: "Palabras dictadas",
                        value: formattedNumber(store.totalWords),
                        subtitle: "Hoy: \(store.wordsToday)"
                    )
                    StatCard(
                        icon: "gauge.with.needle.fill",
                        iconColor: .purple,
                        title: "Velocidad media",
                        value: store.averageWPM > 0 ? "\(store.averageWPM) ppm" : "—",
                        subtitle: "vs ~42 ppm tecleando"
                    )
                    StatCard(
                        icon: "clock.arrow.circlepath",
                        iconColor: .green,
                        title: "Tiempo ahorrado",
                        value: formatMinutes(store.estimatedMinutesSaved),
                        subtitle: "Estimado acumulado"
                    )
                    StatCard(
                        icon: "flame.fill",
                        iconColor: .orange,
                        title: "Racha activa",
                        value: "\(store.currentStreakDays) \(store.currentStreakDays == 1 ? "día" : "días")",
                        subtitle: "\(store.entries.count) dictados guardados"
                    )
                }

                // Transcript History section header + search + filter
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text("Últimas transcripciones")
                            .font(.title3.weight(.semibold))

                        Spacer()

                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("Buscar en tu historial...", text: $searchText)
                                .textFieldStyle(.plain)
                                .frame(width: 210)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))

                        Picker("Tono email", selection: $settings.emailTone) {
                            ForEach(EmailTone.allCases) { tone in
                                Text(tone.shortName).tag(tone)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 146)
                        .help("Tono usado al formatear emails con \(settings.aiProvider.shortName) (Formal vs Profesional cercano)")

                        Toggle(isOn: $onlyStarred) {
                            Label("Favoritos", systemImage: onlyStarred ? "star.fill" : "star")
                                .font(.caption.weight(.medium))
                        }
                        .toggleStyle(.button)
                        .controlSize(.small)
                    }

                    if let emailError = emailFormatter.lastError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(emailError)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Spacer()
                            Button {
                                emailFormatter.lastError = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if groupedEntries.isEmpty {
                        emptyHistoryCard
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(groupedEntries, id: \.title) { group in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(group.title.uppercased())
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 4)

                                    VStack(spacing: 0) {
                                        ForEach(Array(group.items.enumerated()), id: \.element.id) { idx, entry in
                                            dictationRow(entry)
                                            if idx < group.items.count - 1 {
                                                Divider().padding(.leading, 72)
                                            }
                                        }
                                    }
                                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private var permissionsBanner: some View {
        let missingPerm = !permissions.microphoneGranted || !permissions.accessibilityGranted
        let missingModel = !settings.isModelInstalled
        return HStack(spacing: 12) {
            if cohere.isInstallingRuntime {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    cohere.isInstallingRuntime
                        ? "Instalando \(settings.transcriptionEngine.shortName) en local..."
                        : (missingModel
                            ? "Descarga el motor de voz para empezar"
                            : "Falta completar algún permiso de macOS")
                )
                    .font(.subheadline.weight(.semibold))
                Text(
                    cohere.isInstallingRuntime
                        ? (cohere.installProgress.isEmpty ? "Preparando entorno Python MLX y modelo..." : cohere.installProgress)
                        : (missingModel
                            ? (settings.transcriptionEngine.isCohere
                                ? "Descarga automática en 1 clic (~560 MB, sin terminal ni dependencias externas)."
                                : "Descarga el modelo Whisper local en Ajustes → Motor IA.")
                            : "Activa Micrófono y Accesibilidad para dictar con \(settings.hotkey.displayName) en cualquier app.")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
            Spacer()
            if missingModel {
                if settings.transcriptionEngine.isCohere {
                    Button(cohere.isInstallingRuntime ? "Instalando..." : "Instalar \(settings.transcriptionEngine.shortName) (1 clic)") {
                        cohere.installRuntime(preloadModelID: settings.transcriptionEngine.cohereModelID)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(cohere.isInstallingRuntime)
                } else {
                    Button("Motor IA") {
                        controller.selectedSettingsTab = .whisper
                        controller.selectedHubSection = .settings
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            if !permissions.microphoneGranted {
                Button("Micrófono") { permissions.requestMicrophone() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            if !permissions.accessibilityGranted {
                Button("Accesibilidad") { permissions.requestAccessibility() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            if missingPerm {
                Button("Permisos") {
                    controller.selectedSettingsTab = .permissions
                    controller.selectedHubSection = .settings
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.3)))
    }

    private var emptyHistoryCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)
            Text(searchText.isEmpty && !onlyStarred ? "Aún no hay dictados en tu historial" : "Sin resultados para este filtro")
                .font(.headline)
            Text(searchText.isEmpty && !onlyStarred
                 ? "Mantén pulsada la tecla **\(settings.hotkey.displayName)** en cualquier app y habla. Cada transcripción aparecerá aquí al instante para copiarla o buscarla cuando quieras."
                 : "Prueba con otra búsqueda o quita el filtro de favoritos.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(36)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))
    }

    private func dictationRow(_ entry: DictationEntry) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // Left timestamp + metadata column
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.formattedTime)
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                Text(entry.targetAppName)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                if entry.formattedAsEmail {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text("Email")
                            .font(.caption2.weight(.semibold))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.14), in: Capsule())
                    .foregroundStyle(.purple)
                }
            }
            .frame(width: 96, alignment: .leading)

            // Transcribed text
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text("\(entry.wordCount) \(entry.wordCount == 1 ? "palabra" : "palabras")\(entry.wpm > 0 ? " · \(entry.wpm) ppm" : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            // Action buttons
            HStack(spacing: 6) {
                let isFormattingThis = emailFormatter.formattingEntryID == entry.id
                Button {
                    formatEntryAsEmail(entry, tone: settings.emailTone)
                } label: {
                    if isFormattingThis {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Email...")
                                .font(.caption2.weight(.medium))
                        }
                    } else if formattedCopiedID == entry.id {
                        Label("Email copiado", systemImage: "checkmark")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.purple)
                    } else {
                        Label(entry.formattedAsEmail ? "Re-formatear" : "Email", systemImage: "sparkles")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.purple)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(emailFormatter.formattingEntryID != nil)
                .help("Formatear como email (\(settings.emailTone.displayName)) con \(settings.aiProvider.shortName) y copiar al portapapeles. Clic derecho para elegir tono.")
                .contextMenu {
                    Button {
                        formatEntryAsEmail(entry, tone: .formal)
                    } label: {
                        Label("Formatear como email Formal", systemImage: "sparkles")
                    }
                    Button {
                        formatEntryAsEmail(entry, tone: .friendly)
                    } label: {
                        Label("Formatear como email Profesional cercano", systemImage: "sparkles")
                    }
                    if entry.rawText != nil {
                        Divider()
                        Button {
                            store.revertToOriginal(id: entry.id)
                        } label: {
                            Label("Restaurar transcripción original", systemImage: "arrow.uturn.backward")
                        }
                    }
                }

                if entry.rawText != nil {
                    Button {
                        store.revertToOriginal(id: entry.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Restaurar transcripción original sin formatear")
                }

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.text, forType: .string)
                    copiedID = entry.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copiedID == entry.id { copiedID = nil }
                    }
                } label: {
                    if copiedID == entry.id {
                        Label("Copiado", systemImage: "checkmark")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.green)
                    } else {
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copiar transcripción")

                Button {
                    store.toggleStar(id: entry.id)
                } label: {
                    Image(systemName: entry.isStarred ? "star.fill" : "star")
                        .font(.caption)
                        .foregroundStyle(entry.isStarred ? .yellow : .secondary)
                }
                .buttonStyle(.borderless)
                .help("Marcar como favorita")

                Button {
                    store.delete(id: entry.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Eliminar del historial")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func formatEntryAsEmail(_ entry: DictationEntry, tone: EmailTone) {
        Task {
            do {
                _ = try await emailFormatter.formatHistoryEntry(entry, tone: tone)
                formattedCopiedID = entry.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    if formattedCopiedID == entry.id { formattedCopiedID = nil }
                }
            } catch {
                // Error is published in emailFormatter.lastError and shown in the inline banner
            }
        }
    }

    private func formattedNumber(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "es_ES")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private func formatMinutes(_ minutes: Int) -> String {
        if minutes < 60 {
            return "\(minutes) min"
        }
        let h = minutes / 60
        let m = minutes % 60
        return m > 0 ? "\(h)h \(m)m" : "\(h)h"
    }
}

struct StatCard: View {
    let icon: String
    let iconColor: Color
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 28, height: 28)
                    .background(iconColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                Spacer()
            }
            Text(value)
                .font(.system(size: 22, weight: .bold).monospacedDigit())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))
    }
}

// MARK: - 2. Dictionary View (Custom vocabulary & auto-corrections)

struct DictionaryHubView: View {
    @ObservedObject var store = VocabularyStore.shared
    @State private var newTerm = ""
    @State private var newVariant = ""
    @State private var searchText = ""

    private var filtered: [DictionaryEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return store.dictionary }
        return store.dictionary.filter {
            $0.term.localizedCaseInsensitiveContains(q) ||
            $0.spokenVariant.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Diccionario personal")
                        .font(.system(size: 26, weight: .bold))
                    Text("Añade nombres propios, acrónimos o términos técnicos. LocalFlow los inyecta en el contexto de Whisper y aplica correcciones automáticas al transcribir.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // Add form card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Añadir palabra o corrección")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 10) {
                        TextField("Término correcto (ej. Antigravity, Supabase, Next.js)", text: $newTerm)
                            .textFieldStyle(.roundedBorder)
                        TextField("Opcional: si Whisper escucha... (ej. anti gravity)", text: $newVariant)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            store.addDictionaryTerm(term: newTerm, spokenVariant: newVariant)
                            newTerm = ""
                            newVariant = ""
                        } label: {
                            Label("Añadir", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))

                // Search & list
                if !store.dictionary.isEmpty {
                    HStack {
                        Text("\(store.dictionary.count) términos guardados")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        TextField("Buscar término...", text: $searchText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                    }

                    VStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                            HStack(spacing: 12) {
                                Toggle("", isOn: Binding(
                                    get: { item.isEnabled },
                                    set: { _ in store.toggleDictionary(id: item.id) }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .labelsHidden()

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.term)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(item.isEnabled ? Color.primary : Color.secondary)
                                    if !item.spokenVariant.isEmpty {
                                        Text("Reemplaza “\(item.spokenVariant)” → “\(item.term)”")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("Pista de vocabulario para Whisper")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button {
                                    store.deleteDictionary(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            if idx < filtered.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))
                } else {
                    ContentUnavailableView(
                        "Tu diccionario está vacío",
                        systemImage: "character.book.closed",
                        description: Text("Añade nombres de compañeros, productos o palabras técnicas para que Whisper siempre las escriba perfecto.")
                    )
                    .padding(.top, 20)
                }
            }
            .padding(24)
        }
    }
}

// MARK: - 3. Snippets View (Voice Shortcuts -> Text Expansion)

struct SnippetsHubView: View {
    @ObservedObject var store = VocabularyStore.shared
    @State private var newTrigger = ""
    @State private var newExpansion = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Snippets de voz")
                        .font(.system(size: 26, weight: .bold))
                    Text("Asocia una frase corta a un bloque de texto completo. Cuando digas la frase activadora, LocalFlow pegará automáticamente el texto expandido.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // Add snippet card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nuevo snippet")
                        .font(.subheadline.weight(.semibold))
                    TextField("Frase que dices por voz (ej. mi calendario, mi correo, firma trabajo)", text: $newTrigger)
                        .textFieldStyle(.roundedBorder)
                    TextEditor(text: $newExpansion)
                        .font(.body)
                        .frame(height: 82)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                    HStack {
                        Text("Tip: puedes usar saltos de línea, enlaces o plantillas completas.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            store.addSnippet(trigger: newTrigger, expansion: newExpansion)
                            newTrigger = ""
                            newExpansion = ""
                        } label: {
                            Label("Guardar snippet", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(
                            newTrigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                            newExpansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    }
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))

                // Snippets list
                if store.snippets.isEmpty {
                    ContentUnavailableView(
                        "Sin snippets todavía",
                        systemImage: "text.badge.plus",
                        description: Text("Crea atajos como “mi calendario” → tu enlace de Cal.com/Calendly o “firma correo” → tu despedida habitual.")
                    )
                    .padding(.top, 20)
                } else {
                    VStack(spacing: 10) {
                        ForEach(store.snippets) { snippet in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Toggle("", isOn: Binding(
                                        get: { snippet.isEnabled },
                                        set: { _ in store.toggleSnippet(id: snippet.id) }
                                    ))
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)
                                    .labelsHidden()

                                    Label("“\(snippet.trigger)”", systemImage: "mic.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(snippet.isEnabled ? Color.accentColor : Color.secondary)

                                    Spacer()

                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(snippet.expansion, forType: .string)
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .help("Copiar expansión")

                                    Button {
                                        store.deleteSnippet(id: snippet.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                }

                                Text(snippet.expansion)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .padding(14)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}

// MARK: - 4. Insights / Usage Analytics View

struct InsightsHubView: View {
    @ObservedObject var store = DictationStore.shared
    @ObservedObject var noteStore = NoteStore.shared

    var body: some View {
        let activity = store.last14DaysActivity()
        let maxDaily = max(1, activity.map(\.words).max() ?? 1)
        let topApps = store.topApps()
        let maxAppWords = max(1, topApps.first?.words ?? 1)
        let totalMeetingMins = Int(noteStore.notes.reduce(0.0) { $0 + $1.durationSeconds } / 60.0)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Estadísticas de uso")
                        .font(.system(size: 26, weight: .bold))
                    Text("Todo calculado en local en tu MacBook, sin enviar métricas a ningún servidor.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    StatCard(icon: "text.word.spacing", iconColor: .blue, title: "Total palabras", value: "\(store.totalWords)", subtitle: "Esta semana: \(store.wordsThisWeek)")
                    StatCard(icon: "gauge.with.needle.fill", iconColor: .purple, title: "Velocidad media", value: store.averageWPM > 0 ? "\(store.averageWPM) ppm" : "—", subtitle: "Palabras por minuto")
                    StatCard(icon: "person.2.wave.2.fill", iconColor: .pink, title: "Reuniones", value: "\(noteStore.notes.count)", subtitle: "\(totalMeetingMins) min transcritos")
                    StatCard(icon: "flame.fill", iconColor: .orange, title: "Racha actual", value: "\(store.currentStreakDays) d", subtitle: "\(store.entries.count) dictados")
                }

                // 14-day Activity Bar Chart
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Actividad de los últimos 14 días")
                            .font(.headline)
                        Spacer()
                        Text("Palabras por día")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(activity) { day in
                            let ratio = CGFloat(day.words) / CGFloat(maxDaily)
                            VStack(spacing: 6) {
                                if day.words > 0 {
                                    Text("\(day.words)")
                                        .font(.system(size: 9).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(" ")
                                        .font(.system(size: 9))
                                }
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(day.words > 0 ? Color.accentColor : Color.secondary.opacity(0.15))
                                    .frame(height: max(6, ratio * 130))
                                Text(day.label)
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 175, alignment: .bottom)
                }
                .padding(18)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))

                // Top apps breakdown
                VStack(alignment: .leading, spacing: 12) {
                    Text("Apps donde más dictas")
                        .font(.headline)

                    if topApps.isEmpty {
                        Text("Empieza a dictar con Fn en distintas apps para ver aquí el desglose.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(topApps, id: \.app) { item in
                                HStack(spacing: 12) {
                                    Text(item.app)
                                        .font(.subheadline.weight(.medium))
                                        .frame(width: 140, alignment: .leading)
                                        .lineLimit(1)

                                    GeometryReader { geo in
                                        let w = max(8, geo.size.width * CGFloat(item.words) / CGFloat(maxAppWords))
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(Color.accentColor.opacity(0.8))
                                            .frame(width: w, height: 12)
                                            .frame(maxHeight: .infinity, alignment: .center)
                                    }
                                    .frame(height: 18)

                                    Text("\(item.words) pal. · \(item.count)×")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 110, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14)))
            }
            .padding(24)
        }
    }
}
