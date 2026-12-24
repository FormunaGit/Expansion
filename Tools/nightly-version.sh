#!/usr/bin/env bash
set -euo pipefail

IPA=${1:?usage: nightly-version.sh <ipa> [version]}
VERSION=${2:-0.0.0}
IPA="$(cd "$(dirname "$IPA")" && pwd)/$(basename "$IPA")"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unzip -q "$IPA" -d "$TMP"

while IFS= read -r -d '' plist; do
  python3 - "$plist" "$VERSION" <<'PY'
import plistlib, sys
path, version = sys.argv[1], sys.argv[2]
with open(path, "rb") as f:
    data = plistlib.load(f)
data["CFBundleShortVersionString"] = version
data["CFBundleVersion"] = version
with open(path, "wb") as f:
    plistlib.dump(data, f, fmt=plistlib.FMT_BINARY)
PY
done < <(find "$TMP/Payload" -name Info.plist -type f -print0)

if [ "$(uname -s)" = Darwin ]; then
  # Sign nested bundles first, then the app.
  while IFS= read -r -d '' bundle; do
    codesign --force --sign - "$bundle"
  done < <(find "$TMP/Payload" -name '*.appex' -type d -print0)
  while IFS= read -r -d '' bundle; do
    codesign --force --sign - "$bundle"
  done < <(find "$TMP/Payload" -maxdepth 1 -name '*.app' -type d -print0)
fi

rm -f "$IPA"
(cd "$TMP" && zip -qry "$IPA" Payload)
echo "Set version $VERSION in $IPA"
