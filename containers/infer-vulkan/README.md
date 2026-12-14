# infer-vulkan

Ollama with Vulkan, for an iGPU the ROCm image does not support.
CoreOS builds it straight from the upstream tag, with
`OLLAMA_VULKAN=1`. It does not need `localhost/base`.

We tried a Radeon 780M (gfx1103). Other gfx1103 parts, and the
newer gfx1150 iGPUs, are still open.

`0.40.17` is the release that started seeing iGPU memory over
Vulkan. The pin is `0.40.18`. Leave `HSA_OVERRIDE_GFX_VERSION`
unset. We did not set it on the 780M, and we have not tried it
on anything else.

## Build

From a symboot checkout on the CoreOS host:

```bash
scripts/setup.sh --only infer-vulkan --yes
symboot feature install infer-vulkan
```

Either command runs:

```bash
podman build -t infer-vulkan containers/infer-vulkan
```

## Run

```bash
symboot feature start infer-vulkan
containers/infer-vulkan/run.sh
```

The helper binds `11434` to the Tailscale address and passes
`/dev/kfd`, the render node, and the amdgpu card when that node
is readable. Both DRM nodes come from `/dev/dri/by-path`. A
firmware framebuffer can show up first, and the helper skips it.
On the 780M, that framebuffer was `card0` and the GPU was the
next card. We have not tried a machine where the GPU is `card0`.
CoreOS runs SELinux enforcing, so the run sets
`--security-opt label=type:container_runtime_t`.

```bash
podman exec -it infer-vulkan ollama pull qwen2.5:7b
podman logs -f infer-vulkan
```

The user that runs Podman needs `render` and `video`. The groups
apply at the next login. On the boot we tried, the render node and
`/dev/kfd` were mode `666`, so they opened anyway. The GPU card
node was mode `660`. Another install may not look like that.

## What we tried

One CoreOS 45 boot, Radeon 780M (gfx1103): 4 GiB of UMA, about
5.7 GiB of GTT, about 11 GiB of RAM, no swap. A 7B model at 4-bit
is what fits that carveout. We did not try a larger one. With no
swap, a model that does not fit has nowhere to go.

Still open: another gfx1103 chip, a gfx1150 iGPU, a host where
the GPU is `card0`, more UMA or some swap, and the ROCm image on
this kind of iGPU.
