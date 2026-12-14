#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Idempotent rustup check.
# - HIP and CUDA packages come from the dev-accel image.
# - Re-run after create or refresh.
set -euo pipefail

echo "========================================"
echo " Rust Dev Environment Initialization"
echo "========================================"

# cargo install lands in the home mount. The toolchain stays in the image.
export CARGO_HOME="${HOME}/.cargo"
export PATH="$HOME/.cargo/bin:/usr/local/cargo/bin:$PATH"
export ROCM_PATH="${ROCM_PATH:-/usr}"
export HIP_PATH="${HIP_PATH:-/usr}"
export HIP_PLATFORM="${HIP_PLATFORM:-amd}"
export CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"
export CUDA_PATH="${CUDA_PATH:-$CUDA_HOME}"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
accel="$(cd "$here/../dev-accel" && pwd)"

echo "Rust toolchains (via rustup, pre-installed at image build):"
rustc --version
cargo --version
rustup --version || true
rustup show

bash "$accel/gpu-stack.sh"
bash "$here/setup-hip-nvidia.sh"
bash "$accel/gpu-check.sh" dev-rust

# User-level cargo tools. 
install_cargo_tool() {
    local bin="$1"
    local pkg="$2"
    if command -v "$bin" >/dev/null 2>&1; then
        echo "$bin already on PATH."
        return 0
    fi
    echo "Installing $pkg ..."
    cargo install "$pkg" || true
}

echo "Installing common Rust CLI tools (user-level)..."
install_cargo_tool cargo-binstall cargo-binstall
install_cargo_tool cargo-watch cargo-watch
install_cargo_tool just just
install_cargo_tool cargo-add cargo-edit
install_cargo_tool cargo-outdated cargo-outdated
install_cargo_tool cargo-audit cargo-audit

export PYO3_PYTHON=/usr/bin/python3.14
export PYTHON_SYS_EXECUTABLE=/usr/bin/python3.14

echo ""
echo "========================================"
echo " Rust dev environment ready."
echo "----------------------------------------"
echo " - Rust via rustup (pre-installed in image at build time): $(rustc --version)"
echo "   Toolchains: stable (default), nightly"
echo "   stable components: rustfmt, clippy, rust-analyzer, rust-src"
echo "   nightly components: rustfmt, clippy"
echo "   format check: cargo +nightly fmt --all -- --check"
echo "   (switch with 'rustup default nightly'; 'rustup update' to refresh channels)"
echo " - Cargo tools (to ~/.cargo/bin, skipped when already on PATH):"
echo "   cargo-binstall, cargo-watch, just, cargo-edit, cargo-outdated, cargo-audit"
echo " - User-level binaries: ~/.cargo/bin (in PATH)"
echo " - Core rust shims: /usr/local/cargo/bin (from image)"
echo " - ROCM_PATH=$ROCM_PATH"
echo " - HIP_PATH=$HIP_PATH"
echo " - HIP_PLATFORM=$HIP_PLATFORM"
echo " - CUDA_HOME=$CUDA_HOME"
echo " - hipcc: $(command -v hipcc || true)"
echo " - nvcc: $(command -v nvcc || true)"
echo "========================================"
