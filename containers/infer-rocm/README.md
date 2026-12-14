# infer-rocm

Wrapper for a discrete AMD GPU. Fedora Server builds it. The
runtime is `docker.io/ollama/ollama:0.40.18-rocm`. This repo only
adds the device mounts and the SELinux label.

## Build

```bash
toolbox build -f containers/infer-rocm/Containerfile -t infer-rocm
```

## Run

```bash
toolbox run -c infer-rocm infer-rocm
# or with a different image:
OLLAMA_ROCM_IMAGE=docker.io/ollama/ollama:0.40.18-rocm infer-rocm
```

The helper mounts `/dev/dri/renderD128` and `/dev/dri/card0` and
sets `--security-opt label=type:container_runtime_t`. Fedora Server
and CoreOS both enforce SELinux, and the container cannot open the
GPU without that label. A named volume `ollama` keeps the models,
and the API is on port 11434.

## Hardware notes

- A 7900 XTX with 24 GB ran a 14B model comfortably.
- `card0` is assumed to be the GPU. On a Radeon 780M it was the firmware framebuffer, so that machine uses [`infer-vulkan`](../infer-vulkan/README.md).
- ath11k Wi-Fi quirk on kernels <= 6.15: unload/reload ath11k-pci
  after suspend if the link drops
