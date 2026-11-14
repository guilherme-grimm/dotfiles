#!/usr/bin/env bash
# Right-click menu for the Waybar bluetooth module:
# pick which *connected* device the module displays.
# The choice is persisted into modules.jsonc ("format-device-preference")
# and Waybar is restarted (Waybar only reads that option at startup).
#
# Usage: bt_select.sh [device-alias]
#   With an argument: set that device directly (no menu) — used for testing.
#   Without: rofi menu listing currently connected devices.

set -euo pipefail

MODULES="$HOME/.config/waybar/modules.jsonc"

if [ $# -ge 1 ]; then
    choice="$1"
else
    mapfile -t devices < <(bluetoothctl devices Connected | sed 's/^Device [0-9A-F:]* //')
    if [ "${#devices[@]}" -eq 0 ]; then
        notify-send -a Waybar -u normal "Bluetooth" "No connected devices" 2>/dev/null || true
        exit 0
    fi
    if [ "${#devices[@]}" -eq 1 ]; then
        choice="${devices[0]}"
    else
        choice="$(printf '%s\n' "${devices[@]}" | rofi -dmenu -no-custom -p 'Show device')"
        [ -z "${choice:-}" ] && exit 0
    fi
fi

python3 - "$choice" <<'PY'
import json, re, sys, pathlib
choice = sys.argv[1]
p = pathlib.Path.home() / '.config/waybar/modules.jsonc'
s = p.read_text()
new, n = re.subn(
    r'("format-device-preference": )\[.*?\]',
    r'\g<1>' + json.dumps([choice]),
    s, count=1)
if n != 1:
    sys.exit(f"format-device-preference line not found in {p}")
p.write_text(new)
print(f"preference set to: {choice}")
PY

# Restart the bar so the change takes effect.
pkill waybar 2>/dev/null || true
sleep 0.5
setsid waybar >/dev/null 2>&1 < /dev/null &
