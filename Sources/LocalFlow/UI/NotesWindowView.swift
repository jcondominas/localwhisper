import SwiftUI

struct NotesWindowView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var noteStore = NoteStore.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var summarizer = AntigravitySummarizer.shared

    @State private var searchText = ""
    @State private var viewMode: DetailViewMode = .both
    @State private var errorAlert: String?
    @State private var copiedKind: String?

    enum DetailViewMode: String, CaseIterable, Identifiable {
        case both = "Ambos"
        case summary = "Resumen"
        case transcript = "Transcripción"
        var id: String { rawValue }
    }

    private var filteredNotes: [MeetingNote] {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return noteStore.notes
        }
        return noteStore.notes.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            $0.appName.localizedCaseInsensitiveContains(searchText) ||
            $0.transcriptText.localizedCaseInsensitiveContains(searchText) ||
            ($0.summary?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var selectedNote: MeetingNote? {
        if let id = controller.selectedNoteID,
           let match = noteStore.notes.first(where: { $0.id == id }) {
            return match
        }
        return filteredNotes.first
    }

    var body: some View {
        HStack(spacing: 0) {
            meetingsListColumn
            Divider()
            detailColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .alert("Error al resumir", isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorAlert ?? "")
        }
    }

    // MARK: - Meetings List Column

    private var meetingsListColumn: some View {
        VStack(spacing: 0) {
            // Header + inline search
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Reuniones")
                        .font(.headline)
                    Spacer()
                    Text("\(noteStore.notes.count)")
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Buscar reuniones...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.secondary.opacity(0.2)))
            }
            .padding(12)

            Divider()

            // Scrollable list of meetings
            if filteredNotes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(searchText.isEmpty ? "Sin reuniones" : "Sin resultados")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredNotes) { note in
                            let isSelected = selectedNote?.id == note.id
                            Button {
                                controller.selectedNoteID = note.id
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 4) {
                                        Text(note.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if summarizer.summarizingNoteID == note.id {
                                            ProgressView()
                                                .controlSize(.mini)
                                        } else if note.summary != nil {
                                            Image(systemName: "sparkles")
                                                .font(.caption)
                                                .foregroundStyle(.purple)
                                        }
                                    }
                                    HStack(spacing: 6) {
                                        Text(note.appName)
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                        Text(note.formattedDuration)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                    Text(note.formattedDate)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
            }

            Divider()

            // Bottom bar
            HStack(spacing: 8) {
                Button {
                    Task {
                        if controller.meetingRecorder.isRecording {
                            await controller.stopCurrentMeeting()
                        } else {
                            await controller.startManualMeeting()
                        }
                    }
                } label: {
                    Label(
                        controller.meetingRecorder.isRecording ? "Parar (\(controller.meetingRecorder.formattedElapsed))" : "Grabar reunión",
                        systemImage: controller.meetingRecorder.isRecording ? "stop.circle.fill" : "record.circle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.meetingRecorder.isRecording ? .red : .accentColor)
                .controlSize(.small)

                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: settings.notesDirectory))
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Abrir carpeta de notas Markdown en Finder")
            }
            .padding(10)
        }
        .frame(width: 245)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    // MARK: - Detail Column

    @ViewBuilder
    private var detailColumn: some View {
        if let note = selectedNote {
            noteDetailView(note)
        } else {
            ContentUnavailableView(
                "Sin notas de reuniones todavía",
                systemImage: "waveform.badge.mic",
                description: Text("Cuando entres en Slack, Google Meet o Zoom (o pulses Grabar reunión), la transcripción aparecerá aquí lista para resumir con \(settings.aiProvider.shortName).")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func noteDetailView(_ note: MeetingNote) -> some View {
        let isSummarizing = summarizer.summarizingNoteID == note.id

        VStack(alignment: .leading, spacing: 0) {
            // Top bar with metadata & Summarize button
            VStack(alignment: .leading, spacing: 10) {
                // Row 1: Editable title + file & delete actions
                HStack(alignment: .center, spacing: 8) {
                    TextField("Título de la reunión", text: Binding(
                        get: { note.title },
                        set: { noteStore.updateTitle(noteID: note.id, newTitle: $0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.bold))

                    Spacer(minLength: 8)

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: note.markdownPath)])
                    } label: {
                        Label("Ver .md", systemImage: "doc.text")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(role: .destructive) {
                        noteStore.delete(noteID: note.id)
                        controller.selectedNoteID = noteStore.notes.first?.id
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Eliminar nota")
                }

                // Row 2: Metadata + View Mode selector
                HStack(spacing: 12) {
                    Label(note.appName, systemImage: "video.fill")
                    Label(note.formattedDate, systemImage: "calendar")
                    Label(note.formattedDuration, systemImage: "clock")

                    Spacer(minLength: 8)

                    Picker("", selection: $viewMode) {
                        ForEach(DetailViewMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 230)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                // Row 3: AI Summarize bar + Copy buttons
                HStack(spacing: 8) {
                    TextField(
                        settings.aiProvider.defaultModelPlaceholder,
                        text: Binding(
                            get: { settings.activeAIModel },
                            set: { settings.activeAIModel = $0 }
                        )
                    )
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                        .frame(width: 195)
                        .controlSize(.small)

                    Button {
                        Task {
                            do {
                                _ = try await summarizer.summarize(note: note)
                            } catch {
                                errorAlert = error.localizedDescription
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isSummarizing {
                                ProgressView().controlSize(.mini)
                                Text(summarizer.progressMessage ?? "Resumiendo...")
                            } else {
                                Image(systemName: "sparkles")
                                Text(note.summary == nil ? "Resumir con \(settings.aiProvider.shortName)" : "Regenerar")
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .controlSize(.small)
                    .disabled(isSummarizing)

                    Spacer(minLength: 6)

                    if let summary = note.summary {
                        Button {
                            copyToClipboard(summary, kind: "summary")
                        } label: {
                            Label(copiedKind == "summary" ? "Copiado" : "Resumen", systemImage: copiedKind == "summary" ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        copyToClipboard(note.transcriptText, kind: "transcript")
                    } label: {
                        Label(copiedKind == "transcript" ? "Copiado" : "Copiar texto", systemImage: copiedKind == "transcript" ? "checkmark" : "text.alignleft")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Main content area
            Group {
                switch viewMode {
                case .summary:
                    summaryPane(note, isSummarizing: isSummarizing)
                case .transcript:
                    transcriptPane(note)
                case .both:
                    HStack(spacing: 0) {
                        summaryPane(note, isSummarizing: isSummarizing)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Divider()
                        transcriptPane(note)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func summaryPane(_ note: MeetingNote, isSummarizing: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Resumen IA", systemImage: "sparkles")
                        .font(.headline)
                        .foregroundStyle(.purple)
                    if let model = note.summaryModel {
                        Text(model)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.14), in: Capsule())
                    }
                    Spacer()
                }

                if isSummarizing {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Resumiendo con \(settings.aiProvider.shortName)\(settings.activeAIModel.isEmpty ? "" : " (\(settings.activeAIModel))")...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else if let summary = note.summary, !summary.isEmpty {
                    Text(renderedMarkdown(summary))
                        .textSelection(.enabled)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Pulsa **Resumir con \(settings.aiProvider.shortName)** arriba para generar un resumen estructurado con decisiones y action items.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 280)
                    }
                    .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func transcriptPane(_ note: MeetingNote) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label("Transcripción local (Whisper)", systemImage: "waveform")
                    .font(.headline)

                if !note.segments.isEmpty {
                    ForEach(note.segments) { seg in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(seg.speaker)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(seg.speaker == "Tú" ? Color.accentColor : Color.orange)
                                Text(seg.formattedTimestamp)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(seg.text)
                                .textSelection(.enabled)
                                .font(.body)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            (seg.speaker == "Tú" ? Color.accentColor.opacity(0.06) : Color.secondary.opacity(0.07)),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                } else {
                    Text(note.transcriptText)
                        .textSelection(.enabled)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
        }
    }

    private func renderedMarkdown(_ md: String) -> AttributedString {
        (try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(md)
    }

    private func copyToClipboard(_ text: String, kind: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKind = kind
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if copiedKind == kind { copiedKind = nil }
        }
    }
}
