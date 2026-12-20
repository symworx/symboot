# AGENTS.md

<!-- BEGIN symkit harness (do not edit this block) -->
Read [`AGENTS-SYMKIT.md`](AGENTS-SYMKIT.md) and follow it as additional always-on project rules from the installed symkit harness. Instructions in this `AGENTS.md` take precedence when they conflict.
<!-- END symkit harness -->

`symboot` is a bin-only Rust installer for Fedora hosts. The session files
are `desktops/`. The images are `containers/`. `hosts/` describes a private
`--root` tree. Behavior that is already written stays in that doc:

| Doc | Read it for |
|:----|:------------|
| [README.md](README.md) | Install paths and host variants |
| [DEVELOPMENT.md](DEVELOPMENT.md) | Format, clippy, tests, and release |
| [desktops/README.md](desktops/README.md) | What `symboot desktop` copies |
| [containers/README.md](containers/README.md) | Image order and toolbox names |

The GitHub default branch is `worx`. CI also listens to `main`.

## Checks

`rustfmt.toml` needs nightly rustfmt. On this host, `cargo test` and
`cargo clippy` run in the `dev-rust` toolbox. The host toolchain does not
link this crate.

```bash
cargo +nightly fmt --all -- --check
toolbox run -c dev-rust cargo clippy --offline --workspace --all-targets -- -D warnings
toolbox run -c dev-rust cargo test --offline
```

`cargo test --lib` does not apply. Tests are `#[cfg(test)]` modules in
`src/`. There is no `tests/` crate.

Shell you edit must pass `bash -n`. CI parses scripts under `containers/`,
`scripts/`, `tools/`, and `desktops/`.

Helpers in `desktops/waybar/bin/` have no `.py` suffix. Load a sibling with
`importlib.machinery.SourceFileLoader`. A helper that accepts `--self-test`
is called from `cargo test`.

## Public tree

Do not add one machine's hostname, Tailscale name, SSH target, or home
path. The usage-strip allow-list is `~/.config/desktop/usage.hosts`, one
`label user@host` line per host. It is not in this repo.

`desktops/*.toml` is the session this repo ships. `hosts/*.toml` is the
private tree passed to `--root`. A file that `symboot desktop` should copy
needs a `[[copy]]` in the session manifest. `hosts/sway.toml` copies config
and does not install bins.

## Leave alone unless asked

Do not run `symboot install`, `scripts/setup.sh`, `rpm-ostree`, an image
build, or `toolbox create`. Do not start waybar or another service. Do not
bump `Cargo.toml`.

Notes for the next release go under `## [Unreleased]` in `CHANGELOG.md`.
`release.yml` checks that a tag matches that heading and the crate version.
It does not publish.

## Waybar marks

`bar-tools` rewrites a value only when the mark sits on the same line.
Keep these marks:

- `/* text-size */` on a `font-size`
- `/* icon-size N */` and `/* icon-fit */`
- `/* chrome-… */`, `/* menu-… */`, `/* note-… */`, and `/* osd-… */` on the color they name

The stylesheets in the repo are 9pt. A live `~/.config/waybar/` file may
already be another size. Patch the rule. Do not replace that live file
with the repo copy.

New Rust files use the copyright header already in `src/main.rs`.
