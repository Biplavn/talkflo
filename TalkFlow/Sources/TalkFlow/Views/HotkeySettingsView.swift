import SwiftUI
import Carbon

// MARK: - Hotkey Settings Tab
struct HotkeySettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var hotkeys: [HotkeyConfig] = HotkeyConfig.defaults
    @State private var recordingFor: String? = nil
    @State private var conflictMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Header
                VStack(alignment: .leading, spacing: 8) {
                    Text("Keyboard Shortcuts")
                        .font(.title2)
                        .fontWeight(.semibold)

                    Text("Customize hotkeys for dictation. Click on a shortcut to change it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Divider()

                // Main Dictation Controls
                SectionHeader(title: "Dictation Controls", icon: "mic.fill")

                HotkeyRow(
                    config: binding(for: "dictate"),
                    isRecording: recordingFor == "dictate",
                    onStartRecording: { recordingFor = "dictate" },
                    onStopRecording: { recordingFor = nil }
                )

                HotkeyRow(
                    config: binding(for: "hands_free_toggle"),
                    conflictMessage: conflictMessage,
                    isRecording: recordingFor == "hands_free_toggle",
                    onStartRecording: { recordingFor = "hands_free_toggle" },
                    onStopRecording: { recordingFor = nil }
                )

                HotkeyRow(
                    config: binding(for: "cancel"),
                    isRecording: recordingFor == "cancel",
                    onStartRecording: { recordingFor = "cancel" },
                    onStopRecording: { recordingFor = nil }
                )

                Divider()

                Spacer()

                // Reset button
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        hotkeys = HotkeyConfig.defaults
                        saveHotkeys()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .onAppear {
            loadHotkeys()
        }
    }

    private func binding(for action: String) -> Binding<HotkeyConfig> {
        Binding(
            get: {
                hotkeys.first { $0.action == action } ?? HotkeyConfig.defaults.first { $0.action == action }!
            },
            set: { newValue in
                if let index = hotkeys.firstIndex(where: { $0.action == action }) {
                    hotkeys[index] = newValue
                    saveHotkeys()
                }
            }
        )
    }

    private func loadHotkeys() {
        if let data = UserDefaults.standard.data(forKey: "TalkFlowHotkeys"),
           let loaded = try? JSONDecoder().decode([HotkeyConfig].self, from: data) {
            hotkeys = HotkeyConfig.normalizedList(loaded)
        }
    }

    private func saveHotkeys() {
        let normalized = HotkeyConfig.normalizedList(hotkeys)
        hotkeys = normalized

        if let message = Self.shortcutConflictMessage(in: normalized) {
            conflictMessage = message
            return
        }

        conflictMessage = nil
        if let data = try? JSONEncoder().encode(normalized) {
            UserDefaults.standard.set(data, forKey: "TalkFlowHotkeys")
        }
    }

    static func shortcutConflictMessage(in hotkeys: [HotkeyConfig]) -> String? {
        guard let dictate = hotkeys.first(where: { $0.action == "dictate" && $0.isEnabled }),
              let handsFree = hotkeys.first(where: { $0.action == "hands_free_toggle" && $0.isEnabled }) else {
            return nil
        }

        let modifierOnlyKeys: Set<UInt16> = [58, 61, 59, 62, 56, 60, 55, 54, 63]
        guard modifierOnlyKeys.contains(dictate.keyCode) else { return nil }

        let dictateMask = HotkeyConfig.modifierMask(forModifierOnlyKeyCode: dictate.keyCode)
        let handsFreeModifiers = HotkeyConfig.normalizedModifiers(handsFree.modifiers)
        if dictateMask != 0 && (handsFreeModifiers & dictateMask) == dictateMask {
            return "Hands-free shortcut overlaps hold-to-dictate. Pick a different modifier or disable one shortcut."
        }
        return nil
    }
}

// MARK: - Section Header
struct SectionHeader: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.blue)
            Text(title)
                .font(.headline)
        }
        .padding(.top, 8)
    }
}

// MARK: - Individual Hotkey Row
struct HotkeyRow: View {
    @Binding var config: HotkeyConfig
    var conflictMessage: String? = nil
    let isRecording: Bool
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // Enable/disable toggle
                Toggle("", isOn: $config.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)

                VStack(alignment: .leading, spacing: 2) {
                    Text(config.displayName)
                        .font(.body)
                        .foregroundStyle(config.isEnabled ? .primary : .secondary)

                    Text(actionDescription(for: config.action))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Hotkey button
                HotkeyRecorderButton(
                    config: $config,
                    isRecording: isRecording,
                    onStartRecording: onStartRecording,
                    onStopRecording: onStopRecording
                )
            }

            if let conflictMessage, config.action == "hands_free_toggle" {
                Text(conflictMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.leading, 34)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    private func actionDescription(for action: String) -> String {
        switch action {
        case "dictate": return "Hold to start dictating, release to insert text"
        case "command_mode": return "Hold while dictating to speak commands"
        case "hands_free_toggle": return "Toggle continuous dictation mode"
        case "cancel": return "Cancel current dictation"
        case "quick_command": return "Quick access to command mode"
        default: return ""
        }
    }
}

// MARK: - Hotkey Recorder Button
struct HotkeyRecorderButton: View {
    @Binding var config: HotkeyConfig
    let isRecording: Bool
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void

    @State private var localMonitor: Any?
    @State private var globalMonitor: Any?

    var body: some View {
        Button(action: {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        }) {
            HStack(spacing: 4) {
                if isRecording {
                    Text("Press key...")
                        .foregroundStyle(.orange)
                } else {
                    Text(config.fullDisplayString)
                        .font(.system(.body, design: .monospaced))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isRecording ? Color.orange.opacity(0.2) : Color.secondary.opacity(0.15))
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isRecording ? Color.orange : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    private func startRecording() {
        onStartRecording()

        // Monitor for key presses
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handleKeyEvent(event)
            return nil // Consume the event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handleKeyEvent(event)
        }
    }

    private func stopRecording() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        onStopRecording()
    }

    private func handleKeyEvent(_ event: NSEvent) {
        // Get modifiers
        let modifiers = event.modifierFlags.rawValue & (
            NSEvent.ModifierFlags.command.rawValue |
            NSEvent.ModifierFlags.shift.rawValue |
            NSEvent.ModifierFlags.option.rawValue |
            NSEvent.ModifierFlags.control.rawValue
        )

        // For flagsChanged, we might want to capture modifier-only keys
        if event.type == .flagsChanged {
            let modifierMask = HotkeyConfig.modifierMask(forModifierOnlyKeyCode: event.keyCode)
            let isFunctionPress = event.keyCode == 63 && event.modifierFlags.contains(.function)
            let isModifierPress = modifierMask != 0 && (UInt(event.modifierFlags.rawValue) & modifierMask) == modifierMask

            if isModifierPress || isFunctionPress {
                // Capture modifier-only hotkey (like just Option)
                config.keyCode = event.keyCode
                config.modifiers = 0
                stopRecording()
            }
            return
        }

        // Regular key press
        if event.type == .keyDown {
            // Escape cancels recording
            if event.keyCode == 53 {
                stopRecording()
                return
            }

            config.keyCode = event.keyCode
            config.modifiers = HotkeyConfig.normalizedModifiers(UInt(modifiers))
            stopRecording()
        }
    }
}

// MARK: - Voice Commands Reference
struct VoiceCommandsReference: View {
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: { withAnimation { isExpanded.toggle() } }) {
                HStack {
                    Image(systemName: "list.bullet.rectangle")
                        .foregroundStyle(.blue)
                    Text("Voice Commands Reference")
                        .font(.headline)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 16) {
                    CommandCategory(
                        title: "Text Editing",
                        commands: [
                            ("Erase last [N] words", "\"Erase last 5 words\", \"Delete last 3 words\""),
                            ("Erase sentence", "\"Erase sentence\", \"Delete sentence\""),
                            ("Erase all", "\"Erase all\", \"Clear all\", \"Start over\""),
                            ("Replace X with Y", "\"Replace hello with hi\""),
                            ("Undo / Redo", "\"Undo\", \"Redo\", \"Go back\""),
                            ("New line / paragraph", "\"New line\", \"New paragraph\"")
                        ]
                    )

                    CommandCategory(
                        title: "AI Commands",
                        commands: [
                            ("Summarize", "\"Summarize\", \"Make shorter\""),
                            ("Expand", "\"Expand\", \"Elaborate\", \"Add more detail\""),
                            ("Improve grammar", "\"Improve grammar\", \"Fix grammar\""),
                            ("Make formal", "\"Make formal\", \"Make professional\""),
                            ("Make casual", "\"Make casual\", \"Make friendly\""),
                            ("Fix spelling", "\"Fix spelling\", \"Spell check\""),
                            ("Translate to [language]", "\"Translate to Spanish\"")
                        ]
                    )

                    CommandCategory(
                        title: "Selection & Formatting",
                        commands: [
                            ("Select all", "\"Select all\", \"Highlight all\""),
                            ("Make bold / italic", "\"Make bold\", \"Make italic\""),
                            ("Make heading", "\"Make heading\", \"Title\""),
                            ("Make bullet list", "\"Make list\", \"Bullet list\"")
                        ]
                    )
                }
                .padding(.leading, 16)
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(12)
    }
}

struct CommandCategory: View {
    let title: String
    let commands: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            ForEach(commands, id: \.0) { command in
                HStack(alignment: .top, spacing: 12) {
                    Text(command.0)
                        .font(.caption)
                        .frame(width: 140, alignment: .leading)

                    Text(command.1)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

#Preview {
    HotkeySettingsView()
        .environmentObject(AppState.shared)
        .frame(width: 500, height: 700)
}
