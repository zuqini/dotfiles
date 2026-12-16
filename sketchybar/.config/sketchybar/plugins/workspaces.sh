#!/usr/bin/env bash

# Workspace pills: one pill per workspace that has windows or is showing on a display, holding
# its name and one app icon per app. A focus change just recolours, and a pill is refilled in place.
# Items are named after a number of the pill's own: a workspace name can hold spaces and brackets
# ("1 (2)" on a second Mission Control desktop), which break word splitting and the bracket's regex.

CACHE="${TMPDIR:-/tmp}/sketchybar_workspaces"
HOVER="${TMPDIR:-/tmp}/sketchybar_workspaces_hover"

# A bare query can omit a display's workspaces, so every space is asked and the results merged.
# Each Mission Control desktop has its own set of workspaces, one of them active, so a desktop that
# isn't showing has its active and focused flags cleared or its empty workspace would get a pill.
# rift flags the workspace of the last-clicked display as focused even while keyboard focus is in
# another one, so has_focus follows the focused window and falls back to rift's flag without one.
# A workspace's own windows keep is_focused after focus moves to an empty display, so the focused
# window comes from the window query instead.
query_workspaces() {
    local focused
    focused=$(rift-cli query windows 2>/dev/null | jq -c '[.[] | select(.is_focused) | .id]')
    {
        rift-cli query workspaces
        displays=$(rift-cli query displays)
        while read -r display space; do
            rift-cli query workspaces --space-id "$space" | jq -c --arg display "$display" 'map(.display = $display)'
        done < <(jq -r '.[] | .uuid as $uuid | .active_space_ids[] | "\($uuid) \(.)"' <<<"$displays")
        for space in $(jq -r '.[].inactive_space_ids[]' <<<"$displays"); do
            rift-cli query workspaces --space-id "$space" | jq -c 'map(.is_active = false | .is_focused = false)'
        done
    } 2>/dev/null | jq -sc --argjson focused "${focused:-[]}" '
        map(arrays) | add // []
        | (map(select(.display) | {key: (.index | tostring), value: .display}) | from_entries) as $displays
        | unique_by(.index) | map(.display = $displays[.index | tostring])
        | any(.[].windows[].id; IN($focused[])) as $window_focused
        | map(.has_focus = (if $window_focused then any(.windows[].id; IN($focused[])) else .is_focused end))'
}

# This runs before the hover handler: a click_script inherits SENDER from the last hover event.
# After a click on the bar, rift counts that display as current and ignores a switch to the
# workspace already showing on it, leaving keyboard focus elsewhere. A window is then focused
# outright, and an empty workspace gets its display focused (rift also moves the pointer there).
if [ "$1" = click ]; then
    rift-cli execute workspace switch "$2" >/dev/null
    sleep 0.15
    workspace=$(query_workspaces | jq -c --argjson index "$2" '.[] | select(.index == $index)')
    if [ "$(jq '.has_focus' <<<"$workspace")" != true ]; then
        window=$(jq -c '.windows[0].id // empty' <<<"$workspace")
        display=$(jq -r '.display // empty' <<<"$workspace")
        if [ -n "$window" ]; then
            rift-cli execute window focus --window-id "$window" >/dev/null
        elif [ -n "$display" ]; then
            rift-cli execute display focus --uuid "$display" >/dev/null
        fi
    fi
    sketchybar --trigger rift_workspaces_changed
    exit 0
fi

# Hover is the same shade as every other item's hover, a step lighter than the focused pill's.
pill_color() {
    if [ "$1" = focused ]; then
        echo "background.color=0x4d000000"
    elif [ "$2" = "$(hovered_pill)" ]; then
        echo "background.color=0x33000000"
    else
        echo "background.color=0x00000000"
    fi
}

pill_of() {
    local name=${1#ws.}
    echo "${name%%.*}"
}

hovered_pill() {
    pill_of "$(cat "$HOVER" 2>/dev/null)"
}

if [ "$SENDER" = mouse.entered ] || [ "$SENDER" = mouse.exited ]; then
    pill=$(pill_of "$NAME")
    if [ "$SENDER" = mouse.entered ]; then
        echo "$NAME" > "$HOVER"
    else
        # Crossing between two icons of one pill sends exited then entered: wait for the entered
        # so the pill is not switched off and on again.
        sleep 0.05
        [ "$(cat "$HOVER" 2>/dev/null)" = "$NAME" ] && rm -f "$HOVER"
    fi
    state=$(jq -r --argjson pill "$pill" '.[] | select(.pill == $pill and .index != null) | .state' "$CACHE" 2>/dev/null)
    [ -n "$state" ] || exit 0
    sketchybar --set "wsb.$pill" "$(pill_color "$state" "$pill")"
    exit 0
fi

# rift sends several events for one change. Redraws run one at a time so a stale one cannot land
# last; the queued ones then find nothing changed.
if [ -z "$WORKSPACES_LOCKED" ]; then
    WORKSPACES_LOCKED=1 exec lockf -k "${TMPDIR:-/tmp}/sketchybar_workspaces.lock" "$0" "$@"
fi

workspaces=$(query_workspaces | jq -c '
    map(select(.is_active or (.windows | length > 0)))
    | map({index, name, state: (if .has_focus then "focused" elif .is_active then "active" else "idle" end),
           apps: ([.windows[].bundle_id] | unique | join(" "))})')

[ -n "$workspaces" ] && [ "$workspaces" != "[]" ] || exit 0
previous=$(cat "$CACHE" 2>/dev/null)
[ -n "$previous" ] || previous='[]'
[ "$workspaces" = "$(jq -c 'map(select(.index != null) | {index, name, state, apps})' <<<"$previous")" ] && exit 0

# A new item is drawn a few hundred ms after it is added while a removal or a hidden item shows at
# once, so a rebuilt pill would blink. A pill is created with hidden app slots that are filled in
# place, and a pill whose workspace goes away is hidden and kept for the next new one; swiping
# between Mission Control desktops swaps one desktop's workspaces for another's this way.
MIN_SLOTS=10

args=()
entries=()

remove_pill() {
    args+=(--remove "wsb.$1" --remove "/^ws\.$1\./")
}

pill_members() {
    local n
    echo "ws.$1.l"
    for ((n = 0; n < $2; n++)); do
        echo "ws.$1.$n"
    done
    echo "ws.$1.r"
}

last=apple.logo

add_member() {
    args+=(--add item "$1" left --move "$1" after "$last"
        --set "$1" label.drawing=off padding_left=0 padding_right=0
        click_script="$0 click $index"
        script="$0"
        --subscribe "$1" mouse.entered mouse.exited)
    last=$1
}

# Each row is a pill to show for a workspace, a pill to hide, or a hidden one to keep. A workspace
# keeps its pill, or takes one that is hidden or going away, or gets a new one.
while IFS=$'\t' read -r action pill slots index name state apps was_index was_name was_state was_apps; do
    if [ "$action" != show ]; then
        if [ "$action" = hide ]; then
            for member in $(pill_members "$pill" "$slots"); do
                args+=(--set "$member" drawing=off)
            done
        fi
        entries+=("{\"pill\":$pill,\"slots\":$slots,\"index\":null}")
        continue
    fi

    # "-" stands for no apps: read would collapse an empty tab-separated field
    [ "$apps" = - ] && apps=""
    set -- $apps
    count=$#

    if [ "$slots" -lt "$count" ] || [ "$slots" -lt "$MIN_SLOTS" ]; then
        [ "$was_state" = - ] || remove_pill "$pill"
        slots=$((count > MIN_SLOTS ? count : MIN_SLOTS))
        # An image-only icon is drawn at the start of its cell whatever the icon padding, about
        # 2pt in and 14pt wide, so the pill's ends are the name and a spacer member, and each cell is 19 wide.
        add_member "ws.$pill.l"
        args+=(--set "$last" icon.font="Iosevka Nerd Font:Regular:13.0")
        for ((n = 0; n < slots; n++)); do
            add_member "ws.$pill.$n"
            args+=(--set "$last" drawing=off icon.background.drawing=on icon.background.color=0x00000000
                icon.background.image.scale=0.55 icon.padding_left=0 icon.padding_right=0 icon.width=19)
        done
        add_member "ws.$pill.r"
        args+=(--set "$last" icon.drawing=off width=11
            --add bracket "wsb.$pill" "/^ws\.$pill\./"
            --set "wsb.$pill" background.drawing=on background.height=32 background.corner_radius=16)
        was_state=new
        was_name=
    elif [ "$index" != "$was_index" ]; then
        for member in $(pill_members "$pill" "$slots"); do
            args+=(--move "$member" after "$last" --set "$member" click_script="$0 click $index")
            last=$member
        done
    fi

    [ "$name" = "$was_name" ] || args+=(--set "ws.$pill.l" icon="$name")

    if [ "$was_state" = new ] || [ "$was_state" = spare ] || [ "${apps:--}" != "$was_apps" ]; then
        if [ "$count" -eq 0 ]; then
            args+=(--set "ws.$pill.l" drawing=on icon.color=0xff9fb3b3 icon.padding_left=12 icon.padding_right=12
                --set "ws.$pill.r" drawing=off)
        else
            args+=(--set "ws.$pill.l" drawing=on icon.color=0xffe6eaea icon.padding_left=12 icon.padding_right=8
                --set "ws.$pill.r" drawing=on)
        fi
        for ((n = 0; n < slots; n++)); do
            if [ "$n" -lt "$count" ]; then
                app=$1
                shift
                args+=(--set "ws.$pill.$n" drawing=on icon.background.image="app.$app")
            else
                args+=(--set "ws.$pill.$n" drawing=off)
            fi
        done
    fi

    [ "$state" = "$was_state" ] || args+=(--set "wsb.$pill" "$(pill_color "$state" "$pill")")
    entries+=("{\"pill\":$pill,\"slots\":$slots,\"index\":$index}")
    last=ws.$pill.r
done < <(jq -r --argjson now "$workspaces" '
    map(select(.index as $i | $i != null and any($now[]; .index == $i))) as $kept
    | reduce $now[] as $w ({free: (. - $kept), next: ((map(.pill) | max // -1) + 1), show: []};
        (($kept | map(select(.index == $w.index)) | first) // null) as $own
        | if $own then .show += [$w + {pill: $own.pill, slots: $own.slots, was: $own}]
          elif (.free | length) > 0 then
              .show += [$w + {pill: .free[0].pill, slots: .free[0].slots, was: {state: "spare"}}] | .free |= .[1:]
          else .show += [$w + {pill: .next, slots: 0, was: {}}] | .next += 1 end)
    | (.show[] | ["show", .pill, .slots, .index, .name, .state, .apps, .was.index, .was.name, .was.state, .was.apps]),
      (.free[] | [(if .index == null then "spare" else "hide" end), .pill, .slots])
    | map(if . == null or . == "" then "-" else . end) | @tsv' <<<"$previous")

[ ${#args[@]} -eq 0 ] || sketchybar "${args[@]}"
IFS=,
jq -c --argjson now "$workspaces" 'map(. as $e | if .index == null then . else ($now[] | select(.index == $e.index)) + $e end)' \
    <<<"[${entries[*]}]" > "$CACHE"
