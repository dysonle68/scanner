#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# DocLens — IPA Packaging Helper (macOS + Xcode 15+)
# =============================================================================
# Usage:
#   ./scripts/build_ipa.sh altstore                 # Unsigned .ipa for AltStore / Sideloadly (free Apple ID compatible)
#   ./scripts/build_ipa.sh testflight               # Signed archive & TestFlight .ipa (local-only, no iCloud entitlement)
#   ./scripts/build_ipa.sh testflight --icloud      # Signed archive & TestFlight .ipa WITH optional iCloud Drive sync
#
# Optional environment overrides:
#   BUNDLE_ID=com.yourname.doclens ./scripts/build_ipa.sh testflight
#   TEAM_ID=ABCDE12345 ./scripts/build_ipa.sh testflight
# =============================================================================

MODE="${1:-altstore}"
ENABLE_ICLOUD_FLAG="NO"
if [[ "${2:-}" == "--icloud" || "${3:-}" == "--icloud" ]]; then
  ENABLE_ICLOUD_FLAG="YES"
fi

PROJECT="DocLens.xcodeproj"
SCHEME="DocLens"
CONFIG="Release"
BUILD_DIR="build"
ARCHIVE_PATH="${BUILD_DIR}/DocLens.xcarchive"
EXPORT_DIR="${BUILD_DIR}/export"

rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"

EXTRA_ARGS=()
if [[ -n "${BUNDLE_ID:-}" ]]; then
  EXTRA_ARGS+=("APP_BUNDLE_IDENTIFIER=${BUNDLE_ID}")
fi
if [[ -n "${TEAM_ID:-}" ]]; then
  EXTRA_ARGS+=("DEVELOPMENT_TEAM=${TEAM_ID}")
fi
if [[ "${ENABLE_ICLOUD_FLAG}" == "YES" ]]; then
  EXTRA_ARGS+=("SWIFT_ACTIVE_COMPILATION_CONDITIONS=ENABLE_ICLOUD" "CODE_SIGN_ENTITLEMENTS=DocLens/DocLens-iCloud.entitlements")
  echo "iCloud sync: ENABLED (requires paid Apple Developer account + iCloud Documents capability)"
else
  EXTRA_ARGS+=("CODE_SIGN_ENTITLEMENTS=DocLens/DocLens.entitlements")
  echo "iCloud sync: DISABLED (zero paid-only entitlements)"
fi

case "${MODE}" in
  altstore)
    echo "Building unsigned .ipa for AltStore / Sideloadly..."
    xcodebuild archive \
      -project "${PROJECT}" \
      -scheme "${SCHEME}" \
      -configuration "${CONFIG}" \
      -sdk iphoneos \
      -archivePath "${ARCHIVE_PATH}" \
      CODE_SIGN_IDENTITY="" \
      CODE_SIGNING_REQUIRED=NO \
      CODE_SIGNING_ALLOWED=NO \
      "${EXTRA_ARGS[@]}"

    mkdir -p "${EXPORT_DIR}/Payload"
    cp -R "${ARCHIVE_PATH}/Products/Applications/DocLens.app" "${EXPORT_DIR}/Payload/"
    (cd "${EXPORT_DIR}" && zip -qry "../DocLens-AltStore.ipa" Payload)
    echo "Done! Sideloadable IPA created at: ${BUILD_DIR}/DocLens-AltStore.ipa"
    echo "AltStore will automatically re-sign this .ipa using your Apple ID on install."
    ;;

  testflight)
    echo "Building signed archive & TestFlight .ipa..."
    xcodebuild archive \
      -project "${PROJECT}" \
      -scheme "${SCHEME}" \
      -configuration "${CONFIG}" \
      -destination "generic/platform=iOS" \
      -archivePath "${ARCHIVE_PATH}" \
      "${EXTRA_ARGS[@]}"

    xcodebuild -exportArchive \
      -archivePath "${ARCHIVE_PATH}" \
      -exportOptionsPlist "Config/ExportOptions-TestFlight.plist" \
      -exportPath "${EXPORT_DIR}" \
      -allowProvisioningUpdates

    echo "Done! TestFlight export created in: ${EXPORT_DIR}/"
    echo "Upload DocLens.ipa via Transporter or Xcode Organizer."
    ;;

  *)
    echo "Unknown mode: ${MODE}"
    echo "Usage: $0 [altstore|testflight] [--icloud]"
    exit 1
    ;;
esac
