import AppKit
import Combine
import SwiftUI

@MainActor
class DictationBarWindow {
    private var window: NSWindow?
    private var hostingView: NSHostingView<DictationBarView>?
    private var screenChangeObserver: NSObjectProtocol?

    init() {
        setupWindow()
        // Reposition automatically on display hot-plug or resolution change so
        // the bar can never end up stuck off-screen on a disconnected monitor.
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.repositionForCurrentScreen()
            }
        }
    }

    deinit {
        if let observer = screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        // window is NSWindow; AppKit retains it via its windowList. Tear down the
        // hosting view explicitly so the SwiftUI tree releases its observers.
        if let w = window {
            Task { @MainActor in
                w.orderOut(nil)
                w.contentView = nil
            }
        }
        hostingView = nil
        window = nil
    }

    private func setupWindow() {
        let contentView = DictationBarView()
        let hostingView = NSHostingView(rootView: contentView)
        self.hostingView = hostingView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 44),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.contentView = hostingView
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.isMovableByWindowBackground = true
        window.hasShadow = true

        self.window = window
        repositionForCurrentScreen()
    }

    /// Pick the screen the user is most likely looking at — the one
    /// containing the cursor — and pin the bar near its top center.
    /// Falls back to `NSScreen.main` if the cursor isn't on any screen.
    private func repositionForCurrentScreen() {
        guard let window = self.window else { return }
        let cursorPoint = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(cursorPoint) }) ?? NSScreen.main
        guard let screen = targetScreen else { return }

        let screenFrame = screen.visibleFrame
        let windowFrame = window.frame
        let x = screenFrame.midX - windowFrame.width / 2
        let y = screenFrame.maxY - windowFrame.height - 40
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func show() {
        repositionForCurrentScreen()
        window?.alphaValue = 1
        window?.orderFront(nil)
    }

    func hide() {
        window?.orderOut(nil)
    }
}

// MARK: - Dictation Bar SwiftUI View
struct DictationBarView: View {
    @ObservedObject private var transcriptionEngine = AppState.shared.transcriptionEngine
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var commandExecutor = CommandExecutor.shared

    @State private var isProcessingPulse = false
    @State private var commandFeedbackColor: Color? = nil
    @State private var recognizedCommand: String? = nil

    // Use local state to debounce mode changes and prevent crash
    @State private var displayMode: DictationMode = .normal
    @State private var modeChangeTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 10) {
            // Pulsing recording indicator
            Circle()
                .fill(indicatorColor)
                .frame(width: 8, height: 8)
                .shadow(color: indicatorColor.opacity(0.6), radius: 4)
                .scaleEffect(displayMode == .aiProcessing ? (isProcessingPulse ? 1.3 : 1.0) : 1.0)
                .animation(
                    displayMode == .aiProcessing
                        ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true)
                        : .default,
                    value: isProcessingPulse
                )
                .onAppear {
                    isProcessingPulse = true
                    displayMode = appState.dictationMode
                }

            // Content area with stable frame to prevent layout thrashing
            ZStack {
                // Waveform (normal mode)
                MinimalWaveform(audioLevel: transcriptionEngine.audioLevel)
                    .frame(width: 80, height: 20)
                    .opacity(displayMode == .normal ? 1 : 0)

                // Command mode indicator
                VStack(alignment: .leading, spacing: 2) {
                    Text("Command Mode")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.orange)

                    Text(parseCurrentCommand() ?? "Listening...")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange.opacity(0.7))
                }
                .opacity(displayMode == .command ? 1 : 0)

                // AI Processing indicator
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.6)
                        .progressViewStyle(CircularProgressViewStyle(tint: .purple))

                    Text("Processing...")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.purple)
                }
                .opacity(displayMode == .aiProcessing ? 1 : 0)
            }
            .frame(width: 100, height: 24) // Fixed frame to prevent layout changes

            // Live text preview (expanded to 30 chars)
            if !transcriptionEngine.currentText.isEmpty && displayMode == .normal {
                Text(transcriptionEngine.currentText.suffix(30))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                    .frame(maxWidth: 120)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(backgroundFillColor)
                .overlay(
                    Capsule()
                        .strokeBorder(borderColor, lineWidth: 1)
                )
        )
        .scaleEffect(displayMode == .aiProcessing ? 1.02 : 1.0)
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .onChange(of: appState.dictationMode) { newMode in
            // Cancel any pending mode change
            modeChangeTask?.cancel()

            // Use a tiny delay to let SwiftUI settle before changing layout
            modeChangeTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 16_000_000) // ~1 frame (16ms)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    displayMode = newMode
                }
            }
        }
        .onChange(of: commandExecutor.isExecuting) { isExecuting in
            if !isExecuting && displayMode != .normal {
                // Command just finished executing - flash feedback
                withAnimation(.easeInOut(duration: 0.15)) {
                    commandFeedbackColor = .green.opacity(0.3)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        commandFeedbackColor = nil
                    }
                }
            }
        }
    }

    private var indicatorColor: Color {
        switch displayMode {
        case .command: return .orange
        case .aiProcessing: return .purple
        case .normal: return .red
        }
    }

    private var borderColor: Color {
        if let feedbackColor = commandFeedbackColor {
            return feedbackColor
        }
        switch displayMode {
        case .command: return .orange.opacity(0.5)
        case .aiProcessing: return .purple.opacity(0.5)
        case .normal: return .white.opacity(0.15)
        }
    }

    private var backgroundFillColor: Color {
        if let feedbackColor = commandFeedbackColor {
            return feedbackColor.opacity(0.2)
        }
        return .black.opacity(0.85)
    }

    /// Parse the current command buffer to show a preview
    private func parseCurrentCommand() -> String? {
        let buffer = appState.commandBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !buffer.isEmpty else { return nil }

        // Try to identify the command being spoken
        let parser = VoiceCommandParser.shared
        if let command = parser.parse(buffer) {
            return command.type.displayName
        }

        // Show partial text if no command recognized yet
        return buffer.prefix(20).isEmpty ? nil : String(buffer.prefix(20)) + "..."
    }
}

// MARK: - Minimal Waveform
struct MinimalWaveform: View {
    let audioLevel: Float

    private let barCount = 5
    @State private var heights: [CGFloat] = Array(repeating: 0.3, count: 5)

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<barCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.white)
                    .frame(width: 3, height: max(4, heights[index] * 20))
            }
        }
        .onReceive(Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()) { _ in
            updateBars()
        }
    }

    private func updateBars() {
        let level = CGFloat(max(0.2, audioLevel))
        withAnimation(.easeOut(duration: 0.08)) {
            for i in 0..<barCount {
                heights[i] = level * CGFloat.random(in: 0.4...1.0)
            }
        }
    }
}

#Preview {
    DictationBarView()
        .padding(40)
        .background(Color.gray.opacity(0.3))
}
