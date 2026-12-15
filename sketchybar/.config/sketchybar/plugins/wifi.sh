#!/bin/sh

ICON_PADDING="${1:-12}"
GAP="${2:-2}"

case "$SENDER" in
  mouse.entered|mouse.exited) exit 0 ;;
esac

SSID="$(ipconfig getsummary en0 | awk -F ' SSID : ' '/ SSID : / {print $2}')"
# Without location access the SSID is redacted, so the most preferred network stands in for it
case "$SSID" in
  *"<redacted>"*) SSID="$(networksetup -listpreferredwirelessnetworks en0 | sed -n '2p' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" ;;
esac

if [ -z "$SSID" ]; then
  sketchybar --set "$NAME" icon="󰖪" icon.color=0xff9fb3b3 \
    label.drawing=off icon.padding_right="$ICON_PADDING"
else
  sketchybar --set "$NAME" icon="󰖩" icon.color=0xffcbd9d8 \
    label="$SSID" label.drawing=on icon.padding_right="$GAP"
fi
