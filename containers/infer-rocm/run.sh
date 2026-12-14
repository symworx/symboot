#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

# Discrete AMD GPU. Mounts renderD128 and card0, and sets the
# SELinux label those nodes need when enforcing is on.
# card0 is assumed to be the GPU. On the Radeon 780M it was the
# firmware framebuffer, so that machine uses infer-vulkan.

IMAGE="${OLLAMA_ROCM_IMAGE:-docker.io/ollama/ollama:0.40.18-rocm}"

exec podman run --rm -it \
    --device /dev/dri/renderD128 \
    --device /dev/dri/card0 \
    --security-opt label=type:container_runtime_t \
    -v ollama:/root/.ollama \
    -p 11434:11434 \
    "$IMAGE" "$@"
