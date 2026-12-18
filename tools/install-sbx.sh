#!/usr/bin/env bash
# Docker Sandboxes CLI (sbx)
# Linux: ~/.local/opt/sbx and a wrapper in ~/.local/bin.
# macOS: Homebrew docker/tap/sbx.
set -euo pipefail

case "$(uname -s)" in
    Darwin)
        if command -v sbx >/dev/null 2>&1; then
            echo "sbx already on PATH: $(command -v sbx)"
            exit 0
        fi
        if ! command -v brew >/dev/null 2>&1; then
            echo "Homebrew is required: https://brew.sh" >&2
            exit 1
        fi
        if brew help trust >/dev/null 2>&1; then
            brew trust docker/tap
        fi
        brew install docker/tap/sbx
        exit 0
        ;;
    Linux) ;;
    *)
        echo "unsupported OS: $(uname -s)" >&2
        exit 1
        ;;
esac

dest="${HOME}/.local/opt/sbx"
wrap="${HOME}/.local/bin/sbx"
mkdir -p "${HOME}/.local/bin" "$(dirname "$dest")"

case "$(uname -m)" in
    x86_64|amd64) asset="DockerSandboxes-linux-amd64.tar.gz" ;;
    aarch64|arm64) asset="DockerSandboxes-linux-arm64.tar.gz" ;;
    *)
        echo "unsupported architecture: $(uname -m)" >&2
        exit 1
        ;;
esac

if [[ -x "${dest}/bin/sbx" ]]; then
    echo "sbx already at ${dest}/bin/sbx"
else
    json="$(curl -fsSL -H "Accept: application/vnd.github+json" \
        https://api.github.com/repos/docker/sbx-releases/releases/latest)"
    url="$(printf '%s\n' "$json" | sed -n "s/.*\"browser_download_url\": \"\\(https:[^\"]*\\/${asset}\\)\".*/\\1/p" | head -n 1)"
    if [[ -z "$url" ]]; then
        echo "no download URL for ${asset}" >&2
        exit 1
    fi
    echo "installing sbx → ${dest}"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "$url" -o "${tmp}/sbx.tar.gz"
    tar -xzf "${tmp}/sbx.tar.gz" -C "$tmp"
    if [[ ! -f "${tmp}/docker-sbx/install.sh" ]]; then
        echo "docker-sbx/install.sh missing from ${url}" >&2
        exit 1
    fi
    PREFIX="$dest" bash "${tmp}/docker-sbx/install.sh"
    trap - EXIT
    rm -rf "$tmp"
fi

if [[ -e "$wrap" ]]; then
    echo "sbx wrapper already at ${wrap}"
else
    echo "writing sbx wrapper → ${wrap}"
    cat >"$wrap" <<'EOF'
#!/usr/bin/env bash
exec "${HOME}/.local/opt/sbx/bin/sbx" "$@"
EOF
    chmod 0755 "$wrap"
fi

if id -nG | grep -qw kvm; then
    echo "user already in kvm group"
else
    echo "add ${USER} to kvm for local sandboxes: sudo usermod -aG kvm ${USER}"
fi
