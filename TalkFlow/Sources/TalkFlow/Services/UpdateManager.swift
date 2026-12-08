import AppKit
import Combine

/// Opens the public release list only on an explicit user action.
@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()
    func checkForUpdates() {
        NSWorkspace.shared.open(URL(string: "https://github.com/Biplavn/talkflo/releases")!)
    }
}
