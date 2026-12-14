#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Compiler versions and GPU device nodes for a toolbox that
# layers dev-accel. The first argument is the toolbox name
# printed in the host-kernel hint. A missing GPU is a warning.
set -euo pipefail

name="${1:-toolbox}"

export ROCM_PATH="${ROCM_PATH:-/usr}"
export HIP_PATH="${HIP_PATH:-/usr}"
export HIP_PLATFORM="${HIP_PLATFORM:-amd}"
export CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"
export CUDA_PATH="${CUDA_PATH:-$CUDA_HOME}"
case ":${PATH}:" in
    *":${CUDA_HOME}/bin:"*) ;;
    *) export PATH="${CUDA_HOME}/bin:${PATH}" ;;
esac

echo
echo "hipcc:"
hipcc --version
if command -v hipconfig >/dev/null 2>&1; then
    echo
    echo "hipconfig:"
    hipconfig
fi

echo
echo "nvcc:"
if command -v nvcc >/dev/null 2>&1; then
    nvcc --version
else
    echo "WARNING: nvcc is not on PATH (expected ${CUDA_HOME}/bin/nvcc)."
fi

amd_ok=1
nvidia_ok=1

# flag is a nameref. Assignments update the caller's amd_ok or nvidia_ok.
# shellcheck disable=SC2034
check_node() {
    local node="$1"
    local -n flag=$2
    if [[ ! -e "$node" ]]; then
        echo "WARNING: $node is not present in this toolbox."
        flag=0
        return
    fi
    if [[ ! -r "$node" || ! -w "$node" ]]; then
        echo "WARNING: $node is not readable and writable by this user."
        ls -l "$node" || true
        flag=0
        return
    fi
    echo "$node is accessible."
}

check_dri() {
    local node found=0
    if [[ ! -d /dev/dri ]]; then
        echo "WARNING: /dev/dri is not present in this toolbox."
        amd_ok=0
        return
    fi
    shopt -s nullglob
    for node in /dev/dri/renderD* /dev/dri/card*; do
        found=1
        check_node "$node" amd_ok
    done
    shopt -u nullglob
    if [[ "$found" -eq 0 ]]; then
        echo "WARNING: /dev/dri has no card or render nodes."
        amd_ok=0
    fi
}

check_nvidia() {
    local node
    local nodes=()
    shopt -s nullglob
    nodes=(/dev/nvidiactl /dev/nvidia[0-9]*)
    shopt -u nullglob
    if [[ "${#nodes[@]}" -eq 0 ]]; then
        echo "WARNING: /dev/nvidiactl and /dev/nvidiaN are not present in this toolbox."
        nvidia_ok=0
        return
    fi
    for node in "${nodes[@]}"; do
        check_node "$node" nvidia_ok
    done
}

echo
echo "AMD devices:"
check_node /dev/kfd amd_ok
check_dri

echo
echo "NVIDIA devices:"
check_nvidia

if [[ "$amd_ok" -ne 1 ]]; then
    echo
    echo "The host kernel provides amdgpu."
    if [[ ! -e /dev/kfd || ! -d /dev/dri ]]; then
        echo "AMD GPU device nodes are missing in this toolbox."
        echo "Load amdgpu on the host, then re-enter ${name}."
    else
        echo "On the host, add this user to the device groups and start a new login session:"
        echo "  sudo usermod -aG render,video \"\$USER\""
    fi
    echo "Skipping rocminfo and rocm-smi until /dev/kfd and /dev/dri are accessible."
else
    echo
    echo "rocminfo:"
    rocminfo || echo "rocminfo exited non-zero."
    echo
    echo "rocm-smi:"
    rocm-smi || echo "rocm-smi exited non-zero."
fi

if [[ "$nvidia_ok" -ne 1 ]]; then
    echo
    echo "The host kernel provides the NVIDIA module. This image does not."
    echo "Skipping a device check until /dev/nvidiactl is accessible."
    echo "nvidia-smi stays with the host driver. libcuda.so.1 in this image is userspace only."
elif command -v nvidia-smi >/dev/null 2>&1; then
    echo
    echo "nvidia-smi:"
    nvidia-smi || echo "nvidia-smi exited non-zero."
else
    echo
    echo "NVIDIA device nodes are accessible. nvidia-smi is not in this image."
    echo "Run it on the host. libcuda.so.1 in this image is userspace only."
fi
