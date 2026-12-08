import Foundation
import AppKit
import AVFoundation

/// Audio and visual feedback system for command mode
@MainActor
public class CommandFeedbackSystem {
    public static let shared = CommandFeedbackSystem()

    // MARK: - Configuration

    public struct Configuration {
        public var audioEnabled: Bool = true
        public var audioVolume: Float = 0.5
        public var hapticEnabled: Bool = true
        public var visualEnabled: Bool = true

        public init() {}
    }

    private var config = Configuration()

    // MARK: - Audio Players

    private var enterSound: NSSound?
    private var exitSound: NSSound?
    private var successSound: NSSound?
    private var errorSound: NSSound?
    private var confirmSound: NSSound?
    private var executingSound: NSSound?
    private var cancelSound: NSSound?

    // MARK: - Synthesizer for spoken feedback

    private let synthesizer = NSSpeechSynthesizer()

    // MARK: - Initialization

    private init() {
        setupSounds()
        synthesizer.setVoice(NSSpeechSynthesizer.VoiceName(rawValue: "com.apple.voice.compact.en-US.Samantha"))
    }

    private func setupSounds() {
        // Use system sounds or create synthesized tones
        // For now, use system sounds that are guaranteed to exist
        enterSound = NSSound(named: "Tink")
        exitSound = NSSound(named: "Pop")
        successSound = NSSound(named: "Glass")
        errorSound = NSSound(named: "Basso")
        confirmSound = NSSound(named: "Morse")
        executingSound = NSSound(named: "Purr")
        cancelSound = NSSound(named: "Funk")
    }

    // MARK: - Public API

    /// Configure feedback settings
    public func configure(_ config: Configuration) {
        self.config = config
    }

    /// Play sound when entering command mode
    public func playEnterCommandMode() {
        playSound(enterSound)
    }

    /// Play sound when exiting command mode
    public func playExitCommandMode() {
        playSound(exitSound)
    }

    /// Play sound for successful command execution
    public func playSuccess() {
        playSound(successSound)
    }

    /// Play sound for command error
    public func playError() {
        playSound(errorSound)
    }

    /// Play sound when command needs confirmation
    public func playNeedsConfirmation() {
        playSound(confirmSound)
    }

    /// Play sound while executing
    public func playExecuting() {
        playSound(executingSound)
    }

    /// Play sound for cancelled command
    public func playCancel() {
        playSound(cancelSound)
    }

    /// Speak text feedback
    public func speak(_ text: String) {
        guard config.audioEnabled else { return }
        synthesizer.startSpeaking(text)
    }

    /// Stop speaking
    public func stopSpeaking() {
        synthesizer.stopSpeaking()
    }

    /// Show visual notification
    public func showNotification(title: String, message: String, type: NotificationType) {
        guard config.visualEnabled else { return }

        // Post notification for UI to display
        NotificationCenter.default.post(
            name: .commandFeedbackNotification,
            object: nil,
            userInfo: [
                "title": title,
                "message": message,
                "type": type.rawValue
            ]
        )
    }

    // MARK: - Notification Types

    public enum NotificationType: String {
        case info
        case success
        case warning
        case error
    }

    // MARK: - Contextual Feedback

    /// Provide contextual audio feedback for a command
    public func provideFeedback(for intent: AdvancedCommandEngine.CommandIntent, success: Bool) {
        if success {
            playSuccess()

            // Optional spoken confirmation for important actions
            switch intent {
            case .deleteAll:
                speak("Cleared")
            case .undo:
                speak("Undone")
            case .translate:
                speak("Translated")
            default:
                break
            }
        } else {
            playError()
        }
    }

    /// Announce available commands
    public func announceHelp(commands: [AdvancedCommandEngine.CommandIntent]) {
        let commandNames = commands.prefix(5).map {
            $0.rawValue.replacingOccurrences(of: "_", with: " ")
        }
        let text = "Available commands: " + commandNames.joined(separator: ", ")
        speak(text)
    }

    /// Announce suggestions
    public func announceSuggestions(_ suggestions: [AdvancedCommandEngine.CommandSuggestion]) {
        guard !suggestions.isEmpty else { return }

        let text = "Suggestions: " + suggestions.prefix(3).map { $0.displayText }.joined(separator: ", ")
        speak(text)
    }

    // MARK: - Private Methods

    private func playSound(_ sound: NSSound?) {
        guard config.audioEnabled, let sound = sound else { return }

        sound.volume = config.audioVolume
        sound.play()
    }
}

// MARK: - Notification Name

extension Notification.Name {
    static let commandFeedbackNotification = Notification.Name("commandFeedbackNotification")
}
