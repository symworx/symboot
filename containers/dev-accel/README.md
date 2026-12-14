# dev-accel

Shared image for the HIP compiler and the CUDA compiler. It is not a toolbox. `dev-gpu` and `dev-rust` are built `FROM localhost/dev-accel`.

Build this image before `dev-gpu` and `dev-rust`.

| Piece | Where |
| --- | --- |
| `amdgpu` kernel module | Silverblue host |
| NVIDIA kernel module | Silverblue host |
| `hipcc`, HIP headers, `hipify` | image, `hipcc`, `rocm-hip-devel`, `hipify` |
| `rocminfo`, `rocm-smi` | image |
| `nvcc` and CUDA headers | image, `cuda-compiler-13-5`, `cuda-cudart-devel-13-5`, `cuda-driver-devel-13-5` |
| CUDA driver library (`libcuda.so.1`) | image, `nvidia-driver-cuda-libs` |
| ROCm prefix | `/usr` (`ROCM_PATH`, `HIP_PATH`) |
| `/opt/rocm/{bin,lib,lib64,include}` | symlinks onto `/usr` |
| CUDA prefix | `/usr/local/cuda` (`CUDA_HOME`) |

The image is `FROM localhost/base:latest` (`fedora-toolbox:45`), so HIP is that release's ROCm packages. The image does not install the `rocm` or `rocm-devel` meta packages. Those pull rocBLAS, MIOpen, RCCL, and the other math libraries. `dnf` is run with `install_weak_deps=False`.

CUDA comes from NVIDIA's Fedora 44 repository. The Fedora 45 repository publishes DCGM only, and 13.5 is the newest toolkit in the Fedora 44 tree. That repository installs on Fedora 45. The image does not install the `cuda` meta package, because that depends on `nvidia-open`, or `cuda-toolkit`, because that pulls Nsight. `nvidia-smi` stays with the host driver. A project that needs cuBLAS or the rest of the CUDA libraries can `dnf install cuda-libraries-devel-13-5` inside the toolbox.

`HIP_PLATFORM` defaults to `amd`. The NVIDIA HIP headers and the `hipcc` wrapper live only in `dev-rust` (`containers/dev-rust/setup-hip-nvidia.sh`).

```bash
podman build -t dev-accel containers/dev-accel
podman build -t dev-gpu containers/dev-gpu
podman build -t dev-rust containers/dev-rust
```
