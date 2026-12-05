#!/bin/bash
# Archive, export and upload one TestFlight build with manual App Store distribution signing.
#
# Usage: ASC_KEY_ID=... ASC_ISSUER_ID=... tools/testflight.sh <build number> [--no-upload]
#
# Needs, once per machine (see docs/HANDOFF.md):
#   - Config/Local.xcconfig with DEVELOPMENT_TEAM (git-ignored)
#   - the App Store Connect key at ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
#   - the Apple Distribution certificate in the login keychain
#   - the profiles "Neffs Health AppStore" and "Neffs Health Widgets AppStore" (tools/asc_provision.py profiles)
# The build number must be higher than the last one uploaded (tools/asc_provision.py app lists them).
set -euo pipefail
BUILD=${1:?usage: tools/testflight.sh <build number> [--no-upload]}
UPLOAD=${2:-}
cd "$(dirname "$0")/.."

TEAM=$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Config/Local.xcconfig | tr -d '[:space:]')
[ -n "$TEAM" ] || { echo "Set DEVELOPMENT_TEAM in Config/Local.xcconfig" >&2; exit 1; }
OUT=.build/testflight/$BUILD
rm -rf "$OUT" && mkdir -p "$OUT"

# Signing settings for the archive only, so simulator builds and tests keep automatic signing.
# The profile is picked per target through the nested TARGET_NAME reference.
cat > "$OUT/distribution.xcconfig" <<EOF
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = Apple Distribution
DEVELOPMENT_TEAM = $TEAM
NEFFS_PROFILE_NeffsHealth = Neffs Health AppStore
NEFFS_PROFILE_NeffsHealthWidgets = Neffs Health Widgets AppStore
PROVISIONING_PROFILE_SPECIFIER = \$(NEFFS_PROFILE_\$(TARGET_NAME))
CURRENT_PROJECT_VERSION = $BUILD
EOF

cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>teamID</key><string>$TEAM</string>
    <key>signingStyle</key><string>manual</string>
    <key>signingCertificate</key><string>Apple Distribution</string>
    <key>provisioningProfiles</key>
    <dict>
        <key>health.neffs.app</key><string>Neffs Health AppStore</string>
        <key>health.neffs.app.widgets</key><string>Neffs Health Widgets AppStore</string>
    </dict>
    <key>uploadSymbols</key><true/>
    <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
EOF

xcodegen generate
xcodebuild -project NeffsHealth.xcodeproj -scheme NeffsHealth -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/testflight/dd \
  -xcconfig "$OUT/distribution.xcconfig" -archivePath "$OUT/NeffsHealth.xcarchive" archive \
  > "$OUT/archive.log" 2>&1 || { grep -E "error:" "$OUT/archive.log" | sort -u >&2; echo "Archive failed; see $OUT/archive.log" >&2; exit 1; }
xcodebuild -exportArchive -archivePath "$OUT/NeffsHealth.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" > "$OUT/export.log" 2>&1 || { grep -E "error" "$OUT/export.log" >&2; exit 1; }
IPA=$(ls "$OUT"/export/*.ipa)
echo "Exported $IPA"

[ "$UPLOAD" = "--no-upload" ] && exit 0
: "${ASC_KEY_ID:?set ASC_KEY_ID}" "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
# Apple's validation catches bundle problems (such as error 90474, orientations) before the upload starts.
xcrun altool --validate-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
xcrun altool --upload-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
