#!/usr/bin/env bash
#
# Values shared by install.sh and uninstall.sh. Sourced, not executed.

SPNAVRC="/etc/spnavrc"
SPNAVRC_BACKUP="$SPNAVRC.backup"

# Name for a new backup, e.g. /etc/spnavrc.backup.20260101120000
spnavrc_backup_name() { echo "$SPNAVRC_BACKUP.$(date +%Y%m%d%H%M%S)"; }
