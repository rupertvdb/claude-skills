#!/usr/bin/env bash
# PLANTED: needs a file from the private overlay folder, and reads two
# settings nobody documented.
set -eu
. .overlay/local.sh
dir="${BACKUP_DIR:-backups}"
key="${BACKUP_KEY:?set BACKUP_KEY}"
echo "$dir $key"
python -m notes.cli list
