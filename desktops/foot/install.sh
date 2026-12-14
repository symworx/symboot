#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Install foot config.
#
# Source of truth for colors: desktops/gnome/*.palette
# Runtime: ~/.config/foot/foot.ini and ~/.config/foot/themes/<palette>
#
# Each palette becomes a foot theme. foot.ini includes one of them.
# Light and Dark in the palette are written as colors-light and colors-dark.
set -euo pipefail

os_id=""
if [[ -r /etc/os-release ]]; then
    os_id="$(grep -E '^ID=' /etc/os-release | head -n 1 || true)"
    os_id="${os_id#ID=}"
    os_id="${os_id%\"}"
    os_id="${os_id#\"}"
fi
if [[ "$os_id" == omarchy ]]; then
    echo "refusing to install the Fedora Foot themes on Omarchy." >&2
    echo "Omarchy's foot.ini includes the live theme. This script would replace that include." >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")" && pwd)"
PALETTES="$ROOT/../gnome"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/foot"
THEMES="$CONFIG/themes"

hex() {
    local value="${1#"#"}"
    printf '%s' "$value"
}

emit_colors() {
    local title="$1"
    local -n map=$2
    local key bg fg cur i
    for key in Foreground Background Cursor Color0 Color1 Color2 Color3 \
        Color4 Color5 Color6 Color7 Color8 Color9 Color10 Color11 \
        Color12 Color13 Color14 Color15; do
        if [[ -z "${map[$key]:-}" ]]; then
            echo "missing ${key} in palette section for ${title}" >&2
            return 1
        fi
    done
    bg="$(hex "${map[Background]}")"
    fg="$(hex "${map[Foreground]}")"
    cur="$(hex "${map[Cursor]}")"
    printf '[%s]\n' "$title"
    printf 'foreground=%s\n' "$fg"
    printf 'background=%s\n' "$bg"
    # cursor text, then the block color from the palette
    printf 'cursor=%s %s\n' "$bg" "$cur"
    for i in 0 1 2 3 4 5 6 7; do
        printf 'regular%s=%s\n' "$i" "$(hex "${map[Color$i]}")"
    done
    for i in 0 1 2 3 4 5 6 7; do
        printf 'bright%s=%s\n' "$i" "$(hex "${map[Color$((i + 8))]}")"
    done
}

write_theme() {
    local src="$1" dest="$2"
    local section="" key value name=""
    local -A light=() dark=()
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ "$line" =~ ^[[:space:]]*$ ]] && continue
        if [[ "$line" =~ ^\[(Light|Dark|Palette)\]$ ]]; then
            section="${BASH_REMATCH[1]}"
            continue
        fi
        [[ "$line" =~ ^([A-Za-z0-9]+)=(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        case "$section" in
            Palette) [[ "$key" == Name ]] && name="$value" ;;
            Light) light["$key"]="$value" ;;
            Dark) dark["$key"]="$value" ;;
        esac
    done <"$src"

    {
        printf '# %s — generated from %s\n' "${name:-foot theme}" "$(basename "$src")"
        emit_colors colors-light light
        printf '\n'
        emit_colors colors-dark dark
    } >"$dest"
}

mkdir -p "$THEMES"

shopt -s nullglob
palettes=("$PALETTES"/*.palette)
if ((${#palettes[@]} == 0)); then
    echo "No .palette files in $PALETTES" >&2
    exit 1
fi

echo "=== Installing foot themes ==="
echo "  from: $PALETTES"
echo "  to:   $THEMES"
for src in "${palettes[@]}"; do
    base="$(basename "$src" .palette)"
    write_theme "$src" "$THEMES/$base"
    echo "  $base"
done

# Older installs used the vemacs-* filenames. The runtime include
# below maps those onto theme-*.
for stale in vemacs-day vemacs-unicorn vemacs-unicorn-pearl vemacs-rosepine; do
    rm -f "$THEMES/$stale"
done

include_line="$(grep -E '^include=' "$ROOT/foot.ini")"
theme="$(basename "${include_line#include=}")"
font_line="$(grep -E '^font=' "$ROOT/foot.ini" | head -1)"
# Keep the theme the palette cycler last wrote, and the font already
# chosen on this machine. Colors always come from the palettes.
if [[ -f "$CONFIG/foot.ini" ]]; then
    runtime_line="$(grep -E '^include=' "$CONFIG/foot.ini" | head -1 || true)"
    runtime_theme="$(basename "${runtime_line#include=}")"
    case "$runtime_theme" in
        vemacs-day) runtime_theme=theme-day ;;
        vemacs-unicorn) runtime_theme=theme-unicorn ;;
        vemacs-unicorn-pearl) runtime_theme=theme-unicorn-pearl ;;
        vemacs-rosepine) runtime_theme=theme-rosepine ;;
    esac
    if [[ -n "$runtime_theme" && -f "$THEMES/$runtime_theme" ]]; then
        theme="$runtime_theme"
    fi
    runtime_font="$(grep -E '^font=' "$CONFIG/foot.ini" | head -1 || true)"
    if [[ -n "$runtime_font" ]]; then
        font_line="$runtime_font"
    fi
fi
if [[ ! -f "$THEMES/$theme" ]]; then
    echo "foot.ini includes missing theme: $theme" >&2
    exit 1
fi

mkdir -p "$CONFIG"
awk -v path="$THEMES/$theme" -v font="$font_line" '
    /^include=/ { print "include=" path; next }
    /^font=/ { print font; next }
    { print }
' "$ROOT/foot.ini" >"$CONFIG/foot.ini"

echo "  foot.ini -> $CONFIG/foot.ini"
echo "  include $THEMES/$theme"
