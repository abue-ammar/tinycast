#!/bin/bash
set -euo pipefail

# A versioned symlink can point to a release candidate. Single-install images use Xcode.app.
app="$(find -E /Applications -maxdepth 1 -type d -regex '.*/Xcode_27(\.[0-9]+)*\.app' | sort -V | tail -n1)"
export DEVELOPER_DIR="${app:-/Applications/Xcode.app}/Contents/Developer"
version="$(xcodebuild -version)"
echo "$version"
if ! grep -Eq '^Xcode 27(\.[0-9]+)*$' <<< "$version" ||
    ! grep -Eq '^Build version [0-9]+[A-Z][0-9]+$' <<< "$version"; then
    echo "::error::A released Xcode 27.x is required."
    exit 1
fi
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
