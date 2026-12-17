#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Ollama on the host. Not part of `symboot install`.
# scripts/setup.sh asks on Fedora Server. CoreOS skips this script.
# Asks [y/N] unless --yes is passed. --dry-run does not download.
# Linux extracts the release into /usr/local and starts a systemd user
# service. macOS uses Homebrew. Do not run this inside a toolbox.
set -euo pipefail

yes_all=0
dry_run=0

usage() {
    cat <<'EOF'
Usage: tools/install-ollama.sh [--yes] [--dry-run]

Ask [y/N] before installing. --yes skips the question.
--dry-run prints the action and does not download or start a service.

Linux listens on 127.0.0.1:11434 from a user service. The official
install.sh is not used: it writes a system unit that would fight this one.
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

# Toolbox marker. Tests point OLLAMA_CONTAINERENV at a stand-in file.
containerenv="${OLLAMA_CONTAINERENV:-/run/.containerenv}"
if [[ -f "$containerenv" ]]; then
    echo "Inside a toolbox. Install Ollama on the host." >&2
    exit 1
fi

echo
echo "=== Ollama ==="

OLLAMA_BIN="${OLLAMA_BIN:-/usr/local/bin/ollama}"
if [[ "$(uname -s)" == Darwin ]]; then
    OLLAMA_BIN="$(command -v ollama 2>/dev/null || true)"
    if [[ -z "$OLLAMA_BIN" ]]; then
        OLLAMA_BIN="/opt/homebrew/bin/ollama"
    fi
fi

version_line() {
    if [[ -x "$OLLAMA_BIN" ]]; then
        "$OLLAMA_BIN" --version 2>&1 | head -n 1 || true
    fi
}

if [[ -x "$OLLAMA_BIN" || ( "$(uname -s)" == Darwin && -n "$(command -v ollama 2>/dev/null || true)" ) ]]; then
    echo "Ollama already installed: ${OLLAMA_BIN} ($(version_line))"
    echo
    echo "=== Done ==="
    exit 0
fi

if ! ask "Install Ollama on this host?"; then
    echo "No install selected."
    exit 0
fi

echo "Installing 1 package: ollama"

if [[ "$dry_run" -eq 1 ]]; then
    if [[ "$(uname -s)" == Darwin ]]; then
        echo "would run: brew install ollama && brew services start ollama"
    else
        echo "would install the latest Ollama release into /usr/local and enable the user service"
    fi
    echo
    echo "=== Done ==="
    exit 0
fi

if [[ "$(uname -s)" == Darwin ]]; then
    if ! command -v brew >/dev/null 2>&1; then
        echo "Homebrew is required: https://brew.sh" >&2
        exit 1
    fi
    brew install ollama
    brew services start ollama
    echo "Ollama installed: $(command -v ollama) ($(ollama --version 2>&1 | head -n 1))"
    echo
    echo "=== Done ==="
    exit 0
fi

if [[ "$(uname -s)" != Linux ]]; then
    echo "Unsupported OS: $(uname -s)" >&2
    exit 1
fi

if ! command -v curl >/dev/null 2>&1 || ! command -v zstd >/dev/null 2>&1; then
    echo "curl and zstd are required on the host." >&2
    exit 1
fi

if [[ "$(id -u)" -eq 0 ]]; then
    SUDO=
else
    SUDO=sudo
fi

arch="$(uname -m)"
case "$arch" in
    x86_64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *)
        echo "Unsupported architecture: $(uname -m)" >&2
        exit 1
        ;;
esac

latest="$(curl -fsSL -A "symboot-install-ollama" \
    -H "Accept: application/vnd.github+json" \
    https://api.github.com/repos/ollama/ollama/releases/latest \
    | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"v?[^"]*"' \
    | head -n 1 \
    | sed -E 's/.*"v?([^"]*)"/\1/')"
if [[ -z "$latest" ]]; then
    echo "Could not read the latest Ollama release." >&2
    exit 1
fi

echo "Installing Ollama ${latest}..."
$SUDO mkdir -p /usr/local/bin /usr/local/lib
if [[ -d /usr/local/lib/ollama ]]; then
    echo "Removing previous libraries at /usr/local/lib/ollama..."
    $SUDO rm -rf /usr/local/lib/ollama
fi

extract() {
    local bundle="$1"
    echo "Downloading ${bundle} ${latest}..."
    curl -fL --progress-bar -A "symboot-install-ollama" \
        "https://ollama.com/download/${bundle}.tar.zst?version=${latest}" \
        | zstd -d \
        | $SUDO tar -xf - -C /usr/local
}

extract "ollama-linux-${arch}"
if [[ -e /dev/kfd ]] || lsmod 2>/dev/null | grep -q '^amdgpu'; then
    echo "AMD GPU detected. Installing ROCm libraries..."
    extract "ollama-linux-${arch}-rocm"
fi

if [[ ! -x "$OLLAMA_BIN" ]]; then
    echo "${OLLAMA_BIN} is missing after extract." >&2
    exit 1
fi

service="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/ollama.service"
mkdir -p "$(dirname "$service")"
if [[ ! -f "$service" ]]; then
    echo "Creating ${service}..."
    cat >"$service" <<'EOF'
[Unit]
Description=Ollama LLM Service
After=network.target

[Service]
ExecStart=/usr/local/bin/ollama serve
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
EOF
else
    echo "Ollama user service already exists."
fi

systemctl --user daemon-reload
systemctl --user enable ollama --now
echo "Ollama installed: ${OLLAMA_BIN} ($(version_line))"
echo "User service listens on 127.0.0.1:11434."
echo
echo "=== Done ==="
