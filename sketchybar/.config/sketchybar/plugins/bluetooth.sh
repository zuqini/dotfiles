#!/bin/sh

ICON_PADDING="${1:-12}"
GAP="${2:-2}"

BT="$(system_profiler SPBluetoothDataType -json 2>/dev/null)"
STATE="$(echo "$BT" | jq -r '.SPBluetoothDataType[0].controller_properties.controller_state // empty')"

# pmset knows the battery of accessories system_profiler doesn't, such as BLE keyboards, but also
# lists ones that are only in range, so it is matched against the connected names. Its names are
# MacRoman and system_profiler's UTF-8, so both are compared without their non-ASCII bytes.
# The lowest battery is shown, as the one that needs charging first.
BATTERY="$({
  echo "$BT" | jq -r '.SPBluetoothDataType[0].device_connected // [] | .[] | keys[]'
  echo "--"
  pmset -g accps
} | LC_ALL=C tr -d '\200-\377' | awk -F '\t' '
  $0 == "--" { in_pmset = 1; next }
  !in_pmset { connected[$0] = 1; next }
  $2 ~ /^[0-9]+%/ {
    name = $1
    sub(/^ -/, "", name)
    sub(/ \(id=-?[0-9]+\)$/, "", name)
    if ((name in connected) && (lowest == "" || $2 + 0 < lowest)) lowest = $2 + 0
  }
  END { print lowest }')"

[ -n "$STATE" ] || exit 0

if [ "$STATE" != "attrib_on" ]; then
  sketchybar --set "$NAME" icon="󰂲" icon.color=0xff9fb3b3 \
    label.drawing=off icon.padding_right="$ICON_PADDING"
  exit 0
fi

if [ -z "$BATTERY" ]; then
  sketchybar --set "$NAME" icon="󰂯" icon.color=0xffcbd9d8 \
    label.drawing=off icon.padding_right="$ICON_PADDING"
  exit 0
fi

case "$BATTERY" in
  100|9[5-9]) ICON="󰥈" ;;
  9[0-4]) ICON="󰥆" ;;
  8[0-9]) ICON="󰥅" ;;
  7[0-9]) ICON="󰥄" ;;
  6[0-9]) ICON="󰥃" ;;
  5[0-9]) ICON="󰥂" ;;
  4[0-9]) ICON="󰥁" ;;
  3[0-9]) ICON="󰥀" ;;
  2[0-9]) ICON="󰤿" ;;
  1[0-9]) ICON="󰤾" ;;
  *) ICON="󰥇" ;;
esac

if [ "$BATTERY" -le 20 ]; then
  ICON_COLOR=0xffed8796
  LABEL_COLOR=0xffed8796
else
  ICON_COLOR=0xffcbd9d8
  LABEL_COLOR=0xffe6eaea
fi

sketchybar --set "$NAME" icon="$ICON" icon.color="$ICON_COLOR" \
  label="${BATTERY}%" label.color="$LABEL_COLOR" label.drawing=on icon.padding_right="$GAP"
