#!/bin/bash
# Usage: ./release.sh "What changed" ["Another change" ...]
#        ./release.sh --cask        (only points the Homebrew cask at the current release)
# Builds, notarizes and staples the app, then publishes it as a GitHub release: a DMG to download, plus
# the zip and feed (appcast.xml) that installed copies update from. Then points the Homebrew cask in
# cesarnml/homebrew-vpnswitch at the DMG. Bump both versions in Info.plist, commit and push first.
#
# Needs: the Developer ID cert, a notarytool keychain profile (NOTARY_PROFILE, default speakit),
# the "vpnswitch" Sparkle key in the login keychain, uv, and gh logged in.
set -euo pipefail
cd "$(dirname "$0")"
NOTARY_PROFILE="${NOTARY_PROFILE:-speakit}"
REPO=cesarnml/vpn-switch
APP=build/VPNSwitch.app
OUT=build/release
ZIP=$OUT/VPNSwitch.zip
DMG=build/VPNSwitch.dmg
die() { echo "release: $*" >&2; exit 1; }
# Uploads time out on a slow connection: try again before giving up.
again() { local n; for n in 1 2 3 4; do "$@" && return; echo "release: try $n didn't work" >&2; sleep 5; done; return 1; }
info() { /usr/libexec/PlistBuddy -c "Print $1" "${2:-Info.plist}"; }
VERSION=$(info CFBundleShortVersionString)
TAG="v$VERSION"

# brew tap cesarnml/vpnswitch; brew trust cesarnml/vpnswitch; brew install --cask vpnswitch
# Reads the DMG that's on the release, so the checksum is the one people get.
cask() {
  local tap=build/homebrew-vpnswitch dl=build/cask-dmg sha
  rm -rf "$tap" "$dl"
  again gh release download "$TAG" --repo "$REPO" --pattern VPNSwitch.dmg --dir "$dl" --clobber || die "the Homebrew cask wasn't updated"
  gh repo clone cesarnml/homebrew-vpnswitch "$tap" -- -q || die "the Homebrew cask wasn't updated"
  sha=$(shasum -a 256 "$dl/VPNSwitch.dmg" | cut -d' ' -f1)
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
# Sparkle compares build numbers, so a release that forgets to raise it would never be offered.
LAST=$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)
if [ -n "$LAST" ]; then
  mkdir -p build
  git show "$LAST:Info.plist" > build/last.plist
  [ "$(info CFBundleVersion)" -gt "$(info CFBundleVersion build/last.plist)" ] || die "CFBundleVersion must be higher than in $LAST"
fi

./build.sh
BIN=build/Sparkle-$(sed -n 's/^SPARKLE_VERSION=//p' build.sh)/bin
[ "$("$BIN/generate_keys" --account vpnswitch -p)" = "$(info SUPublicEDKey)" ] || die "SUPublicEDKey doesn't match the key in the keychain"
SIGNED=$(codesign -dvv "$APP" 2>&1)
[[ "$SIGNED" == *"Authority=Developer ID Application"* && "$SIGNED" == *"Timestamp="* ]] || die "not signed with Developer ID and a timestamp"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/VPNSwitch" --selftest >/dev/null || die "self-test failed"

notarize() {
  local result
  result=$(again xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json) || die "couldn't reach Apple"
  [[ "$result" == *'"Accepted"'* ]] || die "notarization failed: $result"
}
echo "notarizing…"
rm -rf "$OUT" "$DMG"; mkdir -p "$OUT"
ditto -c -k --keepParent "$APP" build/notarize.zip
notarize build/notarize.zip
rm build/notarize.zip
xcrun stapler staple -q "$APP"
spctl --assess --type execute "$APP"

# The update for installed copies, with its notes and signed feed.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
{ echo "<ul>"; for n in "$@"; do
    printf '<li>%s</li>\n' "$(printf '%s' "$n" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g')"; done; echo "</ul>"; } > "$OUT/VPNSwitch.html"
"$BIN/generate_appcast" --account vpnswitch --maximum-deltas 0 --embed-release-notes --link "https://github.com/$REPO" \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" "$OUT"
grep -q 'sparkle:edSignature' "$OUT/appcast.xml" || die "the appcast isn't signed"

# The download for people: drag the app to Applications. The window's art is in assets/dmg.
uvx --quiet --from 'dmgbuild==2.0.0' dmgbuild -s assets/dmg/settings.py -D app="$APP" VPNSwitch "$DMG" >/dev/null || die "couldn't make the DMG"
codesign --sign "$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 | awk '{print $2}')" --timestamp "$DMG"
notarize "$DMG"
xcrun stapler staple -q "$DMG"

# A draft until all files are up: installed copies read the feed from the latest release.
printf -- '- %s\n' "$@" > build/notes.md
gh release create "$TAG" --repo "$REPO" --target "$(git rev-parse HEAD)" --draft --title "VPNSwitch $VERSION" --notes-file build/notes.md
for f in "$DMG" "$ZIP" "$OUT/appcast.xml"; do
  again gh release upload "$TAG" --repo "$REPO" --clobber "$f" || die "couldn't upload $f; the release is still a draft"
done
gh release edit "$TAG" --repo "$REPO" --draft=false --latest
git fetch -q --tags origin
echo "released $TAG"
cask
