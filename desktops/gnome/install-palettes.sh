#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Install Ptyxis palettes into the user palette directory.
#
# Source of truth:  desktops/gnome/*.palette  (this repo)
# Runtime target:   ~/.local/share/org.gnome.Ptyxis/palettes/
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/org.gnome.Ptyxis/palettes"

mkdir -p "$DEST"

shopt -s nullglob
palettes=("$ROOT"/*.palette)
if ((${#palettes[@]} == 0)); then
  echo "No .palette files in $ROOT" >&2
  exit 1
fi

echo "=== Installing Ptyxis palettes ==="
echo "  from: $ROOT"
echo "  to:   $DEST"

for src in "${palettes[@]}"; do
  base="$(basename "$src")"
  cp "$src" "$DEST/$base"
  echo "  $base"
done

# Ptyxis ids are filenames. Drop the old vemacs-* copies so the picker
# does not keep both names.
for stale in vemacs-day.palette vemacs-unicorn.palette \
    vemacs-unicorn-pearl.palette vemacs-rosepine.palette; do
  rm -f "$DEST/$stale"
done

# Ptyxis looks palettes up by filename, not by the Name= label.
# A setting of "VEmacs Unicorn" stores the label and never matches.
rewrite_display_name() {
  local uuid raw id
  command -v dconf >/dev/null 2>&1 || return 0
  command -v gsettings >/dev/null 2>&1 || return 0
  uuid="$(dconf read /org/gnome/Ptyxis/default-profile-uuid 2>/dev/null || true)"
  uuid="${uuid//\'/}"
  [[ -n "$uuid" ]] || return 0
  raw="$(gsettings get "org.gnome.Ptyxis.Profile:/org/gnome/Ptyxis/Profiles/${uuid}/" palette 2>/dev/null || true)"
  raw="${raw#\'}"
  raw="${raw%\'}"
  case "$raw" in
    "Theme Day"|"VEmacs Day"|vemacs-day) id="theme-day" ;;
    "Theme Dark") id="theme-dark" ;;
    "Theme Unicorn"|"VEmacs Unicorn"|vemacs-unicorn) id="theme-unicorn" ;;
    "Theme Unicorn Pearl"|"VEmacs Unicorn Pearl"|vemacs-unicorn-pearl) id="theme-unicorn-pearl" ;;
    "Theme Rose Pine"|"VEmacs Rose Pine"|vemacs-rosepine) id="theme-rosepine" ;;
    "Theme Ristretto"|theme-ristretto) id="theme-ristretto" ;;
    *) return 0 ;;
  esac
  gsettings set "org.gnome.Ptyxis.Profile:/org/gnome/Ptyxis/Profiles/${uuid}/" palette "$id"
  echo "Pinned default profile palette: $id (was $raw)"
}
rewrite_display_name

echo
echo "Pick a palette in Ptyxis: Preferences → profile → Palette"
echo "  (use Show all palettes if it is not in the short list)"
echo "Names: Theme Day, Theme Dark, Theme Unicorn, Theme Unicorn Pearl, Theme Rose Pine, Theme Ristretto"
echo
echo "Optional: ./install-keybindings.sh"
echo "  Ctrl+Alt+Shift+T next palette, Ctrl+Alt+Shift+P previous"

# Same palettes become foot themes. Included from ~/.config/foot/foot.ini.
bash "$ROOT/../foot/install.sh"
