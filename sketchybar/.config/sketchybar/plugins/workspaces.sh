#!/usr/bin/env bash

# Workspace pills: one pill per workspace that has windows or is showing on a display, holding
# its number and one app icon per app. Only pills whose apps changed are recreated; a focus change just recolours.

CACHE="${TMPDIR:-/tmp}/sketchybar_workspaces"
HOVER="${TMPDIR:-/tmp}/sketchybar_workspaces_hover"

# A bare query can omit a display's workspaces, so every space is asked and the results merged.
# rift flags the workspace of the last-clicked display as focused even while keyboard focus is in
# another one, so has_focus follows the focused window and falls back to rift's flag without one.
query_workspaces() {
    {
        rift-cli query workspaces
        for space in $(rift-cli query displays | jq -r '.[] | .active_space_ids[], .inactive_space_ids[]'); do
            rift-cli query workspaces --space-id "$space"
        done
    } 2>/dev/null | jq -sc '
        map(arrays) | add // [] | unique_by(.index)
        | any(.[].windows[]; .is_focused) as $window_focused
        | map(.has_focus = (if $window_focused then any(.windows[]; .is_focused) else .is_focused end))'
}

# This runs before the hover handler: a click_script inherits SENDER from the last hover event.
# After a click on the bar, rift counts that display as current and ignores a switch to the
# workspace already showing on it, leaving keyboard focus elsewhere. A window is then focused
# outright; focusing the display alone does not move keyboard focus.
if [ "$1" = click ]; then
    rift-cli execute workspace switch "$2" >/dev/null
    sleep 0.15
    workspace=$(query_workspaces | jq -c --argjson index "$2" '.[] | select(.index == $index)')
    if [ "$(jq '.has_focus' <<<"$workspace")" != true ]; then
        window=$(jq -c '.windows[0].id // empty' <<<"$workspace")
        [ -n "$window" ] && rift-cli execute window focus --window-id "$window" >/dev/null
    fi
    sketchybar --trigger rift_workspaces_changed
    exit 0
fi

# Hover and focus share one shade, so clicking a hovered pill changes nothing on screen.
pill_color() {
    if [ "$1" = focused ] || [ "$2" = "$(hovered_pill)" ]; then
        echo "background.color=0x44000000"
    else
        echo "background.color=0x00000000"
    fi
}

pill_of() {
    local name=${1#ws.}
    echo "${name%.*}"
}

hovered_pill() {
    pill_of "$(cat "$HOVER" 2>/dev/null)"
}

if [ "$SENDER" = mouse.entered ] || [ "$SENDER" = mouse.exited ]; then
    name=$(pill_of "$NAME")
    if [ "$SENDER" = mouse.entered ]; then
        echo "$NAME" > "$HOVER"
    else
        # Crossing between two icons of one pill sends exited then entered: wait for the entered
        # so the pill is not switched off and on again.
        sleep 0.05
        [ "$(cat "$HOVER" 2>/dev/null)" = "$NAME" ] && rm -f "$HOVER"
    fi
    state=$(jq -r --arg name "$name" '.[] | select(.name == $name) | .state' "$CACHE" 2>/dev/null)
    [ -n "$state" ] || exit 0
    sketchybar --set "wsb.$name" "$(pill_color "$state" "$name")"
    exit 0
fi

workspaces=$(query_workspaces | jq -c '
    map(select(.is_active or (.windows | length > 0)))
    | map({index, name, state: (if .has_focus then "focused" elif .is_active then "active" else "idle" end),
           apps: ([.windows[].bundle_id] | unique | join(" "))})')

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
        [ "$state" = "$was_state" ] || args+=(--set "wsb.$name" "$(pill_color "$state" "$name")")
        last=$end
        continue
    fi

    [ "$was_state" = "-" ] || remove_pill "$name"

    add_member() {
        args+=(--add item "$1" left --move "$1" after "$last"
            --set "$1" label.drawing=off padding_left=0 padding_right=0
            click_script="$0 click $index"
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
        # 2pt in and 14pt wide, so the pill's ends are the number and a spacer member, and each cell is 22 wide.
        add_member "ws.$name.l"
        args+=(--set "$last" icon="$name" icon.font="Iosevka Nerd Font:Regular:13.0"
            icon.color=0xff9fb3b3 icon.padding_left=13 icon.padding_right=7)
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
    args+=(--add bracket "wsb.$name" "/ws\.$name\..*/"
        --set "wsb.$name" background.drawing=on background.height=32 background.corner_radius=16
        "$(pill_color "$state" "$name")")
done < <(jq -r --argjson was "$previous" '
    .[] | . as $w | ($was | map(select(.name == $w.name)) | first) as $p
    | [.index, .name, .state, .apps, ($p.state // "-"), ($p.apps // "")]
    | map(if . == "" then "-" else . end) | @tsv' <<<"$workspaces")

[ ${#args[@]} -eq 0 ] || sketchybar "${args[@]}"
echo "$workspaces" > "$CACHE"
