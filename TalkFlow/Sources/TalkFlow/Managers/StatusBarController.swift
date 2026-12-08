import AppKit
import SwiftUI
import Combine

@MainActor
class StatusBarController {
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    init() {
        updateVisibility()
        observeState()
    }

    deinit {
        // NSStatusBar.system retains its items until explicitly removed; without
        // this the icon would persist in the menu bar after the controller is
        // deallocated and the observer set would keep AppState publishers alive.
        cancellables.removeAll()
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
        }
    }

    private func updateVisibility() {
        let showIcon = AppState.shared.settings.showMenuBarIcon
        if showIcon {
            if statusItem == nil {
                setupStatusBar()
            }
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "TalkFlo")
            button.action = #selector(statusBarClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        updateMenu()
    }

    private func observeState() {
        // Observe menu bar visibility settings
        AppState.shared.$settings
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &cancellables)

        // Update icon when dictating
        AppState.shared.$isDictating
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isDictating in
                self?.updateIcon(isDictating: isDictating)
            }
            .store(in: &cancellables)

        // Update when model state changes
        AppState.shared.transcriptionEngine.$modelState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.updateMenu()
                self?.updateIconForModelState(state)
            }
            .store(in: &cancellables)

        // Update when model loads
        AppState.shared.transcriptionEngine.$isModelLoading
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isLoading in
                self?.updateMenu()
            }
            .store(in: &cancellables)
    }

    private func updateIconForModelState(_ state: TranscriptionEngine.ModelState) {
        guard !AppState.shared.isDictating else { return }

        switch state {
        case .notLoaded, .downloading, .loading:
            statusItem?.button?.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Loading")
            statusItem?.button?.contentTintColor = .systemOrange
        case .ready:
            statusItem?.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "TalkFlo")
            statusItem?.button?.contentTintColor = nil
        case .error:
            statusItem?.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Error")
            statusItem?.button?.contentTintColor = .systemRed
        }
    }

    private func updateIcon(isDictating: Bool) {
        if isDictating {
            statusItem?.button?.image = NSImage(systemSymbolName: "waveform.circle.fill", accessibilityDescription: "Recording")
            statusItem?.button?.contentTintColor = .systemRed
        } else {
            statusItem?.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "TalkFlo")
            statusItem?.button?.contentTintColor = nil
        }
    }

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        showMenu()
    }

    private func showMenu() {
        updateMenu()
        // updateMenu() sets statusItem.menu, so the next click shows it.
        // Pop the menu programmatically under the button:
        if let button = statusItem?.button, let menu = statusItem?.menu {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
            // Clear menu after display so left-click action works again
            statusItem?.menu = nil
        }
    }

    private func updateMenu() {
        let menu = NSMenu()

        // Status header
        let statusItemHeader = NSMenuItem(title: getStatusText(), action: nil, keyEquivalent: "")
        statusItemHeader.isEnabled = false
        menu.addItem(statusItemHeader)

        menu.addItem(NSMenuItem.separator())

        // Quick dictate
        let dictateItem = NSMenuItem(title: "Start Dictation", action: #selector(startDictation), keyEquivalent: "d")
        dictateItem.target = self
        dictateItem.isEnabled = AppState.shared.transcriptionEngine.modelState == .ready
        menu.addItem(dictateItem)

        // History
        let historyItem = NSMenuItem(title: "View History", action: #selector(showHistory), keyEquivalent: "h")
        historyItem.target = self
        menu.addItem(historyItem)

        menu.addItem(NSMenuItem.separator())

        // Settings
        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let updateItem = NSMenuItem(title: "Check for Updates...", action: #selector(checkForUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        // Hotkey hint
        let hotkeyHint = NSMenuItem(title: "Hold Option to dictate", action: nil, keyEquivalent: "")
        hotkeyHint.isEnabled = false
        menu.addItem(hotkeyHint)

        menu.addItem(NSMenuItem.separator())

        // About
        let aboutItem = NSMenuItem(title: "About TalkFlo", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        // Quit
        let quitItem = NSMenuItem(title: "Quit TalkFlo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        self.statusItem?.menu = menu
    }

    private func getStatusText() -> String {
        let modelState = AppState.shared.transcriptionEngine.modelState

        switch modelState {
        case .notLoaded:
            return "Model not loaded"
        case .downloading:
            let progress = Int(AppState.shared.transcriptionEngine.loadingProgress * 100)
            return "Downloading model... \(progress)%"
        case .loading:
            return "Loading model into memory..."
        case .error(let message):
            return "Error: \(message)"
        case .ready:
            if AppState.shared.isDictating {
                return "Recording..."
            } else if !AppState.shared.hasMicrophonePermission {
                return "Microphone Permission Required"
            } else if !AppState.shared.hasAccessibilityPermission {
                return "Accessibility Permission Required"
            } else {
                return "Ready - Hold ⌥ to dictate"
            }
        }
    }

    @objc private func startDictation() {
        statusItem?.menu = nil
        NotificationCenter.default.post(name: .startDictation, object: nil)
    }

    @objc private func showHistory() {
        statusItem?.menu = nil
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .showHistory, object: nil)
    }

    @objc private func openSettings() {
        statusItem?.menu = nil
        NSApp.activate(ignoringOtherApps: true)

        // First, try to find and show existing settings window
        if let settingsWindow = NSApp.windows.first(where: { $0.identifier?.rawValue == "settings" || $0.title.contains("Settings") }) {
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }

        // Post notification to open settings window via SwiftUI
        NotificationCenter.default.post(name: .showSettings, object: nil)

        // Also try the standard SwiftUI Settings approach as fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if NSApp.keyWindow == nil {
                // Try the system Settings action
                if #available(macOS 13.0, *) {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                } else {
                    NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
                }
            }
        }
    }

    @objc private func showAbout() {
        statusItem?.menu = nil
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func checkForUpdates() {
        statusItem?.menu = nil
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .checkForUpdates, object: nil)
    }

    @objc private func showCheatSheet() {
        statusItem?.menu = nil
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .showCheatSheet, object: nil)
    }

    @objc private func showOnboarding() {
        statusItem?.menu = nil
        NSApp.activate(ignoringOtherApps: true)
        // Reset and show onboarding
        OnboardingManager.shared.resetOnboarding()
        NotificationCenter.default.post(name: .showOnboarding, object: nil)
    }
}

// MARK: - Notification Names
extension Notification.Name {
    static let startDictation = Notification.Name("StartDictation")
    static let stopDictation = Notification.Name("StopDictation")
    static let showCheatSheet = Notification.Name("ShowCheatSheet")
    static let showOnboarding = Notification.Name("ShowOnboarding")
    static let showHistory = Notification.Name("ShowHistory")
    static let showSettings = Notification.Name("ShowSettings")
    static let closeOnboarding = Notification.Name("CloseOnboarding")
    static let checkForUpdates = Notification.Name("CheckForUpdates")
}
