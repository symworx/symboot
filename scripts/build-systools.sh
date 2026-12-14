#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# First setup: base image, systools image, the systools toolbox, and
# host wrappers. base is an image, not a toolbox. Re-running replaces
# the toolbox when it is not using localhost/systools:latest.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if ! command -v podman >/dev/null 2>&1; then
    echo "podman is not on PATH." >&2
    exit 1
fi
if ! command -v toolbox >/dev/null 2>&1; then
    echo "toolbox is not on PATH." >&2
    exit 1
fi

tools=(
    butane
    coreos-installer
    htop
    lynx
    nmap
    pwgen
    gh
    sjmp
    symkit
    symcourse
    symproject
)

echo "podman build -t base containers/base"
podman build -t base containers/base
echo "podman build -t systools containers/systools"
podman build -t systools containers/systools

image="localhost/systools:latest"
if podman container exists systools; then
    current="$(podman container inspect systools --format '{{.Image}}')"
    wanted="$(podman image inspect "$image" --format '{{.Id}}')"
    current="${current#sha256:}"
    wanted="${wanted#sha256:}"
    if [[ "$current" == "$wanted" ]]; then
        echo "toolbox systools uses ${image}"
    else
        echo "toolbox systools is not ${image}; replacing it"
        toolbox rm -f systools
        toolbox create -c systools --image "$image"
    fi
else
    toolbox create -c systools --image "$image"
fi

wrapper_body() {
    local name="$1"
    if [[ "$name" == gh ]]; then
        cat <<'EOF'
#!/usr/bin/env bash
toolbox run --container systools /usr/bin/gh "$@"
status=$?
# setup-git records the gh path it is running, which is /usr/bin/gh
# inside the toolbox. The host git config has to call this wrapper.
if [[ "${1:-}" == auth && "${2:-}" == setup-git && "$status" -eq 0 ]]; then
    sed -i "s|!/usr/bin/gh auth git-credential|!${HOME}/.local/bin/gh auth git-credential|g" "${HOME}/.gitconfig"
fi
exit "$status"
EOF
        return
    fi
    printf '%s\n' '#!/usr/bin/env bash' "toolbox run --container systools /usr/bin/${name} \"\$@\""
}

# sjmp runs from the host shell on every action menu. Copy the image
# binary instead of wrapping it. toolbox run costs about a third of a
# second; the binary itself does not.
copy_host_bin() {
    local name="$1"
    local dest="${HOME}/.local/bin/${name}"
    local tmp
    tmp="$(mktemp)"
    if ! podman cp "systools:/usr/bin/${name}" "$tmp"; then
        rm -f "$tmp"
        echo "could not copy ${name} out of systools" >&2
        return 1
    fi
    if [[ -f "$dest" ]] && cmp -s "$tmp" "$dest"; then
        rm -f "$tmp"
        echo "skip ${name}; host binary matches systools"
        return 0
    fi
    install -m 0755 "$tmp" "$dest"
    rm -f "$tmp"
    echo "host binary ${dest}"
}

mkdir -p "${HOME}/.local/bin"
for name in "${tools[@]}"; do
    dest="${HOME}/.local/bin/${name}"
    if [[ "$name" == sjmp ]]; then
        copy_host_bin "$name"
        continue
    fi
    body="$(wrapper_body "$name")"
    if [[ -e "$dest" ]] && ! grep -q 'toolbox run --container systools' "$dest"; then
        echo "skip ${name} wrapper; ${dest} is not a systools wrapper"
        continue
    fi
    if [[ -f "$dest" ]] && [[ "$(cat "$dest")" == "$body" ]]; then
        echo "skip ${name} wrapper"
        continue
    fi
    tmp="$(mktemp)"
    printf '%s\n' "$body" > "$tmp"
    install -m 0755 "$tmp" "$dest"
    rm -f "$tmp"
    echo "wrapper ${dest}"
done
