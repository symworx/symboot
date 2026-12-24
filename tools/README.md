# tools

Host installers. `scripts/setup-atomic.sh` asks to run these after
systools and before the other images. `scripts/setup.sh` asks for the
AI CLIs on CoreOS and Fedora Server. Ollama is asked on Fedora Server.
CoreOS skips it, because `/usr` is immutable and the infer image is the
runtime. Each script asks before it downloads anything. An empty answer
skips that install. They are not copied into the systools toolbox.

```bash
tools/install-ai-cli.sh
tools/install-ai-cli.sh grok claude
tools/install-ai-cli.sh --all
tools/install-ollama.sh
tools/install-hermes-agent.sh
tools/install-librechat.sh
tools/install-openssl.sh
```

`install-ai-cli.sh` installs the official Grok, Claude Code, Codex,
and Kiro CLIs. Kiro's command is `kiro-cli`. `--dry-run` prints the
installer command and does not run it.

`install-ollama.sh` installs Ollama on the host. On Linux it extracts
the release into `/usr/local` and starts a systemd user service on
127.0.0.1:11434. It refuses to run inside a toolbox. `--yes` skips the
question.

`install-hermes-agent.sh` is not asked by `scripts/setup.sh`. It runs
the Hermes Agent gateway from `docker.io/nousresearch/hermes-agent:stable`
in a rootless podman container. `~/.hermes` is mounted at `/opt/data`.
The service is `hermes-agent.service`. No host port is published.
`--yes` skips the question. `--dry-run` prints the commands and does
not pull.

`install-librechat.sh` is not asked by `scripts/setup.sh`. It runs
LibreChat `v0.8.9` and MongoDB `8.0.20` as a system Quadlet pod.
Port 3080 is published on this machine's Tailscale address only.
MongoDB is not published. Secrets are written to
`/var/lib/librechat/librechat.env` mode `0600` and are not printed.
A later run leaves that file and the Mongo volume. When `openssl` is
not on PATH, it stops and tells you to run `tools/install-openssl.sh`
and reboot. `--yes` skips the question. `--dry-run` prints the plan and
does not write or start it.

`install-openssl.sh` installs the host `openssl` CLI. Fedora Server
uses `dnf`, and the binary is on PATH immediately. Fedora atomic layers
the RPM with `rpm-ostree`, and the binary is on PATH after reboot.
CoreOS is not layered. It is not asked by `scripts/setup.sh`. `--yes`
skips the question. `--dry-run` prints the command and does not install.
