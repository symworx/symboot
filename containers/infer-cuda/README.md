# infer-cuda

Wrapper for an NVIDIA GPU. Fedora Server builds it. CUDA is already
in Ollama's default image, and there is no `:cuda` tag, so the pin
is `docker.io/ollama/ollama:0.40.18` (same release as `infer-vulkan`).
This repo only adds the device nodes and the SELinux label.

## Build

```bash
toolbox build -f containers/infer-cuda/Containerfile -t infer-cuda
```

## Run

```bash
toolbox run -c infer-cuda infer-cuda
# or with a different image:
OLLAMA_CUDA_IMAGE=docker.io/ollama/ollama:0.40.18 infer-cuda
```

The helper mounts `/dev/nvidia0`, `/dev/nvidiactl`, and
`/dev/nvidia-uvm`, and sets `--security-opt label=type:container_runtime_t`.
Fedora Server and CoreOS both enforce SELinux, and the container
cannot open the GPU without that label. A named volume `ollama`
keeps the models, and the API is on port 11434.

## Hardware notes

- The driver stays on the host. This image is the `podman run` line.
- The nodes above are the usual x86_64 set. A Jetson, or another layout, needs a different list.
