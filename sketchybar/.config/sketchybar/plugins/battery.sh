#!/bin/sh

BATT="$(pmset -g batt)"
PERCENTAGE="$(echo "$BATT" | grep -Eo "\d+%" | cut -d% -f1)"

if [ "$PERCENTAGE" = "" ]; then
  exit 0
fi

if echo "$BATT" | grep -q "'AC Power'"; then
  ON_AC=1
  SOURCE_FLAG=-c
else
  ON_AC=0
  SOURCE_FLAG=-b
fi

# Macs with a High Power mode use powermode (0 auto, 1 low, 2 high); others use lowpowermode (0/1).
read -r MODE_KEY POWER_MODE <<EOF
$(pmset -g | awk '$1 == "powermode" || $1 == "lowpowermode" { print $1, $2; exit }')
EOF
PREVIOUS_MODE_FILE="${TMPDIR:-/tmp}/sketchybar_${MODE_KEY}_${SOURCE_FLAG#-}"

set_power_mode() {
  sudo -n /usr/bin/pmset "$SOURCE_FLAG" "$MODE_KEY" "$1" 2>/dev/null \
    || osascript -e "do shell script \"/usr/bin/pmset $SOURCE_FLAG $MODE_KEY $1\" with administrator privileges" >/dev/null \
    || return 1
  POWER_MODE="$1"
}

if [ "$SENDER" = "mouse.clicked" ] && [ -n "$MODE_KEY" ]; then
  if [ "$POWER_MODE" = 1 ]; then
    PREVIOUS_MODE="$(cat "$PREVIOUS_MODE_FILE" 2>/dev/null)"
    # the file is writable by any process running as you, and its value reaches a root shell in the osascript fallback
    case "$PREVIOUS_MODE" in
      0|2) ;;
      *) PREVIOUS_MODE=0 ;;
    esac
    set_power_mode "$PREVIOUS_MODE"
  else
    echo "$POWER_MODE" > "$PREVIOUS_MODE_FILE"
    set_power_mode 1
  fi
fi

case "${PERCENTAGE}" in
  9[6-9]|100) ICON="󰁹"
  ;;
  9[0-5]|8[6-9]) ICON="󰂂"
  ;;
  8[0-5]|7[6-9]) ICON="󰂁"
  ;;
  7[0-5]|6[6-9]) ICON="󰂀"
  ;;
  6[0-5]|5[6-9]) ICON="󰁿"
  ;;
  5[0-5]|4[6-9]) ICON="󰁾"
  ;;
  4[0-5]|3[6-9]) ICON="󰁽"
  ;;
  3[0-5]|2[6-9]) ICON="󰁼"
  ;;
  2[0-5]|1[6-9]) ICON="󰁻"
  ;;
  1[0-5]|[6-9]) ICON="󰁺"
  ;;
  *) ICON="󰂎"
esac

if [ "$ON_AC" = 0 ] && [ "$PERCENTAGE" -le 20 ]; then
  ICON_COLOR=0xffed8796
  LABEL_COLOR=0xffed8796
elif [ "$POWER_MODE" = 1 ]; then
  ICON_COLOR=0xffeed49f
  LABEL_COLOR=0xffeed49f
elif [ "$ON_AC" = 1 ]; then
  ICON_COLOR=0xffa6da95
  LABEL_COLOR=0xffa6da95
else
  ICON_COLOR=0xffcbd9d8
  LABEL_COLOR=0xffe6eaea
fi

sketchybar --set "$NAME" icon="$ICON" label="${PERCENTAGE}%" \
  icon.color="$ICON_COLOR" label.color="$LABEL_COLOR"
