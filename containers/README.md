# Containers

Fedora toolbox build contexts. The directory name is the image tag.
`dev-gpu` and `dev-rust` are `FROM localhost/dev-accel:latest`, so build
`dev-accel` first. Install steps are in the
[repository README](../README.md).

| Directory | Base | What it adds |
|:----------|:-----|:-------------|
| `base` | `fedora-toolbox:45` | Shared toolbox base. `/usr/local/bin/xdg-open` opens URLs through the host desktop portal. Not a toolbox. Build this before the other images. |
| [`dev-accel`](dev-accel/README.md) | `localhost/base` | HIP and CUDA userspace. Base image, not a toolbox. |
| [`dev-gpu`](dev-gpu/README.md) | `localhost/dev-accel` | `cmake`, `ninja-build`, `git`, `python3-pip`. |
| `dev-rust` | `localhost/dev-accel` | rustup `stable` and `nightly`, plus the NVIDIA `hipcc` wrapper. `/usr/local/rustup` and `/usr/local/cargo` are mode `777` so the host user can update that toolchain. |
| `dev-c` | `localhost/base` | C/C++ toolchain and PlatformIO `6.2.0`. |
| `dev-python` | `localhost/base` | Header and library packages for a scientific Python 3.14 build. CLIs are installed later by `init.sh`. |
| `dev-node` | `localhost/base` | Fedora `nodejs` and `npm`. `node-gyp` uses Python 3.14. |
| `dev-rails` | `localhost/base` | Fedora Ruby on Rails group, Node.js 26, SQLite, and the Postgres client. `postgresql-server` is not installed. |
| `dev-dbt` | `localhost/base` | dbt-core `1.12.7` on Python 3.13, with Postgres `1.11.0`, BigQuery `1.12.4`, and Snowflake `1.12.5`. |
| `dev-quarto` | `localhost/base` | Quarto `1.11.9` from the upstream tarball. |
| `dev-tex` | `localhost/base` | `texlive-scheme-medium` and `texlive-subfiles`. |
| `dev-ts` | `localhost/base` | Fedora `nodejs`, `npm`, and `typescript` (`tsc`, `tsserver`). `node-gyp` uses Python 3.14. |
| `cloud` | `localhost/base` | `awscli2`, `azure-cli`, `rclone`, `rsync`, `fuse`, and `inotify-tools`. `scripts/build-boxes.sh` creates the toolbox. Credentials stay in the mounted home directory. |
| `systools` | `localhost/base` | `butane`, `coreos-installer`, `htop`, `lynx`, `nmap`, `pwgen`, `gh`, `neovim`, plus `sjmp` `0.3.0`, `symkit` `0.4.0`, `symcourse` `0.2.1`, and `symproject` `0.1.1`. Installed in `/usr/bin`, with passwordless `sudo` for wheel. `neovim` is not one of those sudo wrappers. `nvim` inside the toolbox reads `~/.config/nvim` from the mounted home. `wl-clipboard`, `xclip`, and `xsel` are on `PATH` so `gh auth login --clipboard` can copy the device code. |
| [`infer-vulkan`](infer-vulkan/README.md) | `ollama/ollama` `0.40.18` | Ollama with Vulkan, for an iGPU the ROCm build skips. Tried on a Radeon 780M (gfx1103). Built from the upstream tag, so it does not need `localhost/base`. |
| [`infer-rocm`](infer-rocm/README.md) | `localhost/base` | Pinned Ollama ROCm tag with render-node mounts and SELinux label for discrete AMD GPUs. |
| [`infer-cuda`](infer-cuda/README.md) | `localhost/base` | Pinned Ollama CUDA tag with NVIDIA device nodes and SELinux label. x86_64 only. |

`dev-accel`, `dev-gpu`, and `dev-rust` are x86_64 because the CUDA
repository URL is Fedora 44 x86_64. Host kernel modules stay on the
host. `kernel-devel` is not installed in these images.

`infer-vulkan` pins Ollama Vulkan `0.40.18` and is the image that
serves on CoreOS. `infer-rocm` pins Ollama ROCm `0.40.18`
(`docker.io/ollama/ollama:0.40.18-rocm`). `infer-cuda` pins Ollama CUDA `0.40.18`
(`docker.io/ollama/ollama:0.40.18`). That last one is the normal Ollama
image. NVIDIA lives there, and there is no `:cuda` tag. The ROCm and
CUDA images are wrappers around device nodes and a SELinux label.
Change the version numbers on purpose.

Scripts to run after `toolbox create`, from a checkout of this repo:

| Toolbox | Script |
|:--------|:-------|
| `dev-gpu` | `containers/dev-gpu/init.sh` |
| `dev-rust` | `containers/dev-rust/init.sh` |
| `dev-python` | `containers/dev-python/init.sh` |
| `dev-quarto` | `containers/dev-quarto/init.sh` |
| `dev-tex` | `containers/dev-tex/init.sh` |
