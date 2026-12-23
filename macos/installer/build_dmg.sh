#!/bin/bash
# Builds the Mac download: a signed, notarized disk image with Voice Lab and
# a shortcut to the Applications folder.
#
#   macos/installer/build_dmg.sh              the release
#   macos/installer/build_dmg.sh --unsigned   to try the disk image locally;
#                                             macOS blocks it on other Macs
#
# The release needs, once per Mac:
#   1. a "Developer ID Application" certificate
#      (Xcode > Settings > Accounts > Manage Certificates)
#   2. Apple's notary login, saved in the keychain under the name "voice-lab":
#      xcrun notarytool store-credentials voice-lab
set -euo pipefail

cd "$(dirname "$0")/../.."
here="$PWD/macos/installer"
out="$PWD/build/installer/macos"
profile="${VOICE_LAB_NOTARY_PROFILE:-voice-lab}"
signed=true
[[ "${1:-}" == "--unsigned" ]] && signed=false

fail() { echo "error: $*" >&2; exit 1; }

version="$(sed -nE 's/^version: ([0-9.]+)\+.*/\1/p' pubspec.yaml)"
[[ -n "$version" ]] || fail "no version found in pubspec.yaml"
app="$out/Voice Lab.app"
dmg="$out/VoiceLab-${version}_MacOS.dmg"

# Checked first, so a missing certificate or login doesn't cost a build.
if $signed; then
  identity="$(security find-identity -v -p codesigning |
    awk '/"Developer ID Application: / && !found { print $2; found = 1 }')"
  [[ -n "$identity" ]] || fail "no \"Developer ID Application\" certificate in the keychain"
  xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 ||
    fail "no working notary login called \"$profile\"; run: xcrun notarytool store-credentials $profile"
fi

mkdir -p "$out"
if [[ ! -x "$out/venv/bin/dmgbuild" ]]; then
  python3 -m venv "$out/venv"
  "$out/venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild==2.0.0
fi

flutter build macos --release
rm -rf "$app" "$dmg"
ditto "build/macos/Build/Products/Release/Voice Lab.app" "$app"

for arch in arm64 x86_64; do
  lipo "$app/Contents/MacOS/Voice Lab" -verify_arch "$arch" || fail "the app has no $arch code"
done

# Sends a file to Apple and waits. A refusal prints Apple's reasons.
notarize() {
  local answer id
  answer="$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format plist)"
  if [[ "$(plutil -extract status raw - <<<"$answer")" != "Accepted" ]]; then
    id="$(plutil -extract id raw - <<<"$answer")"
    xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
    fail "Apple didn't accept $(basename "$1")"
  fi
}

if $signed; then
  # From the inside out: the app's signature covers the frameworks' ones.
  sign=(codesign --force --timestamp --options runtime --sign "$identity")
  for framework in "$app/Contents/Frameworks/"*; do
    "${sign[@]}" "$framework"
  done
  "${sign[@]}" --entitlements macos/Runner/Release.entitlements "$app"
  codesign --verify --deep --strict "$app"

  # The app gets Apple's approval of its own, so it also opens offline once
  # it's out of the disk image.
  ditto -c -k --keepParent "$app" "$out/notarize.zip"
  notarize "$out/notarize.zip"
  rm "$out/notarize.zip"
  xcrun stapler staple -q "$app"
fi

"$out/venv/bin/dmgbuild" -s "$here/dmg_settings.py" \
  -D app="$app" -D here="$here" "Voice Lab" "$dmg" >/dev/null

if $signed; then
  codesign --timestamp --sign "$identity" "$dmg"
  notarize "$dmg"
  xcrun stapler staple -q "$dmg"

  # What macOS itself will say on someone else's Mac.
  spctl --assess --type execute "$app"
  spctl --assess --type open --context context:primary-signature "$dmg"
fi
hdiutil verify -quiet "$dmg"

echo "Built ${dmg#"$PWD/"} ($(du -h "$dmg" | cut -f1 | xargs))"
$signed || echo "Not signed: only for trying it on this Mac."
