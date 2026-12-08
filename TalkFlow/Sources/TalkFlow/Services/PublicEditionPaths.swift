import Foundation

/// Keep public-build state separate from the original app, including when run
/// directly with SwiftPM rather than as an application bundle.
enum PublicEditionPaths {
    static var applicationSupport: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("TalkFlo OSS", isDirectory: true)
    }

    static var modelDownloads: URL {
        applicationSupport.appendingPathComponent("Speech Models", isDirectory: true)
    }
}
