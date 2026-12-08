import SwiftUI
import AppKit
import Carbon
import Combine
import AVFoundation

// Never evaluate verbose debug messages: some legacy call sites contain private text.
func debugLog(_ message: @autoclosure () -> String) {}

@main
struct TalkFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var onboardingManager = OnboardingManager.shared

    var body: some Scene {
        // Standard SwiftUI Settings (Cmd+, when app is active)
        Settings {
            SettingsView()
                .environmentObject(AppState.shared)
        }

        // Dedicated Settings Window for menu bar app
        Window("TalkFlo Settings", id: "settings") {
            SettingsView()
                .environmentObject(AppState.shared)
        }
        .defaultSize(width: 620, height: 600)
        .windowResizability(.contentSize)

        Window("TalkFlo History", id: "history") {
            HistoryView()
                .environmentObject(AppState.shared)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 500, height: 600)

        Window("Welcome to TalkFlo", id: "onboarding") {
            OnboardingView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)

        Window("Command Reference", id: "cheatsheet") {
            CommandCheatSheetView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    var statusBarController: StatusBarController!
    var dictationBarWindow: DictationBarWindow!
    var hotkeyManager: HotkeyManager!
    var settingsWindow: NSWindow?
    var onboardingWindow: NSWindow?
    var cheatSheetWindow: NSWindow?
    var historyWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    private var finalizationTask: Task<Void, Never>?
    private var startRequest: UUID?
    private var dictationTarget: TextInserter.EditorTarget?
    private var destinationCategory: AppContext.AppCategory = .unknown

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow(initialTab: 0)
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("TalkFlo started")

        // Initialize status bar
        statusBarController = StatusBarController()

        // Initialize the manual GitHub release action.
        _ = UpdateManager.shared

        // Initialize dictation bar (floating window)
        dictationBarWindow = DictationBarWindow()

        // Initialize hotkey manager
        hotkeyManager = HotkeyManager.shared
        setupHotkeys()

        refreshPermissions()

        // Observe dock icon setting to update activation policy dynamically
        AppState.shared.$settings
            .map { $0.showDockIcon }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { showDock in
                let currentPolicy = NSApp.activationPolicy()
                let targetPolicy: NSApplication.ActivationPolicy = showDock ? .regular : .accessory
                if currentPolicy != targetPolicy {
                    NSApp.setActivationPolicy(targetPolicy)
                    if showDock {
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }
            .store(in: &cancellables)

        // Setup notification observers
        setupNotificationObservers()

        // Load model in background
        Task {
            // CRITICAL: Force multilingual model if language is not English
            let language = AppState.shared.settings.language
            let model = AppState.shared.settings.whisperModel

            NSLog("TalkFlo: Startup - language='%@', model='%@'", language, model)

            // If language is auto, hinglish, or any non-English, ensure multilingual model
            if language != "en" && model.hasSuffix(".en") {
                let multilingualModel = model.replacingOccurrences(of: ".en", with: "")
                NSLog("TalkFlo: ⚠️ Switching from English-only '%@' to multilingual '%@' for language '%@'",
                      model, multilingualModel, language)
                AppState.shared.settings.whisperModel = multilingualModel
                AppState.shared.saveSettings()
            }

            // Set language from settings
            AppState.shared.transcriptionEngine.setLanguage(AppState.shared.settings.language)
            // Load the Whisper model
            await AppState.shared.transcriptionEngine.loadModel(allowDownload: false)
        }
    }

    private func setupNotificationObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showSettingsWindowFromNotification),
            name: .showSettings,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showOnboardingWindow),
            name: .showOnboarding,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closeOnboardingWindow),
            name: .closeOnboarding,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showCheatSheetWindow),
            name: .showCheatSheet,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showHistoryWindow),
            name: .showHistory,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(checkForUpdates),
            name: .checkForUpdates,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(startDictationFromNotification),
            name: .startDictation,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(stopDictationFromNotification),
            name: .stopDictation,
            object: nil
        )
    }

    @objc private func startDictationFromNotification() {
        Task { @MainActor in
            await startDictation()
        }
    }

    @objc private func stopDictationFromNotification() {
        stopDictationAndInsert()
    }

    @objc private func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        UpdateManager.shared.checkForUpdates()
    }

    @objc private func showSettingsWindowFromNotification() {
        showSettingsWindow(initialTab: 0)
    }

    private func showSettingsWindow(initialTab: Int) {
        NSApp.activate(ignoringOtherApps: true)

        // Check if settings window already exists
        if let existingWindow = settingsWindow, existingWindow.isVisible {
            existingWindow.makeKeyAndOrderFront(nil)
            return
        }

        // Create a new settings window with SwiftUI content
        if initialTab == 4 {
            AppState.shared.settings.uiComplexity = .powerUser
            AppState.shared.saveSettings()
        }
        let settingsView = SettingsView(initialTab: initialTab)
            .environmentObject(AppState.shared)

        let hostingController = NSHostingController(rootView: settingsView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "TalkFlo Settings"
        window.identifier = NSUserInterfaceItemIdentifier("settings")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 620, height: 600))
        window.center()
        window.makeKeyAndOrderFront(nil)

        self.settingsWindow = window
    }

    @objc private func showOnboardingWindow() {
        NSApp.activate(ignoringOtherApps: true)
        OnboardingManager.shared.resetOnboarding()

        if let existingWindow = onboardingWindow, existingWindow.isVisible {
            existingWindow.makeKeyAndOrderFront(nil)
            return
        }

        let hostingController = NSHostingController(rootView: OnboardingView())
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Welcome to TalkFlo"
        window.identifier = NSUserInterfaceItemIdentifier("onboarding")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 500, height: 450))
        window.center()
        window.makeKeyAndOrderFront(nil)
        onboardingWindow = window
    }

    @objc private func closeOnboardingWindow() {
        onboardingWindow?.close()
        onboardingWindow = nil
    }

    @objc private func showCheatSheetWindow() {
        NSApp.activate(ignoringOtherApps: true)

        if let existingWindow = cheatSheetWindow, existingWindow.isVisible {
            existingWindow.makeKeyAndOrderFront(nil)
            return
        }

        let hostingController = NSHostingController(rootView: CommandCheatSheetView())
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Command Reference"
        window.identifier = NSUserInterfaceItemIdentifier("cheatsheet")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 520, height: 560))
        window.center()
        window.makeKeyAndOrderFront(nil)
        cheatSheetWindow = window
    }

    @objc private func showHistoryWindow() {
        NSApp.activate(ignoringOtherApps: true)

        if let existingWindow = historyWindow, existingWindow.isVisible {
            existingWindow.makeKeyAndOrderFront(nil)
            return
        }

        let historyView = HistoryView()
            .environmentObject(AppState.shared)
        let hostingController = NSHostingController(rootView: historyView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "TalkFlo History"
        window.identifier = NSUserInterfaceItemIdentifier("history")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 500, height: 600))
        window.center()
        window.makeKeyAndOrderFront(nil)
        historyWindow = window
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep app running in background like Whispr Flow - it's a menu bar app
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Clean up before terminating
        hotkeyManager?.stopMonitoring()
        NotificationCenter.default.removeObserver(self)
        finalizationTask?.cancel()
        AppState.shared.transcriptionEngine.stopRecording()
        return .terminateNow
    }

    private func setupHotkeys() {
        // Primary dictation hotkey (Option key)
        hotkeyManager.onHotkeyPressed = { [weak self] in
            Task { @MainActor in
                await self?.startDictation()
            }
        }

        hotkeyManager.onHotkeyReleased = { [weak self] in
            self?.stopDictationAndInsert()
        }

        // Escape for cancellation
        hotkeyManager.onEscapePressed = { [weak self] in
            self?.cancelDictation()
        }

        // Hands-free toggle (Option + Space)
        hotkeyManager.onHandsFreeToggle = { [weak self] in
            self?.toggleHandsFreeMode()
        }

        hotkeyManager.startMonitoring()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshPermissions()
    }

    private func refreshPermissions() {
        AppState.shared.hasMicrophonePermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        AppState.shared.hasAccessibilityPermission = AXIsProcessTrusted()
    }

    // MARK: - Dictation Control

    func startDictation() async {
        let requestedAt = DispatchTime.now().uptimeNanoseconds
        guard !AppState.shared.isDictating, startRequest == nil else { return }
        let request = UUID()
        startRequest = request
        defer { if startRequest == request { startRequest = nil } }
        refreshPermissions()
        guard AppState.shared.hasMicrophonePermission else {
            AppState.shared.showError("Allow microphone access in TalkFlo Settings.")
            AppState.shared.isHandsFreeMode = false
            return
        }
        // The old task must complete its teardown before we start a new session.
        if let pending = finalizationTask {
            pending.cancel()
            _ = await pending.value
        }
        guard startRequest == request, !AppState.shared.isDictating else { return }

        dictationTarget = TextInserter.captureEditorTarget()
        destinationCategory = AppContext.current().appCategory
        dictationBarWindow.show()
        LocalDictation.record("shortcut_to_indicator", since: requestedAt, outcome: "shown")

        guard AppState.shared.transcriptionEngine.startRecording() else {
            dictationBarWindow.hide()
            dictationTarget = nil
            AppState.shared.isDictating = false
            AppState.shared.isHandsFreeMode = false
            return
        }

        LocalDictation.record("shortcut_to_capture", since: requestedAt, outcome: "started")
        AppState.shared.isDictating = true
        AppState.shared.setDictationMode(.normal)
        AppState.shared.playStartSound()
        MediaController.pause()
    }

    func stopDictationAndInsert() {
        startRequest = nil
        guard AppState.shared.isDictating else { return }
        let releasedAt = DispatchTime.now().uptimeNanoseconds
        let target = dictationTarget
        let category = destinationCategory
        dictationTarget = nil
        AppState.shared.isDictating = false
        AppState.shared.playStopSound()

        finalizationTask = Task { @MainActor [weak self] in
            defer {
                AppState.shared.transcriptionEngine.clearText()
                self?.dictationBarWindow?.hide()
                MediaController.resume()
                self?.finalizationTask = nil
            }
            await AppState.shared.transcriptionEngine.finalizeTranscription()
            guard !Task.isCancelled else { return }

            let state = AppState.shared
            let text = LocalDictation.applyDictionary(
                state.transcriptionEngine.currentText.trimmingCharacters(in: .whitespacesAndNewlines),
                entries: state.settings.customDictionary
            )
            let outcome = DictationDelivery.finish(
                text, target: target, insert: { TextInserter.insertText($0, target: $1) },
                saveHistory: { state.addToHistory($0, suggestMailCleanup: category == .email) }
            )
            if outcome == .historyOnly {
                let hint = category == .email ? "Open History to copy it into your draft." : "Find it in TalkFlo History."
                state.showError("Couldn’t safely insert the text. " + hint)
            }
            LocalDictation.record("release_to_result", since: releasedAt, outcome: outcome.rawValue)
        }
    }

    func cancelDictation() {
        startRequest = nil
        AppState.shared.isHandsFreeMode = false
        guard AppState.shared.isDictating else { return }

        // Cancel any pending finalization from a previous stopDictationAndInsert
        finalizationTask?.cancel()
        finalizationTask = nil

        AppState.shared.isDictating = false
        AppState.shared.setDictationMode(.normal)
        AppState.shared.transcriptionEngine.stopRecording()
        dictationTarget = nil
        MediaController.resume()

        AppState.shared.transcriptionEngine.clearText()
        dictationBarWindow.hide()

        AppState.shared.playCancelSound()
    }

    func toggleHandsFreeMode() {
        if AppState.shared.isHandsFreeMode {
            // Stop hands-free mode
            AppState.shared.isHandsFreeMode = false
            stopDictationAndInsert()
        } else {
            // Start hands-free mode
            AppState.shared.isHandsFreeMode = true
            Task { @MainActor in
                await startDictation()
            }
        }
    }

}
