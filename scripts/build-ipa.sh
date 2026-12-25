#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${SPOTIFY_CLIENT_ID:-}" ]] && [[ ! "${SPOTIFY_CLIENT_ID}" =~ ^[0-9a-fA-F]{32}$ ]]; then
  echo 'SPOTIFY_CLIENT_ID must be a 32-character public Client ID, not a secret.' >&2
  exit 2
fi
swift scripts/generate-icon.swift "$PWD"
xcodegen generate
xcodebuild -project LyricsDrive.xcodeproj -scheme LyricsDrive -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  "SPOTIFY_CLIENT_ID=${SPOTIFY_CLIENT_ID:-}" build
app='build/DerivedData/Build/Products/Release-iphoneos/LyricsDrive.app'
test -d "$app/PlugIns/LyricsDriveWidget.appex"
mkdir -p build/Payload
ditto "$app" build/Payload/LyricsDrive.app
python3 scripts/verify-ipa.py --app build/Payload/LyricsDrive.app
# An ad-hoc signature carries entitlement hints for local re-signing. It does
# not authorize iPhone installation and contains no Apple account/certificate.
python3 scripts/prepare-entitlements.py build/Payload/LyricsDrive.app
codesign --force --sign - --entitlements build/widget-entitlements.plist build/Payload/LyricsDrive.app/PlugIns/LyricsDriveWidget.appex
codesign --force --sign - --entitlements build/app-entitlements.plist build/Payload/LyricsDrive.app
(
  cd build
  /usr/bin/zip -qry LyricsDrive-unsigned.ipa Payload
  shasum -a 256 LyricsDrive-unsigned.ipa > SHA256SUMS.txt
  {
    echo 'No Apple development signature/profile: requires local Apple signing before installation.'
    echo 'An ad-hoc signature carries shared-keychain hints for the local signer.'
    echo 'Source commit:'
    git rev-parse HEAD
    xcodebuild -version
    echo 'Device/CarPlay behavior: not verified by CI.'
  } > BUILD-INFO.txt
)
