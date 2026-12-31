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

# A cached build can retain stringsdata for files that moved to another target.
sync_catalog() {
    local catalog=$1 sources=$2 directory=${2%/*} source name
    local args=()
    if [[ ! -s "$sources" ]]; then
        echo "Missing Swift source list for $catalog in $DERIVED." >&2
        exit 1
    fi
    while IFS= read -r source; do
        name=${source##*/}
        args+=(--stringsdata "$directory/${name%.swift}.stringsdata")
    done < "$sources"
    if [[ -f "$directory/ExtractedAppShortcutsMetadata.stringsdata" ]]; then
        args+=(--stringsdata "$directory/ExtractedAppShortcutsMetadata.stringsdata")
    fi
    xcrun xcstringstool sync "$catalog" "${args[@]}"
}

intermediates="$DERIVED/Build/Intermediates.noindex"
sync_catalog Tinycast/Resources/Localizable.xcstrings \
    "$intermediates/Tinycast.build/Debug/Tinycast.build/Objects-normal/arm64/Tinycast (Debug).SwiftFileList"
sync_catalog Packages/CalculatorEngine/Sources/CalculatorEngine/Resources/Localizable.xcstrings \
    "$intermediates/CalculatorEngine.build/Debug/CalculatorEngine-t.build/Objects-normal/arm64/CalculatorEngine.SwiftFileList"

node Scripts/check-localizations.js
