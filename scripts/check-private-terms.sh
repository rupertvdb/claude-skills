#!/usr/bin/env bash
# Maintainer check, run before every push: fails if a shared skill still carries
# a private detail. Not part of any plugin; nothing installs or runs it for you.
#
# Built-in patterns catch machine paths and dated incident notes. Add your own
# private words (project names, people, hosts), one per line, to .private-terms
# in the repo root. They are matched as plain text, ignoring case. That file is
# git-ignored on purpose, so the words themselves are never published.
#
# Exit 0 = clean. Exit 1 = a private detail was found. Exit 2 = the check itself
# could not run, which is NOT a pass.
set -u
cd "$(dirname "$0")/.." || { echo "ERROR: cannot enter the repo root" >&2; exit 2; }
targets=(plugins README.md .claude-plugin)
for t in "${targets[@]}"; do
  [ -e "$t" ] || { echo "ERROR: $t is missing, nothing was checked" >&2; exit 2; }
done
found=0

# scan <grep mode flag> <pattern or pattern file flag...>: grep exits 0 on a
# match, 1 on none, anything else on an error.
scan() {
  grep -rn -i "$@" "${targets[@]}"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    found=1
  elif [ "$rc" -ne 1 ]; then
    echo "ERROR: grep failed (exit $rc), the check did not run" >&2
    exit 2
  fi
}

builtin='/home/[a-z]|/opt/[a-z]|/srv/[a-z]|/var/log/|[0-9]{1,2} (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) 20[0-9]{2}|\(#[0-9]{3,}\)|PR #[0-9]+'
scan -E -e "$builtin"

if [ -f .private-terms ]; then
  terms=$(mktemp) || { echo "ERROR: cannot create a temp file" >&2; exit 2; }
  trap 'rm -f "$terms"' EXIT
  # Keep a last line with no newline, drop Windows line ends and blank lines.
  while IFS= read -r term || [ -n "$term" ]; do
    term=${term%$'\r'}
    [ -n "$term" ] && printf '%s\n' "$term" >> "$terms"
  done < .private-terms
  if [ -s "$terms" ]; then
    scan -F -f "$terms"
  else
    echo "note: .private-terms is empty, checked built-in patterns only" >&2
  fi
else
  echo "note: no .private-terms file, checked built-in patterns only" >&2
fi

if [ "$found" -ne 0 ]; then
  echo "FAIL: private details found above" >&2
  exit 1
fi
echo "OK: no private details found"
