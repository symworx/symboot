#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# HIP and CUDA packages come from the dev-accel image.
# Re-run after create or refresh. 
set -euo pipefail

echo "========================================"
echo " dev-gpu initialization"
echo "========================================"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
accel="$(cd "$here/../dev-accel" && pwd)"

bash "$accel/gpu-stack.sh"
bash "$accel/gpu-check.sh" dev-gpu

echo
echo "========================================"
echo " dev-gpu environment ready."
echo "----------------------------------------"
echo " - ROCM_PATH=${ROCM_PATH:-/usr}"
echo " - HIP_PATH=${HIP_PATH:-/usr}"
echo " - HIP_PLATFORM=${HIP_PLATFORM:-amd}"
echo " - CUDA_HOME=${CUDA_HOME:-/usr/local/cuda}"
echo " - hipcc: $(command -v hipcc || true)"
echo " - nvcc: $(command -v nvcc || true)"
echo "========================================"
