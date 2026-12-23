#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Host openssl CLI. Not part of `symboot install`.
# Asks [y/N] unless --yes is passed. --dry-run does not install.
# Fedora Server uses dnf, and the binary is on PATH immediately.
# Fedora atomic layers the openssl RPM with rpm-ostree. That binary
# is on PATH after reboot. CoreOS is not layered.
# Do not run this inside a toolbox.
set -euo pipefail

yes_all=0
dry_run=0

usage() {
    cat <<'EOF'
Usage: tools/install-openssl.sh [--yes] [--dry-run]

Ask [y/N] before installing. --yes skips the question.
--dry-run prints the command and does not install.

Installs the host openssl CLI. A binary that is already on PATH is
left as it is. Fedora Server uses dnf. Fedora atomic layers the RPM
with rpm-ostree and needs a reboot before openssl is on PATH.
CoreOS is not layered.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --yes) yes_all=1 ;;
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

ask() {
    local prompt="$1"
    local reply
    if [[ "$yes_all" -eq 1 ]]; then
        return 0
    fi
    while true; do
        if ! read -r -p "${prompt} [y/N] " reply; then
            echo "No reply. Stopping." >&2
            exit 2
        fi
        case "$reply" in
            y|Y|yes|YES) return 0 ;;
            n|N|no|NO|"") return 1 ;;
            *) echo "Answer y or n." ;;
        esac
    done
}

die() {
    echo "$*" >&2
    exit 1
}

# Toolbox marker. Tests point OPENSSL_CONTAINERENV at a stand-in file.
containerenv="${OPENSSL_CONTAINERENV:-/run/.containerenv}"
if [[ -f "$containerenv" ]]; then
    echo "Inside a toolbox. Install openssl on the host." >&2
    exit 1
fi

if command -v openssl >/dev/null 2>&1; then
    echo "openssl already on PATH: $(command -v openssl)"
    exit 0
fi

echo
echo "=== OpenSSL ==="

if ! ask "Install the openssl CLI on this host?"; then
    echo "No install selected."
    exit 0
fi

if [[ "$(uname -s)" != Linux ]]; then
    die "Unsupported OS: $(uname -s)"
fi

os_file="${OPENSSL_OS_RELEASE:-/etc/os-release}"
if [[ ! -f "$os_file" ]]; then
    die "Missing ${os_file}."
fi

variant=""
while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
        VARIANT_ID=*)
            variant="${line#VARIANT_ID=}"
            variant="${variant%\"}"
            variant="${variant#\"}"
            ;;
    esac
done <"$os_file"

if [[ "$variant" == coreos ]]; then
    die "CoreOS does not layer packages. openssl has to be in the OS image."
fi

method=""
if command -v rpm-ostree >/dev/null 2>&1 && [[ "$variant" != server ]]; then
    method="ostree"
elif command -v dnf >/dev/null 2>&1; then
    method="dnf"
else
    die "no openssl install path for this host."
fi

if [[ "$method" == ostree ]]; then
    cmd=(sudo rpm-ostree install --idempotent -y openssl)
else
    cmd=(sudo dnf install -y openssl)
fi

if [[ "$dry_run" -eq 1 ]]; then
    echo "would run: ${cmd[*]}"
    if [[ "$method" == ostree ]]; then
        echo "openssl is on PATH after reboot."
    fi
    echo
    echo "=== Done ==="
    exit 0
fi

echo "${cmd[*]}"
"${cmd[@]}"

hash -r
if command -v openssl >/dev/null 2>&1; then
    echo "openssl on PATH: $(command -v openssl)"
    echo
    echo "=== Done ==="
    exit 0
fi

if [[ "$method" == ostree ]]; then
    die "openssl is staged for the next boot. Reboot, then re-run."
fi
die "openssl is not on PATH."
