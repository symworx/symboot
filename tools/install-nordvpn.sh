#!/usr/bin/env bash
# NordVPN client.
# The daemon takes the host default route once you connect.
#   ./install-nordvpn.sh        # CLI
#   ./install-nordvpn.sh --gui  # also the GUI package, where one exists
#
# - Fedora atomic and CoreOS: rpm-ostree. The first run only stages the
#   package. rpm-ostree does not reliably create the nordvpn group or
#   enable nordvpnd, so run this again after reboot. 
# - Fedora Server and other dnf hosts: dnf, then the group and nordvpnd.
# - macOS: Homebrew cask.
# - Arch and Omarchy: AUR package nordvpn-bin, when yay or paru is installed.
#
# Login stays manual. After the second run:
#   nordvpn login
#   nordvpn connect
#   nordvpn set killswitch on
#   nordvpn set autoconnect on
# 
set -euo pipefail

WITH_GUI=0
for arg in "$@"; do
    case "$arg" in
        --gui) WITH_GUI=1 ;;
        -h|--help)
            sed -n '2,/^set -euo pipefail$/p' "$0"
            exit 0
            ;;
        *)
            echo "unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

# Repo metapackage. The client version comes from the repo at install time.
RELEASE_RPM_URL="https://repo.nordvpn.com/yum/nordvpn/centos/noarch/Packages/n/nordvpn-release-1.0.0-1.noarch.rpm"
REPO_DEST="/etc/yum.repos.d/nordvpn.repo"
KEY_DEST="/etc/pki/rpm-gpg/RPM-GPG-KEY-NordVPN"

_origin="${BASH_SOURCE[0]}"
if [[ -L "$_origin" ]]; then
    _target="$(readlink "$_origin")"
    if [[ "$_target" != /* ]]; then
        _target="$(cd "$(dirname "$_origin")" && pwd)/${_target}"
    fi
    _origin="$_target"
fi
_root="$(cd -P "$(dirname "$_origin")" && pwd)"
while [[ ! -f "${_root}/host/bootstrap.sh" && "$_root" != / ]]; do
    _root="$(dirname "$_root")"
done
# shellcheck source=src/os_release_value.sh
source "${_root}/src/os_release_value.sh"
# shellcheck source=src/logp.sh
source "${_root}/src/logp.sh"
unset _origin _target _root

die() {
    logp error "$*" >&2
    exit 1
}

refuse_container() {
    if [[ -f /run/.containerenv ]] || systemd-detect-virt --container >/dev/null 2>&1; then
        die "run on the host, not inside a toolbox"
    fi
}

# ostree on atomic and CoreOS. dnf on Fedora Server. arch via the AUR.
# darwin is the Homebrew cask.
install_method() {
    local variant
    case "$(uname -s)" in
        Darwin) printf 'darwin\n'; return ;;
        Linux) ;;
        *) die "unsupported OS: $(uname -s)" ;;
    esac
    refuse_container
    command -v curl >/dev/null 2>&1 || die "curl is required"
    variant="$(os_release_value VARIANT_ID)"
    # Atomic and CoreOS layer with rpm-ostree. Fedora Server has dnf.
    if command -v rpm-ostree >/dev/null 2>&1 && [[ "$variant" != server ]]; then
        printf 'ostree\n'
        return
    fi
    if command -v dnf >/dev/null 2>&1; then
        printf 'dnf\n'
        return
    fi
    if command -v pacman >/dev/null 2>&1; then
        printf 'arch\n'
        return
    fi
    die "no NordVPN install path for this host"
}

login_user() {
    if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]]; then
        printf '%s\n' "$SUDO_USER"
        return
    fi
    if [[ "$(id -un)" != root ]]; then
        id -un
        return
    fi
    die "run as the login user so the nordvpn group is added to that account"
}

# booted: package is in the running rpmdb
# staged: queued on the pending deployment
# absent: not requested
pkg_state() {
    local pkg="$1"
    if rpm -q "$pkg" >/dev/null 2>&1; then
        printf 'booted\n'
        return
    fi
    rpm-ostree status --json | jq -r --arg p "$pkg" '
        .deployments[0] as $d
        | if $d.booted then "absent"
          elif ((($d.packages // []) + ($d["requested-packages"] // [])) | index($p)) != null then "staged"
          else "absent"
          end
    '
}

install_file() {
    local src="$1" dest="$2"
    if [[ -f "$dest" ]] && cmp -s "$src" "$dest"; then
        logp skip "$dest already current"
        return 0
    fi
    logp host "writing $dest"
    sudo install -d -m 0755 "$(dirname "$dest")"
    sudo install -m 0644 "$src" "$dest"
}

ensure_repo() {
    local work extract
    work="$(mktemp -d)"
    # EXIT, not RETURN: a RETURN trap also fires when install_file returns.
    # shellcheck disable=SC2064
    trap "rm -rf $(printf '%q' "$work")" EXIT
    extract="$work/root"
    mkdir -p "$extract"
    logp host "downloading NordVPN repo package"
    curl -fsSL -o "$work/nordvpn-release.rpm" "$RELEASE_RPM_URL"
    rpm2cpio "$work/nordvpn-release.rpm" | (cd "$extract" && cpio -idm --quiet --no-absolute-filenames >/dev/null)
    [[ -f "$extract/etc/yum.repos.d/nordvpn.repo" ]] || die "release rpm has no nordvpn.repo"
    [[ -f "$extract/etc/pki/rpm-gpg/RPM-GPG-KEY-NordVPN" ]] || die "release rpm has no GPG key"
    install_file "$extract/etc/pki/rpm-gpg/RPM-GPG-KEY-NordVPN" "$KEY_DEST"
    install_file "$extract/etc/yum.repos.d/nordvpn.repo" "$REPO_DEST"
    trap - EXIT
    rm -rf "$work"
}

require_ostree_tools() {
    command -v rpm2cpio >/dev/null 2>&1 || die "rpm2cpio not found"
    command -v cpio >/dev/null 2>&1 || die "cpio not found"
    command -v jq >/dev/null 2>&1 || die "jq is required"
}

install_dnf() {
    logp host "installing NordVPN repo package"
    sudo dnf install -y "$RELEASE_RPM_URL"
    logp host "installing: $*"
    sudo dnf install -y "$@"
}

install_arch() {
    local helper
    if command -v yay >/dev/null 2>&1; then
        helper=yay
    elif command -v paru >/dev/null 2>&1; then
        helper=paru
    else
        die "Arch uses the AUR package nordvpn-bin. Install yay or paru, then re-run."
    fi
    logp host "installing nordvpn-bin via ${helper}"
    "$helper" -S --noconfirm nordvpn-bin
    if ((WITH_GUI)); then
        logp host "installing nordvpn-gui via ${helper}"
        "$helper" -S --noconfirm nordvpn-gui
    fi
}

install_darwin() {
    command -v brew >/dev/null 2>&1 || die "Homebrew is required: https://brew.sh"
    if brew list --cask nordvpn >/dev/null 2>&1; then
        logp skip "NordVPN cask already installed"
        return 0
    fi
    logp host "installing NordVPN cask"
    brew install --cask nordvpn
}

stage_packages() {
    local pkg state
    local -a missing=()
    for pkg in "$@"; do
        state="$(pkg_state "$pkg")"
        case "$state" in
            booted) logp skip "$pkg already in the running deployment" ;;
            staged) logp skip "$pkg already staged for the next boot" ;;
            absent) missing+=("$pkg") ;;
            *) die "unexpected state '$state' for $pkg" ;;
        esac
    done
    if ((${#missing[@]} == 0)); then
        return 0
    fi
    logp host "layering: ${missing[*]}"
    sudo rpm-ostree install --idempotent -y "${missing[@]}"
    logp host "ostree deployment queued. Reboot to boot it."
}

ensure_group() {
    local user="$1"
    if ! getent group nordvpn >/dev/null; then
        logp host "creating group nordvpn"
        sudo groupadd --system nordvpn
    else
        logp skip "group nordvpn exists"
    fi
    if id -nG "$user" | tr ' ' '\n' | grep -qx nordvpn; then
        logp skip "$user is in group nordvpn"
        return 0
    fi
    logp host "adding $user to group nordvpn"
    sudo usermod -aG nordvpn "$user"
    logp host "log out and back in before running nordvpn"
}

enable_daemon() {
    if systemctl is-enabled --quiet nordvpnd && systemctl is-active --quiet nordvpnd; then
        logp skip "nordvpnd is enabled and running"
        return 0
    fi
    logp host "enabling nordvpnd"
    sudo systemctl enable --now nordvpnd
}

print_next() {
    cat <<'EOF'

NordVPN is installed. Log in, then send host traffic through the tunnel:

  nordvpn login
  nordvpn connect
  nordvpn set killswitch on
  nordvpn set autoconnect on

Leave LAN discovery on if printers and other machines on this network
should stay reachable. Turn the browser extension off once
`nordvpn status` shows Connected. Check the host address with:

  curl -4 https://ipinfo.io

EOF
}

main() {
    local method
    local -a want=(nordvpn)
    method="$(install_method)"
    case "$method" in
        darwin)
            install_darwin
            return 0
            ;;
        arch)
            install_arch
            ensure_group "$(login_user)"
            enable_daemon
            print_next
            return 0
            ;;
        dnf)
            if ((WITH_GUI)); then
                want+=(nordvpn-gui)
            fi
            install_dnf "${want[@]}"
            ensure_group "$(login_user)"
            enable_daemon
            print_next
            return 0
            ;;
        ostree)
            require_ostree_tools
            if ((WITH_GUI)); then
                want+=(nordvpn-gui)
            fi
            ensure_repo
            stage_packages "${want[@]}"
            if ! rpm -q nordvpn >/dev/null 2>&1; then
                logp host "after reboot, run this script again to enable nordvpnd"
                return 0
            fi
            ensure_group "$(login_user)"
            enable_daemon
            print_next
            ;;
        *)
            die "unexpected install method: ${method}"
            ;;
    esac
}

main
