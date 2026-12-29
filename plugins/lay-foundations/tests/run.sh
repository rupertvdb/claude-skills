#!/usr/bin/env bash
# Tests for scan.sh. Runs the scan on each fixture project and compares the
# findings with an expected list.
#
#   tests/run.sh                    run everything
#   UPDATE_EXPECTED=1 tests/run.sh  rewrite the expected lists from the current
#                                   output (then read the diff: an expected
#                                   list is only worth what its reviewer checked)
#   KEEP_WORK=1 tests/run.sh       keep the temp folder (full scan output is in
#                                   <case>.out) and print where it is
#   FAIL_FAST=1 tests/run.sh       stop at the first failure
#   SCAN_SH=/path/to/scan.sh        test another copy of the scan (used for
#                                   mutation checks)
#
# How it works: each fixture is copied to a temp folder and made into its own
# git repo there, because the scan reads tracked files through git. A few
# lines are written at test time rather than kept in the fixtures:
#   - strings shaped like real provider keys, put together from pieces here so
#     that no such string is ever stored in this repository;
#   - a few ordinary-looking machine paths, for the same reason;
#   - the ".private-terms" word lists, which are git-ignored by design.
# Everything in the fixtures and in this file is invented.
#
# Two honesty rules the fixtures follow:
#   1. every planted defect has a clean twin (in clean-tool, or in the correct
#      part of data-app) where the same check must stay silent;
#   2. every pattern in scan.sh has at least one line that must match and one
#      that must not.
#
# Needs: bash 3.2+, git, and the standard tools the scan itself uses, plus
# cp, find, cksum, diff and cut.
set -u
LC_ALL=C
export LC_ALL

HERE=$(cd "$(dirname "$0")" && pwd)
SCAN=${SCAN_SH:-$HERE/../skills/lay-foundations/scan.sh}
FIX=$HERE/fixtures
EXP=$HERE/expected
WORK=$(mktemp -d "${TMPDIR:-/tmp}/lay-foundations-test.XXXXXX") || { echo "cannot create a temp folder" >&2; exit 2; }
if [ "${KEEP_WORK:-0}" = "1" ]; then
  echo "keeping the work folder: $WORK"
else
  trap 'rm -rf "$WORK"' EXIT
fi

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok    %s\n' "$1"; }
bad() {
  fail=$((fail + 1))
  printf 'FAIL  %s\n' "$1"
  if [ "${FAIL_FAST:-0}" = "1" ]; then
    echo "stopping at the first failure (FAIL_FAST=1)"
    exit 1
  fi
}

[ -f "$SCAN" ] || { echo "scan.sh not found at $SCAN" >&2; exit 2; }

# copy <fixture> <name>: a private copy of a fixture (symlinks kept as links)
copy() {
  cp -RP "$FIX/$1" "$WORK/$2"
}

# repo <name>: make the copy its own git repo and track its files
repo() {
  (
    cd "$WORK/$1" || exit 1
    git -c init.defaultBranch=main init -q . || exit 1
    git -c core.excludesFile=/dev/null add -A || exit 1
  ) || { echo "could not set up the test repo $1" >&2; exit 2; }
}

# The comparable part of the scan output: FINDING, CHECK (name, status, total)
# and HINT lines. For findings in the file written at test time the matched
# text is left out, so that no key-shaped string or ordinary-looking machine
# path is stored in the expected lists. Everywhere else the text is compared
# too, which also pins down how values are masked.
summary() {
  awk -F '\t' '
    $1 == "CHECK" { print $1 "\t" $2 "\t" $3 "\t" $4 }
    $1 == "FINDING" || $1 == "HINT" {
      if ($3 == "notes/generated_shapes.py") print $1 "\t" $2 "\t" $3 "\t" $4 "\t(text written at test time, not compared)"
      else print $0
    }' "$1"
}

# run_case <case name> <repo name> <packs>
run_case() {
  local name=$1 dir=$2 packs=$3 rc
  bash "$SCAN" "$WORK/$dir" --packs "$packs" --secret-scanner builtin > "$WORK/$name.out" 2> "$WORK/$name.err"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    bad "$name: scan exit status $rc, expected 0"
    return
  fi
  summary "$WORK/$name.out" > "$WORK/$name.sum"
  if [ "${UPDATE_EXPECTED:-0}" = "1" ]; then
    cp "$WORK/$name.sum" "$EXP/$name.txt"
  fi
  if [ ! -f "$EXP/$name.txt" ]; then
    bad "$name: no expected list at expected/$name.txt"
    return
  fi
  if diff "$EXP/$name.txt" "$WORK/$name.sum" > "$WORK/$name.diff"; then
    ok "$name: findings match the expected list"
  else
    bad "$name: findings differ from expected/$name.txt ('<' expected, '>' got)"
    sed 's/^/      /' "$WORK/$name.diff"
  fi
}

count() { grep -c "$1" "$2" || true; }

# snapshot <repo name>: every file's checksum, plus the git index
snapshot() {
  (
    cd "$WORK/$1" || exit 1
    find . -path ./.git -prune -o \( -type f -o -type l \) -print | sort | while IFS= read -r f; do
      if [ -L "$f" ]; then printf 'link %s\n' "$f"; else cksum "$f"; fi
    done
    cksum .git/index
  )
}

# Pieces of key-shaped strings. Joined only at test time.
A16=ABCDEFGHIJKLMNOP
L36=abcdefghijklmnopqrstuvwxyz0123456789
FAKE_AWS="AK""IA$A16"

gen_dirty() {
  local d=$WORK/$1
  {
    printf '# Written by tests/run.sh. Invented strings in the shape of well-known keys.\n'
    printf 'BLOCK = "-----BEGIN %s KEY-----"\n' 'RSA PRIVATE'
    printf 'CLOUD_ID = "%s"\n' "$FAKE_AWS"
    printf 'FORGE = "%s%s%s"\n' 'gh' 'p_' "$L36"
    printf 'FORGE_FINE = "%s%s%s"\n' 'github_' 'pat_' "$L36"
    printf 'CHAT = "%s%s%s"\n' 'xo' 'xb-' '1234567890-abcdef'
    printf 'MODEL = "%s%s"\n' 's' "k-$L36"
    printf 'PAY = "%s%s%s"\n' 'sk_' 'live_' "$L36"
    printf 'MAPS = "%s%s%s"\n' 'AI' 'za' "$L36"
    printf 'WEB = "%s%s.%s%s.sig"\n' 'ey' 'Jhbgcioijiuzi1nij9' 'ey' 'Jzdwiioiixmjm0nty3'
    printf '# Ordinary-looking machine paths.\n'
    printf 'HOME_DIR = "%s%s"\n' '/ho' 'me/sam/notes'
    printf 'TOOL_DIR = "%s%s"\n' '/op' 't/acme/bin'
    printf 'SHARE_DIR = "%s%s"\n' '/sr' 'v/acme/data'
  } > "$d/notes/generated_shapes.py"
  printf 'zorbleflux\nqx-never-used\n' > "$d/.private-terms"
}

gen_clean() {
  local d=$WORK/$1
  {
    printf '# Written by tests/run.sh. Near misses: none of these is key-shaped.\n'
    printf 'BLOCK = "-----BEGIN %s KEY-----"\n' 'PUBLIC'
    printf 'CLOUD_ID = "%s%s"\n' 'AK' 'IA12345'
    printf 'FORGE = "%s%s%s"\n' 'gh' 'p_' 'tooshort'
    printf 'FORGE_FINE = "%s%s%s"\n' 'github_' 'pat_' 'short'
    printf 'CHAT = "%s%s%s"\n' 'xo' 'xb-' '123'
    printf 'MODEL = "%s%s"\n' 's' 'k-tiny'
    printf 'PAY = "%s%s%s"\n' 'sk_' 'live_' 'abc'
    printf 'MAPS = "%s%s%s"\n' 'AI' 'za' 'short'
    printf 'WEB = "%s%s"\n' 'ey' 'Jonly'
  } > "$d/notes/generated_near_misses.py"
  printf 'zorbleflux\n' > "$d/.private-terms"
}

# --- 1. clean-tool: every check must stay silent, with the packs off and on --
copy clean-tool clean
gen_clean clean
repo clean
snapshot clean > "$WORK/clean.before"
run_case clean-tool clean none
run_case clean-tool-all-packs clean all
snapshot clean > "$WORK/clean.after"
for c in clean-tool clean-tool-all-packs; do
  if [ -f "$WORK/$c.out" ] && [ "$(count '^FINDING' "$WORK/$c.out")" = "0" ]; then
    ok "$c: no findings at all"
  else
    bad "$c: the clean fixture produced findings"
  fi
done
if diff "$WORK/clean.before" "$WORK/clean.after" > /dev/null; then
  ok "read-only: the scanned project and its git index are unchanged"
else
  bad "read-only: the scan changed something in the project"
fi
if grep -q 'not-checked.*no SQL migrations found' "$WORK/clean-tool-all-packs.out" 2>/dev/null; then
  ok "no SQL migrations: the table checks say not-checked, not clean"
else
  bad "no SQL migrations: expected the table checks to say not-checked"
fi

# --- 2. dirty-tool: one planted defect per core check ------------------------
copy dirty-tool dirty
gen_dirty dirty
repo dirty
run_case dirty-tool dirty none

# Masking: no full secret-shaped value and no private word may be printed.
leak=0
# shellcheck disable=SC2016
for s in "notreal-invented-token-000111" "notrealpw123" "notreal0invented0value0001" "$FAKE_AWS" "$L36" "zorbleflux" \
  'notreal(invented)pw77' '$notreal_invented_88' 'notrealcachepw9' 'notreal(old)pw55' 'notrealpw_ends_paren_7('; do
  if grep -q -F -- "$s" "$WORK/dirty-tool.out" 2>/dev/null; then
    leak=1
    printf '      printed in full: a value starting %s\n' "$(printf '%s' "$s" | cut -c 1-4)"
  fi
done
# Placeholders and function calls hold no secret and must stay readable.
# shellcheck disable=SC2016
for s in 'token=${SYNC_TOKEN_2}' 'token=$SYNC_TOKEN_2' 'api_key = "<paste-key-here>"' 'token = "{{ vault_token }}"' 'password = load_password2('; do
  if ! grep -q -F -- "$s" "$WORK/dirty-tool.out" 2>/dev/null; then
    leak=1
    printf '      hidden, but it should be readable: %s\n' "$s"
  fi
done
if [ "$leak" -eq 0 ] && grep -q -F -- 'no****' "$WORK/dirty-tool.out" 2>/dev/null; then
  ok "masking: secret-shaped values and private words are hidden, placeholders stay readable"
else
  bad "masking: a value was printed in full, or a placeholder was hidden"
fi

# --- 3. data-app: correct tables next to planted pack defects ----------------
copy data-app data
repo data
run_case data-app data all

# The correct part alone: remove the files that carry the planted defects.
copy data-app data-good
rm -r "$WORK/data-good/migrations/002_orders.sql" "$WORK/data-good/app/routes" \
  "$WORK/data-good/app/web" "$WORK/data-good/scripts/reset-db.sh" "$WORK/data-good/compose.dev.yml"
printf '# Operations\n\nBackup: the host takes a nightly dump.\nRestore: load the dump with the owner role, then run the migrations.\n' \
  > "$WORK/data-good/docs/operations.md"
repo data-good
run_case data-app-correct-part data-good all
if [ -f "$WORK/data-app-correct-part.out" ] && [ "$(count '^FINDING' "$WORK/data-app-correct-part.out")" = "0" ]; then
  ok "data-app-correct-part: no findings at all"
else
  bad "data-app-correct-part: the correct part of data-app produced findings"
fi

# --- 4. drifted-app: the readiness file says no customer data ----------------
copy drifted-app drifted
repo drifted
run_case drifted-app drifted hosted
if grep -q "^HINT	customer-data	migrations/" "$WORK/drifted-app.out" 2>/dev/null \
  && grep -q "^CHECK	table-no-org	off" "$WORK/drifted-app.out" 2>/dev/null; then
  ok "drifted-app: with the pack off, the scan still shows the sign of customer data"
else
  bad "drifted-app: expected a customer-data HINT while the pack is off"
fi

# --- 5. a project with the basics removed ------------------------------------
copy clean-tool stripped
rm -r "$WORK/stripped/README.md" "$WORK/stripped/LICENSE" "$WORK/stripped/.env.example" \
  "$WORK/stripped/tests" "$WORK/stripped/.github" "$WORK/stripped/uv.lock" "$WORK/stripped/.gitignore"
repo stripped
run_case stripped-tool stripped none

# --- 6. a project the scan only half understands ------------------------------
# Another CI system, migrations in a tool's own format, loose requirements.
copy clean-tool odd
rm -r "$WORK/odd/.github" "$WORK/odd/uv.lock"
printf 'test:\n  script: pytest\n' > "$WORK/odd/.gitlab-ci.yml"
printf 'click>=8.1\n' > "$WORK/odd/requirements.txt"
mkdir -p "$WORK/odd/migrations/versions"
printf 'def upgrade(op, sa):\n    op.create_table("things", sa.Column("id", sa.Integer))\n' \
  > "$WORK/odd/migrations/versions/001_things.py"
repo odd
run_case odd-tool odd all
if grep -q "^CHECK	ci-runner	not-checked	.*not GitHub Actions" "$WORK/odd-tool.out" 2>/dev/null \
  && grep -q "^CHECK	table-no-org	not-checked	.*tool's own format" "$WORK/odd-tool.out" 2>/dev/null; then
  ok "odd-tool: checks that cannot read the project say not-checked, with the reason"
else
  bad "odd-tool: expected not-checked for the CI and table checks"
fi

# --- 7. the cap: more than 50 findings in one check --------------------------
copy clean-tool many
i=0
while [ "$i" -lt 60 ]; do
  i=$((i + 1))
  printf 'DIR_%s = "/Users/sam/folder-%s"\n' "$i" "$i"
done > "$WORK/many/notes/many_paths.py"
repo many
bash "$SCAN" "$WORK/many" --secret-scanner builtin > "$WORK/many.out" 2> /dev/null
shown=$(count '^FINDING	hard-path' "$WORK/many.out")
if [ "$shown" = "50" ] && grep -q "^CHECK	hard-path	ran	60	50	showing the first 50 of 60" "$WORK/many.out"; then
  ok "cap: 50 findings printed, true total of 60 reported"
else
  bad "cap: expected 50 printed and a total of 60, got $shown printed"
fi

# A project that declares no dependencies needs no lock file.
copy clean-tool bare
rm "$WORK/bare/pyproject.toml" "$WORK/bare/uv.lock"
repo bare
bash "$SCAN" "$WORK/bare" --secret-scanner builtin > "$WORK/bare.out" 2> /dev/null
if grep -q "^CHECK	files-present	ran	0	0	no dependency manifest found" "$WORK/bare.out"; then
  ok "no dependencies declared: no lock file is asked for"
else
  bad "no dependencies declared: files-present should stay silent"
fi

# --- file names that look like options or assignments --------------------------
# A scanned repo is not trusted. Names starting with "-" or holding "=" must
# be read as files, give the same findings as ordinary names, and write nothing.
# build_names <repo> <dash> <eq>: the same small project, with "-" and "="
# in the names (dash="-", eq="=") or without (both empty).
build_names() {
  local d=$WORK/$1 dash=$2 eq=$3
  mkdir -p "$d/${dash}e" "$d/${dash}r" "$d/.github/workflows"
  printf 'DATABASE_URL=postgres://app:change-me@localhost/app\n' > "$d/${dash}e/.env.example"
  printf 'click>=8.1\n' > "$d/${dash}r/requirements.txt"
  printf 'import os\nA = os.environ["DATABASE_URL"]\nB = os.environ["UNDOCUMENTED_ONE"]\n' > "$d/app.py"
  printf 'DATA = "/Users/sam/data"\n' > "$d/${dash}n"
  printf 'CREATE TABLE first_things (id uuid PRIMARY KEY);\n' > "$d/${dash}f.sql"
  printf 'CREATE TABLE second_things (id uuid PRIMARY KEY);\n' > "$d/x${eq}1.sql"
  printf 'name: ci\non: [push]\njobs:\n  test:\n    runs-on: self-hosted\n    steps:\n      - uses: actions/checkout@v4\n' \
    > "$d/.github/workflows/a${eq}b.yml"
  printf '# names\n' > "$d/README.md"
  repo "$1"
}
build_names names-odd - =
build_names names-plain "" ""
mkdir "$WORK/empty-cwd"
snapshot names-odd > "$WORK/names.before"
(cd "$WORK/empty-cwd" && bash "$SCAN" "$WORK/names-odd" --packs all --secret-scanner builtin > "$WORK/names-odd.out" 2> "$WORK/names-odd.err")
rc=$?
snapshot names-odd > "$WORK/names.after"
bash "$SCAN" "$WORK/names-plain" --packs all --secret-scanner builtin > "$WORK/names-plain.out" 2> /dev/null
# the odd names, rewritten to their plain twins, must give the same lines
summary "$WORK/names-odd.out" | sed -e 's#-e/#e/#g' -e 's#-r/#r/#g' -e 's#	-n	#	n	#' -e 's#	-f\.sql	#	f.sql	#' -e 's#x=1\.sql#x1.sql#g' -e 's#a=b\.yml#ab.yml#g' > "$WORK/names-odd.sum"
summary "$WORK/names-plain.out" > "$WORK/names-plain.sum"
if [ "$rc" -eq 0 ] && [ "$(count '^FINDING' "$WORK/names-plain.out")" -ge 6 ] \
  && grep -q "second_things" "$WORK/names-plain.out" \
  && diff "$WORK/names-plain.sum" "$WORK/names-odd.sum" > "$WORK/names.diff"; then
  ok "odd file names: names starting with - or holding = give the same findings as plain names"
else
  bad "odd file names: exit status $rc, or findings differ from the plainly named twin ('<' plain, '>' odd)"
  [ -f "$WORK/names.diff" ] && sed 's/^/      /' "$WORK/names.diff"
fi
if diff "$WORK/names.before" "$WORK/names.after" > /dev/null && [ -z "$(ls -A "$WORK/empty-cwd")" ]; then
  ok "odd file names: nothing was written in the project or in the folder the scan was run from"
else
  bad "odd file names: the scan wrote a file outside its temp folder"
fi

# --- 8. when the scan cannot run, it says so with exit status 2 ---------------
mkdir "$WORK/plain"
GIT_CEILING_DIRECTORIES="$WORK" bash "$SCAN" "$WORK/plain" > "$WORK/plain.out" 2> /dev/null
rc=$?
if [ "$rc" -eq 2 ] && grep -q '^ERROR' "$WORK/plain.out"; then ok "not a git repo: exit status 2"; else bad "not a git repo: exit status $rc, expected 2"; fi
bash "$SCAN" "$WORK/no-such-folder" > /dev/null 2>&1
rc=$?
if [ "$rc" -eq 2 ]; then ok "missing folder: exit status 2"; else bad "missing folder: exit status $rc, expected 2"; fi
bash "$SCAN" "$WORK/clean" --packs nonsense > /dev/null 2>&1
rc=$?
if [ "$rc" -eq 2 ]; then ok "unknown pack name: exit status 2"; else bad "unknown pack name: exit status $rc, expected 2"; fi

# --- 9. the scanner the scan says it used -------------------------------------
if grep -q "^INFO	secret-scanner	built-in list" "$WORK/clean-tool.out" 2>/dev/null; then
  ok "secret scanner: the output names the one that was used"
else
  bad "secret scanner: the output does not say which scanner was used"
fi

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
