#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
sandbox="$(mktemp -d "${TMPDIR:-/tmp}/focus-device.XXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
mkdir "$sandbox/scripts"
cp "$repo_root/scripts/run-device.sh" "$sandbox/scripts/"

cat > "$sandbox/xcrun" <<'SH'
#!/bin/bash
set -eu
[[ "$*" == "devicectl --quiet list devices --json-output "* ]] || exit 2
printf '{"result":{"devices":[%s]}}\n' "$DEVICES" > "${!#}"
SH

cat > "$sandbox/scripts/build-device.sh" <<'SH'
#!/bin/bash
echo "$DEVICE_DESTINATION"
exit 42  # Stop after device selection, before signing or installing.
SH
chmod +x "$sandbox/xcrun" "$sandbox/scripts/build-device.sh"

iphone() {
  cat <<JSON
{
  "identifier": "id-$1",
  "hardwareProperties": {"platform":"iOS", "reality":"physical", "deviceType":"iPhone", "udid":"udid-$1"},
  "deviceProperties": {"bootState":"booted", "name":"$1"},
  "connectionProperties": {"pairingState":"paired", "transportType":"$2"}
}
JSON
}

check_selection() {
  local output status=0
  output="$(PATH="$sandbox:$PATH" RUN_VERBOSE=0 DEVICES="$1" DEVICE_ID="$2" "$sandbox/scripts/run-device.sh" 2>&1)" || status=$?
  if [[ "$status" != "$3" || "$output" != *"$4"* ]]; then
    printf 'Expected status %s and "%s", got status %s\n%s\n' "$3" "$4" "$status" "$output" >&2
    exit 1
  fi
}

usb="$(iphone Cable wired)"
wifi="$(iphone Wireless localNetwork)"
check_selection "$usb" "" 42 "platform=iOS,id=udid-Cable"
check_selection "$wifi" "" 42 "platform=iOS,id=udid-Wireless"
check_selection "$(iphone Other unknown)" "" 1 "No paired iPhone"
check_selection "${usb/paired/unpaired},$wifi" "" 42 "platform=iOS,id=udid-Wireless"
check_selection "${usb/booted/shutdown}" "" 1 "No paired iPhone"
check_selection "${usb/physical/simulator}" "" 1 "No paired iPhone"
check_selection "${usb/iPhone/iPad}" "" 1 "No paired iPhone"
check_selection "$usb,$wifi" "" 1 "More than one iPhone"
check_selection "$usb,$wifi" "id-Cable" 42 "platform=iOS,id=udid-Cable"
check_selection "$usb,$wifi" "udid-Wireless" 42 "platform=iOS,id=udid-Wireless"
check_selection "$usb,$wifi" "Cable" 42 "platform=iOS,id=udid-Cable"
check_selection "$usb,$wifi" "Missing" 1 "DEVICE_ID does not match"
