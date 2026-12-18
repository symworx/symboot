#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Hermes Agent on a server. Not part of `symboot install`.
# Asks [y/N] unless --yes is passed. --dry-run does not pull or start it.
# The official image runs under rootless podman. State stays in ~/.hermes,
# mounted at /opt/data. A toolbox is the wrong shape: it mounts the whole
# home and is not a boot service. The host installer is the wrong shape
# too: it unpacks a Python and Node toolchain into the home on a host
# whose /usr is immutable.
# The gateway is a systemd user service. No port is published. Chat
# platforms connect out. The API on 8642 stays inside the container.
set -euo pipefail

yes_all=0
dry_run=0

usage() {
    cat <<'EOF'
Usage: tools/install-hermes-agent.sh [--yes] [--dry-run]

Ask [y/N] before installing. --yes skips the question.
--dry-run prints the podman commands and does not pull or start the gateway.

Pulls docker.io/nousresearch/hermes-agent:stable and runs `gateway run`
as a rootless container. ~/.hermes is mounted at /opt/data. On SELinux
the mount is private (:Z). The first run opens the setup wizard when
~/.hermes/.env is missing.

The service is hermes-agent.service in the user systemd instance.
Rootless podman does not come back at boot on its own. If lingering is
off, the gateway stops at logout until:

  loginctl enable-linger "$USER"

No host port is published. Do not add -p 8642:8642 on a public address.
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

# Toolbox marker. Tests point HERMES_CONTAINERENV at a stand-in file.
containerenv="${HERMES_CONTAINERENV:-/run/.containerenv}"
if [[ -f "$containerenv" ]]; then
    echo "Inside a toolbox. Install Hermes from the host." >&2
    exit 1
fi

HERMES_HOME="${HERMES_HOME:-${HOME}/.hermes}"
image="${HERMES_IMAGE:-docker.io/nousresearch/hermes-agent:stable}"
container_name="${HERMES_CONTAINER:-hermes}"
unit_name="hermes-agent.service"
unit="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user/${unit_name}"

for value in "$HERMES_HOME" "$image" "$container_name"; do
    case "$value" in
        *[[:space:]]*)
            echo "Paths and names cannot contain spaces: ${value}" >&2
            exit 1
            ;;
    esac
done

volume_spec() {
    local spec="${HERMES_HOME}:/opt/data"
    if [[ -f /sys/fs/selinux/enforce ]] && [[ "$(< /sys/fs/selinux/enforce)" == "1" ]]; then
        spec="${spec}:Z"
    fi
    printf '%s\n' "$spec"
}

echo
echo "=== Hermes Agent ==="

if [[ -f "$unit" ]]; then
    echo "Hermes already installed: ${unit}"
    echo "Data: ${HERMES_HOME}"
    echo
    echo "=== Done ==="
    exit 0
fi

if ! ask "Install Hermes Agent on this host?"; then
    echo "No install selected."
    exit 0
fi

volume="$(volume_spec)"
echo "Installing 1 container: ${image}"

if [[ "$dry_run" -eq 1 ]]; then
    echo "would pull ${image}"
    if [[ -f "${HERMES_HOME}/.env" ]]; then
        echo "config already present, skipping setup"
    else
        echo "would run: podman run -it --rm --name ${container_name}-setup -e PUID=$(id -u) -e PGID=$(id -g) -v ${volume} ${image} setup"
    fi
    echo "would write ${unit}"
    echo "would run: podman run --rm --name ${container_name} -e PUID=%U -e PGID=%G -v ${volume} ${image} gateway run"
    echo "would run: systemctl --user enable --now ${unit_name}"
    echo "The API port is not published."
    echo
    echo "=== Done ==="
    exit 0
fi

if [[ "$(uname -s)" != Linux ]]; then
    echo "Unsupported OS: $(uname -s)" >&2
    exit 1
fi

if ! command -v podman >/dev/null 2>&1; then
    echo "podman is not on PATH." >&2
    exit 1
fi

if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
    echo "XDG_RUNTIME_DIR is unset. systemctl --user needs a user session." >&2
    exit 1
fi

podman_bin="$(command -v podman)"
echo "Pulling ${image}..."
"$podman_bin" pull "$image"

mkdir -p "$HERMES_HOME"
if [[ ! -f "${HERMES_HOME}/.env" ]]; then
    if [[ ! -t 0 || ! -t 1 ]]; then
        echo "No ${HERMES_HOME}/.env. Run this from a terminal so setup can ask." >&2
        exit 1
    fi
    echo "Opening setup. Answers are stored in ${HERMES_HOME}."
    "$podman_bin" run -it --rm \
        --name "${container_name}-setup" \
        -e "PUID=$(id -u)" \
        -e "PGID=$(id -g)" \
        -v "$volume" \
        "$image" setup
fi

echo "Creating ${unit}..."
mkdir -p "$(dirname "$unit")"
cat >"$unit" <<EOF
[Unit]
Description=Hermes Agent gateway
After=network-online.target
Wants=network-online.target

[Service]
ExecStartPre=-${podman_bin} rm -f ${container_name}
ExecStart=${podman_bin} run --rm --name ${container_name} -e PUID=%U -e PGID=%G -v ${volume} ${image} gateway run
ExecStop=${podman_bin} stop -t 20 ${container_name}
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now "$unit_name"

linger="$(loginctl show-user "$(id -un)" -p Linger 2>/dev/null || true)"
if [[ "$linger" != "Linger=yes" ]]; then
    echo "The gateway stops at logout until lingering is on:"
    echo "  loginctl enable-linger $(id -un)"
fi

echo "Hermes gateway: systemctl --user status ${unit_name}"
echo "Data: ${HERMES_HOME}"
echo "The API port is not published."
echo
echo "=== Done ==="
