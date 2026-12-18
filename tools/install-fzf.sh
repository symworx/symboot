#!/usr/bin/env bash
# fzf for the host shell.
# Required with SymJump - sjmp_actions calls fzf directly
# A systools wrapper would start a toolbox on every picker
set -euo pipefail

DEST="${HOME}/.local/bin/fzf"
mkdir -p "${HOME}/.local/bin"
if command -v fzf >/dev/null 2>&1; then
    echo "fzf already on PATH: $(command -v fzf)"
    exit 0
fi
if [[ -x "$DEST" ]]; then
    echo "fzf already at $DEST"
    exit 0
fi

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) asset='darwin_arm64[.]tar[.]gz$' ;;
    Darwin-x86_64) asset='darwin_amd64[.]tar[.]gz$' ;;
    Linux-x86_64) asset='linux_amd64[.]tar[.]gz$' ;;
    Linux-aarch64|Linux-arm64) asset='linux_arm64[.]tar[.]gz$' ;;
    *) echo "no fzf asset for $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if command -v gh >/dev/null 2>&1; then
    url="$(gh api repos/junegunn/fzf/releases/latest --jq ".assets[].browser_download_url | select(test(\"${asset}\"))" | head -n1)"
else
    url="$(curl -fsSL https://api.github.com/repos/junegunn/fzf/releases/latest \
        | jq -r --arg re "$asset" '.assets[].browser_download_url | select(test($re))' \
        | head -n1)"
fi
if [[ -z "$url" || "$url" == "null" ]]; then
    echo "no fzf release asset for $asset" >&2
    exit 1
fi
curl -fsSL "$url" -o "$tmp/fzf.tgz"
tar -xzf "$tmp/fzf.tgz" -C "$tmp"
found="$(find "$tmp" -type f -name fzf | head -n1)"
if [[ -z "$found" ]]; then
    echo "fzf binary missing in $url" >&2
    exit 1
fi
install -m 0755 "$found" "$DEST"
if [[ "$(uname -s)" == Darwin ]]; then
    xattr -d com.apple.quarantine "$DEST" 2>/dev/null || true
fi
echo "fzf installed at $DEST"
