#!/usr/bin/env bash
#
# SpaceMouse Linux Control: uninstaller
#
set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
. "$SCRIPT_DIR/scripts/common.sh"

info() { echo -e "[INFO] $*"; }
ok() { echo -e "${GREEN}[OK]${NC}   $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }

# ask <question>: true only for y or Y. No input (e.g. < /dev/null) counts as no.
ask() {
    local ans=""
    read -rp "$1 [y/N] " ans || echo
    [[ "$ans" == [yY] ]]
}

# stop_service <label> <unit> [--user]
#   systemd not running          info, skipped
#   no unit file, not running    info, nothing to do
#   no unit file, still running  stopped (e.g. package removed by hand before)
#   stopped and disabled         ok
#   systemctl fails, any reason  warning, its error stays visible
stop_service() {
    local label="$1" unit="$2" query=(systemctl) change=(sudo systemctl) failed=false
    if [[ "${3:-}" == --user ]]; then
        query+=(--user)
        change=(systemctl --user)
    fi
    if ! $HAVE_SYSTEMD; then
        info "systemd is not running, skipped stopping $label"
        return
    fi
    if [[ "$("${query[@]}" show -p LoadState --value "$unit" 2>/dev/null)" == not-found ]]; then
        if ! "${query[@]}" is-active --quiet "$unit"; then
            info "$unit does not exist, nothing to stop"
        elif "${change[@]}" stop "$unit"; then
            ok "$label stopped"
        else
            warn "Could not stop $label"
        fi
        return
    fi
    "${change[@]}" stop "$unit" || failed=true
    "${change[@]}" disable "$unit" || failed=true
    if $failed; then
        warn "Could not stop and disable $label"
    else
        ok "$label stopped and disabled"
    fi
}

echo -e "${BOLD}SpaceMouse Uninstaller${NC}\n"

# ── Stop and disable desktop daemon ─────────────────────────────

info "Stopping spacemouse-desktop..."
stop_service "Desktop daemon" spacemouse-desktop.service --user
rm -f "$HOME/.config/systemd/user/spacemouse-desktop.service"

info "Stopping spacemouse-config GUI..."
stop_service "Config GUI" spacemouse-config.service --user
rm -f "$HOME/.config/systemd/user/spacemouse-config.service"

if $HAVE_SYSTEMD; then
    systemctl --user daemon-reload || warn "Could not reload the systemd user services"
fi

# ── Stop spacenavd ──────────────────────────────────────────────

info "Stopping spacenavd..."
stop_service spacenavd spacenavd.service

# ── Remove configuration ────────────────────────────────────────

info "Removing configuration..."
sudo rm -f /etc/udev/rules.d/99-spacemouse.rules
sudo rm -f /etc/udev/rules.d/99-uinput.rules
sudo udevadm control --reload-rules 2>/dev/null || true
ok "udev rules removed"

# Moved, not deleted: it may contain changes made after the installation.
if [[ -f "$SPNAVRC" ]]; then
    backup="$(spnavrc_backup_name)"
    if sudo mv "$SPNAVRC" "$backup"; then
        ok "spnavrc removed, backup: $backup"
    else
        warn "Could not back up $SPNAVRC, left in place"
    fi
fi

# ── Remove user files ───────────────────────────────────────────

info "Removing user files..."
rm -f "$HOME/.local/bin/spacemouse-desktop"
rm -f "$HOME/.local/bin/spacemouse-test"
rm -f "$HOME/.local/bin/spnav_example"
rm -f "$HOME/.local/bin/spacemouse-config.py"
rm -rf "$HOME/.local/share/spacemouse/spacemouse_config"
rm -f "$HOME/.local/share/spacemouse/blender_spacemouse_sync.py"
rmdir "$HOME/.local/share/spacemouse" 2>/dev/null || true
# Legacy package directory from older install layouts.
rm -rf "$HOME/.local/bin/spacemouse_config"
# Blender startup script: the GUI's "Install startup script" button copies
# blender_spacemouse_sync.py here, possibly across multiple Blender versions.
for d in "$HOME"/.config/blender/*/scripts/startup; do
    [[ -d "$d" ]] || continue
    rm -f "$d/spacemouse_sync.py"
done
ok "Binaries and GUI removed"

# GNOME Shell extension (bundled focus bridge)
EXT_UUID="spacemouse-focus@maik-0000ff"
EXT_DIR="$HOME/.local/share/gnome-shell/extensions/$EXT_UUID"
if [[ -d "$EXT_DIR" ]]; then
    if command -v gnome-extensions &>/dev/null; then
        gnome-extensions disable "$EXT_UUID" 2>/dev/null || true
    fi
    # Also strip the UUID from enabled-extensions so a stale gsettings
    # entry doesn't survive after the files are gone (GNOME logs a
    # warning on every login for missing UUIDs).
    if command -v gsettings &>/dev/null; then
        CURRENT=$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null || true)
        if [[ "$CURRENT" == *"'$EXT_UUID'"* ]]; then
            # Remove "'uuid'" along with any neighbouring ", " glue.
            NEW="${CURRENT/, \'$EXT_UUID\'/}"
            NEW="${NEW/\'$EXT_UUID\', /}"
            NEW="${NEW/\'$EXT_UUID\'/}"
            # Collapse "[]" the cleaner @as [] form GNOME emits.
            [[ "$NEW" == "[]" ]] && NEW="@as []"
            gsettings set org.gnome.shell enabled-extensions "$NEW" 2>/dev/null || true
        fi
    fi
    rm -rf "$EXT_DIR"
    ok "GNOME focus bridge extension removed"
fi

if ask "Remove config directory ~/.config/spacemouse/?"; then
    rm -rf "$HOME/.config/spacemouse"
    ok "Config directory removed"
fi

# Remove pip venv created on Debian 12 / Ubuntu 24.04 (PySide6 fallback)
if [[ -d "$HOME/.local/share/spacemouse-venv" ]]; then
    if ask "Remove PySide6 venv at ~/.local/share/spacemouse-venv?"; then
        rm -rf "$HOME/.local/share/spacemouse-venv"
        ok "PySide6 venv removed"
    fi
fi

# ── Optionally remove packages ──────────────────────────────────

if ask "Remove spacenavd package?"; then
    DISTRO_FAMILY="$(distro_family)"
    # State afterwards           Message
    # unsupported distribution   warning, nothing done
    # was not installed          info, nothing done
    # package gone               removed
    # still there, any reason    warning
    if [[ -z "$DISTRO_FAMILY" ]]; then
        warn "Unsupported distribution, remove spacenavd by hand"
    elif ! pkg_installed spacenavd; then
        info "spacenavd is not installed as a package"
    else
        case "$DISTRO_FAMILY" in
            arch) sudo pacman -R --noconfirm spacenavd || true ;;
            fedora) sudo dnf remove -y spacenavd || true ;;
            debian) sudo apt-get remove -y spacenavd || true ;;
            opensuse) sudo zypper --non-interactive remove spacenavd || true ;;
        esac
        if pkg_installed spacenavd; then
            warn "Could not remove spacenavd"
        else
            ok "spacenavd removed"
        fi
    fi
fi

echo ""
echo -e "${BOLD}Uninstall complete.${NC}"
echo "Note: libspnav was NOT removed (may be needed by Blender/FreeCAD)."
for f in "$SPNAVRC_BACKUP".*; do
    [[ -f "$f" ]] || continue
    echo "Note: spnavrc backup kept: $f"
done
echo ""
