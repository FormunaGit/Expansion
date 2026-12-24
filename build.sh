#!/usr/bin/env bash
# build the app, write its App Intents index, then sign the bundle.
set -euo pipefail
cd "$(dirname "$0")"

ARGS=()
MAKE_IPA=0
for arg in "$@"; do
  case "$arg" in
    -i|--ipa) MAKE_IPA=1 ;;
    -s|--sign)
      echo "error: do not pass $arg; this script injects the index before signing" >&2
      exit 1
      ;;
    *) ARGS+=("$arg") ;;
  esac
done
set -- ${ARGS[@]+"${ARGS[@]}"}

CONFIG=Debug
prev=
for arg in "$@"; do
  case "$prev" in -c|--configuration) CONFIG=$arg ;; esac
  case "$arg" in -c=*|--configuration=*) CONFIG=${arg#*=} ;; esac
  prev=$arg
done
case "$CONFIG" in
  debug|Debug) CONFIG=Debug ;;
  release|Release) CONFIG=Release ;;
  *) echo "error: unknown configuration $CONFIG" >&2; exit 1 ;;
esac

BUNDLE_ID=$(awk '/^bundleID:/{print $2; exit}' xtool.yml)
MODULE=$(awk '/^product:/{print $2; exit}' xtool.yml)
[ -n "$BUNDLE_ID" ] && [ -n "$MODULE" ] || {
  echo "error: bundleID or product missing from xtool.yml" >&2
  exit 1
}

echo "==> Building $MODULE"
xtool dev build "$@"

APP="xtool/$MODULE.app"
CV_ROOT="xtool/.xtool-tmp/DerivedData/Intermediates.noindex/$MODULE.build"
CV_DIR=$(find "$CV_ROOT" -type d -path "*/$CONFIG-iphoneos/$MODULE-t.build/Objects-normal/arm64" 2>/dev/null | head -n 1)
CV=()
if [ -n "$CV_DIR" ]; then
  while IFS= read -r f; do
    [ -n "$f" ] && CV+=("$f")
  done < <(find "$CV_DIR" -name '*.swiftconstvalues' 2>/dev/null | sort)
fi
[ ${#CV[@]} -gt 0 ] || {
  echo "error: no .swiftconstvalues files under $CV_ROOT" >&2
  exit 1
}

echo "==> Writing Metadata.appintents"
rm -rf "$APP/Metadata.appintents"
python3 Tools/AppIntents/appintents-gen.py \
  --module "$MODULE" \
  --bundle-id "$BUNDLE_ID" \
  --out "$APP/Metadata.appintents" \
  "${CV[@]}"
[ -f "$APP/Metadata.appintents/extract.actionsdata" ] || {
  echo "error: index was not written" >&2
  exit 1
}

echo "==> Signing $APP"
if [ "$(uname -s)" = Darwin ]; then
  codesign --force --deep --sign - "$APP"
else
  xtool _emulate codesign --force --sign - "$APP"
fi

if [ "$MAKE_IPA" = 1 ]; then
  IPA="xtool/$MODULE.ipa"
  echo "==> Packaging $IPA"
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  mkdir -p "$TMP/Payload"
  cp -a "$APP" "$TMP/Payload/"
  rm -f "$IPA"
  (cd "$TMP" && zip -qry "$OLDPWD/$IPA" Payload)
  echo "Done: $IPA"
else
  echo "Done: $APP"
fi
