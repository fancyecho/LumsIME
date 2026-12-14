#!/bin/zsh
# Compiles Support/Shaders.metal into Support/default.metallib, the library SwiftUI's
# ShaderLibrary.default loads from the app. Needs Xcode's Metal Toolchain
# (xcodebuild -downloadComponent MetalToolchain); the result is committed, so the build itself
# (scripts/build.sh, CI, Command Line Tools only) never needs it. Run it after changing a shader.
set -euo pipefail
cd "${0:A:h}/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
xcrun -sdk macosx metal -mmacosx-version-min=14.0 -c Support/Shaders.metal -o $TMP/Shaders.air
xcrun -sdk macosx metallib $TMP/Shaders.air -o Support/default.metallib
ls -l Support/default.metallib
