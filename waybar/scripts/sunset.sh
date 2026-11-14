#!/bin/bash

# Waybar night-light AND screen-dimmer toggle, with intensity sliders.
#
# Both features share ONE generated shader because Hyprland only supports a
# single `decoration:screen_shader` at a time — two independent shaders would
# stomp on each other. The generated shader composes both effects:
#
#   color *= brightness;                                    (dim: 0.0-1.0)
#   color = mix(color, color*temp, temperatureStrength);    (night light)
#
# `[[EMPTY]]` is applied whenever both are off.
#
# Uses Hyprland's `decoration:screen_shader` (a GPU fragment shader applied at
# render time to EVERY output) instead of `wlsunset`. The DisplayLink dock
# exposes external monitors as DVI-I-1/DVI-I-2, whose evdi driver rejects the
# wlr-gamma-control ramps wlsunset relies on — so wlsunset only ever warmed
# the laptop panel (eDP-1). A screen shader runs in Hyprland's renderer before
# the buffer reaches evdi, so it covers all three monitors equally.
#
# Shader base: the blue-light-filter.glsl shipped by the `hyprshade` package.
# We use hyprshade's shader but NOT its CLI — we drive `decoration:screen_shader`
# directly via `hyprctl eval hl.config({ ... })`, the same call hyprshade 5.0.0
# makes in its shader/hyprctl.py. An earlier version used the `keyword`
# dispatcher, but Hyprland 0.56 rejects that for screen_shader ("keyword can't
# work with non-legacy parsers. Use eval.") and silently no-ops. `getoption`
# still works for reading state, so we keep it for current_shader.
#
# Intensities (0-100) are baked into a generated copy of the shader and the
# generated path applied. Values live in a cache dir (not the dotfiles repo).
# On/off state is kept in flag files, because "a shader is applied" no longer
# tells you WHICH effect is on once they compose.

SHADER_SRC="/usr/share/hyprshade/shaders/blue-light-filter.glsl"
EMPTY="[[EMPTY]]"
DEFAULT_NIGHT=50             # night-light intensity, 0-100
DEFAULT_DIM=30               # dim intensity, 0-100 (30% brightness reduction)
STRENGTH_LINE='const float temperatureStrength = 1.0;'
COLOR_LINE='    vec3 color = pixColor.rgb;'

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/waybar-sunset"
NIGHT_INT_FILE="$CACHE_DIR/intensity"
DIM_INT_FILE="$CACHE_DIR/dim-intensity"
NIGHT_ON_FILE="$CACHE_DIR/night-on"
DIM_ON_FILE="$CACHE_DIR/dim-on"
GEN_SHADER="$CACHE_DIR/active.glsl"
LOCK_FILE="$CACHE_DIR/slider.lock"   # guard against spawning multiple popups

ensure_dirs() {
    mkdir -p "$CACHE_DIR"
}

clamp100() {
    local v
    v="$(printf '%s' "$1" | tr -dc '0-9')"
    [ -n "$v" ] || v="$2"
    awk -v v="$v" -v d="$2" 'BEGIN {
        if (v < 0 || v > 100) v = d
        printf "%d", v
    }'
}

# read_intensity night|dim
read_intensity() {
    local file="${1:-night}"
    ensure_dirs
    local f def
    if [ "$file" = dim ]; then f="$DIM_INT_FILE"; def=$DEFAULT_DIM; else f="$NIGHT_INT_FILE"; def=$DEFAULT_NIGHT; fi
    if [ -f "$f" ]; then
        clamp100 "$(cat "$f" 2>/dev/null | head -1)" "$def"
    else
        echo "$def"
    fi
}

# write_intensity night|dim <0-100>
write_intensity() {
    local which="$1" v
    v="$(clamp100 "$2" 0)"
    ensure_dirs
    if [ "$which" = dim ]; then
        printf '%s' "$v" > "$DIM_INT_FILE"
    else
        printf '%s' "$v" > "$NIGHT_INT_FILE"
    fi
}

is_night_on() { [ -f "$NIGHT_ON_FILE" ]; }
is_dim_on()   { [ -f "$DIM_ON_FILE" ]; }

# Bake current night/dim state into the generated shader and print its path.
# Night-off -> temperatureStrength 0.0 (identity mix); dim-off -> brightness 1.0.
render_shader() {
    ensure_dirs
    local night dim nstrength brightness
    night="$(read_intensity night)"
    dim="$(read_intensity dim)"
    if is_night_on; then nstrength="$(awk -v i="$night" 'BEGIN { printf "%.2f", i/100 }')"; else nstrength="0.00"; fi
    if is_dim_on;   then brightness="$(awk -v d="$dim"   'BEGIN { printf "%.2f", (100-d)/100 }')"; else brightness="1.00"; fi
    if [ ! -f "$SHADER_SRC" ]; then
        echo "source shader not found: $SHADER_SRC" >&2
        return 1
    fi
    sed -e "s|${STRENGTH_LINE}|const float temperatureStrength = ${nstrength};\nconst float brightness = ${brightness};|" \
        -e "s|${COLOR_LINE}|${COLOR_LINE}\n    color *= brightness;|" \
        "$SHADER_SRC" > "$GEN_SHADER"
    echo "$GEN_SHADER"
}

# Print the currently-applied shader path (or the EMPTY sentinel).
current_shader() {
    hyprctl -j getoption decoration:screen_shader 2>/dev/null \
        | jq -r '.str // empty' 2>/dev/null
}

# Escape a string for a single-quoted Lua literal (backslash -> \\, ' -> \').
# awk is used because bash parameter-expansion quoting around a single quote
# is fragile here and can swallow the following function definition.
lua_escape_str() {
    printf '%s' "$1" | awk '{ gsub(/\\/, "\\\\"); gsub(/\047/, "\\\047"); printf "%s", $0 }'
}

# Set decoration:screen_shader via the `eval` dispatcher. Hyprland 0.56 rejects
# the `keyword` dispatcher for this option ("keyword can't work with non-legacy
# parsers. Use eval."), so the functional-call form hyprshade 5.0 uses is
# required:  hl.config({ decoration = { screen_shader = '<path>' } })
set_shader() {
    local path
    path="$(lua_escape_str "$1")"
    hyprctl eval "hl.config({ decoration = { screen_shader = '${path}' } })" >/dev/null
}

# Render and apply the composed shader if either effect is on, else clear it.
apply() {
    if is_night_on || is_dim_on; then
        local gen
        gen="$(render_shader)" || return 1
        set_shader "$gen"
    else
        set_shader "$EMPTY"
    fi
}

# toggle night|dim
toggle() {
    local which="${1:-night}"
    if [ "$which" = dim ]; then
        if is_dim_on; then rm -f "$DIM_ON_FILE"; else ensure_dirs; touch "$DIM_ON_FILE"; fi
    else
        if is_night_on; then rm -f "$NIGHT_ON_FILE"; else ensure_dirs; touch "$NIGHT_ON_FILE"; fi
    fi
    apply
}

# set night|dim <0-100> — set intensity; applies live if that effect is on.
set_n() {
    local which="$1"
    write_intensity "$which" "$2"
    if { [ "$which" = dim ] && is_dim_on; } || { [ "$which" = night ] && is_night_on; }; then
        apply
    fi
}

# Open the themed intensity popup (sunset-slider.py). The popup writes the
# chosen intensity and re-applies the shader live as the user drags. It
# auto-dismisses after ~1.5s of idle and fades out. It is positioned just below
# the module icon by anchoring on the pointer coords captured at click time.
#
# A PID lock guards against spamming the popup: if a popup is already open,
# the right-click is a no-op. Stale locks (dead PID) self-heal so a crashed
# popup can't wedge the feature.
#
# Usage: slider night|dim
slider() {
    ensure_dirs
    local which="${1:-night}" script cursor pid

    # Already-open check: a live PID in the lock means a popup is up.
    if [ -f "$LOCK_FILE" ]; then
        pid="$(tr -dc '0-9' < "$LOCK_FILE" 2>/dev/null | head -1)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            return 0                      # popup already open — ignore the click
        fi
        rm -f "$LOCK_FILE"               # stale lock; clean and proceed
    fi

    script="$(cd "$(dirname "$0")" && pwd)/sunset-slider.py"
    if [ ! -f "$script" ]; then
        echo "slider popup not found: $script" >&2
        return 1
    fi
    cursor="$(hyprctl cursorpos 2>/dev/null | tr -d ' ' | head -1)"
    GDK_BACKEND=wayland python3 "$script" "$which" "$cursor" >/dev/null 2>&1 &
    printf '%s' "$!" > "$LOCK_FILE"
}

# status night|dim — waybar module JSON (icon, tooltip, css class).
status() {
    local which="${1:-night}" intensity label tip class
    intensity="$(read_intensity "$which")"
    if [ "$which" = dim ]; then
        if is_dim_on; then
            label="󰃟"
            tip="Screen dim ON · ${intensity}%"
            class="on"
        else
            label="󰃠"
            tip="Screen dim OFF · ${intensity}%"
            class="off"
        fi
    else
        if is_night_on; then
            label="󰖔"
            tip="Night light ON · ${intensity}%"
            class="on"
        else
            label="󰖕"
            tip="Night light OFF · ${intensity}%"
            class="off"
        fi
    fi
    jq -c -n --arg t "$tip" --arg l "$label" --arg c "$class" \
        '{text: $l, tooltip: $t, class: $c}'
}

case "$1" in
    toggle)                        # legacy: night-light toggle
        toggle "${2:-night}"
        ;;
    dim-toggle)
        toggle dim
        ;;
    slider)                        # slider night|dim
        slider "${2:-night}"
        ;;
    set)                           # legacy: `sunset.sh set 70` (night)
        set_n night "$2"
        ;;
    dim-set)                       # `sunset.sh dim-set 40`
        set_n dim "$2"
        ;;
    apply)                         # internal: re-render+apply from state files
        apply
        ;;
    status)                        # status night|dim
        status "$2"
        ;;
    *)
        status night               # default module output = night light
        ;;
esac
