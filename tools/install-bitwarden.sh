#!/usr/bin/env bash
# Bitwarden CLI (bw) 
# Official native binary, the commercial build the download page serves,
# installed under ~/.local/bin. 
set -euo pipefail

if [[ -f /run/.containerenv ]]; then
    echo "Install bw on the host, not inside a toolbox." >&2
    exit 1
fi

bw_bin() {
    if [[ -x "${HOME}/.local/bin/bw" ]]; then
        printf '%s\n' "${HOME}/.local/bin/bw"
        return 0
    fi
    if command -v bw >/dev/null 2>&1; then
        command -v bw
        return 0
    fi
    return 1
}

if bin="$(bw_bin)"; then
    echo "bw already installed: ${bin}"
    "$bin" --version 2>&1 | head -n 1 || true
    exit 0
fi

if ! command -v curl >/dev/null 2>&1; then
    echo "curl is required." >&2
    exit 1
fi
if ! command -v unzip >/dev/null 2>&1; then
    echo "unzip is required." >&2
    exit 1
fi

case "$(uname -s)" in
    Linux) osname="linux" ;;
    Darwin) osname="macos" ;;
    *)
        echo "unsupported OS: $(uname -s)" >&2
        exit 1
        ;;
esac

case "$(uname -m)" in
    x86_64|amd64) archname="" ;;
    aarch64|arm64) archname="-arm64" ;;
    *)
        echo "unsupported architecture: $(uname -m)" >&2
        exit 1
        ;;
esac

json="$(curl -fsSL -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "https://api.github.com/repos/bitwarden/clients/releases?per_page=40")"
tag="$(grep -m 1 -o 'cli-v[0-9][^"]*' <<<"$json" || true)"
if [[ -z "$tag" ]]; then
    echo "no Bitwarden CLI release in the recent release list." >&2
    exit 1
fi
version="${tag#cli-v}"
asset="bw-bit-${osname}${archname}-${version}.zip"
if [[ "$json" != *"\"name\": \"${asset}\""* ]]; then
    echo "no ${asset} on ${tag}." >&2
    exit 1
fi

url="https://github.com/bitwarden/clients/releases/download/${tag}/${asset}"
dest="${HOME}/.local/bin"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "installing bw ${version} → ${dest}/bw"
curl -fsSL "$url" -o "${tmp}/bw.zip"
unzip -q -d "$tmp" "${tmp}/bw.zip"
if [[ ! -f "${tmp}/bw" ]]; then
    echo "bw missing from ${asset}." >&2
    exit 1
fi
mkdir -p "$dest"
install -m 0755 "${tmp}/bw" "${dest}/bw"
trap - EXIT
rm -rf "$tmp"

echo "bw installed: ${dest}/bw"
"${dest}/bw" --version 2>&1 | head -n 1 || true
