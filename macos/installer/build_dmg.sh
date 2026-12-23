#!/bin/bash
# Builds the Mac download: a disk image with Voice Lab, signed and notarized,
# and a shortcut to the Applications folder.
#
#   macos/installer/build_dmg.sh              the release
#   macos/installer/build_dmg.sh --unsigned   to try the disk image locally;
#                                             macOS blocks it on other Macs
#
# The release needs Xcode signed in to the Apple Developer account
# (Xcode > Settings > Accounts). Xcode signs the app with a certificate Apple
# keeps, and sends it to Apple's security check, so there are no other
# certificates or passwords to set up.
set -euo pipefail

cd "$(dirname "$0")/../.."
here="$PWD/macos/installer"
out="$PWD/build/installer/macos"
signed=true
[[ "${1:-}" == "--unsigned" ]] && signed=false

fail() { echo "error: $*" >&2; exit 1; }

# Runs a command quietly. If it fails, shows the end of what it said.
quietly() {
  "$@" >"$out/last-step.log" 2>&1 || { tail -30 "$out/last-step.log" >&2; fail "$1 failed"; }
}

version="$(sed -nE 's/^version: ([0-9.]+)\+.*/\1/p' pubspec.yaml)"
[[ -n "$version" ]] || fail "no version found in pubspec.yaml"
archive="$out/VoiceLab.xcarchive"
app="$out/app/Voice Lab.app"
dmg="$out/VoiceLab-${version}_MacOS.dmg"

mkdir -p "$out"
if [[ ! -x "$out/venv/bin/dmgbuild" ]]; then
  python3 -m venv "$out/venv"
  "$out/venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild==2.0.0
fi
rm -rf "$archive" "$out/app" "$out/upload" "$dmg"

echo "Building Voice Lab $version..."
quietly flutter build macos --release --config-only
quietly xcodebuild archive -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination "generic/platform=macOS" -archivePath "$archive" \
  ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO

if $signed; then
  echo "Signing it and sending it to Apple..."
  quietly xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/upload" \
    -exportOptionsPlist "$here/export_options.plist" -allowProvisioningUpdates

  # Apple usually answers within a few minutes. Until then this command fails.
  echo "Waiting for Apple's approval..."
  approved=false
  for _ in $(seq 60); do
    if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$out/app" \
      >"$out/last-step.log" 2>&1; then
      approved=true
      break
    fi
    grep -q "is processing" "$out/last-step.log" || break
    sleep 15
  done
  if ! $approved; then
    tail -5 "$out/last-step.log" >&2
    fail "no approval from Apple; Xcode > Window > Organizer shows why"
  fi
else
  mkdir -p "$out/app"
  ditto "$archive/Products/Applications/Voice Lab.app" "$app"
fi

codesign --verify --deep --strict "$app"
for arch in arm64 x86_64; do
  lipo "$app/Contents/MacOS/Voice Lab" -verify_arch "$arch" || fail "the app has no $arch code"
done
if $signed; then
  # What macOS itself will say on someone else's Mac, online or offline.
  xcrun stapler validate -q "$app"
  spctl --assess --type execute "$app"
fi

"$out/venv/bin/dmgbuild" -s "$here/dmg_settings.py" \
  -D app="$app" -D here="$here" "Voice Lab" "$dmg" >/dev/null
hdiutil verify -quiet "$dmg"

echo "Built ${dmg#"$PWD/"} ($(du -h "$dmg" | cut -f1 | xargs))"
$signed || echo "Not signed: only for trying it on this Mac."
