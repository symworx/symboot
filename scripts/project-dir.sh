#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Ask for the primary project directory, create it, and record the path.
# The default is ~/worx. An empty answer accepts that default.
# A name without a leading slash is created under $HOME.
# SYMBOOT_PROJECT_DIR skips the prompt.
#
#   scripts/project-dir.sh
#   scripts/project-dir.sh --dry-run
#   SYMBOOT_PROJECT_DIR=~/work scripts/project-dir.sh
set -euo pipefail

dry_run=0
default='~/worx'

usage() {
    cat <<'EOF'
Usage: scripts/project-dir.sh [--dry-run]

Ask for the primary project directory and create it.
The default is ~/worx. An empty answer accepts that default.
A name without a leading slash is created under $HOME.
The absolute path is written to ~/.config/symboot/project-dir.

SYMBOOT_PROJECT_DIR sets the path and skips the prompt.
--dry-run prints the step and does not ask or create.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) dry_run=1 ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

config_root() {
    local root="${XDG_CONFIG_HOME:-$HOME/.config}"
    if [[ "$root" != /* ]]; then
        echo "XDG_CONFIG_HOME must be an absolute path." >&2
        exit 1
    fi
    printf '%s\n' "$root/symboot"
}

if [[ "$dry_run" -eq 1 ]]; then
    echo "would ask: primary project directory [${default}]"
    echo "would write: $(config_root)/project-dir"
    exit 0
fi

if [[ -z "${HOME:-}" ]]; then
    echo "HOME is not set." >&2
    exit 1
fi

trim() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s\n' "$value"
}

reject_dots() {
    local raw="$1" part
    local IFS=/
    local -a parts=()
    read -ra parts <<< "$raw"
    for part in "${parts[@]}"; do
        if [[ "$part" == "." || "$part" == ".." ]]; then
            echo "Path cannot contain . or .." >&2
            exit 2
        fi
    done
}

expand_path() {
    local raw="$1"
    raw="$(trim "$raw")"
    raw="${raw%/}"
    if [[ -z "$raw" ]]; then
        raw="$default"
    fi
    reject_dots "$raw"
    # Match the two characters "~/" directly. A pattern of ~/ is expanded
    # to $HOME before the comparison, which leaves the tilde in the path.
    if [[ "$raw" == '~' ]]; then
        printf '%s\n' "$HOME"
        return
    fi
    if [[ "${raw:0:2}" == '~/' ]]; then
        printf '%s\n' "$HOME/${raw:2}"
        return
    fi
    if [[ "$raw" != /* ]]; then
        printf '%s\n' "$HOME/$raw"
        return
    fi
    printf '%s\n' "$raw"
}

if [[ -n "${SYMBOOT_PROJECT_DIR+x}" ]]; then
    reply="$SYMBOOT_PROJECT_DIR"
else
    if ! read -r -p "Primary project directory [${default}]: " reply; then
        echo "No reply. Stopping." >&2
        exit 2
    fi
fi

path="$(expand_path "$reply")"
if [[ -e "$path" && ! -d "$path" ]]; then
    echo "${path} is not a directory." >&2
    exit 1
fi
existed=0
if [[ -d "$path" ]]; then
    existed=1
fi
mkdir -p -- "$path"
recorded="$(cd -- "$path" && pwd)"
dest="$(config_root)/project-dir"
mkdir -p -- "$(config_root)"
printf '%s\n' "$recorded" >"$dest"
if [[ "$existed" -eq 1 ]]; then
    echo "project directory ${recorded}"
else
    echo "created ${recorded}"
fi
echo "wrote ${dest}"
