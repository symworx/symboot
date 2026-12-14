# dev-gpu toolbox

Silverblue/toolbox image for C/C++ GPU work. It is `localhost/dev-accel` plus `cmake`, `ninja-build`, `git`, and `python3-pip`.

HIP, `nvcc`, and the `/opt/rocm` links live in `dev-accel`. See `containers/dev-accel/README.md` for the package list. This image does not install the NVIDIA HIP wrapper. `HIP_PLATFORM` stays `amd`. `nvcc` is the CUDA compiler. `dev-rust` is the toolbox that adds the NVIDIA `hipcc` wrapper.

| Piece | Where |
| --- | --- |
| `amdgpu` kernel module | Silverblue host |
| NVIDIA kernel module | Silverblue host |
| `hipcc`, HIP headers, `hipify`, `rocminfo`, `rocm-smi` | `dev-accel` |
| `nvcc`, CUDA headers, `libcuda.so.1` | `dev-accel` |
| `cmake`, `ninja`, `git` | this image |
| ROCm prefix | `/usr` (`ROCM_PATH`, `HIP_PATH`) |
| `/opt/rocm/{bin,lib,lib64,include}` | symlinks onto `/usr/bin`, `/usr/lib64`, `/usr/include` |
| CUDA prefix | `/usr/local/cuda` (`CUDA_HOME`) |

On the host, the user needs the groups that own the GPU devices. Log in again after changing groups:

```bash
sudo usermod -aG render,video "$USER"
```

```bash
podman build -t dev-accel containers/dev-accel
podman build -t dev-gpu containers/dev-gpu
toolbox create -c dev-gpu --image localhost/dev-gpu:latest
toolbox run -c dev-gpu bash containers/dev-gpu/init.sh
hipcc --version
nvcc --version
rocminfo
rocm-smi
```

`init.sh` is safe to re-run. It runs `containers/dev-accel/gpu-stack.sh` when `hipcc`, the HIP headers, `nvcc`, or `libcuda.so.1` are missing, then checks the AMD and NVIDIA device nodes.

`hipcc --version` and `nvcc --version` work without a GPU. `rocminfo` needs `/dev/kfd` and `/dev/dri` visible inside the toolbox and readable by the user. An NVIDIA device check needs `/dev/nvidiactl`.
