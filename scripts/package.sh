#!/bin/zsh
# Builds a universal app, zips it and signs it for a GitHub release
#   → dist/LumaIME.zip and dist/LumaIME.zip.sig (upload both).
# Signs with the key at $LUMA_SIGNING_KEY (default ~/.config/luma/release-signing.key), which
# must match releasePublicKey in Sources/App/Updater.swift: the app installs no update without it.
set -euo pipefail
cd "${0:A:h}/.."
KEY=${LUMA_SIGNING_KEY:-$HOME/.config/luma/release-signing.key}
PUBLIC=$(sed -n 's/.*releasePublicKey: String? = "\([^"]*\)".*/\1/p' Sources/App/Updater.swift)
[[ -n $PUBLIC ]] || { echo "releasePublicKey not found in Sources/App/Updater.swift" >&2; exit 1; }
[[ -f $KEY ]] || { echo "signing key not found at $KEY (set LUMA_SIGNING_KEY)" >&2; exit 1; }

./scripts/build.sh
mkdir -p dist
rm -f dist/LumaIME.zip dist/LumaIME.zip.sig
ditto -c -k --norsrc --noextattr --keepParent build/LumaIME.app dist/LumaIME.zip
swift scripts/sign_release.swift sign "$KEY" dist/LumaIME.zip "$PUBLIC"
ls -lh dist/LumaIME.zip dist/LumaIME.zip.sig
shasum -a 256 dist/LumaIME.zip
