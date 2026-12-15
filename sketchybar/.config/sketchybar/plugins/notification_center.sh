#!/bin/sh

SOURCE="$(dirname "$0")/../helpers/notification_center.swift"
HELPER="${XDG_CACHE_HOME:-$HOME/.cache}/sketchybar/notification_center"
LOG="${TMPDIR:-/tmp}/sketchybar_notification_center.log"

if [ ! -x "$HELPER" ] || [ "$SOURCE" -nt "$HELPER" ]; then
  mkdir -p "$(dirname "$HELPER")"
  swiftc -O "$SOURCE" -o "$HELPER.$$" 2>"$LOG" && mv -f "$HELPER.$$" "$HELPER" || rm -f "$HELPER.$$"
fi

"$HELPER" 2>>"$LOG"
