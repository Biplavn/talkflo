# TalkFlo

TalkFlo is an MIT-licensed dictation app for Apple silicon Macs. This edition needs no TalkFlo account, subscription, cloud transcription service or API key.

## Download the app

Use **[Releases](https://github.com/Biplavn/talkflo/releases)** for a signed Mac app ZIP when available. GitHub’s **Code → Download ZIP** and automatically attached **Source code** archives contain source, not an app. A Mac app ZIP does not require Xcode.

## Build from a source ZIP or Git clone

Build on an Apple silicon Mac with Swift 6.4 or later (tested toolchain: Xcode 27.2). The pinned packages require Swift 6.4 even though the app targets macOS 13 or later. The first build downloads the pinned Swift packages. Use `swift --version` to check the selected toolchain.

1. Extract the source ZIP or clone the repository.
2. In Terminal, enter the extracted repository’s `TalkFlow` subfolder.
3. Run:

   ```sh
   swift test --configuration release --jobs 2
   bash build_app.sh
   open TalkFlo.app
   ```

The script creates an ad-hoc signed app for development on your own Mac, not a notarized distribution. It does not require Git metadata, environment files, private signing credentials, or a neighbouring checkout. To build another copy without replacing an existing app, set `TALKFLO_OUTPUT_DIR` to a new folder.

## First use

Allow Microphone access for recording and Accessibility for global hotkeys and inserting text into another app. Use Dictation settings to download and select a speech model while online. The app does not bundle model weights. After setup, quit and reopen while offline, focus a text editor such as Notes, and use the configured hotkey. Dictation and cleanup process your text on the Mac, not through an external AI provider. Use **History** if a destination changes while you dictate. History is session-only unless you explicitly turn on saving it.

## Maintainers

This distribution contains the Mac app source only. A Developer ID build uses the same packaging script with `TALKFLO_SIGN_IDENTITY` set to an existing certificate; the maintainership account must separately notarize, staple, and verify the ZIP’s app before publishing. Do not add credentials, local history, model weights or private distribution files to this repo.

See [the MIT license](LICENSE), [third-party notices](Docs/Legal/ThirdPartyNotices.md), and [privacy information](Docs/Legal/PrivacyPolicy.md). Dependency and model licenses are separate from TalkFlo’s MIT license.
