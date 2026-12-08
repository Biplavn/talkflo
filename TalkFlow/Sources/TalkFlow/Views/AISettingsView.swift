import SwiftUI

struct AICommandsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedEnhancementLevel: EnhancementLevel = .balanced

    // Aliases state
    @State private var newAliasKey = ""
    @State private var newAliasValue = ""
    @State private var showingAliasEditor = false

    enum EnhancementLevel: String, CaseIterable {
        case minimal = "minimal"
        case balanced = "balanced"
        case aggressive = "aggressive"

        var displayName: String {
            switch self {
            case .minimal: return "Minimal"
            case .balanced: return "Balanced"
            case .aggressive: return "Aggressive"
            }
        }

        var description: String {
            switch self {
            case .minimal: return "Only course correction (scratch that, actually...)"
            case .balanced: return "Course correction + filler word removal"
            case .aggressive: return "Full LLM enhancement with grammar fixes"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Real-Time Enhancement
                SettingsCard("Real-Time Enhancement") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Enhance your dictation in real-time with AI-powered corrections, filler removal, and context-aware formatting.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Toggle("Enable AI Enhancement", isOn: $appState.settings.llmEnhancementEnabled)
                            .toggleStyle(.switch)
                            .onChange(of: appState.settings.llmEnhancementEnabled) { _ in
                                appState.saveSettings()
                            }

                        if appState.settings.llmEnhancementEnabled {
                            VStack(alignment: .leading, spacing: 12) {
                                Divider()

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Enhancement Level")
                                        .font(.subheadline)
                                        .fontWeight(.medium)

                                    Picker("Level", selection: $selectedEnhancementLevel) {
                                        ForEach(EnhancementLevel.allCases, id: \.self) { level in
                                            Text(level.displayName).tag(level)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .onChange(of: selectedEnhancementLevel) { newValue in
                                        appState.settings.enhancementLevel = newValue.rawValue
                                        appState.saveSettings()
                                    }

                                    Text(selectedEnhancementLevel.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Divider()

                                Toggle("Course Correction", isOn: $appState.settings.courseCorrectionEnabled)
                                    .onChange(of: appState.settings.courseCorrectionEnabled) { _ in
                                        appState.saveSettings()
                                    }
                                Text("Detect phrases like \"scratch that\", \"actually\" to auto-correct.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 18)

                                Toggle("Context-Aware Formatting", isOn: $appState.settings.contextAwareFormatting)
                                    .onChange(of: appState.settings.contextAwareFormatting) { _ in
                                        appState.saveSettings()
                                    }
                                Text("Format text automatically based on the active active window.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 18)

                                Toggle("Auto-Learning Dictionary", isOn: $appState.settings.autoLearningEnabled)
                                    .onChange(of: appState.settings.autoLearningEnabled) { _ in
                                        appState.saveSettings()
                                    }
                                Text("Learn custom terminology dynamically from corrections.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 18)
                            }
                        }
                    }
                }

                SettingsCard("On-device Processing") {
                    Text("TalkFlo processes your audio and text on this Mac. Internet access is needed to download a speech model, not to dictate once that model is installed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Inline Voice Commands
                SettingsCard("Inline Voice Commands") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Enable Inline Commands", isOn: $appState.settings.inlineCommandsEnabled)
                            .onChange(of: appState.settings.inlineCommandsEnabled) { _ in appState.saveSettings() }
                        Text("Detect editing commands like \"scratch that\" automatically within continuous dictation.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 18)

                        Toggle("Show Command Preview", isOn: $appState.settings.showCommandPreview)
                            .onChange(of: appState.settings.showCommandPreview) { _ in appState.saveSettings() }
                        Text("Render transient command overlays in the floating bar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 18)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Detection Sensitivity")
                                Spacer()
                                Text("\(Int(appState.settings.commandSensitivity * 100))%")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $appState.settings.commandSensitivity, in: 0.3...1.0, step: 0.1)
                                .onChange(of: appState.settings.commandSensitivity) { _ in appState.saveSettings() }
                        }
                    }
                }

                // Custom Voice Command Aliases
                SettingsCard("Custom Voice Command Aliases") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Create trigger overrides for voice commands.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Spacer()

                            Button("Add Alias") {
                                showingAliasEditor = true
                            }
                            .buttonStyle(.bordered)
                        }

                        if appState.settings.customAliases.isEmpty {
                            Text("No custom aliases configured.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(Array(appState.settings.customAliases.keys.sorted()), id: \.self) { key in
                                    HStack {
                                        Text("\"\(key)\"")
                                            .font(.system(.body, design: .monospaced))
                                        Image(systemName: "arrow.right")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text("\"\(appState.settings.customAliases[key] ?? "")\"")
                                            .font(.system(.body, design: .monospaced))
                                            .foregroundStyle(.secondary)

                                        Spacer()

                                        Button(action: {
                                            appState.settings.customAliases.removeValue(forKey: key)
                                            appState.saveSettings()
                                        }) {
                                            Image(systemName: "trash")
                                                .foregroundStyle(.red)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(8)
                                    .background(Color.secondary.opacity(0.04))
                                    .cornerRadius(6)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .scrollContentBackground(.hidden)
        .onAppear {
            loadEnhancementSettings()
        }
        .sheet(isPresented: $showingAliasEditor) {
            VStack(spacing: 20) {
                Text("Add Command Alias")
                    .font(.headline)

                Form {
                    TextField("Spoken trigger (e.g. \"nuke it\")", text: $newAliasKey)
                        .textFieldStyle(.roundedBorder)

                    TextField("Mapped instruction (e.g. \"erase all\")", text: $newAliasValue)
                        .textFieldStyle(.roundedBorder)
                }

                HStack {
                    Button("Cancel") {
                        showingAliasEditor = false
                        newAliasKey = ""
                        newAliasValue = ""
                    }
                    .keyboardShortcut(.escape)

                    Spacer()

                    Button("Add") {
                        if !newAliasKey.isEmpty && !newAliasValue.isEmpty {
                            appState.settings.customAliases[newAliasKey.lowercased()] = newAliasValue.lowercased()
                            appState.saveSettings()
                            showingAliasEditor = false
                            newAliasKey = ""
                            newAliasValue = ""
                        }
                    }
                    .keyboardShortcut(.return)
                    .disabled(newAliasKey.isEmpty || newAliasValue.isEmpty)
                }
            }
            .padding()
            .frame(width: 350)
        }
    }

    private func loadEnhancementSettings() {
        if let level = EnhancementLevel(rawValue: appState.settings.enhancementLevel) {
            selectedEnhancementLevel = level
        }
    }

}
