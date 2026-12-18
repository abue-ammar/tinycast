#!/bin/bash
# Lint the whole project. `--fix` auto-corrects the mechanical subset first.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

command -v swiftlint >/dev/null || {
    echo "✗ swiftlint not found. Install it with:  brew install swiftlint" >&2
    exit 2
}

# Keep the cache writable in a sandboxed checkout.
lint_options=(--quiet --cache-path "$PWD/build/SwiftLint")
[ "${1:-}" = "--fix" ] && swiftlint lint --fix "${lint_options[@]}"

if ! swiftlint lint "${lint_options[@]}"; then
    echo
    echo "Lint errors above. Warnings do not block; errors do." >&2
    exit 1
fi
# An unclaimed settings anchor or unmarked row fails silently, and nothing else catches it.
if ! node Scripts/check-settings-search.js; then
    exit 1
fi
# An untranslated string still builds and runs, in English, inside a translated window.
if ! node Scripts/check-localizations.js; then
    exit 1
fi
# A migration that a stable release has shipped is dead code, and only this notices.
if ! Scripts/check-migrations.sh; then
    exit 1
fi

echo "✓ lint-clean"
