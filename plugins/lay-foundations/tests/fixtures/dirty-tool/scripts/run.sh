#!/usr/bin/env bash
# Loads local settings, then lists the notes.
set -eu
. .overlay/local.sh
dir="${BACKUP_DIR:-backups}"
key="${BACKUP_KEY:?set BACKUP_KEY}"
echo "$dir $key"
python -m notes.cli list
