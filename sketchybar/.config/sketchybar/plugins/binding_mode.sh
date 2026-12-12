#!/usr/bin/env bash

if [ "$(rift-cli query binding-mode 2>/dev/null | tr -d '"')" = "service" ]; then
    sketchybar --set "$NAME" drawing=on
else
    sketchybar --set "$NAME" drawing=off
fi
