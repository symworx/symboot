#!/usr/bin/env bash
# Official Docker client
# Linux copies the client from Docker's static tarball into ~/.local/bin.
# macOS installs the Homebrew docker formula, not Docker Desktop.
set -euo pipefail

if command -v docker >/dev/null 2>&1; then
    echo "docker already on PATH: $(command -v docker)"
    exit 0
fi

case "$(uname -s)" in
    Darwin)
        if ! command -v brew >/dev/null 2>&1; then
            echo "Homebrew is required: https://brew.sh" >&2
            exit 1
        fi
        brew install docker
        exit 0
        ;;
    Linux) ;;
    *)
        echo "unsupported OS: $(uname -s)" >&2
        exit 1
        ;;
esac

case "$(uname -m)" in
    x86_64|amd64) archdir="x86_64" ;;
    aarch64|arm64) archdir="aarch64" ;;
    *)
        echo "unsupported architecture: $(uname -m)" >&2
        exit 1
        ;;
esac

mkdir -p "${HOME}/.local/bin"
index="$(curl -fsSL "https://download.docker.com/linux/static/stable/${archdir}/")"
tarball="$(printf '%s\n' "$index" | grep -oE 'docker-[0-9]+\.[0-9]+\.[0-9]+\.tgz' | sort -uV | tail -n 1)"
if [[ -z "$tarball" ]]; then
    echo "no docker static tarball for ${archdir}" >&2
    exit 1
fi
url="https://download.docker.com/linux/static/stable/${archdir}/${tarball}"
echo "installing docker client → ${HOME}/.local/bin/docker (${tarball})"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "$url" -o "${tmp}/docker.tgz"
tar -xzf "${tmp}/docker.tgz" -C "$tmp"
if [[ ! -f "${tmp}/docker/docker" ]]; then
    echo "docker client missing from ${url}" >&2
    exit 1
fi
install -m 0755 "${tmp}/docker/docker" "${HOME}/.local/bin/docker"
trap - EXIT
rm -rf "$tmp"
echo "docker client installed. No dockerd was started."
