#!/usr/bin/env bash

# Workspace pills: one pill per workspace that has windows or is showing on a display, holding
# one app icon per app. Only pills whose apps changed are recreated; a focus change just recolours.

CACHE="${TMPDIR:-/tmp}/sketchybar_workspaces"

pill_colors() {
    case "$1${2:+-hover}" in
        focused) echo "background.color=0x44000000" ;;
        focused-hover) echo "background.color=0x66000000" ;;
        *-hover) echo "background.color=0x44000000" ;;
        *) echo "background.color=0x00000000" ;;
    esac
}

if [ "$SENDER" = mouse.entered ] || [ "$SENDER" = mouse.exited ]; then
    name=${NAME#ws.}
    name=${name%.*}
    state=$(jq -r --arg name "$name" '.[] | select(.name == $name) | .state' "$CACHE" 2>/dev/null)
    [ -n "$state" ] || exit 0
    # shellcheck disable=SC2046
    sketchybar --set "wsb.$name" $(pill_colors "$state" $([ "$SENDER" = mouse.entered ] && echo hover))
    exit 0
fi

# A bare query can omit a display's workspaces, so every space is asked and the results merged.
workspaces=$(
    {
        rift-cli query workspaces
        for space in $(rift-cli query displays | jq -r '.[] | .active_space_ids[], .inactive_space_ids[]'); do
            rift-cli query workspaces --space-id "$space"
        done
    } 2>/dev/null | jq -sc '
        map(arrays) | add // [] | unique_by(.index)
        | map(select(.is_active or (.windows | length > 0)))
        | map({index, name, state: (if .is_focused then "focused" elif .is_active then "active" else "idle" end),
               apps: ([.windows[].bundle_id] | unique | join(" "))})'
)

[ -n "$workspaces" ] && [ "$workspaces" != "[]" ] || exit 0
previous=$(cat "$CACHE" 2>/dev/null)
[ "$workspaces" = "$previous" ] && exit 0
[ -n "$previous" ] || previous='[]'

args=()

remove_pill() {
    args+=(--remove "wsb.$1" --remove "/ws\.$1\..*/")
}

while read -r name; do
    remove_pill "$name"
done < <(jq -r --argjson now "$workspaces" '.[].name | select(. as $n | $now | all(.name != $n))' <<<"$previous")

last=apple.logo

while IFS=$'\t' read -r index name state apps was_state was_apps; do
    # "-" stands for no apps: read would collapse an empty tab-separated field
    end=$([ "$apps" = - ] && echo "ws.$name.0" || echo "ws.$name.r")
    if [ "$was_state" != "-" ] && [ "$apps" = "$was_apps" ]; then
        # shellcheck disable=SC2046
        [ "$state" = "$was_state" ] || args+=(--set "wsb.$name" $(pill_colors "$state"))
        last=$end
        continue
    fi

    [ "$was_state" = "-" ] || remove_pill "$name"

    add_member() {
        args+=(--add item "$1" left --move "$1" after "$last"
            --set "$1" label.drawing=off padding_left=0 padding_right=0
            click_script="rift-cli execute workspace switch $index"
            script="$0"
            --subscribe "$1" mouse.entered mouse.exited)
        last=$1
    }

    if [ "$apps" = - ]; then
        add_member "ws.$name.0"
        args+=(--set "$last" icon="$name" icon.font="Iosevka Nerd Font:Regular:13.0"
            icon.color=0xffcbd9d8 icon.padding_left=15 icon.padding_right=15)
    else
        # An image-only icon is drawn at the start of its cell whatever the icon padding, about
        # 2pt in and 14pt wide, so the pill's insets are spacer members and each cell is 22 wide.
        add_member "ws.$name.l"
        args+=(--set "$last" icon.drawing=off width=13)
        n=0
        for app in $apps; do
            add_member "ws.$name.$n"
            args+=(--set "$last" icon.background.drawing=on icon.background.color=0x00000000
                icon.background.image="app.$app" icon.background.image.scale=0.55
                icon.padding_left=0 icon.padding_right=0 icon.width=22)
            n=$((n + 1))
        done
        add_member "ws.$name.r"
        args+=(--set "$last" icon.drawing=off width=9)
    fi
    # shellcheck disable=SC2046
    args+=(--add bracket "wsb.$name" "/ws\.$name\..*/"
        --set "wsb.$name" background.drawing=on background.height=32 background.corner_radius=16
        $(pill_colors "$state"))
done < <(jq -r --argjson was "$previous" '
    .[] | . as $w | ($was | map(select(.name == $w.name)) | first) as $p
    | [.index, .name, .state, .apps, ($p.state // "-"), ($p.apps // "")]
    | map(if . == "" then "-" else . end) | @tsv' <<<"$workspaces")

[ ${#args[@]} -eq 0 ] || sketchybar "${args[@]}"
echo "$workspaces" > "$CACHE"
