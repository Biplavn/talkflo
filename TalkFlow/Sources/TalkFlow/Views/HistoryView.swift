import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchText = ""
    @State private var selectedEntry: DictationEntry?

    var filteredHistory: [DictationEntry] {
        if searchText.isEmpty {
            return appState.history
        }
        return appState.history.filter { entry in
            entry.text.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                // Header
                HStack {
                    Text("History")
                        .font(.title2)
                        .fontWeight(.semibold)

                    Spacer()

                    if !appState.history.isEmpty || appState.keepsHistoryBetweenLaunches {
                        Button(action: clearHistory) {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .help("Clear all history")
                    }
                }
                .padding()

                Toggle("Save between launches", isOn: Binding(
                    get: { appState.keepsHistoryBetweenLaunches },
                    set: { appState.setHistoryPersistence($0) }
                ))
                .help("Off by default. Turning this off removes saved dictation history from this Mac.")
                .padding(.horizontal)
                Text(appState.keepsHistoryBetweenLaunches ? "History is saved on this Mac." : "History is cleared when you quit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)

                // Search
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search history...", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(8)
                .background(Color.secondary.opacity(0.1))
                .cornerRadius(8)
                .padding(.horizontal)

                Divider()
                    .padding(.top, 8)

                // List
                if filteredHistory.isEmpty {
                    EmptyStateView(
                        title: searchText.isEmpty ? "No dictations yet" : "No results",
                        systemImage: searchText.isEmpty ? "waveform" : "magnifyingglass",
                        description: searchText.isEmpty ? "Start dictating to see your history here" : "Try a different search term"
                    )
                } else {
                    List(filteredHistory, selection: $selectedEntry) { entry in
                        HistoryRowView(entry: entry)
                            .tag(entry)
                    }
                    .listStyle(.sidebar)
                }
            }
            .frame(minWidth: 250)
        } detail: {
            if let entry = selectedEntry {
                HistoryDetailView(entry: entry).id(entry.id)
            } else {
                EmptyStateView(
                    title: "Select a dictation",
                    systemImage: "text.bubble",
                    description: "Choose a dictation from the list to view details"
                )
            }
        }
        .frame(minWidth: 600, minHeight: 400)
    }

    private func clearHistory() {
        appState.clearDictationHistory()
        selectedEntry = nil
    }
}

// Note: EmptyStateView is defined in SettingsView.swift

struct HistoryRowView: View {
    let entry: DictationEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.text)
                    .lineLimit(2)
                    .font(.body)

                Spacer()

                if entry.cancelled {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
            }

            HStack {
                Text(entry.timestamp, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("•")
                    .foregroundStyle(.secondary)

                Text("\(entry.wordCount) words")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct HistoryDetailView: View {
    let entry: DictationEntry
    @State private var showCopiedFeedback = false
    @State private var showCleanup = false
    @State private var forMail = false

    private var displayedText: String {
        showCleanup ? LocalDictation.cleanupPreview(entry.text, forMail: forMail) : entry.text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(entry.timestamp, style: .date)
                        Text("at")
                        Text(entry.timestamp, style: .time)
                    }
                    .font(.headline)

                    HStack(spacing: 12) {
                        Label("\(entry.wordCount) words", systemImage: "text.word.spacing")

                        if entry.cancelled {
                            Label("Cancelled", systemImage: "xmark.circle")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button(showCleanup ? "Show Original" : "Clean Up") {
                    if !showCleanup { forMail = entry.suggestMailCleanup == true }
                    showCleanup.toggle()
                    showCopiedFeedback = false
                }
                .buttonStyle(.bordered)

                Button(action: copyToClipboard) {
                    Label(showCopiedFeedback ? "Copied!" : (showCleanup ? "Copy Preview" : "Copy"), systemImage: showCopiedFeedback ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
            }

            Divider()

            if showCleanup {
                Toggle("Mail punctuation", isOn: $forMail)
                Text("On-device preview. Your original stays in History.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ScrollView {
                Text(displayedText)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer()
        }
        .padding()
    }

    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(displayedText, forType: .string)

        showCopiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            showCopiedFeedback = false
        }
    }
}

#Preview {
    HistoryView()
        .environmentObject(AppState.shared)
}
