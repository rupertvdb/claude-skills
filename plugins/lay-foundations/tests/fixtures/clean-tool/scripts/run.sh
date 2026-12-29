#!/usr/bin/env bash
# Runs the tool with the settings from the environment.
set -eu
file="${NOTES_FILE:-notes.txt}"
port="${SYNC_PORT-8080}"
first="${1:-list}"
echo "notes file: ${file} (sync port ${port})"
python -m notes.cli "$first"
