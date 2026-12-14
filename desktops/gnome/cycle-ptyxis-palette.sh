#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Cycle the default Ptyxis profile through the short theme palette list,
# and point ~/.config/foot/foot.ini at the same theme. Sway binds
# Ctrl+Alt+Shift+T and Ctrl+Alt+Shift+P to this script. Without a Ptyxis
# profile it cycles the Foot include. A running Foot window keeps its colors.
#
# Usage:
#   cycle-ptyxis-palette.sh          # next
#   cycle-ptyxis-palette.sh next
#   cycle-ptyxis-palette.sh prev
#   cycle-ptyxis-palette.sh list
#   cycle-ptyxis-palette.sh theme-rosepine
set -euo pipefail

PALETTES=(
  theme-day
  theme-dark
  theme-unicorn
  theme-unicorn-pearl
  theme-rosepine
  theme-ristretto
)

label_for() {
  case "$1" in
    theme-day) echo "Theme Day" ;;
    theme-dark) echo "Theme Dark" ;;
    theme-unicorn) echo "Theme Unicorn" ;;
    theme-unicorn-pearl) echo "Theme Unicorn Pearl" ;;
    theme-rosepine) echo "Theme Rose Pine" ;;
    theme-ristretto) echo "Theme Ristretto" ;;
    *) echo "$1" ;;
  esac
}

profile_uuid() {
  local raw
  raw="$(dconf read /org/gnome/Ptyxis/default-profile-uuid 2>/dev/null || true)"
  raw="${raw//\'/}"
  printf '%s' "$raw"
}

current_palette() {
  local uuid="$1"
  local raw
  raw="$(gsettings get "org.gnome.Ptyxis.Profile:/org/gnome/Ptyxis/Profiles/${uuid}/" palette 2>/dev/null || true)"
  raw="${raw#\'}"
  raw="${raw%\'}"
  printf '%s' "$raw"
}

set_palette() {
  local uuid="$1" id="$2"
  gsettings set "org.gnome.Ptyxis.Profile:/org/gnome/Ptyxis/Profiles/${uuid}/" palette "$id"
}

# Foot reads include= at startup. A running window keeps its colors.
set_foot_theme() {
  local id="$1"
  local config="${XDG_CONFIG_HOME:-$HOME/.config}/foot"
  local ini="$config/foot.ini"
  local theme="$config/themes/$id"
  local tmp
  [[ -f "$ini" && -f "$theme" ]] || return 0
  tmp="$(mktemp)"
  awk -v path="$theme" '
    /^include=/ { print "include=" path; found=1; next }
    { print }
    END { if (!found) print "include=" path }
  ' "$ini" >"$tmp"
  mv "$tmp" "$ini"
}

foot_theme_id() {
  local config="${XDG_CONFIG_HOME:-$HOME/.config}/foot"
  local ini="$config/foot.ini" line
  [[ -f "$ini" ]] || return 1
  line="$(grep -E '^include=' "$ini" | head -1 || true)"
  [[ -n "$line" ]] || return 1
  basename "${line#include=}"
}

apply_theme() {
  local id="$1"
  if [[ -n "$uuid" ]]; then
    set_palette "$uuid" "$id"
  fi
  set_foot_theme "$id"
  notify "$id"
}

palette_id() {
  # Old vemacs-* ids and "VEmacs …" labels still resolve to theme-*.
  case "$1" in
    theme-day|vemacs-day|"Theme Day"|"VEmacs Day") printf '%s' theme-day ;;
    theme-dark|"Theme Dark") printf '%s' theme-dark ;;
    theme-unicorn|vemacs-unicorn|"Theme Unicorn"|"VEmacs Unicorn") printf '%s' theme-unicorn ;;
    theme-unicorn-pearl|vemacs-unicorn-pearl|"Theme Unicorn Pearl"|"VEmacs Unicorn Pearl") printf '%s' theme-unicorn-pearl ;;
    theme-rosepine|vemacs-rosepine|"Theme Rose Pine"|"VEmacs Rose Pine") printf '%s' theme-rosepine ;;
    theme-ristretto|"Theme Ristretto") printf '%s' theme-ristretto ;;
    *) printf '%s' "$1" ;;
  esac
}

index_of() {
  local needle="$1" i
  needle="$(palette_id "$needle")"
  for i in "${!PALETTES[@]}"; do
    if [[ "${PALETTES[$i]}" == "$needle" ]]; then
      printf '%s' "$i"
      return 0
    fi
  done
  return 1
}

notify() {
  local id="$1" title="Foot"
  if [[ -n "$uuid" ]]; then
    title="Ptyxis and Foot"
  fi
  if command -v notify-send >/dev/null 2>&1; then
    notify-send --app-name="Ptyxis" --expire-time=1500 \
      "$title" "$(label_for "$id")"
  fi
  printf '%s\n' "$(label_for "$id")"
}

uuid="$(profile_uuid)"
foot_cur="$(foot_theme_id || true)"
if [[ -z "$uuid" && -z "$foot_cur" ]]; then
  echo "No Ptyxis profile and no Foot theme include" >&2
  exit 1
fi

cmd="${1:-next}"
case "$cmd" in
  list|next|prev) ;;
  *) cmd="$(palette_id "$cmd")" ;;
esac
n="${#PALETTES[@]}"

case "$cmd" in
  list)
    if [[ -n "$uuid" ]]; then
      cur="$(palette_id "$(current_palette "$uuid")")"
    else
      cur="$(palette_id "$foot_cur")"
    fi
    for id in "${PALETTES[@]}"; do
      mark=" "
      [[ "$id" == "$cur" ]] && mark="*"
      printf '%s %s\n' "$mark" "$(label_for "$id")"
    done
    ;;
  next|prev)
    if [[ -n "$uuid" ]]; then
      cur="$(current_palette "$uuid")"
    else
      cur="$foot_cur"
    fi
    i=0
    if idx="$(index_of "$cur")"; then
      i="$idx"
    else
      i=-1
    fi
    if [[ "$cmd" == next ]]; then
      i=$(( (i + 1) % n ))
    else
      i=$(( (i - 1 + n) % n ))
    fi
    apply_theme "${PALETTES[$i]}"
    ;;
  theme-day|theme-dark|theme-unicorn|theme-unicorn-pearl|theme-rosepine|theme-ristretto)
    apply_theme "$cmd"
    ;;
  *)
    echo "Usage: $0 [next|prev|list|theme-day|theme-dark|theme-unicorn|theme-unicorn-pearl|theme-rosepine|theme-ristretto]" >&2
    exit 2
    ;;
esac
