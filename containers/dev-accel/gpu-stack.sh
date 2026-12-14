#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Idempotent ROCm/HIP and CUDA userspace for the dev-accel image.
# dev-gpu and dev-rust call this from init.sh. The image build
# runs it once. A missing GPU is not an error here.
set -euo pipefail

export ROCM_PATH="${ROCM_PATH:-/usr}"
export HIP_PATH="${HIP_PATH:-/usr}"
export HIP_PLATFORM="${HIP_PLATFORM:-amd}"
export CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"
export CUDA_PATH="${CUDA_PATH:-$CUDA_HOME}"

# NVIDIA's Fedora 45 repository publishes DCGM only. The toolkit
# still lives in the Fedora 44 repository, and that repository
# installs on Fedora 45. The host kernel provides the NVIDIA module.
cuda_repo=/etc/yum.repos.d/cuda-fedora44.repo
cuda_key=https://developer.download.nvidia.com/compute/cuda/repos/fedora44/x86_64/73CD9B30.pub

if [[ ! -f "$cuda_repo" ]]; then
    echo "Adding the NVIDIA CUDA repository for Fedora 44..."
    sudo tee "$cuda_repo" >/dev/null <<'EOF'
[cuda-fedora44-x86_64]
name=cuda-fedora44-x86_64
baseurl=https://developer.download.nvidia.com/compute/cuda/repos/fedora44/x86_64
enabled=1
gpgcheck=1
gpgkey=https://developer.download.nvidia.com/compute/cuda/repos/fedora44/x86_64/73CD9B30.pub
EOF
    sudo rpm --import "$cuda_key"
fi

# hipcc, the HIP headers, rocminfo, and rocm-smi. Not the rocm
# meta package: that pulls rocBLAS, MIOpen, RCCL, and the rest
# of the math libraries. hipify is the source translator.
# cuda-compiler is nvcc. cuda-cudart-devel and cuda-driver-devel
# are the headers. nvidia-driver-cuda-libs is libcuda.so.1.
# The cuda meta package depends on a kernel module, and
# cuda-toolkit pulls Nsight, so neither is installed.
# install_weak_deps stays off so a future Recommends cannot
# pull that math stack back in.
if ! command -v hipcc >/dev/null 2>&1 \
    || ! command -v rocminfo >/dev/null 2>&1 \
    || ! command -v rocm-smi >/dev/null 2>&1 \
    || ! command -v hipify-clang >/dev/null 2>&1 \
    || [[ ! -f /usr/include/hip/hip_runtime.h ]] \
    || [[ ! -x "${CUDA_HOME}/bin/nvcc" && ! -x /usr/local/cuda/bin/nvcc ]] \
    || [[ ! -e /usr/lib64/libcuda.so.1 ]]; then
    echo "Installing Fedora HIP and the NVIDIA CUDA compiler..."
    sudo dnf install -y --setopt=install_weak_deps=False \
        --exclude='kmod-nvidia*' \
        --exclude='akmod-nvidia*' \
        --exclude='dkms-nvidia*' \
        --exclude='nvidia-open' \
        bash-completion \
        gcc \
        gcc-c++ \
        make \
        clang \
        pkg-config \
        hipcc \
        rocm-hip-devel \
        hipify \
        rocminfo \
        rocm-smi \
        cuda-compiler-13-5 \
        cuda-cudart-devel-13-5 \
        cuda-driver-devel-13-5 \
        nvidia-driver-cuda-libs
    sudo dnf clean all
else
    echo "HIP and CUDA packages already present."
fi

# Fedora ROCm packages live in /usr. Projects that probe /opt/rocm
# find bin, lib, and headers through these links.
if [[ ! -L /opt/rocm/bin || ! -L /opt/rocm/lib ]]; then
    echo "Linking /opt/rocm to the Fedora /usr layout..."
    sudo mkdir -p /opt/rocm
    sudo ln -sfn /usr/bin /opt/rocm/bin
    sudo ln -sfn /usr/lib64 /opt/rocm/lib
    sudo ln -sfn /usr/lib64 /opt/rocm/lib64
    sudo ln -sfn /usr/include /opt/rocm/include
fi

if [[ ! -e /usr/local/cuda ]]; then
    cuda_prefix="$(find /usr/local -maxdepth 1 -type d -name 'cuda-*' | sort -V | tail -n 1 || true)"
    if [[ -z "$cuda_prefix" ]]; then
        echo "CUDA prefix not found under /usr/local." >&2
        exit 1
    fi
    echo "Linking /usr/local/cuda to ${cuda_prefix}..."
    sudo ln -sfn "$cuda_prefix" /usr/local/cuda
fi
if [[ -d /usr/local/cuda/lib64 ]]; then
    if [[ ! -f /etc/ld.so.conf.d/cuda.conf ]]; then
        echo /usr/local/cuda/lib64 | sudo tee /etc/ld.so.conf.d/cuda.conf >/dev/null
    fi
    sudo ldconfig
fi
