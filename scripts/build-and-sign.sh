#!/usr/bin/env bash
# Build a standalone macOS executable. Keep ordinary SwiftPM builds unchanged.
set -euo pipefail
if [[ $(uname -s) != Darwin ]]; then
  echo "Standalone signing requires macOS with Xcode Command Line Tools." >&2
  exit 1
fi
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
plist="$root/scripts/event-Info.plist"
entitlements="$root/scripts/event.entitlements"
plutil -lint "$plist" "$entitlements"
# SwiftPM does not track -sectcreate inputs. Changing the path on a plist
# edit forces a relink without deleting an existing release build.
digest=$(shasum -a 256 "$plist" | cut -d ' ' -f 1)
args=(-c release --scratch-path "$root/.build/standalone-$digest")
# Resolve the public SSH dependency on hosts without a GitHub SSH key.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=url.https://github.com/.insteadOf
export GIT_CONFIG_VALUE_0=git@github.com:
swift build "${args[@]}" --product event \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$plist"
bin_path=$(swift build "${args[@]}" --show-bin-path)
identity=${APPLE_SIGNING_IDENTITY:--}
out="$root/.build/standalone"
mkdir -p "$out"
# Only replace the previous output when verification succeeds.
stage=$(mktemp "$out/event.XXXXXX")
trap 'rm -f "$stage"' EXIT
cp "$bin_path/event" "$stage"
chmod 755 "$stage"
codesign --force --sign "$identity" --options runtime --identifier me.frad.event \
  --entitlements "$entitlements" "$stage"
"$root/scripts/verify-signature.sh" "$stage"
mv -f "$stage" "$out/event"
printf 'Built %s/event\n' "$out"
