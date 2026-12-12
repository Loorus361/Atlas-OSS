#!/bin/bash
# Gemeinsame Option für beide Beta-Builds, solange die lokalen Profile noch kein PCC erlauben.
# Aufruf aus den Bauskripten mit dem jeweiligen Beta-Entitlement.
ATLAS_SCAN_FLAGS=()
if [[ "${ATLAS_LOCAL_SCAN:-}" == 1 ]]; then
  ATLAS_SCAN_DIR="$(mktemp -d /private/tmp/Atlas-Scan.XXXXXXXX)"
  atlas_cleanup_scan_profile() {
    rm -f "$ATLAS_SCAN_DIR/local.entitlements"
    rmdir "$ATLAS_SCAN_DIR"
  }
  trap atlas_cleanup_scan_profile EXIT
  cp "$1" "$ATLAS_SCAN_DIR/local.entitlements"
  /usr/libexec/PlistBuddy -c 'Delete :com.apple.developer.private-cloud-compute' "$ATLAS_SCAN_DIR/local.entitlements"
  ATLAS_SCAN_FLAGS=("ATLAS_BETA_ENTITLEMENTS=$ATLAS_SCAN_DIR/local.entitlements" "ATLAS_PCC_FLAG=")
  echo "Beta ohne Private Cloud Compute. Belege nur von Hand erfassen."
fi
