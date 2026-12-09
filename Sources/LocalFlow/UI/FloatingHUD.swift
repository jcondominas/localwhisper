import SwiftUI
import AppKit

enum HUDState: Equatable {
    case hidden
    case listening(handsFree: Bool, isEmailMode: Bool = false)
    case transcribing
    case formattingEmail(providerName: String)
    case pasted(preview: String)
    case meetingRecording(appName: String, elapsed: String)
    case meetingTranscribing(appName: String)
    case meetingSummarizing(appName: String)
    case error(message: String)
}

@MainActor
final class FloatingHUDController: ObservableObject {
    static let shared = FloatingHUDController()

    @Published var state: HUDState = .hidden
    @Published var audioLevel: Float = 0.0

    var onStopMeeting: (() -> Void)?
    var onCancelDictation: (() -> Void)?

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    func show(_ newState: HUDState, autoDismissAfter: TimeInterval? = nil) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil

        self.state = newState

        if newState == .hidden {
            panel?.orderOut(nil)
            return
        }

        ensurePanel()
        positionPanel()
        panel?.orderFrontRegardless()

        if let delay = autoDismissAfter {
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    self?.state = .hidden
                    self?.panel?.orderOut(nil)
                }
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func hide() {
        show(.hidden)
    }

    private func ensurePanel() {
        if panel != nil { return }

        let hosting = NSHostingView(rootView: FloatingHUDView(controller: self))
        hosting.translatesAutoresizingMaskIntoConstraints = false

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 54),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = false
        p.contentView = hosting

        self.panel = p
    }

    private func positionPanel() {
        guard let panel else { return }
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }

        let size = panel.contentView?.fittingSize ?? NSSize(width: 280, height: 48)
        let width = max(210, min(420, size.width + 20))
        let height = max(44, size.height)

        let x = visible.midX - width / 2.0
        let y = visible.minY + 28.0
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }
}

struct FloatingHUDView: View {
    @ObservedObject var controller: FloatingHUDController

    var body: some View {
        Group {
            switch controller.state {
            case .hidden:
                EmptyView()

            case .listening(let handsFree, let isEmailMode):
                HStack(spacing: 10) {
                    if isEmailMode {
                        Image(systemName: "envelope.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.purple)
                    } else {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 9, height: 9)
                    }
                    AudioBarsView(level: controller.audioLevel)
                    Text(
                        isEmailMode
                            ? (handsFree ? "Dictando email (manos libres)" : "Dictando email...")
                            : (handsFree ? "Escuchando (manos libres)" : "Escuchando...")
                    )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground(isAI: isEmailMode))

            case .transcribing:
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)
                    Text("Transcribiendo en local...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground)

            case .formattingEmail(let providerName):
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(.purple)
                    Text("Formateando email con \(providerName)...")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground(isAI: true))

            case .pasted(let preview):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(preview)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 260, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground)

            case .meetingRecording(let appName, let elapsed):
                HStack(spacing: 10) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 9, height: 9)
                    Text("\(appName) · \(elapsed)")
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    Button {
                        controller.onStopMeeting?()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("Parar")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.red, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(pillBackground)

            case .meetingTranscribing(let appName):
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)
                    Text("Transcribiendo \(appName)...")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground)

            case .meetingSummarizing(let appName):
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(.purple)
                    Text("Resumiendo \(appName) con IA...")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground)

            case .error(let message):
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 300, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground)
            }
        }
        .fixedSize()
    }

    private var pillBackground: some View {
        pillBackground(isAI: false)
    }

    private func pillBackground(isAI: Bool) -> some View {
        Capsule()
            .fill(Color.black.opacity(isAI ? 0.88 : 0.84))
            .overlay(
                Capsule()
                    .strokeBorder(isAI ? Color.purple.opacity(0.65) : Color.white.opacity(0.16), lineWidth: isAI ? 1.2 : 1)
            )
    }
}

struct AudioBarsView: View {
    let level: Float
    private let multipliers: [CGFloat] = [0.45, 0.85, 1.0, 0.75, 0.5]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<multipliers.count, id: \.self) { idx in
                let h = max(4, min(18, CGFloat(level) * 20 * multipliers[idx] + 4))
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white)
                    .frame(width: 2.8, height: h)
                    .animation(.easeOut(duration: 0.06), value: level)
            }
        }
        .frame(height: 18)
    }
}
