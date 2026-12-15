#!/bin/bash
# Merge the strings the compiler extracted into Localizable.xcstrings, as an Xcode build in the IDE
# does; `xcodebuild` alone never writes them back. Run after changing any UI text.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

if [[ $# -eq 0 ]]; then
    # Match the test action so Xcode can reuse compiled Swift files.
    DERIVED=build/DerivedData
    settings=(-destination "platform=macOS,arch=$(uname -m)")
elif [[ $# -eq 1 && $1 == --unsigned ]]; then
    DERIVED=build/strings
    settings=(CODE_SIGNING_ALLOWED=NO)
else
    echo "Usage: $0 [--unsigned]" >&2
    exit 2
fi

xcodebuild build -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
    "${settings[@]}" -derivedDataPath "$DERIVED" -quiet

# A read loop rather than `mapfile`, which is bash 4 — macOS ships bash 3.2.
args=()
while IFS= read -r f; do args+=(--stringsdata "$f"); done < <(
    find "$DERIVED/Build/Intermediates.noindex/Tinycast.build/Debug/Tinycast.build" \
        -name '*.stringsdata'
)
if [[ ${#args[@]} -eq 0 ]]; then
    echo "No extracted strings found in $DERIVED." >&2
    exit 1
fi

# The catalog's file name is its table, so only `Localizable` strings land in it.
xcrun xcstringstool sync Tinycast/Resources/Localizable.xcstrings "${args[@]}"

node Scripts/check-localizations.js
