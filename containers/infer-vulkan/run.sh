#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

# Picks the render node and the amdgpu card from /dev/dri/by-path
# and skips a simple-framebuffer. On the Radeon 780M, card0 was that
# framebuffer and the GPU was a later card. A machine where the GPU
# itself is card0 is still untried.
# Publishes on the Tailscale address only. This host has no firewalld,
# so binding every interface would leave 11434 open on the LAN.

IMAGE="${OLLAMA_VULKAN_IMAGE:-infer-vulkan}"
PORT="${OLLAMA_PORT:-11434}"
NAME="${OLLAMA_CONTAINER:-infer-vulkan}"

if [[ $# -gt 0 ]]; then
    echo "This starts the server. Pull or run with:" >&2
    echo "  podman exec -it ${NAME} ollama pull <model>" >&2
    exit 2
fi

if ! command -v podman >/dev/null 2>&1; then
    echo "podman is not on PATH." >&2
    exit 1
fi

if ! podman image exists "$IMAGE" >/dev/null 2>&1; then
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    echo "Image ${IMAGE} is not local." >&2
    echo "podman build -t infer-vulkan ${here}" >&2
    exit 1
fi

if ! command -v tailscale >/dev/null 2>&1; then
    echo "tailscale is not on PATH. Join the tailnet before publishing ${PORT}." >&2
    exit 1
fi
ts_ip="$(tailscale ip -4 2>/dev/null || true)"
ts_ip="${ts_ip%%$'\n'*}"
case "$ts_ip" in
    100.*) ;;
    *)
        echo "tailscale ip -4 did not return a 100.x address (${ts_ip:-empty})." >&2
        exit 1
        ;;
esac

devices=()
if [[ -e /dev/kfd ]]; then
    devices+=(--device /dev/kfd)
fi

render=""
card=""
if [[ -d /dev/dri/by-path ]]; then
    for link in /dev/dri/by-path/*-render; do
        [[ -e "$link" ]] || continue
        render="$(readlink -f "$link")"
        break
    done
    for link in /dev/dri/by-path/*-card; do
        [[ -e "$link" ]] || continue
        case "$link" in
            *simple-framebuffer*) continue ;;
        esac
        card="$(readlink -f "$link")"
        break
    done
fi
if [[ -z "$render" || ! -e "$render" ]]; then
    echo "No DRM render node. amdgpu is not up." >&2
    exit 1
fi
devices+=(--device "$render":/dev/dri/renderD128)
if [[ -n "$card" && -r "$card" ]]; then
    devices+=(--device "$card":/dev/dri/card1)
elif [[ -n "$card" ]]; then
    echo "Skipping ${card} (not readable). The render node is enough for Vulkan." >&2
    echo "Join the render and video groups, then start a new login, if the GPU stays idle." >&2
fi

podman run -d --replace --name "$NAME" \
    "${devices[@]}" \
    --security-opt label=type:container_runtime_t \
    -e OLLAMA_VULKAN=1 \
    -v ollama:/root/.ollama \
    -p "${ts_ip}:${PORT}:${PORT}" \
    "$IMAGE"
echo "Ollama is on http://${ts_ip}:${PORT}"
