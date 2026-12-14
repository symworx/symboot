#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Install the Ptyxis palette cycler and GNOME shortcuts.
#
#   Ctrl+Alt+Shift+T  next palette
#   Ctrl+Alt+Shift+P  previous palette
#
# Fits next to the existing Ctrl+Alt+T / E / F launchers.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"
SCRIPT_SRC="$ROOT/cycle-ptyxis-palette.sh"
SCRIPT_DEST="$BIN/cycle-ptyxis-palette"

mkdir -p "$BIN"
install -m 0755 "$SCRIPT_SRC" "$SCRIPT_DEST"

BASE="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings"
LIST_KEY="org.gnome.settings-daemon.plugins.media-keys"
LIST_REL="custom-keybindings"

upsert() {
  local name="$1" binding="$2" command="$3"
  local paths path n dest="" max=-1
  mapfile -t paths < <(gsettings get "$LIST_KEY" "$LIST_REL" \
    | tr -d "[]'," | tr ' ' '\n' | grep -E '^/org/' || true)

  for path in "${paths[@]}"; do
    [[ -z "$path" ]] && continue
    local cur
    cur="$(dconf read "${path}name" 2>/dev/null || true)"
    cur="${cur#\'}"
    cur="${cur%\'}"
    if [[ "$cur" == "$name" ]]; then
      dest="$path"
      break
    fi
    if [[ "$path" =~ custom([0-9]+)/$ ]]; then
      n="${BASH_REMATCH[1]}"
      (( n > max )) && max="$n"
    fi
  done

  if [[ -z "$dest" ]]; then
    dest="${BASE}/custom$((max + 1))/"
    paths+=("$dest")
    local formatted="["
    local first=1 p
    for p in "${paths[@]}"; do
      [[ -z "$p" ]] && continue
      if ((first)); then first=0; else formatted+=", "; fi
      formatted+="'$p'"
    done
    formatted+="]"
    gsettings set "$LIST_KEY" "$LIST_REL" "$formatted"
  fi

  dconf write "${dest}name" "'$name'"
  dconf write "${dest}binding" "'$binding'"
  dconf write "${dest}command" "'$command'"
  echo "  $binding  $name"
}

echo "=== Installing Ptyxis palette keybindings ==="
echo "  cycler: $SCRIPT_DEST"
upsert "ptyxis palette next" "<Control><Alt><Shift>t" "$SCRIPT_DEST next"
upsert "ptyxis palette prev" "<Control><Alt><Shift>p" "$SCRIPT_DEST prev"
upsert "desktop background next" "<Control><Alt><Shift>b" "$BIN/desktop-background next"
echo
echo "Ctrl+Alt+Shift+T  next   (Day → Dark → Unicorn → Pearl → Rose Pine → Ristretto)"
echo "Ctrl+Alt+Shift+P  previous"
echo "Ctrl+Alt+Shift+B  next background"
