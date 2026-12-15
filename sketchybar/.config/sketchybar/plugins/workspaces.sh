#!/usr/bin/env bash

# Workspace pills: one pill per workspace that has windows or is showing on a display, holding
# its number and one app icon per app. Only pills whose apps changed are recreated; a focus change just recolours.

CACHE="${TMPDIR:-/tmp}/sketchybar_workspaces"
HOVER="${TMPDIR:-/tmp}/sketchybar_workspaces_hover"

# A bare query can omit a display's workspaces, so every space is asked and the results merged.
# Each Mission Control desktop has its own set of workspaces, one of them active, so a desktop that
# isn't showing has its active and focused flags cleared or its empty workspace would get a pill.
# rift flags the workspace of the last-clicked display as focused even while keyboard focus is in
# another one, so has_focus follows the focused window and falls back to rift's flag without one.
query_workspaces() {
    {
        rift-cli query workspaces
        displays=$(rift-cli query displays)
        for space in $(jq -r '.[].active_space_ids[]' <<<"$displays"); do
            rift-cli query workspaces --space-id "$space"
        done
        for space in $(jq -r '.[].inactive_space_ids[]' <<<"$displays"); do
            rift-cli query workspaces --space-id "$space" | jq -c 'map(.is_active = false | .is_focused = false)'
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
[ "$workspaces" = "$(jq -c 'map(del(.slots))' <<<"$previous")" ] && exit 0

# A new item is drawn a few hundred ms after it is added while a removal shows at once, so a
# rebuilt pill would blink. Each pill is created with hidden app slots that are filled in place.
MIN_SLOTS=10

args=()
slots_by_name='{}'

remove_pill() {
    args+=(--remove "wsb.$1" --remove "/ws\.$1\..*/")
}

pill_members() {
    local n
    echo "ws.$1.l"
    for ((n = 0; n < $2; n++)); do
        echo "ws.$1.$n"
    done
    echo "ws.$1.r"
}

# Switching between two empty workspaces drops one pill and adds another, which would blink the
# same way, so a pill that is going away is renamed to one that is new and refilled in place.
while IFS=$'\t' read -r from to slots; do
    for member in $(pill_members "$from" "$slots"); do
        args+=(--rename "$member" "ws.$to.${member##*.}")
    done
    args+=(--rename "wsb.$from" "wsb.$to")
    previous=$(jq -c --arg from "$from" --arg to "$to" \
        'map(if .name == $from then .name = $to | .renamed = true else . end)' <<<"$previous")
done < <(jq -r --argjson now "$workspaces" '
    ([.[].name] - [$now[].name]) as $gone | ([$now[].name] - [.[].name]) as $new
    | map({key: .name, value: .slots}) | from_entries as $slots
    | range([($gone | length), ($new | length)] | min) | [$gone[.], $new[.], $slots[$gone[.]]] | @tsv' <<<"$previous")

while read -r name; do
    remove_pill "$name"
done < <(jq -r --argjson now "$workspaces" '.[].name | select(. as $n | $now | all(.name != $n))' <<<"$previous")

last=apple.logo

add_member() {
    args+=(--add item "$1" left --move "$1" after "$last"
        --set "$1" label.drawing=off padding_left=0 padding_right=0
        click_script="$0 click $index"
        script="$0"
        --subscribe "$1" mouse.entered mouse.exited)
    last=$1
}

while IFS=$'\t' read -r index name state apps was_state was_apps slots renamed; do
    # "-" stands for no apps: read would collapse an empty tab-separated field
    [ "$apps" = - ] && apps=""
    set -- $apps
    count=$#

    if [ "$was_state" = - ] || [ "$slots" -lt "$count" ] || [ "$slots" -lt "$MIN_SLOTS" ]; then
        [ "$was_state" = - ] || remove_pill "$name"
        slots=$((count > MIN_SLOTS ? count : MIN_SLOTS))
        # An image-only icon is drawn at the start of its cell whatever the icon padding, about
        # 2pt in and 14pt wide, so the pill's ends are the number and a spacer member, and each cell is 19 wide.
        add_member "ws.$name.l"
        args+=(--set "$last" icon="$name" icon.font="Iosevka Nerd Font:Regular:13.0")
        for ((n = 0; n < slots; n++)); do
            add_member "ws.$name.$n"
            args+=(--set "$last" drawing=off icon.background.drawing=on icon.background.color=0x00000000
                icon.background.image.scale=0.55 icon.padding_left=0 icon.padding_right=0 icon.width=19)
        done
        add_member "ws.$name.r"
        args+=(--set "$last" icon.drawing=off width=11
            --add bracket "wsb.$name" "/ws\.$name\..*/"
            --set "wsb.$name" background.drawing=on background.height=32 background.corner_radius=16)
        was_state=new
        was_apps=-
    elif [ "$renamed" = true ]; then
        for member in $(pill_members "$name" "$slots"); do
            args+=(--move "$member" after "$last" --set "$member" click_script="$0 click $index")
            last=$member
        done
        args+=(--set "ws.$name.l" icon="$name")
    fi

    if [ "${apps:--}" != "$was_apps" ]; then
        if [ "$count" -eq 0 ]; then
            args+=(--set "ws.$name.l" icon.color=0xff9fb3b3 icon.padding_left=12 icon.padding_right=12
                --set "ws.$name.r" drawing=off)
        else
            args+=(--set "ws.$name.l" icon.color=0xffe6eaea icon.padding_left=12 icon.padding_right=8
                --set "ws.$name.r" drawing=on)
        fi
        for ((n = 0; n < slots; n++)); do
            if [ "$n" -lt "$count" ]; then
                app=$1
                shift
                args+=(--set "ws.$name.$n" drawing=on icon.background.image="app.$app")
            else
                args+=(--set "ws.$name.$n" drawing=off)
            fi
        done
    fi

    [ "$state" = "$was_state" ] || args+=(--set "wsb.$name" "$(pill_color "$state" "$name")")
    slots_by_name=$(jq -c --arg name "$name" --argjson slots "$slots" '.[$name] = $slots' <<<"$slots_by_name")
    last=ws.$name.r
done < <(jq -r --argjson was "$previous" '
    .[] | . as $w | ($was | map(select(.name == $w.name)) | first) as $p
    | [.index, .name, .state, .apps, ($p.state // "-"), ($p.apps // ""), ($p.slots // 0), ($p.renamed // false)]
    | map(if . == "" then "-" else . end) | @tsv' <<<"$workspaces")

[ ${#args[@]} -eq 0 ] || sketchybar "${args[@]}"
jq -c --argjson slots "$slots_by_name" 'map(.slots = $slots[.name])' <<<"$workspaces" > "$CACHE"
