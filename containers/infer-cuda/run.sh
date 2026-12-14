#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

# NVIDIA device nodes, plus the SELinux label they need when
# enforcing is on. The image is the default Ollama tag.
# Upstream does not publish a :cuda tag.

IMAGE="${OLLAMA_CUDA_IMAGE:-docker.io/ollama/ollama:0.40.18}"

exec podman run --rm -it \
    --device /dev/nvidia0 \
    --device /dev/nvidiactl \
    --device /dev/nvidia-uvm \
    --security-opt label=type:container_runtime_t \
    -v ollama:/root/.ollama \
    -p 11434:11434 \
    "$IMAGE" "$@"
