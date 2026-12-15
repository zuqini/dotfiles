#!/bin/sh

STEPS="20 40 60 80 100"
SOURCE="$(dirname "$0")/../helpers/brightness.swift"
HELPER="${XDG_CACHE_HOME:-$HOME/.cache}/sketchybar/brightness"

# Built on first use and after the source changes; written elsewhere first so a run
# that starts mid-build never finds a half-written binary.
if [ ! -x "$HELPER" ] || [ "$SOURCE" -nt "$HELPER" ]; then
  mkdir -p "$(dirname "$HELPER")"
  swiftc -O "$SOURCE" -o "$HELPER.$$" 2>/dev/null && mv -f "$HELPER.$$" "$HELPER" || {
    rm -f "$HELPER.$$"
    exit 1
  }
fi

if [ "$SENDER" = "mouse.clicked" ]; then
  CURRENT="$("$HELPER")" || exit 1
  NEXT="${STEPS%% *}"
  for STEP in $STEPS; do
    if [ "$STEP" -gt "$CURRENT" ]; then
      NEXT="$STEP"
      break
    fi
  done
  BRIGHTNESS="$("$HELPER" set "$NEXT")" || exit 1
elif [ "$SENDER" = "brightness_change" ] && [ -n "$INFO" ]; then
  BRIGHTNESS="${INFO%.*}"
else
  BRIGHTNESS="$("$HELPER")" || exit 1
fi

case "$BRIGHTNESS" in
  100|9[5-9]) ICON="󰛨"
  ;;
  8[5-9]|9[0-4]) ICON="󱩖"
  ;;
  7[5-9]|8[0-4]) ICON="󱩕"
  ;;
  6[5-9]|7[0-4]) ICON="󱩔"
  ;;
  5[5-9]|6[0-4]) ICON="󱩓"
  ;;
  4[5-9]|5[0-4]) ICON="󱩒"
  ;;
  3[5-9]|4[0-4]) ICON="󱩑"
  ;;
  2[5-9]|3[0-4]) ICON="󱩐"
  ;;
  1[5-9]|2[0-4]) ICON="󱩏"
  ;;
  [5-9]|1[0-4]) ICON="󱩎"
  ;;
  *) ICON="󰛩"
esac

sketchybar --set "$NAME" icon="$ICON" label="${BRIGHTNESS}%"
