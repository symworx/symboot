#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Official AI CLIs. Not part of symboot install.
# Asks [y/N] for each one. An empty answer skips it.
#   tools/install-ai-cli.sh
#   tools/install-ai-cli.sh grok claude
#   tools/install-ai-cli.sh kiro
#   tools/install-ai-cli.sh --all
#   tools/install-ai-cli.sh --all --dry-run
set -euo pipefail

yes_all=0
dry_run=0
picked=()

usage() {
    cat <<'EOF'
Usage: tools/install-ai-cli.sh [--all] [--dry-run] [grok|claude|codex|kiro ...]

With no names, ask [y/N] for Grok, Claude Code, Codex, and Kiro CLI.
Names install those CLIs and do not ask. --all installs every one.
--dry-run prints the installer command and does not download it.

Each CLI is the vendor's official installer:
  grok    https://x.ai/cli/install.sh
  claude  https://claude.ai/install.sh
  codex   https://chatgpt.com/codex/install.sh
  kiro    https://cli.kiro.dev/install
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --all) yes_all=1 ;;
        --dry-run) dry_run=1 ;;
        -h|--help)
            usage
            exit 0
            ;;
        grok|claude|codex|kiro) picked+=("$1") ;;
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
    if [[ "$yes_all" -eq 1 || ${#picked[@]} -gt 0 ]]; then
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

wants() {
    local needle="$1"
    local name
    if [[ ${#picked[@]} -eq 0 ]]; then
        return 1
    fi
    for name in "${picked[@]}"; do
        if [[ "$name" == "$needle" ]]; then
            return 0
        fi
    done
    return 1
}

have_bin() {
    local name="$1"
    shift
    if command -v "$name" >/dev/null 2>&1; then
        command -v "$name"
        return 0
    fi
    local path
    for path in "$@"; do
        if [[ -x "$path" ]]; then
            printf '%s\n' "$path"
            return 0
        fi
    done
    return 1
}

version_line() {
    local bin="$1"
    "$bin" --version 2>&1 | head -n 1 || true
}

install_cli() {
    local name="$1" url="$2" shell="$3"
    shift 3
    local bin
    if bin="$(have_bin "$name" "$@")"; then
        echo "${name} already installed: ${bin} ($(version_line "$bin"))"
        return 0
    fi
    echo "curl -fsSL ${url} | ${shell}"
    if [[ "$dry_run" -eq 1 ]]; then
        echo "would install ${name}"
        return 0
    fi
    if ! command -v curl >/dev/null 2>&1; then
        echo "curl is required." >&2
        exit 1
    fi
    curl -fsSL "$url" | "$shell"
    if bin="$(have_bin "$name" "$@")"; then
        echo "${name} installed: ${bin} ($(version_line "$bin"))"
    else
        echo "${name} installer finished. Open a new shell if ${name} is not on PATH."
    fi
}

echo
echo "=== AI CLIs ==="

selected=()
for name in grok claude codex kiro; do
    if [[ ${#picked[@]} -gt 0 ]]; then
        wants "$name" || continue
        selected+=("$name")
        continue
    fi
    if ask "Install ${name}?"; then
        selected+=("$name")
    fi
done

if [[ ${#selected[@]} -eq 0 ]]; then
    echo "No CLIs selected."
    exit 0
fi

if [[ ${#selected[@]} -eq 1 ]]; then
    echo "Installing 1 CLI: ${selected[0]}"
else
    echo "Installing ${#selected[@]} CLIs: ${selected[*]}"
fi

for name in "${selected[@]}"; do
    case "$name" in
        grok)
            install_cli grok "https://x.ai/cli/install.sh" bash \
                "${HOME}/.grok/bin/grok"
            ;;
        claude)
            install_cli claude "https://claude.ai/install.sh" bash \
                "${HOME}/.local/bin/claude"
            ;;
        codex)
            install_cli codex "https://chatgpt.com/codex/install.sh" sh \
                "${HOME}/.local/bin/codex"
            ;;
        kiro)
            # The installer extracts a zip. Skip the check when the
            # binary is already present or this is a dry run.
            if [[ "$dry_run" -eq 0 ]] && ! have_bin kiro-cli "${HOME}/.local/bin/kiro-cli" >/dev/null; then
                if ! command -v unzip >/dev/null 2>&1; then
                    echo "unzip is required to install kiro-cli." >&2
                    exit 1
                fi
            fi
            install_cli kiro-cli "https://cli.kiro.dev/install" bash \
                "${HOME}/.local/bin/kiro-cli"
            ;;
    esac
done

echo
echo "=== Done ==="
echo "Sign in from each CLI on first launch. Grok and Codex can use a device code on a remote machine."
