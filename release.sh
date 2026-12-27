#!/bin/bash
# Usage: ./release.sh "What changed" ["Another change" ...]
#        ./release.sh --cask        (only points the Homebrew cask at the current release)
# Builds, notarizes and staples the app, publishes it as a GitHub release, then updates the Homebrew
# cask in cesarnml/homebrew-vpnswitch. Bump both versions in Info.plist, commit and push first.
#
# Needs: the Developer ID cert, a notarytool keychain profile (NOTARY_PROFILE, default speakit), and gh logged in.
set -euo pipefail
cd "$(dirname "$0")"
NOTARY_PROFILE="${NOTARY_PROFILE:-speakit}"
REPO=cesarnml/vpn-switch
APP=build/VPNSwitch.app
ZIP=build/VPNSwitch.zip
die() { echo "release: $*" >&2; exit 1; }
# Uploads time out on a slow connection: try again before giving up.
again() { local n; for n in 1 2 3 4; do "$@" && return; echo "release: try $n didn't work" >&2; sleep 5; done; return 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
TAG="v$VERSION"

# brew install --cask cesarnml/vpnswitch/vpnswitch
# Reads the zip that's on the release, so the checksum is the one people get.
cask() {
  local tap=build/homebrew-vpnswitch dl=build/cask-zip sha
  rm -rf "$tap" "$dl"
  again gh release download "$TAG" --repo "$REPO" --pattern VPNSwitch.zip --dir "$dl" --clobber || die "the Homebrew cask wasn't updated"
  gh repo clone cesarnml/homebrew-vpnswitch "$tap" -- -q || die "the Homebrew cask wasn't updated"
  sha=$(shasum -a 256 "$dl/VPNSwitch.zip" | cut -d' ' -f1)
  mkdir -p "$tap/Casks"
  sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA@/$sha/" assets/vpnswitch.rb > "$tap/Casks/vpnswitch.rb"
  git -C "$tap" add Casks/vpnswitch.rb
  git -C "$tap" diff --cached --quiet || { git -C "$tap" commit -qm "VPNSwitch $VERSION"; again git -C "$tap" push -q origin HEAD:main || die "the Homebrew cask wasn't updated"; }
  echo "Homebrew cask is at $VERSION"
}

if [ "${1:-}" = --cask ]; then cask; exit; fi
[ $# -gt 0 ] || die 'say what changed: ./release.sh "Fixed X"'
[ "$(git branch --show-current)" = main ] || die "not on main"
[ -z "$(git status --porcelain)" ] || die "uncommitted changes"
git fetch -q --tags origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main isn't pushed"
[ -z "$(git tag -l "$TAG")" ] || die "$TAG already exists; bump the version in Info.plist"

./build.sh
SIGNED=$(codesign -dvv "$APP" 2>&1)
[[ "$SIGNED" == *"Authority=Developer ID Application"* && "$SIGNED" == *"Timestamp="* ]] || die "not signed with Developer ID and a timestamp"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/VPNSwitch" --selftest >/dev/null || die "self-test failed"

echo "notarizing…"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
RESULT=$(again xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json) || die "couldn't reach Apple"
[[ "$RESULT" == *'"Accepted"'* ]] || die "notarization failed: $RESULT"
xcrun stapler staple -q "$APP"
spctl --assess --type execute "$APP"
rm "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# A draft until the file is up, so the latest release always has a download.
printf -- '- %s\n' "$@" > build/notes.md
gh release create "$TAG" --repo "$REPO" --target "$(git rev-parse HEAD)" --draft --title "VPNSwitch $VERSION" --notes-file build/notes.md
again gh release upload "$TAG" --repo "$REPO" --clobber "$ZIP" || die "couldn't upload the zip; the release is still a draft"
gh release edit "$TAG" --repo "$REPO" --draft=false --latest
git fetch -q --tags origin
echo "released $TAG"
cask
