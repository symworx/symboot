# symboot

`symboot` is an installer, focused on Fedora-based systems. The project
provides reproducible and deterministic workflows for atomic hosts. The
same containers can be used on a mutable system, though the fit depends
on that host. The Containerfiles stay as small as they can while still
carrying the development tools a given workflow is likely to need.

Primary targets are `Fedora Sway Atomic`, the other atomic desktops
(Silverblue, Kinoite, Sericea, Onyx), `Fedora CoreOS`, and `Fedora Server`.
`Omarchy` can build the images. The Sway, Hyprland, and GNOME session
files are refused there: Omarchy already owns its Hyprland config and
Foot theme so we leave those alone.

Additional sessions can be installed: Sway, Hyprland, and a GNOME
terminal palette set. These copy configuration into the home directory.
They do not install the desktop packages, layer packages, or reboot.
`emacs-pgtk` is an optional ostree package on Sway Atomic. An Emacs
configuration is not copied. The first setup question is a primary
project directory, default `~/worx`.

## Install

Clone this repo first. One command picks the host:

```bash
./scripts/setup.sh
```

`--dry-run` prints the steps and does not create, build, or install.

| `VARIANT_ID` | Setup |
|:-------------|:------|
| `sway-atomic`, and the other atomic desktops | `scripts/setup-atomic.sh` |
| `coreos` | Home-directory CLIs, then `infer-vulkan`. Packages stay in the OS image. |
| `server` | The `dnf` list in `hosts/server.toml`, those CLIs including Ollama, then `infer-rocm` and `infer-cuda`. |

Neither path builds an ISO.

The order is fixed.

1. Primary project directory. The prompt is `Primary project directory [~/worx]:`. An empty answer uses `~/worx`. A name without a leading slash is created under the home directory. The absolute path is written to `~/.config/symboot/project-dir`.
2. Systools. `./scripts/build-systools.sh` builds `localhost/base`, the `systools` image, and the toolbox, then writes `~/.local/bin` wrappers. `sjmp` is copied out of the image. The `gh` wrapper points host git at `~/.local/bin/gh`.
3. Host tools, one `[y/N]` each.
4. On Sway Atomic, the session in this repo.
5. The other images, one `[y/N]` each. `scripts/build-boxes.sh` is that step on its own. A yes for `cloud`, `dev-gpu`, or `dev-rust` also creates that toolbox. `base` and `dev-accel` stay images. Leave them out of `toolbox create`.

On CoreOS and Fedora Server, one feature can be installed without the rest of setup:

```bash
scripts/setup.sh --only infer-vulkan --yes
symboot feature list
symboot feature install infer-vulkan
symboot feature start infer-vulkan
```

`feature start` runs that image's `run.sh`. `infer-vulkan` listens on the Tailscale address. A name from another host is refused.

`symboot install` builds the same toolbox once cargo is available.

```bash
symboot install --desktop sway
symboot install --desktop sway --ostree
symboot install --packages
```

`--desktop sway` copies the session after the toolbox. A plain install
does not call `rpm-ostree` and does not reboot. `--ostree` layers the
packages in `hosts/sway.toml`, including `emacs-pgtk`, and stops for a
reboot. It does not copy an Emacs config. `--packages` is Fedora Server.
CoreOS rejects it. Pass `--root` when the session files live in a private
tree. Do not combine `--root` and `--desktop`.

```bash
symboot desktop sway
symboot desktop hyprland
symboot desktop gnome
symboot update
symboot update --dry-run
```

`symboot desktop` copies a session and does not build the toolbox.
`gnome` is the Ptyxis palettes and Foot themes, not a GNOME Shell
session. See [desktops/README.md](desktops/README.md). `symboot update`
copies that session again after a git pull. On Sway Atomic the session
is Sway, and an already-installed Hyprland config is refreshed too.

## Containers

The image list, build order, and the scripts to run after
`toolbox create` are in [containers/README.md](containers/README.md).
GPU package lists are in
[containers/dev-accel/README.md](containers/dev-accel/README.md) and
[containers/dev-gpu/README.md](containers/dev-gpu/README.md).

Join `render` and `video`, then start a new login, before a GPU toolbox
can see the devices. Kernel modules stay on the host.

```bash
sudo usermod -aG render,video "$USER"
```

Installed under `/usr/share/symboot`, build contexts are
`/usr/share/symboot/containers/<name>`.

## Versions

`containers/base` is `registry.fedoraproject.org/fedora-toolbox:45`.
That tag follows Fedora 45. It is not a digest. rustup `stable` and
`nightly` are the channels current at build time. The CUDA packages are
the `13-5` names from NVIDIA's Fedora 44 repository. That repository is
not a snapshot. `dev-rails` installs the Fedora 45 Ruby on Rails comps
group, so Ruby, Rails, and Node.js 26 follow that same tag. `dev-ts`
installs Fedora `nodejs` and the `typescript` package, so Node.js,
`tsc`, and `tsserver` follow it too.

Pinned in the build context:

| Piece | Pin |
|:------|:----|
| Quarto | `1.11.9` |
| PlatformIO | `6.2.0` |
| dbt-core | `1.12.7` |
| dbt-postgres | `1.11.0` |
| dbt-bigquery | `1.12.4` |
| dbt-snowflake | `1.12.5` |
| hipother | `97d245f134d09e91f9948bbbd9d162ce3542ce34` |
| sjmp | `0.3.0` |
| symkit | `0.4.0` |
| symcourse | `0.2.1` |
| symproject | `0.1.1` |
| Ollama Vulkan | `0.40.18` |
| Ollama ROCm | `0.40.18` |
| Ollama CUDA | `0.40.18` |

dbt runs on Python 3.13. The toolbox system Python is 3.15. `dev-c`,
`dev-node`, `dev-python`, `dev-rust`, and `dev-ts` use Python 3.14 where
a package needs that interpreter.

## Home directory

A toolbox mounts your home directory. Keys and tokens there are visible
in the toolbox. Keep them out of Containerfiles and image layers.

## Development

Day-to-day checks and the release workflow are in
[DEVELOPMENT.md](DEVELOPMENT.md).

## License

Project source is under the Apache License, Version 2.0.
See [LICENSE](LICENSE).

Drawings in `desktops/waybar/icons/` and `desktops/waybar/icon-sets/`
keep the licenses in the `ATTRIBUTION.md` beside them.

An image build downloads Fedora packages, NVIDIA CUDA, ROCm, Quarto,
Rust, TeX Live, and the symworx CLIs named above. Those projects keep
their own licenses. This repository does not redistribute their binaries.
