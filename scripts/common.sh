#!/usr/bin/env bash
#
# Values and helpers shared by install.sh and uninstall.sh. Sourced, not executed.

SPNAVRC="/etc/spnavrc"
SPNAVRC_BACKUP="$SPNAVRC.backup"

# Unused name for a new backup, e.g. /etc/spnavrc.backup.20260101120000, with
# .1, .2, ... appended if that second already has one.
spnavrc_backup_name() {
    local base name n=0
    base="$SPNAVRC_BACKUP.$(date +%Y%m%d%H%M%S)"
    name="$base"
    while [[ -e "$name" || -L "$name" ]]; do
        n=$((n + 1))
        name="$base.$n"
    done
    echo "$name"
}

# Print arch, fedora, debian or opensuse, or nothing if unsupported. ID_LIKE
# covers derivatives (Manjaro is arch, Linux Mint is debian, etc.).
distro_family() {
    [[ -r /etc/os-release ]] || return 0
    (
        # shellcheck disable=SC1091
        . /etc/os-release
        case " ${ID:-} ${ID_LIKE:-} " in
            *" arch "*) echo arch ;;
            *" fedora "* | *" rhel "* | *" centos "*) echo fedora ;;
            *" debian "* | *" ubuntu "*) echo debian ;;
            *" opensuse "* | *" opensuse-tumbleweed "* | *" opensuse-leap "* | *" suse "* | *" sles "*) echo opensuse ;;
        esac
    )
}

# pkg_installed <package>, needs DISTRO_FAMILY. Debian prints one state per
# architecture. Only config-files (removed, config left) and not-installed count
# as gone, a half-removed package is still there.
pkg_installed() {
    case "$DISTRO_FAMILY" in
        arch) pacman -Q "$1" &>/dev/null ;;
        fedora | opensuse) rpm -q "$1" &>/dev/null ;;
        debian) dpkg-query -W -f='${db:Status-Status}\n' "$1" 2>/dev/null | grep -qvxE 'config-files|not-installed' ;;
        *) return 1 ;;
    esac
}

# /run/systemd/system exists only when systemd is PID 1, so not in containers
# or with other init systems. Service and udev management is skipped without it.
# shellcheck disable=SC2034  # used by the scripts that source this file
if [[ -d /run/systemd/system ]]; then HAVE_SYSTEMD=true; else HAVE_SYSTEMD=false; fi
