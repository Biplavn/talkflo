import SwiftUI

// MARK: - Onboarding Manager
@MainActor
class OnboardingManager: ObservableObject {
    static let shared = OnboardingManager()

    @Published var hasSeenOnboarding: Bool {
        didSet {
            UserDefaults.standard.set(hasSeenOnboarding, forKey: "TalkFlowHasSeenOnboarding")
        }
    }

    @Published var showCheatSheet = false

    private init() {
        self.hasSeenOnboarding = UserDefaults.standard.bool(forKey: "TalkFlowHasSeenOnboarding")
    }

    func resetOnboarding() {
        hasSeenOnboarding = false
    }
}

// MARK: - Onboarding View
struct OnboardingView: View {
    @ObservedObject var manager = OnboardingManager.shared
    @State private var currentPage = 0

    let pages: [OnboardingPage] = [
        OnboardingPage(
            title: "Welcome to TalkFlo",
            subtitle: "Local dictation for your Mac",
            icon: "waveform.circle.fill",
            color: .blue,
            features: [
                "Hold Option (⌥) key to start dictating",
                "Release to insert into the original supported field",
                "If the field changes, find the result in History"
            ]
        ),
        OnboardingPage(
            title: "Set up your Mac",
            subtitle: "Choose when to grant access and download the speech model",
            icon: "lock.shield",
            color: .orange,
            features: [
                "In Settings, allow microphone and Accessibility access",
                "Use Download Model in Settings to set up local transcription",
                "Speak into the microphone only when you start dictation"
            ]
        ),
        OnboardingPage(
            title: "Your words, your way",
            subtitle: "Keep names accurate without rewriting your draft",
            icon: "text.book.closed",
            color: .purple,
            features: [
                "Add names or heard → correct aliases in Dictionary",
                "Choose Clean Up in History to preview edits",
                "Copy only when you choose to"
            ]
        ),
        OnboardingPage(
            title: "Tips & Tricks",
            subtitle: "Get the most out of TalkFlo",
            icon: "lightbulb.fill",
            color: .yellow,
            features: [
                "Option + Space for hands-free mode",
                "Press Escape to cancel dictation",
                "Check menu bar icon for quick access"
            ]
        )
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Page content
            TabView(selection: $currentPage) {
                ForEach(0..<pages.count, id: \.self) { index in
                    OnboardingPageView(page: pages[index])
                        .tag(index)
                }
            }
            .tabViewStyle(.automatic)

            // Navigation
            VStack(spacing: 16) {
                // Page indicators
                HStack(spacing: 8) {
                    ForEach(0..<pages.count, id: \.self) { index in
                        Circle()
                            .fill(currentPage == index ? pages[index].color : Color.gray.opacity(0.3))
                            .frame(width: 8, height: 8)
                    }
                }

                // Buttons
                HStack(spacing: 16) {
                    if currentPage > 0 {
                        Button("Back") {
                            withAnimation {
                                currentPage -= 1
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if currentPage < pages.count - 1 {
                        Button("Next") {
                            withAnimation {
                                currentPage += 1
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Get Started") {
                            manager.hasSeenOnboarding = true
                            NotificationCenter.default.post(name: .closeOnboarding, object: nil)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(24)
        }
        .frame(width: 500, height: 450)
    }
}

// MARK: - Onboarding Page Model
struct OnboardingPage {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let features: [String]
}

// MARK: - Onboarding Page View
struct OnboardingPageView: View {
    let page: OnboardingPage

    var body: some View {
        VStack(spacing: 24) {
            // Icon
            Image(systemName: page.icon)
                .font(.system(size: 60))
                .foregroundStyle(page.color)
                .padding(.top, 24)

            // Title and subtitle
            VStack(spacing: 8) {
                Text(page.title)
                    .font(.title.bold())

                Text(page.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Features
            VStack(alignment: .leading, spacing: 12) {
                ForEach(page.features, id: \.self) { feature in
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(page.color)

                        Text(feature)
                            .font(.body)
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(page.color.opacity(0.1))
            )

            Spacer()
        }
        .padding()
    }
}

// MARK: - Command Cheat Sheet
struct CommandCheatSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let commandCategories: [(String, [(String, String)])] = [
        ("Text Editing", [
            ("erase last [N] words", "Delete the last N words"),
            ("erase last sentence", "Delete the last sentence"),
            ("erase all", "Delete all text"),
            ("scratch that", "Undo last dictation"),
            ("undo", "Undo last action"),
            ("redo", "Redo last action")
        ]),
        ("Navigation", [
            ("new line", "Insert a line break"),
            ("new paragraph", "Insert a paragraph break"),
            ("select all", "Select all text")
        ]),
        ("AI Commands", [
            ("summarize", "Make text more concise"),
            ("improve grammar", "Fix grammar issues"),
            ("make formal", "Convert to formal tone"),
            ("make casual", "Convert to casual tone"),
            ("fix spelling", "Correct spelling errors"),
            ("expand", "Add more detail")
        ]),
        ("Formatting", [
            ("make bold", "Apply bold formatting"),
            ("make italic", "Apply italic formatting"),
            ("make heading", "Convert to heading")
        ])
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Voice Command Reference")
                    .font(.title2.bold())

                Spacer()

                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding()

            Divider()

            // Command list
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(commandCategories, id: \.0) { category, commands in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(category)
                                .font(.headline)
                                .foregroundStyle(.secondary)

                            ForEach(commands, id: \.0) { command, description in
                                HStack(alignment: .top) {
                                    Text(command)
                                        .font(.system(.body, design: .monospaced))
                                        .foregroundStyle(.primary)
                                        .frame(minWidth: 180, alignment: .leading)

                                    Text(description)
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .padding()
            }

            Divider()

            // Footer tip
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundStyle(.yellow)

                Text("Tip: Hold the Fn key while dictating to enter command mode")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(width: 550, height: 500)
    }
}

// MARK: - Tooltip View Helper
struct TooltipView: View {
    let text: String
    let icon: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.blue)

            Text(text)
                .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
        )
    }
}

// MARK: - Preview
#Preview("Onboarding") {
    OnboardingView()
}

#Preview("Cheat Sheet") {
    CommandCheatSheetView()
}
