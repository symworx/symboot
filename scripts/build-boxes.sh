#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Build images from this checkout. The directory name is the tag.
# --all builds every Containerfile. Otherwise ask [y/N] for each.
# cloud, dev-gpu, and dev-rust, when selected, also get a toolbox.
# dev-gpu and dev-rust then run init.sh. cloud has no init.sh.
# dev-accel is a base image, not a toolbox.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

yes_all=0

usage() {
    cat <<'EOF'
Usage: scripts/build-boxes.sh [--all]

--all builds every Containerfile. Without it, ask [y/N] for each one.
An empty answer skips that image.

dev-gpu and dev-rust need localhost/dev-accel:latest. If either is
included and dev-accel was skipped, the script asks once to build
dev-accel first.

dev-accel is not a toolbox. For cloud, dev-gpu, and dev-rust, a yes
also creates the toolbox. dev-gpu and dev-rust then run init.sh.
cloud has no init.sh.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --all)
            yes_all=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

if ! command -v podman >/dev/null 2>&1; then
    echo "podman is not on PATH." >&2
    exit 1
fi

contexts=()
while IFS= read -r dir; do
    if [[ -f "${dir}/Containerfile" ]]; then
        contexts+=("$(basename "$dir")")
    fi
done < <(find containers -mindepth 1 -maxdepth 1 -type d | sort)

if [[ ${#contexts[@]} -eq 0 ]]; then
    echo "No Containerfiles under containers/." >&2
    exit 1
fi

ask() {
    local prompt="$1"
    local reply
    if [[ "$yes_all" -eq 1 ]]; then
        return 0
    fi
    if [[ ! -t 0 ]]; then
        echo "stdin is not a terminal. Pass --all to build every Containerfile." >&2
        exit 2
    fi
    while true; do
        if ! read -r -p "${prompt} [y/N] " reply; then
            echo "No reply. Stopping." >&2
            exit 2
        fi
        case "$reply" in
            y|Y|yes|YES) return 0 ;;
            n|N|no|NO|"") return 1 ;;
            *) echo "Answer y or n." ;;
        esac
    done
}

wants() {
    local needle="$1"
    local name
    if [[ ${#selected[@]} -eq 0 ]]; then
        return 1
    fi
    for name in "${selected[@]}"; do
        if [[ "$name" == "$needle" ]]; then
            return 0
        fi
    done
    return 1
}

selected=()
for name in "${contexts[@]}"; do
    if ask "Build containers/${name}?"; then
        selected+=("$name")
    fi
done

if wants dev-gpu || wants dev-rust; then
    if ! wants dev-accel; then
        need=()
        if wants dev-gpu; then
            need+=(dev-gpu)
        fi
        if wants dev-rust; then
            need+=(dev-rust)
        fi
        if ask "Build containers/dev-accel (${need[*]} use localhost/dev-accel:latest)?"; then
            selected=(dev-accel "${selected[@]}")
        else
            echo "Skipping ${need[*]}."
            kept=()
            for name in "${selected[@]}"; do
                if [[ "$name" == dev-gpu || "$name" == dev-rust ]]; then
                    continue
                fi
                kept+=("$name")
            done
            selected=()
            if [[ ${#kept[@]} -gt 0 ]]; then
                selected=("${kept[@]}")
            fi
        fi
    fi
fi

if [[ ${#selected[@]} -eq 0 ]]; then
    echo "No images selected."
    exit 0
fi

if [[ ${#selected[@]} -eq 1 ]]; then
    echo "Building 1 image: ${selected[0]}"
else
    echo "Building ${#selected[@]} images: ${selected[*]}"
fi

for name in "${selected[@]}"; do
    echo "podman build -t ${name} containers/${name}"
    podman build -t "$name" "containers/${name}"
done

setup_toolbox() {
    local name="$1"
    local init="containers/${name}/init.sh"
    if podman container exists "$name"; then
        echo "Toolbox ${name} already exists."
    else
        toolbox create -c "$name" --image "localhost/${name}:latest"
    fi
    if [[ -f "$init" ]]; then
        toolbox run -c "$name" bash "${root}/${init}"
    fi
}

if wants cloud || wants dev-gpu || wants dev-rust; then
    if ! command -v toolbox >/dev/null 2>&1; then
        echo "toolbox is not on PATH." >&2
        exit 1
    fi
    if wants cloud; then
        setup_toolbox cloud
    fi
    if wants dev-gpu; then
        setup_toolbox dev-gpu
    fi
    if wants dev-rust; then
        setup_toolbox dev-rust
    fi
fi
