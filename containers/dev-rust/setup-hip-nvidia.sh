#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Fedora rocm-hip-devel ships AMD HIP headers only, and its hipcc
# passes -isystem /usr/include to nvcc. That hides math.h from g++.
# CUDA 13 also moved APIs that the pinned hipother headers still call.
# Fedora 45's ROCm 7.2 header already declares PciDomainId and
# HostNumaId. 
#
# This installs a pinned hipother tree that compiles against the
# CUDA 13 toolkit, adds those three device-attribute names, and
# installs a hipcc wrapper. AMD builds keep HIP_PATH=/usr
# and /usr/bin/hipcc. NVIDIA builds use /opt/hip-nv so the system
# include path stays intact, and .hip sources are handed to nvcc
# under a .cu name (nvcc does not recognize .hip, and -x cu makes
# this hipcc drop -fPIC).
set -euo pipefail

rev=97d245f134d09e91f9948bbbd9d162ce3542ce34
url="https://github.com/ROCm/hipother/archive/${rev}.tar.gz"
dest=/usr/include/hip/nvidia_detail
stamp="${dest}/.hipother-rev"

if [[ "$(id -u)" -eq 0 ]]; then
    sudo=()
else
    sudo=(sudo)
fi

if [[ "$(cat "$stamp" 2>/dev/null || true)" != "$rev" ]]; then
    echo "Installing HIP NVIDIA headers (${rev})..."
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "$url" | tar -xz -C "$tmp" --strip-components=1
    "${sudo[@]}" mkdir -p "$dest"
    "${sudo[@]}" find "$dest" -mindepth 1 -delete
    "${sudo[@]}" cp -a "${tmp}/hipnv/include/hip/nvidia_detail/." "$dest/"
    echo "$rev" | "${sudo[@]}" tee "$stamp" >/dev/null
    rm -rf "$tmp"
    trap - EXIT
else
    echo "HIP NVIDIA headers already present (${rev})."
fi

header=/usr/include/hip/hip_runtime_api.h
if ! grep -q 'hipDeviceAttributeDmaBufSupported' "$header"; then
    echo "Adding CUDA 13 device-attribute names to hip_runtime_api.h..."
    patched="$(mktemp)"
    python3 - "$header" "$patched" <<'PY'
import pathlib, sys
src, dst = sys.argv[1:]
text = pathlib.Path(src).read_text()
needle = (
    "  hipDeviceAttributeVendorSpecificBegin = 20000,\n"
    "  // Extended attributes for vendors\n"
    "} hipDeviceAttribute_t;"
)
extra = """  hipDeviceAttributeVendorSpecificBegin = 20000,
  // Names referenced by the pinned hipother NVIDIA headers.
  hipDeviceAttributeDmaBufSupported,
  hipDeviceAttributeGPUDirectRDMAWithHipVMMSupported,
  hipDeviceAttributeHandleTypeFabricSupported,
  // Extended attributes for vendors
} hipDeviceAttribute_t;"""
if needle not in text:
    sys.exit("hip_runtime_api.h enum anchor not found")
pathlib.Path(dst).write_text(text.replace(needle, extra, 1))
PY
    "${sudo[@]}" cp "$patched" "$header"
    rm -f "$patched"
fi

echo "Linking /opt/hip-nv at the HIP headers..."
"${sudo[@]}" mkdir -p /opt/hip-nv/include /opt/hip-nv/share/hip
"${sudo[@]}" ln -sfn /usr/include/hip /opt/hip-nv/include/hip
"${sudo[@]}" ln -sfn /usr/share/hip/version /opt/hip-nv/share/hip/version

"${sudo[@]}" tee /usr/local/bin/hipcc >/dev/null <<'EOF'
#!/bin/bash
# NVIDIA builds must not use HIP_PATH=/usr. See setup-hip-nvidia.sh.
platform="${HIP_PLATFORM:-amd}"
platform="${platform,,}"
if [[ "$platform" != "nvidia" ]]; then
    exec /usr/bin/hipcc "$@"
fi

case "${HIP_PATH:-/usr}" in
    /usr|/opt/rocm)
        export HIP_PATH=/opt/hip-nv
        ;;
esac

links=()
cleanup() {
    local link
    for link in "${links[@]}"; do
        rm -f "$link"
    done
}
trap cleanup EXIT

args=()
for arg in "$@"; do
    if [[ "$arg" == *.hip && -f "$arg" ]]; then
        link="${arg}.cu"
        if [[ -e "$link" && ! -L "$link" ]]; then
            echo "hipcc: ${link} exists and is not a symlink, so ${arg} was left unchanged." >&2
            args+=("$arg")
            continue
        fi
        ln -sfn "$(basename "$arg")" "$link"
        links+=("$link")
        args+=("$link")
    else
        args+=("$arg")
    fi
done

/usr/bin/hipcc "${args[@]}"
EOF
"${sudo[@]}" chmod 755 /usr/local/bin/hipcc
