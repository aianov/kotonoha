#!/bin/bash
# Builds Kotonoha in Release and installs it on an unlocked iPhone. Values come from tools/local.env (see local.env.example).
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f tools/local.env ] && source tools/local.env
: "${ASC_KEY_PATH:?set ASC_KEY_PATH}" "${ASC_KEY_ID:?set ASC_KEY_ID}" "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}" "${DEVICE:?set DEVICE}"
nice -n 10 xcodebuild -project Opaline.xcodeproj -scheme Opaline -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build-device -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" -jobs 8 build 2>&1 | grep -E " error:|BUILD (SUCCEEDED|FAILED)"
xcrun devicectl device install app --device "$DEVICE" build-device/Build/Products/Release-iphoneos/Opaline.app | tail -3
