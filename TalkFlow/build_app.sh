#!/bin/bash
# Build from an extracted source archive; a Git checkout is not required.
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo "This TalkFlo package targets Apple silicon Macs." >&2
    exit 1
fi

output="${TALKFLO_OUTPUT_DIR:-$PWD}"
mkdir -p "$output"
output="$(cd "$output" && pwd -P)"
app="$output/TalkFlo.app"
if [[ -e "$app" || -L "$app" ]]; then
    echo "Already exists: $app. Set TALKFLO_OUTPUT_DIR to a new folder." >&2
    exit 1
fi

build=(swift build --configuration release --jobs "${TALKFLO_BUILD_JOBS:-2}")
if [[ -n "${TALKFLO_SCRATCH_PATH:-}" ]]; then
    build+=(--scratch-path "$TALKFLO_SCRATCH_PATH")
fi
"${build[@]}"
bin="$("${build[@]}" --show-bin-path)"
test -x "$bin/TalkFlow"

stage="$(mktemp -d "$output/.talkflo-stage.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/TalkFlo.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$bin/TalkFlow" "$bundle/Contents/MacOS/TalkFlo"
install -m 644 Sources/TalkFlow/Resources/Info.plist "$bundle/Contents/Info.plist"
install -m 644 Sources/TalkFlow/Resources/PrivacyInfo.xcprivacy "$bundle/Contents/Resources/"
cp -R ../Docs/Legal "$bundle/Contents/Resources/"
install -m 644 ../LICENSE "$bundle/Contents/Resources/"
cp -R ../NOTICE "$bundle/Contents/Resources/"

if [[ -n "${TALKFLO_SIGN_IDENTITY:-}" ]]; then
    codesign --options runtime --timestamp --entitlements TalkFlow.entitlements \
        --sign "$TALKFLO_SIGN_IDENTITY" "$bundle"
else
    codesign --sign - "$bundle"
fi
codesign --verify --strict "$bundle"
mv -n "$bundle" "$app"
test ! -e "$bundle"  # Refuse to overwrite a bundle created concurrently.
printf 'Built %s\n' "$app"
