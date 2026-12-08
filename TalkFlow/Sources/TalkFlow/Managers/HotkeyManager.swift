import Carbon
import AppKit
import Combine

// File logger for hotkey debugging
private func hotkeyLog(_ message: @autoclosure () -> String) {}

private let hotkeyLogFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f
}()

/// HotkeyManager handles global keyboard event monitoring for dictation control.
/// Hotkeys are configurable through the settings.
final class HotkeyManager: ObservableObject {
    static let shared = HotkeyManager()

    // Callbacks for dictation - called on main thread
    var onHotkeyPressed: (() -> Void)?
    var onHotkeyReleased: (() -> Void)?
    var onEscapePressed: (() -> Void)?
    var onHandsFreeToggle: (() -> Void)?

    // Callbacks for command mode
    var onCommandModePressed: (() -> Void)?
    var onCommandModeReleased: (() -> Void)?
    private var quickCommandAutoRelease: DispatchWorkItem?

    // State
    @Published private(set) var isHotkeyDown = false
    @Published private(set) var isCommandModeKeyDown = false

    private var flagsMonitor: Any?
    private var keyMonitor: Any?
    private var localFlagsMonitor: Any?
    private var localKeyMonitor: Any?

    // Loaded hotkey configurations
    private var hotkeys: [HotkeyConfig] = []

    // Accessibility permission retry
    private var accessibilityRetryTimer: Timer?
    private var accessibilityRetryCount = 0
    private let maxAccessibilityRetries = 30  // 30 * 2s = 60s of retrying

    // Track modifier key state with thread-safe access
    private let lock = NSLock()
    private var _dictateKeyDown = false
    private var _commandModeKeyDown = false
    private var _lastEventTime: TimeInterval = 0

    private var dictateKeyDown: Bool {
        get { lock.withLock { _dictateKeyDown } }
        set { lock.withLock { _dictateKeyDown = newValue } }
    }

    private var commandModeKeyDown: Bool {
        get { lock.withLock { _commandModeKeyDown } }
        set { lock.withLock { _commandModeKeyDown = newValue } }
    }

    // Debounce to prevent double-triggering
    private let debounceInterval: TimeInterval = 0.05

    private init() {
        loadHotkeys()

        // Observe for hotkey changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(hotkeyConfigChanged),
            name: UserDefaults.didChangeNotification,
            object: nil
        )
    }

    @objc private func hotkeyConfigChanged() {
        loadHotkeys()
        hotkeyLog("Hotkey configuration reloaded")
    }

    private func loadHotkeys() {
        if let data = UserDefaults.standard.data(forKey: "TalkFlowHotkeys"),
           var loaded = try? JSONDecoder().decode([HotkeyConfig].self, from: data) {

            // Migration: Update old Fn-based command_mode to Shift-based
            if let index = loaded.firstIndex(where: { $0.action == "command_mode" && $0.keyCode == 63 }) {
                loaded[index].keyCode = 56  // Update Fn (63) to Shift (56)
                hotkeyLog("Migrated command_mode hotkey from Fn to Shift")

                // Save the migrated config
                if let updatedData = try? JSONEncoder().encode(loaded) {
                    UserDefaults.standard.set(updatedData, forKey: "TalkFlowHotkeys")
                }
            }

            let normalized = HotkeyConfig.normalizedList(loaded)
            hotkeys = normalized
            if normalized != loaded, let updatedData = try? JSONEncoder().encode(normalized) {
                UserDefaults.standard.set(updatedData, forKey: "TalkFlowHotkeys")
                hotkeyLog("Migrated hotkey modifiers to NSEvent modifier raw values")
            }
            hotkeyLog("Loaded \(hotkeys.count) hotkey configurations")
        } else {
            hotkeys = HotkeyConfig.defaults
            hotkeyLog("Using default hotkey configurations")
        }
    }

    private func getHotkey(for action: String) -> HotkeyConfig? {
        return hotkeys.first { $0.action == action && $0.isEnabled }
    }

    func startMonitoring() {
        stopMonitoring()

        hotkeyLog("Setting up event monitors...")

        // CRITICAL: Check accessibility permission FIRST before setting up global monitors
        // Global event monitoring (NSEvent.addGlobalMonitorForEvents) requires Accessibility permission
        let trusted = AXIsProcessTrusted()
        hotkeyLog("AXIsProcessTrusted = \(trusted)")

        if !trusted {
            hotkeyLog("Accessibility permission not granted")
            NSLog("HotkeyManager: ⚠️ Accessibility permission not granted.")

            // Prompt user to grant accessibility permission

            // Still set up local monitor (works without accessibility when app is focused)
            localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                hotkeyLog("LOCAL flags event received!")
                self?.handleFlags(event)
                return event
            }

            // Also set up local key monitor for escape/etc when app is focused
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handleKeyDown(event)
                return event
            }

            NSLog("HotkeyManager: Waiting for Accessibility permission. Only local events will work.")
            hotkeyLog("Only local monitor set up - waiting for accessibility permission")

            // Start polling for accessibility permission (every 2s for 60s)
            startAccessibilityRetryPolling()
            return
        }

        // Global monitor for modifier keys (works when app is not focused)
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            hotkeyLog("GLOBAL flags event received!")
            self?.handleFlags(event)
        }

        // Local monitor for modifier keys (works when app is focused)
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            hotkeyLog("LOCAL flags event received!")
            self?.handleFlags(event)
            return event
        }

        // Global monitor for regular keys
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            hotkeyLog("GLOBAL keyDown event received!")
            self?.handleKeyDown(event)
        }

        NSLog("HotkeyManager: Started monitoring with full permissions")
        hotkeyLog("Started monitoring - all monitors set up (global + local)")
        print("  - Hold Option (⌥) key to dictate")
        print("  - Hold Shift while dictating for command mode")
        print("  - Press Escape to cancel")

        // Verify monitors were created
        if flagsMonitor == nil {
            NSLog("HotkeyManager: ERROR - Global flags monitor is nil even with accessibility!")
            hotkeyLog("ERROR: flagsMonitor is nil despite accessibility being trusted!")
        } else {
            NSLog("HotkeyManager: Global flags monitor created successfully")
            hotkeyLog("All monitors created OK")
        }

        // Snapshot current modifier state. If the dictation modifier was already
        // held when the monitor was installed (or before the app launched), the
        // global monitor will never see a down-transition for it — we'd be stuck
        // waiting for a release event that already happened. Synthesize the
        // press now so the state machine matches reality.
        syncInitialModifierState()
    }

    /// Read the current `NSEvent.modifierFlags` and drive the dictate-key state
    /// machine to match. Idempotent — safe to call whenever the monitor restarts.
    private func syncInitialModifierState() {
        let currentFlags = NSEvent.modifierFlags
        hotkeyLog("Initial modifier snapshot: rawValue=\(currentFlags.rawValue) option=\(currentFlags.contains(.option)) shift=\(currentFlags.contains(.shift)) control=\(currentFlags.contains(.control)) command=\(currentFlags.contains(.command)) fn=\(currentFlags.contains(.function))")

        guard let dictateConfig = getHotkey(for: "dictate") else { return }

        // For modifier-only hotkeys (Option/Shift/Cmd/Control/Fn), infer "down"
        // from the corresponding modifier flag. Skip the keyCode check —
        // there's no event to read a keyCode from at startup time.
        let isModifierOnly: Bool = [58, 61, 56, 60, 59, 62, 55, 54, 63].contains(dictateConfig.keyCode)
        guard isModifierOnly else { return }

        let isHeld: Bool
        switch dictateConfig.keyCode {
        case 58, 61: isHeld = currentFlags.contains(.option)
        case 56, 60: isHeld = currentFlags.contains(.shift)
        case 59, 62: isHeld = currentFlags.contains(.control)
        case 55, 54: isHeld = currentFlags.contains(.command)
        case 63:     isHeld = currentFlags.contains(.function)
        default:     isHeld = false
        }

        if isHeld && !dictateKeyDown {
            hotkeyLog("*** Initial state: dictate modifier already held — synthesizing DOWN ***")
            dictateKeyDown = true
            DispatchQueue.main.async { [weak self] in
                self?.isHotkeyDown = true
                self?.onHotkeyPressed?()
            }
        } else if !isHeld && dictateKeyDown {
            // Recovery path: monitor was stale, modifier already released
            hotkeyLog("*** Initial state: dictate modifier already released — synthesizing UP ***")
            dictateKeyDown = false
            DispatchQueue.main.async { [weak self] in
                self?.isHotkeyDown = false
                self?.onHotkeyReleased?()
            }
        }
    }

    private func startAccessibilityRetryPolling() {
        // Stop any existing timer
        accessibilityRetryTimer?.invalidate()
        accessibilityRetryCount = 0

        // Poll every 2 seconds
        accessibilityRetryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }

            self.accessibilityRetryCount += 1

            if AXIsProcessTrusted() {
                hotkeyLog("✅ Accessibility now granted after \(self.accessibilityRetryCount) checks! Restarting monitoring...")
                NSLog("HotkeyManager: ✅ Accessibility permission granted! Setting up global monitors.")
                timer.invalidate()
                self.accessibilityRetryTimer = nil

                // Update AppState
                DispatchQueue.main.async {
                    AppState.shared.hasAccessibilityPermission = true
                }

                // Restart monitoring with full global monitors
                self.startMonitoring()
            } else if self.accessibilityRetryCount >= self.maxAccessibilityRetries {
                hotkeyLog("⚠️ Accessibility permission not granted after \(self.accessibilityRetryCount) checks (60s). Will keep checking at slower rate.")
                timer.invalidate()

                // Switch to slower polling (every 10s)
                self.accessibilityRetryTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] slowTimer in
                    if AXIsProcessTrusted() {
                        hotkeyLog("✅ Accessibility granted (slow poll)! Restarting monitoring...")
                        slowTimer.invalidate()
                        self?.accessibilityRetryTimer = nil
                        DispatchQueue.main.async {
                            AppState.shared.hasAccessibilityPermission = true
                        }
                        self?.startMonitoring()
                    }
                }
            } else {
                hotkeyLog("Accessibility check \(self.accessibilityRetryCount)/\(self.maxAccessibilityRetries) - still waiting...")
            }
        }
    }

    func stopMonitoring() {
        accessibilityRetryTimer?.invalidate()
        accessibilityRetryTimer = nil

        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
            flagsMonitor = nil
        }
        if let monitor = localFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            localFlagsMonitor = nil
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    private func handleFlags(_ event: NSEvent) {
        let flags = event.modifierFlags
        let currentTime = event.timestamp
        let keyCode = event.keyCode

        // Log all modifier events for debugging. `rawValue` exposes the device-specific
        // bits (left-vs-right, etc.) which are invisible behind `.option`/`.shift`.
        hotkeyLog("Flags event - keyCode: \(keyCode), rawValue: \(flags.rawValue), option: \(flags.contains(.option)), shift: \(flags.contains(.shift)), control: \(flags.contains(.control)), command: \(flags.contains(.command)), fn: \(flags.contains(.function))")

        // Debounce rapid events (read+write under single lock to prevent TOCTOU race)
        lock.lock()
        if currentTime - _lastEventTime < debounceInterval {
            lock.unlock()
            return
        }
        _lastEventTime = currentTime
        lock.unlock()

        // Check configured dictation hotkey
        if let dictateConfig = getHotkey(for: "dictate") {
            let isDictateKeyPressed = isHotkeyPressed(config: dictateConfig, flags: flags, keyCode: keyCode)
            let wasDictateDown = dictateKeyDown

            hotkeyLog("Dictate check: isDictateKeyPressed=\(isDictateKeyPressed), wasDictateDown=\(wasDictateDown)")

            if isDictateKeyPressed && !wasDictateDown {
                // Dictation key pressed - start dictation
                dictateKeyDown = true
                hotkeyLog("*** Dictation key DOWN → calling onHotkeyPressed ***")
                NSLog("HotkeyManager: Dictation key DOWN - starting dictation")
                DispatchQueue.main.async { [weak self] in
                    self?.isHotkeyDown = true
                    self?.onHotkeyPressed?()
                }
            } else if !isDictateKeyPressed && wasDictateDown {
                // Dictation key released - stop dictation
                dictateKeyDown = false
                hotkeyLog("*** Dictation key UP → calling onHotkeyReleased ***")
                NSLog("HotkeyManager: Dictation key UP - stopping dictation")
                DispatchQueue.main.async { [weak self] in
                    self?.isHotkeyDown = false
                    self?.onHotkeyReleased?()
                }
            }
        }

        // Check configured command mode hotkey (while dictating)
        if dictateKeyDown {
            // Always check for Shift while dictating (both left and right shift)
            let isShiftPressed = flags.contains(.shift)
            let wasCommandDown = commandModeKeyDown

            hotkeyLog("Command mode check: dictateKeyDown=\(dictateKeyDown), shift=\(isShiftPressed), wasCommandDown=\(wasCommandDown)")

            if isShiftPressed && !wasCommandDown {
                // Command mode key pressed - enter command mode
                commandModeKeyDown = true
                hotkeyLog("*** COMMAND MODE KEY DOWN - entering COMMAND MODE (Shift pressed) ***")
                DispatchQueue.main.async { [weak self] in
                    self?.isCommandModeKeyDown = true
                    self?.onCommandModePressed?()
                }
            } else if !isShiftPressed && wasCommandDown {
                // Command mode key released - exit command mode
                commandModeKeyDown = false
                hotkeyLog("*** COMMAND MODE KEY UP - exiting COMMAND MODE (Shift released) ***")
                DispatchQueue.main.async { [weak self] in
                    self?.isCommandModeKeyDown = false
                    self?.onCommandModeReleased?()
                }
            }
        } else if !dictateKeyDown && commandModeKeyDown {
            // Dictation ended, reset command mode
            commandModeKeyDown = false
            hotkeyLog("Command mode reset (dictation not active)")
            DispatchQueue.main.async { [weak self] in
                self?.isCommandModeKeyDown = false
            }
        }
    }

    private func isHotkeyPressed(config: HotkeyConfig, flags: NSEvent.ModifierFlags, keyCode: UInt16) -> Bool {
        // Check if the key matches
        let keyMatches = config.keyCode == keyCode

        // Check for modifier-only keys (Option, Shift, Control, Command, Fn)
        let modifierKeyCodes: [UInt16] = [58, 61, 59, 62, 56, 60, 55, 54, 63] // Option L/R, Control L/R, Shift L/R, Command L/R, Fn

        if modifierKeyCodes.contains(config.keyCode) {
            // Modifier-only hotkey: the flagsChanged event carries the modifier
            // bit for the CURRENT state (set on down, cleared on up). Comparing
            // against `wasDictateDown` in the caller handles down/up transitions.
            //
            // The "device-dependent" bits in the raw value (NX_DEVICELALTKEYMASK
            // = 0x20, NX_DEVICERALTKEYMASK = 0x40, etc.) provide a sanity check:
            // if the canonical `.option` bit happens to be filtered out by a
            // remapper but the device bit is present, we still detect the press.
            // We deliberately AVOID a keyCode-only fallback because that would
            // make the release event look identical to the press event.
            let raw = flags.rawValue
            switch config.keyCode {
            case 58, 61: // Option keys
                let deviceOption = raw & (0x20 | 0x40) != 0
                return flags.contains(.option) || deviceOption
            case 56, 60: // Shift keys
                let deviceShift = raw & (0x02 | 0x04) != 0
                return flags.contains(.shift) || deviceShift
            case 59, 62: // Control keys
                let deviceControl = raw & (0x01 | 0x2000) != 0
                return flags.contains(.control) || deviceControl
            case 55, 54: // Command keys
                let deviceCommand = raw & (0x08 | 0x10) != 0
                return flags.contains(.command) || deviceCommand
            case 63: // Fn key
                return flags.contains(.function)
            default:
                return false
            }
        }

        // For regular keys, check both key and modifiers
        return keyMatches
    }

    private func handleKeyDown(_ event: NSEvent) {
        let keyCode = event.keyCode
        let flags = event.modifierFlags

        // Check configured cancel hotkey
        if let cancelConfig = getHotkey(for: "cancel") {
            if matchesHotkey(config: cancelConfig, keyCode: keyCode, flags: flags) {
                NSLog("HotkeyManager: Cancel key pressed")
                DispatchQueue.main.async { [weak self] in
                    self?.onEscapePressed?()
                }
                return
            }
        }

        // Check configured hands-free toggle hotkey
        if let handsFreeConfig = getHotkey(for: "hands_free_toggle") {
            if matchesHotkey(config: handsFreeConfig, keyCode: keyCode, flags: flags) {
                NSLog("HotkeyManager: Hands-free toggle pressed")
                DispatchQueue.main.async { [weak self] in
                    self?.onHandsFreeToggle?()
                }
                return
            }
        }

        // Check configured quick command hotkey
        if let quickCommandConfig = getHotkey(for: "quick_command") {
            if matchesHotkey(config: quickCommandConfig, keyCode: keyCode, flags: flags) {
                NSLog("HotkeyManager: Quick command pressed")
                // For quick command, briefly enter command mode with cancellable auto-release
                quickCommandAutoRelease?.cancel()
                DispatchQueue.main.async { [weak self] in
                    self?.onCommandModePressed?()
                    let workItem = DispatchWorkItem { [weak self] in
                        self?.onCommandModeReleased?()
                    }
                    self?.quickCommandAutoRelease = workItem
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: workItem)
                }
                return
            }
        }
    }

    private func matchesHotkey(config: HotkeyConfig, keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        // Check if key matches
        guard config.keyCode == keyCode else { return false }

        // Check if modifiers match
        let configModifiers = HotkeyConfig.normalizedModifiers(config.modifiers)
        let requiredModifiers: UInt = configModifiers & (
            UInt(NSEvent.ModifierFlags.command.rawValue) |
            UInt(NSEvent.ModifierFlags.shift.rawValue) |
            UInt(NSEvent.ModifierFlags.option.rawValue) |
            UInt(NSEvent.ModifierFlags.control.rawValue)
        )

        let currentModifiers = flags.rawValue & (
            NSEvent.ModifierFlags.command.rawValue |
            NSEvent.ModifierFlags.shift.rawValue |
            NSEvent.ModifierFlags.option.rawValue |
            NSEvent.ModifierFlags.control.rawValue
        )

        // For keys with no modifier requirement, just check the key
        if requiredModifiers == 0 {
            return true
        }

        return UInt(currentModifiers) == requiredModifiers
    }
}
