# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a
Changelog](https://keepachangelog.com/en/1.0.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added 

### Changed 

## [0.3.0] - 2026-12-24

### Added

- On battery, a notice fires once on the way down at 20%, 10%, 5%, and
  2%. Charging past a level lets that notice fire again.
- `containers/cloud` installs `awscli2`, `azure-cli`, `rclone`,
  `rsync`, `fuse`, and `inotify-tools` on
  `localhost/base`. `scripts/build-boxes.sh` creates the `cloud`
  toolbox. Credentials stay in the mounted home directory.
- Super+Ctrl+C toggles stay awake. The coffee cup does the same.
- Look → Space scales each monitor from 1 to 2.5 in quarter
  steps. More space is the smallest scale, Less space is the largest,
  and Normal space is the scale that monitor already used.
- The usage strip shows this machine's cores, RAM, and
  GPU. Super+Ctrl+U opens that strip. The next press adds each online
  host in `~/.config/desktop/usage.hosts`, with the host name above
  its cores. The next press closes both. Every strip is the same
  width: cores on the left, RAM in the middle, GPU on the right.
- `tools/install-hermes-agent.sh` runs the Hermes Agent gateway from
  the official image in a rootless podman container. It is not part of
  `symboot install`.
- `tools/install-librechat.sh` runs LibreChat and MongoDB as a system
  Quadlet pod. Port 3080 is published on the Tailscale address only.
  It is not part of `symboot install`.
- `tools/install-openssl.sh` installs the host `openssl` CLI. Fedora
  Server uses `dnf`. Fedora atomic layers the RPM with `rpm-ostree`.
  `tools/install-librechat.sh` stops when `openssl` is missing and
  tells you to run that installer and reboot.
- `scripts/bump-version.sh` updates `version` in `CITATION.cff` with
  the crate version. `date-released` stays a hand edit.

### Changed

- systools pins `sjmp` `0.4.0`, `symkit` `0.6.1`, `symcourse` `0.3.1`,
  and `symproject` `0.2.0`.
- Core squares in the usage strip use the same 2pt gap horizontally
  and vertically.
- The usage strip shows this machine's short name above its cores, in
  the same place as a remote host.

## [0.2.3] - 2026-12-17

### Changed

- The Bluetooth mark in the bar is drawn on the 16px grid, so its
  edges stay hard.

### Added

- The dot menu has a Do list. Super+Ctrl+G opens it. Items live in
  `~/.config/desktop/todos`. Issues reads GitHub through `gh`, from
  `~/.config/desktop/issues.watch` or from the open issues assigned to
  you.
- The Sway agent list adds a symserve section for windows running
  `symserve`, when that command is on PATH.
- `systools` installs `neovim`. `nvim` inside the toolbox reads
  `~/.config/nvim` from the mounted home. It is not a host wrapper.

## [0.2.2] - 2026-12-09

### Added

- Adding `dev-rails` and `dev-ts` for ruby and typescript development

### Changed

- Sway and Hyprland app launches updated.
- Updates to keybindings/chorts across genreal workflow; alingning for
  consistency across setups.
- The bar follows the desktop theme: Ristretto, Mandelbrot, or
  Midnight.
- Sway lock's Match theme paints glyph rain from the desktop
  palette. - `hypr-hue` leaves the wallpaper alone when `hyprpaper` is
  not installed.
- Waybar drawings under `desktops/waybar/icons/` and
  `desktops/waybar/icon-sets/` keep the licenses in the
  `ATTRIBUTION.md` beside them. Project source stays Apache-2.0.

## [0.2.1] - 2026-12-04

### Added

- `symboot feature list`, `feature install`, and `feature start`
  install one post-boot tool or infer image from this host's
  manifest. CoreOS has `ai-cli` and `infer-vulkan`. Fedora Server has
  `ai-cli`, `ollama`, `infer-rocm`, and `infer-cuda`.
- `scripts/setup.sh --only FEATURE --yes` installs that same feature
  from a fresh clone, without a prompt. `--only` applies to CoreOS and
  Fedora Server.

## [0.2.0] - 2026-12-03

### Added

- `systools` installs `wl-clipboard`, `xclip`, and `xsel` so `gh auth
  login --clipboard` can copy the device code from the toolbox.
- `scripts/project-dir.sh` asks for a primary project directory. The
  default is `~/worx`. Setup asks this first on every host and writes
  the absolute path to `~/.config/symboot/project-dir`.
- `tools/install-ai-cli.sh` installs Kiro CLI (`kiro-cli`) from
  `https://cli.kiro.dev/install`. The selector is `kiro`.
- `symboot update` copies this host's desktop session after a git
  pull. It does not build the toolbox, layer packages, or reboot. On
  Sway Atomic that session is Sway, and an already-installed Hyprland
  config is refreshed too.
- `infer-vulkan` for the CoreOS host. Pins Ollama `0.40.18`. Vulkan
  for an RDNA3 iGPU the ROCm build does not target (tested: Radeon
  780M, gfx1103).

### Changed

- Hyprland window rules and `hypr-keys` use `org.symworx`.
- `hosts/sway.toml` still layers `emacs-pgtk` with `--ostree`. It does
  not copy an Emacs config.
- `symboot desktop sway`, `hyprland`, and `gnome` refuse to copy onto
  Omarchy. The Foot installer does the same.
- Rust formatting follows the org nightly rustfmt config
  (`rustfmt.toml`). Clippy stays `cargo clippy --workspace
  --all-targets -- -D warnings`.
- CoreOS post-boot builds `infer-vulkan`. `infer-rocm` and
  `infer-cuda` stay on the Fedora Server host.
- `infer-rocm` pins
  `docker.io/ollama/ollama:0.40.18-rocm`. `infer-cuda` pins
  `docker.io/ollama/ollama:0.40.18`, the default image, because Ollama
  does not publish a `:cuda` tag. The helper notes describe Fedora
  Server and any host with SELinux enforcing.

## [0.1.0] - 2026-11-24

### Added

- `scripts/setup.sh` selects the host. Atomic desktops build systools,
  ask for the host CLIs, copy the Sway session on Sway Atomic, then
  ask for the other images.
- Fedora CoreOS post-boot keeps packages in the OS image, asks for the
  AI CLIs, and asks to build the infer images. It does not layer
  packages or build an ISO.
- Fedora Server installs the `dnf` list in `hosts/server.toml`,
  enables `firewalld` and `cockpit.socket`, and asks for Ollama.
- `symboot install` builds the systools toolbox on Sway
  Atomic. `--desktop sway` copies the session in this repo. `--ostree`
  layers the listed packages and does not reboot. `--packages` is the
  Fedora Server `dnf` list.
- Sway, Hyprland, and GNOME session files. `symboot desktop` copies
  one session and does not layer packages.
- Toolbox images for the dev contexts, plus `infer-rocm` and
  `infer-cuda`.
- Host installers for the official Grok, Claude Code, and Codex CLIs,
  and for Ollama.

## Version Links

[0.3.0]: https://github.com/symworx/symboot/releases/tag/v0.3.0
[0.2.3]: https://github.com/symworx/symboot/releases/tag/v0.2.3
[0.2.0]: https://github.com/symworx/symboot/releases/tag/v0.2.0
[0.1.0]: https://github.com/symworx/symboot/releases/tag/v0.1.0
