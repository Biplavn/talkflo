import Foundation
import AppKit

/// MediaController handles pausing/resuming media during dictation.
/// DISABLED by default - media key simulation can trigger Music app to open.
/// Users should manually pause their media if needed.
class MediaController {

    @MainActor
    static func pause() {
        // DISABLED: Media key simulation opens Music app when no media is playing
        // This causes unwanted behavior. Users can manually pause their media.
        //
        // To re-enable, uncomment the code below and set pauseMediaDuringDictation = true in settings
        //
        // guard AppState.shared.settings.pauseMediaDuringDictation else { return }
        // simulateMediaKey(key: NX_KEYTYPE_PLAY)
    }

    @MainActor
    static func resume() {
        // DISABLED: See pause() for explanation
        //
        // guard AppState.shared.settings.pauseMediaDuringDictation else { return }
        // simulateMediaKey(key: NX_KEYTYPE_PLAY)
    }

    /// Simulate pressing a media key (play/pause)
    /// Note: This can trigger Music app to open if no media is playing
    @available(*, deprecated, message: "Media key simulation can trigger Music app")
    private static func simulateMediaKey(key: Int32) {
        // Create key down event
        let keyDown = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xa00),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: Int((key << 16) | (0xa << 8)),
            data2: -1
        )

        // Create key up event
        let keyUp = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xb00),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: Int((key << 16) | (0xb << 8)),
            data2: -1
        )

        // Post the events
        if let downEvent = keyDown?.cgEvent {
            downEvent.post(tap: .cghidEventTap)
        }
        if let upEvent = keyUp?.cgEvent {
            upEvent.post(tap: .cghidEventTap)
        }
    }
}

// Media key constants
private let NX_KEYTYPE_PLAY: Int32 = 16
