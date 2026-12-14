#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Fresh clone. The host picks the path:
#   sway-atomic and the other atomic desktops → scripts/setup-atomic.sh
#   coreos → post-boot only. No toolbox, no rpm-ostree, no ISO.
#            The infer image is infer-vulkan.
#   server → the dnf list in hosts/server.toml, then the same post-boot
#            questions, including Ollama.
#   every host asks for a primary project directory first. The default
#   is ~/worx. The absolute path is written to
#   ~/.config/symboot/project-dir.
#
#   scripts/setup.sh
#   scripts/setup.sh --dry-run
#   scripts/setup.sh --only infer-vulkan --yes
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

dry_run=0
yes_all=0
only=""

usage() {
    cat <<'EOF'
Usage: scripts/setup.sh [--dry-run] [--yes] [--only FEATURE]

Reads VARIANT_ID and runs that host's setup.

  sway-atomic, silverblue, kinoite, sericea, onyx, *-atomic
      scripts/setup-atomic.sh
  coreos
      project directory, home-directory CLIs, then infer-vulkan
  server
      project directory, dnf packages from hosts/server.toml, then
      those CLIs, including Ollama, then the infer images

Every host asks for a primary project directory first. The default is
~/worx. CoreOS keeps packages in the OS image. Neither path builds an ISO.
--dry-run prints the steps and does not install, create, or build.
--yes answers yes to the remaining questions.
--only FEATURE installs that one post-boot tool or infer image.
On CoreOS that is ai-cli or infer-vulkan. On Fedora Server it is
ai-cli, ollama, infer-rocm, or infer-cuda. --only does not apply to
an atomic desktop.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) dry_run=1 ;;
        --yes) yes_all=1 ;;
        --only)
            shift
            if [[ $# -eq 0 || -z "${1:-}" ]]; then
                echo "--only needs a feature name." >&2
                exit 2
            fi
            only="$1"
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

os_file="${SETUP_OS_RELEASE:-/etc/os-release}"
if [[ ! -f "$os_file" ]]; then
    echo "Missing ${os_file}." >&2
    exit 1
fi

id=""
variant=""
while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
        ID=*)
            id="${line#ID=}"
            id="${id%\"}"
            id="${id#\"}"
            ;;
        VARIANT_ID=*)
            variant="${line#VARIANT_ID=}"
            variant="${variant%\"}"
            variant="${variant#\"}"
            ;;
    esac
done <"$os_file"

read_array() {
    local file="$1"
    local section="$2"
    local key="$3"
    awk -v section="$section" -v key="$key" '
        function emit_list(line) {
            sub(/\].*/, "", line)
            n = split(line, parts, ",")
            for (i = 1; i <= n; i++) {
                value = parts[i]
                gsub(/["[:space:]]/, "", value)
                if (value != "") print value
            }
        }
        $0 ~ "^\\[" section "\\]" { in_s = 1; next }
        in_s && /^\[/ { in_s = 0 }
        in_s && $0 ~ "^[[:space:]]*" key "[[:space:]]*=[[:space:]]*\\[" {
            line = $0
            sub(/^[^\[]*\[/, "", line)
            if (line ~ /\]/) {
                emit_list(line)
                next
            }
            in_a = 1
            next
        }
        in_s && in_a && /^[[:space:]]*\]/ { exit }
        in_s && in_a {
            gsub(/[",]/, "", $0)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", $0)
            if ($0 != "") print $0
        }
    ' "$file"
}

ask() {
    local prompt="$1"
    local reply
    if [[ "$yes_all" -eq 1 ]]; then
        return 0
    fi
    if [[ ! -t 0 ]]; then
        echo "stdin is not a terminal. Skipping ${prompt}." >&2
        return 1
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

install_one_feature() {
    local name="$1"
    local root="$2"
    shift 2
    local tools=() images=() kind=""
    local seeing_images=0
    local item
    for item in "$@"; do
        if [[ "$item" == "--" ]]; then
            seeing_images=1
            continue
        fi
        if [[ "$seeing_images" -eq 0 ]]; then
            tools+=("$item")
        else
            images+=("$item")
        fi
        if [[ "$item" == "$name" ]]; then
            if [[ "$seeing_images" -eq 0 ]]; then
                kind="tool"
            else
                kind="image"
            fi
        fi
    done
    if [[ -z "$kind" ]]; then
        echo "Unknown feature ${name} on this host." >&2
        echo "Features: ${tools[*]:-} ${images[*]:-}" >&2
        exit 1
    fi
    echo "feature ${name}"
    case "$kind" in
        tool)
            case "$name" in
                ai-cli)
                    if [[ "$yes_all" -eq 1 ]]; then
                        if [[ "$dry_run" -eq 1 ]]; then
                            echo "would run: tools/install-ai-cli.sh --all"
                        else
                            "$root/tools/install-ai-cli.sh" --all
                        fi
                    elif [[ "$dry_run" -eq 1 ]]; then
                        echo "would ask: tools/install-ai-cli.sh"
                    else
                        "$root/tools/install-ai-cli.sh"
                    fi
                    ;;
                ollama)
                    if [[ "$dry_run" -eq 1 ]]; then
                        echo "would run: tools/install-ollama.sh --yes"
                    else
                        "$root/tools/install-ollama.sh" --yes
                    fi
                    ;;
                *)
                    echo "Unknown tool ${name}." >&2
                    exit 1
                    ;;
            esac
            ;;
        image)
            if [[ "$dry_run" -eq 1 ]]; then
                echo "would run: podman build -t ${name} containers/${name}"
            else
                if ! command -v podman >/dev/null 2>&1; then
                    echo "podman is not on PATH." >&2
                    exit 1
                fi
                podman build -t "$name" "containers/${name}"
            fi
            ;;
    esac
}

post_boot() {
    local manifest="$1"
    local manager names=() services=() tools=() images=()
    mapfile -t names < <(read_array "$manifest" packages names)
    mapfile -t services < <(read_array "$manifest" services enable)
    mapfile -t tools < <(read_array "$manifest" post_boot tools)
    mapfile -t images < <(read_array "$manifest" post_boot images)
    manager="$(awk '
        $0 ~ /^\[packages\]/ { in_s = 1; next }
        in_s && /^\[/ { exit }
        in_s && /^[[:space:]]*manager[[:space:]]*=/ {
            value = $0
            sub(/^[^=]*=[[:space:]]*/, "", value)
            gsub(/["]/, "", value)
            print value
            exit
        }
    ' "$manifest")"

    echo "host ${id} (${variant})"
    if [[ -n "$only" ]]; then
        install_one_feature "$only" "$root" "${tools[@]}" -- "${images[@]}"
        return 0
    fi
    echo
    echo "=== 1. project directory ==="
    if [[ "$dry_run" -eq 1 ]]; then
        "$root/scripts/project-dir.sh" --dry-run
    else
        "$root/scripts/project-dir.sh"
    fi
    echo
    echo "=== 2. packages ==="
    if [[ "$manager" == image ]]; then
        echo "packages stay in the OS image"
    elif [[ "$manager" == dnf ]]; then
        if [[ ${#names[@]} -eq 0 ]]; then
            echo "hosts/server.toml lists no dnf packages." >&2
            exit 1
        fi
        local dnf_line="sudo dnf install -y ${names[*]}"
        local unit_line=""
        if [[ ${#services[@]} -gt 0 ]]; then
            unit_line="sudo systemctl enable --now ${services[*]}"
        fi
        if [[ "$dry_run" -eq 1 ]]; then
            echo "would run: ${dnf_line}"
            if [[ -n "$unit_line" ]]; then
                echo "would run: ${unit_line}"
            fi
        else
            echo "${dnf_line}"
            sudo dnf install -y "${names[@]}"
            if [[ -n "$unit_line" ]]; then
                echo "${unit_line}"
                sudo systemctl enable --now "${services[@]}"
            fi
        fi
    else
        echo "unknown package manager ${manager:-none} in ${manifest}." >&2
        exit 1
    fi

    echo
    echo "=== 3. tools ==="
    local tool
    local asked_ollama=0
    for tool in "${tools[@]}"; do
        case "$tool" in
            ai-cli)
                if [[ "$dry_run" -eq 1 ]]; then
                    echo "would ask: tools/install-ai-cli.sh"
                else
                    "$root/tools/install-ai-cli.sh"
                fi
                ;;
            ollama)
                asked_ollama=1
                if [[ "$dry_run" -eq 1 ]]; then
                    echo "would ask: tools/install-ollama.sh"
                else
                    "$root/tools/install-ollama.sh"
                fi
                ;;
            *)
                echo "Unknown tool ${tool} in ${manifest}." >&2
                exit 1
                ;;
        esac
    done
    if [[ "$asked_ollama" -eq 0 ]]; then
        echo "ollama skipped; /usr is immutable. The infer image is the runtime."
    fi

    echo
    echo "=== 4. desktop ==="
    echo "desktop skipped"

    echo
    echo "=== 5. images ==="
    if [[ "$dry_run" -eq 0 ]] && ! command -v podman >/dev/null 2>&1; then
        echo "podman is not on PATH." >&2
        exit 1
    fi
    local image
    for image in "${images[@]}"; do
        if [[ "$dry_run" -eq 1 ]]; then
            echo "would ask: podman build -t ${image} containers/${image}"
            continue
        fi
        if ask "Build containers/${image}?"; then
            podman build -t "$image" "containers/${image}"
        fi
    done
}

if [[ -n "$only" ]]; then
    case "$variant" in
        coreos|server) ;;
        *)
            echo "--only applies to coreos and server. This host is ${variant:-unknown}." >&2
            exit 1
            ;;
    esac
fi

case "$variant" in
    coreos)
        if [[ "$id" != fedora ]]; then
            echo "This host is ${id:-unknown} (${variant}). CoreOS post-boot expects ID=fedora." >&2
            exit 1
        fi
        post_boot "$root/hosts/coreos.toml"
        ;;
    server)
        if [[ "$id" != fedora ]]; then
            echo "This host is ${id:-unknown} (${variant}). Fedora Server post-boot expects ID=fedora." >&2
            exit 1
        fi
        post_boot "$root/hosts/server.toml"
        ;;
    sway-atomic|silverblue|kinoite|sericea|onyx|*-atomic)
        if [[ "$dry_run" -eq 1 ]]; then
            exec "$root/scripts/setup-atomic.sh" --dry-run
        fi
        exec "$root/scripts/setup-atomic.sh"
        ;;
    *)
        echo "This host is ${id:-unknown} (VARIANT_ID=${variant:-none}). setup.sh applies sway-atomic, the other atomic desktops, coreos, and server." >&2
        exit 1
        ;;
esac
