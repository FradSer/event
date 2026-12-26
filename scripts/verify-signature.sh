#!/usr/bin/env bash
# Verify a single-architecture output from build-and-sign.sh without opening
# Calendar, Reminders or the EventKit store.
set -euo pipefail
binary=${1:?Usage: verify-signature.sh path/to/event}
codesign --verify --strict --verbose=2 "$binary"
signature=$(codesign -d --verbose=4 "$binary" 2>&1)
grep -Fxq 'Identifier=me.frad.event' <<< "$signature"
grep -Eq 'flags=.*\(.*runtime.*\)' <<< "$signature"

# Read raw section bytes. otool -s can print words in architecture-specific
# byte order, whereas the section offset and size are unambiguous.
location=$(otool -l "$binary" | awk '
  $1 == "sectname" { info = ($2 == "__info_plist") }
  info && $1 == "segname" { info = ($2 == "__TEXT") }
  info && $1 == "size" { size = $2 }
  info && $1 == "offset" { print $2, size; info = 0 }
')
read -r offset size <<< "$location"
[[ $offset =~ ^[0-9]+$ && $size =~ ^0x[0-9a-fA-F]+$ ]]
scratch=$(mktemp -d)
trap 'rm -f "$scratch/info.plist" "$scratch/entitlements.plist"; rmdir "$scratch"' EXIT
dd if="$binary" of="$scratch/info.plist" bs=1 skip="$offset" count="$((size))" 2>/dev/null
[[ $(plutil -extract CFBundleIdentifier raw -o - "$scratch/info.plist") == me.frad.event ]]
for domain in Calendars Reminders; do
  for scope in '' FullAccess WriteOnlyAccess; do
    key="NS${domain}${scope}UsageDescription"
    value=$(plutil -extract "$key" raw -o - "$scratch/info.plist")
    [[ -n "$value" ]]
  done
done
codesign -d --entitlements - "$binary" > "$scratch/entitlements.plist"
for domain in calendars reminders; do
  key="com.apple.security.personal-information.$domain"
  [[ $(/usr/libexec/PlistBuddy -c "Print :$key" "$scratch/entitlements.plist") == true ]]
done
printf 'Verified EventKit usage descriptions, identifier, hardened runtime and entitlements.\n'
