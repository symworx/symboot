#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Fresh clone on an atomic Fedora desktop. Systools comes first.
# Optional host tools are next. On Sway Atomic the session is copied
# before the other images, which are the slow step and are asked one
# by one. CoreOS and Fedora Server use scripts/setup.sh instead.
#
#   scripts/setup-atomic.sh
#   scripts/setup-atomic.sh --dry-run
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

dry_run=0

usage() {
    cat <<'EOF'
Usage: scripts/setup-atomic.sh [--dry-run]

Atomic Fedora desktops. CoreOS and Fedora Server use scripts/setup.sh.
The order is fixed:

  1. project      primary project directory, default ~/worx
  2. systools     base image, systools toolbox, host wrappers
  3. tools        Grok, Claude, Codex, and Ollama, each asked [y/N]
  4. desktop      Sway session, when VARIANT_ID is sway-atomic
  5. containers   the other images, each asked [y/N]

--dry-run prints that order and does not build, ask, or install.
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

os_file="${SETUP_OS_RELEASE:-/etc/os-release}"
if [[ ! -f "$os_file" ]]; then
    echo "Missing ${os_file}." >&2
    exit 1
fi

id=""
variant=""
while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
        ID=*)
            id="${line#ID=}"
            id="${id%\"}"
            id="${id#\"}"
            ;;
        VARIANT_ID=*)
            variant="${line#VARIANT_ID=}"
            variant="${variant%\"}"
            variant="${variant#\"}"
            ;;
    esac
done <"$os_file"

case "$variant" in
    coreos|server)
        echo "This host is ${id:-unknown} (${variant}). Post-boot setup is scripts/setup.sh." >&2
        exit 1
        ;;
esac

atomic=0
case "$variant" in
    sway-atomic|silverblue|kinoite|sericea|onyx|*-atomic) atomic=1 ;;
esac
if [[ "$atomic" -ne 1 ]]; then
    echo "This host is ${id:-unknown} (VARIANT_ID=${variant:-none}). setup-atomic is for atomic Fedora." >&2
    exit 1
fi

run_step() {
    local title="$1"
    shift
    echo
    echo "=== ${title} ==="
    if [[ "$dry_run" -eq 1 ]]; then
        echo "would run: $*"
        return 0
    fi
    "$@"
}

echo "host ${id} (${variant})"

echo
echo "=== 1. project directory ==="
if [[ "$dry_run" -eq 1 ]]; then
    "$root/scripts/project-dir.sh" --dry-run
else
    "$root/scripts/project-dir.sh"
fi

run_step "2. systools" "$root/scripts/build-systools.sh"

if [[ "$dry_run" -eq 1 ]]; then
    echo
    echo "=== 3. tools ==="
    echo "would ask: tools/install-ai-cli.sh"
    echo "would ask: tools/install-ollama.sh"
else
    echo
    echo "=== 3. tools ==="
    "$root/tools/install-ai-cli.sh"
    "$root/tools/install-ollama.sh"
fi

echo
echo "=== 4. desktop ==="
if [[ "$variant" != sway-atomic ]]; then
    echo "desktop skipped; the session in this repo is Sway (VARIANT_ID=${variant})"
elif [[ "$dry_run" -eq 1 ]]; then
    echo "would run: symboot desktop sway"
else
    if command -v symboot >/dev/null 2>&1; then
        symboot desktop sway
    elif command -v cargo >/dev/null 2>&1; then
        cargo run --quiet --manifest-path "$root/Cargo.toml" -- desktop sway
    else
        echo "cargo is not on PATH. Systools is installed." >&2
        echo "Install cargo, then run: cargo run -- desktop sway" >&2
        exit 1
    fi
fi

run_step "5. containers" "$root/scripts/build-boxes.sh"
