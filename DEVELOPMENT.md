# Development

## Checks

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on push and
pull request to `worx` and `main`, and on `workflow_dispatch`. It does
not publish images or crates.

| Job | What it runs |
|:----|:-------------|
| `fmt` | `cargo +nightly fmt --all -- --check` |
| `rust-checks` | `cargo clippy --workspace --all-targets -- -D warnings`, then `cargo test --workspace` |
| `containers` | Each `containers/**/Containerfile` has a `FROM`. `bash -n` on shell scripts under `containers`, `scripts`, `tools`, and `desktops`. `scripts/bump-version.sh` checks the image pins. |

`rustfmt.toml` needs nightly rustfmt. This crate is one binary, so
`cargo test --lib` does not apply. Use `cargo test`.

Those three jobs have no `name:` key. Rulesets match the job id.

## Release

[`.github/workflows/release.yml`](.github/workflows/release.yml) runs the
same checks plus a `release-meta` job. It runs on pull requests into
`main`, pushes to `release/**`, tags `v*`, and `workflow_dispatch`. A
push to `worx` does not run it.

`release-meta` reads `[package] version` from `Cargo.toml`. A
`release/X.Y.Z` branch and a `vX.Y.Z` tag must match that version. A tag
or a release branch must have a `## [X.Y.Z]` heading in `CHANGELOG.md`.
The workflow does not publish images or crates.

`main` is the branch this checkout tracks. `worx` is the release trunk
in the org standard. CI listens to both until `worx` carries this tree.

Image pins are separate from the crate version. `scripts/bump-version.sh`
with no arguments prints the pins and checks the README tables.
`./scripts/bump-version.sh minor` (no pin name) bumps `[package] version`
in `Cargo.toml`, the `symboot` entry in `Cargo.lock`, and `version` in
`CITATION.cff`. `date-released` in that file is set by hand on the
release. A pin name, such as `sjmp minor`, still changes only that image pin.
