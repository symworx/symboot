#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# LibreChat on a server. Not part of `symboot install`.
# Asks [y/N] unless --yes is passed. --dry-run does not write or start it.
# LibreChat and MongoDB run as one system Quadlet pod, so the pod
# survives logout. Port 3080 is published on the target machine's Tailscale
# address only. MongoDB stays inside the pod. Meilisearch is not
# installed. The image is a pinned tag from registry.librechat.ai.
# Secrets go into a mode 0600 env file and are not printed. A later
# run leaves that file and the Mongo volume. When openssl is missing,
# this stops and tells you to run tools/install-openssl.sh and reboot.
set -euo pipefail

yes_all=0
dry_run=0

usage() {
    cat <<'EOF'
Usage: tools/install-librechat.sh [--yes] [--dry-run]

Ask [y/N] before installing. --yes skips the question.
--dry-run prints the plan and does not write files, pull images, or
start the pod.

Pulls registry.librechat.ai/librechat-ai/librechat-api:v0.8.9 and
docker.io/library/mongo:8.0.20. Writes a system Quadlet pod under
/etc/containers/systemd/. Publishes 3080 on the Tailscale IPv4
address only. MongoDB is not published.

Secrets are written to /var/lib/librechat/librechat.env mode 0600.
The script does not print them. If that file already exists, it is
left as it is. The same is true of librechat.yaml and the Mongo
volume. When openssl is not on PATH, the script stops. Run
tools/install-openssl.sh and reboot, then re-run this installer.

Registration stays open so the first account can be created. That
account is the admin. After it exists, set ALLOW_REGISTRATION=false
in the env file and restart the pod. Social login is off.

Ollama is expected at http://<tailnet-address>:11434/v1. Edit
librechat.yaml if the model server is somewhere else. A later run
does not overwrite that file.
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

# Toolbox marker. Tests point LIBRECHAT_CONTAINERENV at a stand-in file.
containerenv="${LIBRECHAT_CONTAINERENV:-/run/.containerenv}"
if [[ -f "$containerenv" ]]; then
    echo "Inside a toolbox. Install LibreChat on the host." >&2
    exit 1
fi

image="${LIBRECHAT_IMAGE:-registry.librechat.ai/librechat-ai/librechat-api:v0.8.9}"
mongo_image="${LIBRECHAT_MONGO_IMAGE:-docker.io/library/mongo:8.0.20}"
unit_dir="${LIBRECHAT_UNIT_DIR:-/etc/containers/systemd}"
state_dir="${LIBRECHAT_STATE_DIR:-/var/lib/librechat}"
port=3080

reject_image() {
    local value="$1"
    case "$value" in
        *[[:space:]]*)
            die "Image names cannot contain spaces: ${value}"
            ;;
        *:latest|*:latest@*)
            die "Refusing ${value}. Pin a release tag."
            ;;
        *ghcr.io/danny-avila/librechat*)
            die "Use registry.librechat.ai, not ghcr.io/danny-avila/librechat."
            ;;
    esac
}

reject_image "$image"
reject_image "$mongo_image"

valid_tailscale_ip() {
    [[ "$1" =~ ^100\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]
}

# First 100.x line from `tailscale ip -4`, or LIBRECHAT_TAILSCALE_IP.
# Dry-run may continue without an address. A real install may not.
tailscale_ipv4() {
    local out bin
    if [[ -n "${LIBRECHAT_TAILSCALE_IP:-}" ]]; then
        out="$LIBRECHAT_TAILSCALE_IP"
    else
        if ! command -v tailscale >/dev/null 2>&1; then
            return 1
        fi
        bin="$(command -v tailscale)"
        out="$("$bin" ip -4 2>/dev/null || true)"
        out="${out%%$'\n'*}"
    fi
    if valid_tailscale_ip "$out"; then
        printf '%s\n' "$out"
        return 0
    fi
    return 1
}

echo
echo "=== LibreChat ==="

if [[ -f "${unit_dir}/librechat.pod" ]]; then
    echo "LibreChat already installed: ${unit_dir}/librechat.pod"
    echo "Data: ${state_dir}"
    echo
    echo "=== Done ==="
    exit 0
fi

if ! ask "Install LibreChat on this host?"; then
    echo "No install selected."
    exit 0
fi

ts_ip=""
if ts_ip="$(tailscale_ipv4)"; then
    publish="${ts_ip}:${port}"
    ollama_url="http://${ts_ip}:11434/v1"
else
    publish="the tailnet address:${port}"
    ollama_url="http://the-tailnet-address:11434/v1"
fi

if ! command -v openssl >/dev/null 2>&1; then
    die "openssl is not on PATH. Run tools/install-openssl.sh and reboot, then re-run this installer."
fi

if [[ "$dry_run" -eq 1 ]]; then
    echo "would pull ${image}"
    echo "would pull ${mongo_image}"
    echo "would write ${state_dir}/librechat.env mode 0600"
    echo "Secrets are not printed."
    echo "would write ${state_dir}/librechat.yaml"
    echo "Ollama base URL ${ollama_url}"
    echo "would write ${unit_dir}/librechat.pod"
    echo "would write ${unit_dir}/librechat.container"
    echo "would write ${unit_dir}/librechat-mongo.container"
    echo "would write ${unit_dir}/librechat-mongo.volume"
    echo "would publish ${publish}"
    echo "MongoDB is not published."
    echo "would run: systemctl enable --now librechat-pod.service"
    echo "would allow TCP ${port} from 100.64.0.0/10 when firewalld is active"
    echo "Registration stays open until the first account exists."
    echo
    echo "=== Done ==="
    exit 0
fi

if [[ "$(uname -s)" != Linux ]]; then
    die "Unsupported OS: $(uname -s)"
fi

if [[ -z "$ts_ip" ]]; then
    die "tailscale ip -4 did not return a 100.x address. Join this machine to the tailnet first."
fi

command -v podman >/dev/null 2>&1 || die "podman is not on PATH."
command -v sudo >/dev/null 2>&1 || die "sudo is not on PATH."

env_file="${state_dir}/librechat.env"
yaml_file="${state_dir}/librechat.yaml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

write_env() {
    umask 077
    cat >"${work}/librechat.env" <<EOF
HOST=0.0.0.0
PORT=${port}
MONGO_URI=mongodb://127.0.0.1:27017/LibreChat
DOMAIN_CLIENT=http://${ts_ip}:${port}
DOMAIN_SERVER=http://${ts_ip}:${port}
CONFIG_PATH=/app/librechat.yaml
ALLOW_REGISTRATION=true
ALLOW_EMAIL_LOGIN=true
ALLOW_SOCIAL_LOGIN=false
NO_INDEX=true
CREDS_KEY=$(openssl rand -hex 32)
CREDS_IV=$(openssl rand -hex 16)
JWT_SECRET=$(openssl rand -hex 32)
JWT_REFRESH_SECRET=$(openssl rand -hex 32)
EOF
}

write_yaml() {
    cat >"${work}/librechat.yaml" <<EOF
version: "1.2.8"
cache: true
endpoints:
  custom:
    - name: "Ollama"
      apiKey: "ollama"
      baseURL: "${ollama_url}"
      models:
        default: ["llama3.2"]
        fetch: true
      titleConvo: true
      titleModel: "current_model"
      modelDisplayLabel: "Ollama"
EOF
}

write_units() {
    cat >"${work}/librechat.pod" <<EOF
[Unit]
Description=LibreChat pod
After=network-online.target
Wants=network-online.target

[Pod]
PodName=librechat
PublishPort=${ts_ip}:${port}:${port}

[Install]
WantedBy=multi-user.target
EOF
    cat >"${work}/librechat-mongo.volume" <<EOF
[Volume]
VolumeName=librechat-mongo
EOF
    cat >"${work}/librechat-mongo.container" <<EOF
[Unit]
Description=LibreChat MongoDB

[Container]
ContainerName=librechat-mongo
Image=${mongo_image}
Pod=librechat.pod
Volume=librechat-mongo.volume:/data/db:Z

[Service]
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    cat >"${work}/librechat.container" <<EOF
[Unit]
Description=LibreChat
After=librechat-mongo.service
Requires=librechat-mongo.service

[Container]
ContainerName=librechat
Image=${image}
Pod=librechat.pod
EnvironmentFile=${env_file}
Volume=${yaml_file}:/app/librechat.yaml:ro,Z

[Service]
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
}

install_file() {
    local mode="$1" src="$2" dest="$3"
    sudo install -m "$mode" -o root -g root "$src" "$dest"
}

echo "Installing LibreChat on ${ts_ip}:${port}"
sudo mkdir -p -m 0700 "$state_dir" "$unit_dir"

if [[ ! -f "$env_file" ]]; then
    write_env
    install_file 0600 "${work}/librechat.env" "$env_file"
    echo "Wrote ${env_file} mode 0600. Secrets were not printed."
else
    echo "Leaving existing ${env_file}"
fi

if [[ ! -f "$yaml_file" ]]; then
    write_yaml
    install_file 0644 "${work}/librechat.yaml" "$yaml_file"
    echo "Wrote ${yaml_file}"
    echo "Ollama base URL ${ollama_url}"
else
    echo "Leaving existing ${yaml_file}"
fi

write_units
install_file 0644 "${work}/librechat.pod" "${unit_dir}/librechat.pod"
install_file 0644 "${work}/librechat.container" "${unit_dir}/librechat.container"
install_file 0644 "${work}/librechat-mongo.container" "${unit_dir}/librechat-mongo.container"
install_file 0644 "${work}/librechat-mongo.volume" "${unit_dir}/librechat-mongo.volume"

echo "Pulling ${mongo_image}..."
sudo podman pull "$mongo_image"
echo "Pulling ${image}..."
sudo podman pull "$image"

sudo systemctl daemon-reload
sudo systemctl enable --now librechat-pod.service

if systemctl is-active --quiet firewalld 2>/dev/null; then
    zone="$(sudo firewall-cmd --get-zone-of-interface=tailscale0 2>/dev/null || true)"
    if [[ -n "$zone" ]]; then
        rule='rule family="ipv4" source address="100.64.0.0/10" port port="3080" protocol="tcp" accept'
        if sudo firewall-cmd --zone="$zone" --query-rich-rule="$rule" >/dev/null 2>&1; then
            echo "firewalld already allows TCP ${port} from the tailnet (${zone})."
        else
            echo "Allowing TCP ${port} from 100.64.0.0/10 in firewalld zone ${zone}..."
            sudo firewall-cmd --permanent --zone="$zone" --add-rich-rule="$rule"
            sudo firewall-cmd --reload
        fi
    fi
fi

echo "LibreChat: http://${ts_ip}:${port}"
echo "MongoDB is not published."
echo "Registration is open so the first account can be created. That account is the admin."
echo "After it exists, set ALLOW_REGISTRATION=false in ${env_file} and restart the pod."
echo "Social login is off."
echo
echo "=== Done ==="
