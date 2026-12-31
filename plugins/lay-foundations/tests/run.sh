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
# What is planted where is written down in tests/FIXTURES.md, never inside a
# fixture: a fixture reads like a real project.
#
# The failure paths are tested with fake tools (a fake git, awk or
# detect-secrets placed first on PATH), written at test time into the temp
# folder.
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
    $1 == "CHECK" || $1 == "SKIPPED" { print $1 "\t" $2 "\t" $3 "\t" $4 }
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
  'notreal(invented)pw77' '$notreal_invented_88' 'notrealcachepw9' 'notreal(old)pw55' 'notrealpw_ends_paren_7(' \
  'notrealbearervalue12345' 'notrealhookvalue9' 'notrealquerykey88' 'notrealdsnkeyvalue77' 'notrealpgpassword' 'notreal@pw:9/x' 'pw:9/x' \
  'notrealpwafterword1' 'notrealq77'; do
  if grep -q -F -- "$s" "$WORK/dirty-tool.out" 2>/dev/null; then
    leak=1
    printf '      printed in full: a value starting %s\n' "$(printf '%s' "$s" | cut -c 1-4)"
  fi
done
# Placeholders and function calls hold no secret and must stay readable.
# shellcheck disable=SC2016
for s in 'token=${SYNC_TOKEN_2}' 'token=$SYNC_TOKEN_2' 'api_key = "<paste-key-here>"' 'token = "{{ vault_token }}"' 'password = load_password2(' \
  'Basic authentication' 'key=<your-key>&page=3' 'https://hooks.acme-internal.io/****' 'Bearer ****' 'key=****&page=2' \
  'https://no****@errors.acme-internal.io/42' 'PGPASSWORD=no****' 'postgres://notes:****@db.acme-internal.io/notes' \
  'https://mirror.[private word]-internal.io/notes' 'https://people.acme-internal.io:8443/staff/sam@acme'; do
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
rm -r "$WORK/data-good/migrations/002_orders.sql" "$WORK/data-good/migrations/003_shipping.sql" \
  "$WORK/data-good/migrations/004_returns.sql" "$WORK/data-good/migrations/005_tags.sql" \
  "$WORK/data-good/migrations/006_couriers.sql" "$WORK/data-good/migrations/007_depots.sql" "$WORK/data-good/app/routes" \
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
if [ "$shown" = "50" ] && grep -q "^CHECK	hard-path	ran	60	50	showing 50 of 60" "$WORK/many.out" \
  && grep -q "^COUNT	hard-path	notes	60$" "$WORK/many.out"; then
  ok "cap: 50 findings printed, true total of 60 reported (one file holds them all, so it fills the list)"
else
  bad "cap: expected 50 printed and a total of 60, got $shown printed"
fi

# Which 50 are shown when there are thousands. A generated repo: a little
# application code, and far more in deploy files, docs, tests, a dot-folder
# and a baseline file. File-name order would show only the dot-folder.
mkdir -p "$WORK/big/.tooling" "$WORK/big/docs" "$WORK/big/app" "$WORK/big/services" "$WORK/big/tests" "$WORK/big/deploy" "$WORK/big/infra"
(
  cd "$WORK/big" || exit 1
  awk 'BEGIN {
    # folder, files, lines in each
    spec[1] = ".tooling 4 100 py"; spec[2] = "docs 4 100 md"; spec[3] = "tests 4 100 py"
    spec[4] = "deploy 5 80 sh"; spec[5] = "infra 5 80 sh"; spec[6] = "app 4 5 py"; spec[7] = "services 2 5 py"
    for (k = 1; k <= 7; k++) {
      split(spec[k], a, " ")
      for (f = 1; f <= a[2]; f++) {
        fn = a[1] "/part_" f "." a[4]
        for (l = 1; l <= a[3]; l++) print "DIR_" l "=\"/Users/sam/" a[1] "-" f "-" l "\"" > fn
        close(fn)
      }
    }
    for (l = 1; l <= 70; l++) print "\"/Users/sam/base-" l "\"" > ".secrets.baseline"
  }'
)
repo big
bash "$SCAN" "$WORK/big" --secret-scanner builtin > "$WORK/big.out" 2> /dev/null
bash "$SCAN" "$WORK/big" --secret-scanner builtin > "$WORK/big2.out" 2> /dev/null
grep "^FINDING	hard-path" "$WORK/big.out" | cut -f 3 > "$WORK/big.files"
in_top() { grep -c "^$1/" "$WORK/big.files" || true; }
if grep -q "^CHECK	hard-path	ran	2100	50	showing 50 of 2100" "$WORK/big.out" \
  && [ "$(in_top app)" = "20" ] && [ "$(in_top services)" = "10" ] \
  && [ "$(in_top '\.tooling')" = "0" ] && [ "$(in_top docs)" = "0" ] && [ "$(in_top tests)" = "0" ] \
  && [ "$(grep -c 'secrets.baseline' "$WORK/big.files" || true)" = "0" ] \
  && [ "$(head -n 1 "$WORK/big.files" | cut -d / -f 1)" = "app" ]; then
  ok "which 50: all the application code is shown first; docs, tests, the dot-folder and the baseline file wait"
else
  bad "which 50: expected the 30 application-code findings first and none from docs, tests, dot-folders or baseline files"
fi
if [ "$(in_top deploy)" = "10" ] && [ "$(in_top infra)" = "10" ]; then
  ok "which 50: the remaining places are shared between the top-level folders of the next kind"
else
  bad "which 50: expected 10 from deploy and 10 from infra, got $(in_top deploy) and $(in_top infra)"
fi
most=$(sort "$WORK/big.files" | uniq -c | sort -rn | head -n 1 | awk '{ print $1 }')
if [ "$most" = "5" ]; then
  ok "which 50: no single file has more than 5 of the places"
else
  bad "which 50: one file has $most of the 50 places"
fi
sum=$(awk -F '\t' '$1 == "COUNT" && $2 == "hard-path" { n += $4 } END { print n + 0 }' "$WORK/big.out")
if [ "$sum" = "2100" ] && grep -q "^COUNT	hard-path	.tooling	400$" "$WORK/big.out" \
  && grep -q "^COUNT	hard-path	(repo root)	70$" "$WORK/big.out" && grep -q "^COUNT	hard-path	app	20$" "$WORK/big.out"; then
  ok "which 50: the COUNT lines cover every finding and add up to the total"
else
  bad "which 50: the COUNT lines add up to $sum, expected 2100"
fi
if cmp -s "$WORK/big.out" "$WORK/big2.out"; then
  ok "which 50: two runs give the same output"
else
  bad "which 50: two runs on the same repo gave different output"
fi

# --- a database started in CI, in each of the ways the scan knows ----------------
# ci_repo <name>: a repo with one SQL migration; the workflow's run steps are
# read from stdin.
ci_repo() {
  local d=$WORK/$1
  mkdir -p "$d/migrations" "$d/.github/workflows"
  printf 'CREATE TABLE things (id uuid PRIMARY KEY);\n' > "$d/migrations/001.sql"
  {
    printf 'name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n'
    cat
  } > "$d/.github/workflows/ci.yml"
  printf '# ci\n' > "$d/README.md"
  repo "$1"
  bash "$SCAN" "$d" --secret-scanner builtin > "$WORK/$1.out" 2> /dev/null
}
no_db() { grep -q "^FINDING	ci-runner	.*found no sign that a CI job starts a database" "$WORK/$1.out"; }
STEPS='    steps:\n      - uses: actions/checkout@v4\n'
# wf <text>: the usual first steps, then the given text (a printf format)
wf() {
  # shellcheck disable=SC2059  # the text holds \n escapes on purpose
  printf "$STEPS$1"
}
{ printf '    services:\n      db:\n        image: postgres:16\n'; wf '      - run: make test\n'; } | ci_repo ci-services
wf '      - run: docker run -d -p 5432:5432 postgres:16\n' | ci_repo ci-run
wf '      - run: |\n          docker run -d \\\n            --name db \\\n            -e POSTGRES_PASSWORD=ci-only \\\n            ghcr.io/example/postgres:16\n' | ci_repo ci-run-continued
wf '      - run: docker compose -f compose.ci.yml up -d\n' | ci_repo ci-compose
wf '      - run: sudo apt-get install -y postgresql\n' | ci_repo ci-package
wf '      - run: sudo systemctl start postgresql\n' | ci_repo ci-service
n=0
for c in ci-services ci-run ci-run-continued ci-compose ci-package ci-service; do
  if no_db "$c"; then printf '      not recognised: %s\n' "$c"; else n=$((n + 1)); fi
done
if [ "$n" -eq 6 ]; then
  ok "CI database: a services image, docker run (one line and continued), compose up, a package and a service are each recognised"
else
  bad "CI database: only $n of 6 ways of starting a database were recognised"
fi
# near misses, each alone: none of them starts a database
n=0
i=0
for step in 'docker run --rm alpine sh -c "echo no-postgres-here"' 'docker compose -f compose.ci.yml config' \
  'sudo apt-get install -y postgresql-client' 'sudo systemctl start nginx' 'echo "image: redis:7"' \
  'docker build -t app . \\\n            && echo postgres' '# docker run -d postgres:16'; do
  i=$((i + 1))
  wf "      - run: |\n          $step\n" | ci_repo "ci-miss-$i"
  if no_db "ci-miss-$i"; then n=$((n + 1)); else printf '      wrongly taken as a database: near miss %s\n' "$i"; fi
done
if [ "$n" -eq 7 ]; then
  ok "CI database: seven near misses are each still reported as no sign of a database"
else
  bad "CI database: only $n of 7 near misses stayed reported"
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

# --- names with a quote, a backslash, a tab or a newline ------------------------
mkdir "$WORK/names-quote"
printf 'CREATE TABLE notes_q (id uuid PRIMARY KEY);\n' > "$WORK/names-quote/a\"b.sql"
printf 'CREATE TABLE notes_r (id uuid PRIMARY KEY);\n' > "$WORK/names-quote/c\\d.sql"
printf 'x\n' > "$WORK/names-quote/de\"ploy.pem"
printf 'DATA = "/Users/sam/quoted"\n' > "$WORK/names-quote/e\"f.py"
printf 'DATA = "/Users/sam/hidden"\n' > "$WORK/names-quote/$(printf 'new\nline.py')"
printf '# names\n' > "$WORK/names-quote/README.md"
repo names-quote
bash "$SCAN" "$WORK/names-quote" --packs customer-data --secret-scanner builtin < /dev/null > "$WORK/names-quote.out" 2> /dev/null
rc=$?
if [ "$rc" -eq 0 ] && grep -q "^FINDING	table-no-org	a\"b.sql	1	" "$WORK/names-quote.out" \
  && grep -q "^FINDING	table-no-org	c\\\\d.sql	1	" "$WORK/names-quote.out" \
  && grep -q "^FINDING	secret-file	de\"ploy.pem	" "$WORK/names-quote.out" \
  && grep -q "^FINDING	hard-path	e\"f.py	1	" "$WORK/names-quote.out"; then
  ok "odd file names: files with a quote or a backslash in the name are read"
else
  bad "odd file names: a file with a quote or backslash in its name was not read (exit status $rc)"
fi
if grep -q "^SKIPPED	odd-file-names	1	" "$WORK/names-quote.out"; then
  ok "odd file names: a name with a newline is reported as not scanned"
else
  bad "odd file names: expected a SKIPPED odd-file-names line for the name with a newline"
fi

# --- tables with no organisation column: the checks that skip them say so -------
# "skipall": every table lacks the column. "skipsome": one table of three does
# (and tables that never count, such as the migration ledger, are left out).
mkdir -p "$WORK/skipall/migrations" "$WORK/skipsome/migrations"
printf 'CREATE TABLE people (id bigserial PRIMARY KEY, email text UNIQUE);\nCREATE TABLE visits (id bigserial PRIMARY KEY);\n' \
  > "$WORK/skipall/migrations/001.sql"
{
  printf 'CREATE TABLE people (id bigserial PRIMARY KEY, email text UNIQUE);\n'
  for t in things others; do
    printf 'CREATE TABLE %s (id uuid PRIMARY KEY, org_id uuid NOT NULL);\n' "$t"
    printf 'ALTER TABLE %s ENABLE ROW LEVEL SECURITY;\nALTER TABLE %s FORCE ROW LEVEL SECURITY;\n' "$t" "$t"
  done
  printf 'CREATE TABLE organisations (id uuid PRIMARY KEY);\nCREATE TABLE schema_migrations (version text);\n'
  printf 'CREATE TABLE gone (id serial PRIMARY KEY);\nDROP TABLE gone;\n'
} > "$WORK/skipsome/migrations/001.sql"
for d in skipall skipsome; do
  printf '# sql\n' > "$WORK/$d/README.md"
  repo "$d"
  bash "$SCAN" "$WORK/$d" --packs customer-data --secret-scanner builtin > "$WORK/$d.out" 2> /dev/null
done
n=0
for c in no-row-security unique-no-org counting-id; do
  grep -q "^CHECK	$c	not-checked	0	0	all 2 tables were skipped" "$WORK/skipall.out" && n=$((n + 1))
done
if [ "$n" -eq 3 ] && grep -q "^CHECK	table-no-org	ran	2	2	read as Postgres" "$WORK/skipall.out"; then
  ok "skipped tables: when every table lacks an organisation column, the three checks that need one say not-checked"
else
  bad "skipped tables: expected three not-checked checks naming 2 skipped tables, got $n"
fi
n=0
for c in no-row-security unique-no-org counting-id; do
  grep -q "^CHECK	$c	ran	0	0	1 of 3 tables was skipped" "$WORK/skipsome.out" && n=$((n + 1))
done
if [ "$n" -eq 3 ] && grep -q "^CHECK	table-no-org	ran	1	1	read as Postgres" "$WORK/skipsome.out"; then
  ok "skipped tables: when some tables lack an organisation column, the note says how many were skipped"
else
  bad "skipped tables: expected three notes saying 1 of 3 tables was skipped, got $n"
fi

# --- SQL the reader cannot follow is reported, never passed over ----------------
mkdir -p "$WORK/sqlback/migrations"
printf 'CREATE TABLE things (id uuid PRIMARY KEY, org_id uuid NOT NULL);\nALTER TABLE things ENABLE ROW LEVEL SECURITY;\nALTER TABLE things FORCE ROW LEVEL SECURITY;\n' \
  > "$WORK/sqlback/migrations/001_ok.sql"
printf "DO \$\$ BEGIN EXECUTE 'CREATE TABLE made_in_code (id serial)'; END \$\$;\n" > "$WORK/sqlback/migrations/002_in_code.sql"
printf 'CREATE TABLE IF NOT EXISTS\nSELECT 1 INTO TEMP x; create  table' > "$WORK/sqlback/migrations/003_broken.sql"
{
  printf 'CREATE TABLE wide (id uuid PRIMARY KEY'
  i=0
  while [ "$i" -lt 12000 ]; do i=$((i + 1)); printf ', column_number_%s text' "$i"; done
  printf ');\n'
} > "$WORK/sqlback/migrations/004_long_statement.sql"
{
  printf 'CREATE TABLE big_load (id uuid PRIMARY KEY);\n'
  awk 'BEGIN { for (i = 0; i < 125001; i++) print "INSERT INTO big_load VALUES (gen_random_uuid()); -- padding padding padding padding padding" }'
} > "$WORK/sqlback/migrations/005_too_large.sql"
printf '# sql\n' > "$WORK/sqlback/README.md"
repo sqlback
bash "$SCAN" "$WORK/sqlback" --packs customer-data --secret-scanner builtin > "$WORK/sqlback.out" 2> /dev/null
if grep -q "^CHECK	table-no-org	partly-checked	" "$WORK/sqlback.out" && grep -q "^SKIPPED	sql-files	4	" "$WORK/sqlback.out" \
  && grep -q "^CHECK	no-row-security	partly-checked	" "$WORK/sqlback.out"; then
  ok "SQL backstop: four files the reader cannot follow are reported, and the table checks say partly-checked"
else
  bad "SQL backstop: expected partly-checked and SKIPPED sql-files 4"
  grep -E "^(SKIPPED|CHECK	table-no-org)" "$WORK/sqlback.out" | sed 's/^/      /'
fi
for f in 002_in_code 003_broken 004_long_statement 005_too_large; do
  if awk -F '\t' '$1 == "SKIPPED" && $2 == "sql-files"' "$WORK/sqlback.out" | grep -q "$f" \
    || { [ "$f" = "004_long_statement" ] && grep -q "^SKIPPED	sql-files	.*and 1 more" "$WORK/sqlback.out"; }; then :; else
    bad "SQL backstop: $f.sql is not named in the SKIPPED line"
  fi
done
if grep -q "^FINDING	table-no-org	.*table select " "$WORK/sqlback.out"; then
  bad "SQL backstop: a broken statement was reported as a table"
else
  ok "SQL backstop: a broken statement is not reported as a table"
fi

# --- a project's .gitattributes cannot hide text from the scan -----------------
mkdir "$WORK/attrs"
printf '*.py -diff\nconf.txt binary\n*.dat binary\n' > "$WORK/attrs/.gitattributes"
printf 'DIR = "/Users/sam/data"\n' > "$WORK/attrs/a.py"
printf 'dir=/Users/sam/other\n' > "$WORK/attrs/conf.txt"
printf 'x\000y /Users/sam/bin\n' > "$WORK/attrs/real.bin"
printf 'x\000y /Users/sam/bin2\n' > "$WORK/attrs/marked.dat"
printf 'Backups run nightly. To restore, load the latest dump.\n' > "$WORK/attrs/ops.txt"
printf 'ops.txt -diff\n' >> "$WORK/attrs/.gitattributes"
printf '# attrs\n' > "$WORK/attrs/README.md"
repo attrs
bash "$SCAN" "$WORK/attrs" --packs hosted --secret-scanner builtin > "$WORK/attrs.out" 2> /dev/null
if grep -q "^FINDING	hard-path	a.py	1	" "$WORK/attrs.out" && grep -q "^FINDING	hard-path	conf.txt	1	" "$WORK/attrs.out" \
  && grep -q "^CHECK	hard-path	ran	2	" "$WORK/attrs.out" && grep -q "^CHECK	no-backup-doc	ran	0	" "$WORK/attrs.out"; then
  ok "attributes: text files marked as binary by the project are searched anyway"
else
  bad "attributes: a text file marked as binary by .gitattributes was not searched"
fi
if grep -q "^SKIPPED	binary-files	2	" "$WORK/attrs.out"; then
  ok "attributes: files that really are binary are counted and reported"
else
  bad "attributes: expected SKIPPED binary-files 2"
fi

# --- nothing tracked, and files git does not track ------------------------------
mkdir "$WORK/untracked"
(cd "$WORK/untracked" && git -c init.defaultBranch=main init -q .)
printf 'DIR = "/Users/sam/data"\n' > "$WORK/untracked/a.py"
bash "$SCAN" "$WORK/untracked" --secret-scanner builtin > "$WORK/untracked.out" 2> /dev/null
rc=$?
if [ "$rc" -eq 2 ] && grep -q "^ERROR	nothing to check" "$WORK/untracked.out" && ! grep -q "^DONE" "$WORK/untracked.out" \
  && ! grep -q "^CHECK" "$WORK/untracked.out" && grep -q "^SKIPPED	untracked-files	1	" "$WORK/untracked.out"; then
  ok "nothing tracked: exit status 2 and 'nothing to check', not a clean report"
else
  bad "nothing tracked: exit status $rc; expected 2, an ERROR line, no CHECK and no DONE line"
fi
copy clean-tool untracked2
repo untracked2
printf 'DIR = "/Users/sam/data"\n' > "$WORK/untracked2/new_one.py"
printf 'x\n' > "$WORK/untracked2/new_two.txt"
printf 'x\n' > "$WORK/untracked2/notes.txt"
bash "$SCAN" "$WORK/untracked2" --secret-scanner builtin > "$WORK/untracked2.out" 2> /dev/null
if grep -q "^SKIPPED	untracked-files	2	" "$WORK/untracked2.out" && tail -n 1 "$WORK/untracked2.out" | grep -q "^DONE	0	[0-9]*	1$"; then
  ok "untracked files: counted and reported as not scanned (ignored files are left out)"
else
  bad "untracked files: expected SKIPPED untracked-files 2 and a DONE line that counts it"
fi
# a tracked file flagged skip-worktree is passed over by git grep: say so
copy clean-tool sparse
printf 'DIR = "/Users/sam/data"\n' > "$WORK/sparse/notes/local_paths.py"
repo sparse
(cd "$WORK/sparse" && git update-index --skip-worktree notes/local_paths.py)
bash "$SCAN" "$WORK/sparse" --secret-scanner builtin > "$WORK/sparse.out" 2> /dev/null
if grep -q "^SKIPPED	sparse-files	1	" "$WORK/sparse.out" || grep -q "^FINDING	hard-path	notes/local_paths.py" "$WORK/sparse.out"; then
  ok "skip-worktree: a file git was told to leave out is reported as not searched"
else
  bad "skip-worktree: a flagged file was passed over without a word"
fi
if tail -n 1 "$WORK/clean-tool.out" | grep -q "^DONE	0	" && tail -n 1 "$WORK/dirty-tool.out" | grep -q "^DONE	[1-9]"; then
  ok "last line: a finished scan ends with a DONE line"
else
  bad "last line: a finished scan must end with a DONE line"
fi
bash "$SCAN" "$WORK/untracked2" --info > "$WORK/info.out" 2> /dev/null
if grep -q "^INFO	branch	" "$WORK/info.out" && grep -q "^INFO	tracked-files	" "$WORK/info.out" \
  && grep -q "^SKIPPED	untracked-files	2	" "$WORK/info.out" && ! grep -q "^CHECK" "$WORK/info.out"; then
  ok "--info: prints the project facts and runs no check"
else
  bad "--info: expected INFO and SKIPPED lines and no CHECK line"
fi

# --- the private word list in .overlay/ -----------------------------------------
copy clean-tool terms-overlay
mkdir -p "$WORK/terms-overlay/.overlay"
printf 'zorbleflux\r\n\r\nqx-never-used\n' > "$WORK/terms-overlay/.overlay/.private-terms"
printf 'First written for the Zorbleflux team.\n' >> "$WORK/terms-overlay/README.md"
repo terms-overlay
bash "$SCAN" "$WORK/terms-overlay" --secret-scanner builtin > "$WORK/terms-overlay.out" 2> /dev/null
if grep -q "^FINDING	private-terms	README.md	[0-9]*	private word 1 (zo\*\*\*, 10 characters)" "$WORK/terms-overlay.out" \
  && grep -q "^CHECK	private-terms	ran	1	1	private words read from .overlay/.private-terms: 2;" "$WORK/terms-overlay.out" \
  && ! grep -q -i "zorbleflux" "$WORK/terms-overlay.out"; then
  ok "private words: the list in .overlay/ is used, and the word is not printed"
else
  bad "private words: the list in .overlay/.private-terms was not used, or a word was printed"
fi

# --- commands in the project's own git config must not run ----------------------
copy clean-tool gitcfg
mkdir "$WORK/marks" "$WORK/hooks"
for m in fsmonitor clean smudge textconv pager ssh hook; do
  # the filters and the pager must pass their input on; the others read none
  # shellcheck disable=SC2016  # the $1 is for the marker script, not for this one
  case "$m" in clean|smudge|pager) pass_on='cat' ;; textconv) pass_on='cat "$1"' ;; *) pass_on=':' ;; esac
  printf '#!/bin/sh\n: > "%s/marks/%s"\n%s\nexit 0\n' "$WORK" "$m" "$pass_on" > "$WORK/m-$m.sh"
  chmod +x "$WORK/m-$m.sh"
done
cp "$WORK/m-hook.sh" "$WORK/hooks/post-index-change"
printf '*.py filter=mark diff=mark\n' > "$WORK/gitcfg/.gitattributes"
repo gitcfg
(
  cd "$WORK/gitcfg" || exit 1
  git config core.fsmonitor "$WORK/m-fsmonitor.sh"
  git config filter.mark.clean "$WORK/m-clean.sh"
  git config filter.mark.smudge "$WORK/m-smudge.sh"
  git config diff.mark.textconv "$WORK/m-textconv.sh"
  git config core.pager "$WORK/m-pager.sh"
  git config core.sshCommand "$WORK/m-ssh.sh"
  git config core.hooksPath "$WORK/hooks"
  printf '\n# changed after it was added\n' >> notes/cli.py
  # same size, another time stamp: git has to read the file to compare it,
  # which is when it runs the clean filter
  touch -t 200001010000 notes/config.py
  git status < /dev/null > /dev/null 2>&1
)
if [ -f "$WORK/marks/clean" ] && [ -f "$WORK/marks/fsmonitor" ]; then
  rm -f "$WORK/marks"/*
  printf '\n# changed again\n' >> "$WORK/gitcfg/notes/cli.py"
  touch -t 200101010000 "$WORK/gitcfg/notes/config.py"
  bash "$SCAN" "$WORK/gitcfg" --packs all --secret-scanner builtin > "$WORK/gitcfg.out" 2> /dev/null
  rc=$?
  ran1=$(ls -A "$WORK/marks")
  bash "$SCAN" "$WORK/gitcfg" --info > "$WORK/gitcfg-info.out" 2> /dev/null
  ran2=$(ls -A "$WORK/marks")
  if [ "$rc" -eq 0 ] && [ -z "$ran1" ] && [ -z "$ran2" ] && grep -q "^INFO	changed-files	[1-9]" "$WORK/gitcfg-info.out"; then
    ok "git config: no command from the project's own git config ran (full scan and --info)"
  else
    bad "git config: a command from the project's git config ran: $(printf '%s %s' "$ran1" "$ran2" | tr '\n' ' ')"
  fi
else
  bad "git config: test setup is wrong, plain git did not run the fsmonitor and filter marker commands"
fi
# a GIT_DIR left in the environment must not send the scan to another repo
GIT_DIR="$WORK/dirty/.git" bash "$SCAN" "$WORK/clean" --secret-scanner builtin > "$WORK/gitdir.out" 2> /dev/null
if grep -q "^INFO	root	$WORK/clean\$" "$WORK/gitdir.out" && [ "$(count '^FINDING' "$WORK/gitdir.out")" = "0" ]; then
  ok "git config: a GIT_DIR in the environment does not redirect the scan"
else
  bad "git config: with GIT_DIR set, the scan read another repo"
fi
(cd "$WORK/gitcfg" && git config core.worktree "$WORK/clean")
bash "$SCAN" "$WORK/gitcfg" --secret-scanner builtin > "$WORK/gitcfg-wt.out" 2> /dev/null
rc=$?
if [ "$rc" -eq 2 ] && ! grep -q "^DONE" "$WORK/gitcfg-wt.out"; then
  ok "git config: a repo that points its work tree elsewhere is refused"
else
  bad "git config: expected exit status 2 for a repo with core.worktree set, got $rc"
fi

# --- a partial-clone setup must not make git fetch (and run a command) ----------
mkdir "$WORK/lazy"
printf '#!/bin/sh\n: > "%s/marks/uploadpack"\nexit 1\n' "$WORK" > "$WORK/m-uploadpack.sh"
chmod +x "$WORK/m-uploadpack.sh"
(
  cd "$WORK/lazy" || exit 1
  git -c init.defaultBranch=main init -q .
  printf 'x = 1\n' > a.py
  git add -A
  git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m one
  tree=$(git rev-parse 'HEAD^{tree}')
  rm -f ".git/objects/$(printf '%s' "$tree" | cut -c 1-2)/$(printf '%s' "$tree" | cut -c 3-)"
  git config extensions.partialClone origin
  git config remote.origin.promisor true
  git config remote.origin.partialclonefilter blob:none
  git config remote.origin.url "$WORK/no-such-remote"
  git config remote.origin.uploadpack "$WORK/m-uploadpack.sh"
  git status < /dev/null > /dev/null 2>&1
)
if [ -f "$WORK/marks/uploadpack" ]; then
  rm -f "$WORK/marks"/*
  bash "$SCAN" "$WORK/lazy" --secret-scanner builtin > "$WORK/lazy.out" 2> /dev/null
  bash "$SCAN" "$WORK/lazy" --info > /dev/null 2>&1
  if [ -z "$(ls -A "$WORK/marks")" ]; then
    ok "partial clone: git fetches nothing, so the remote's command does not run"
  else
    bad "partial clone: the scan made git fetch, and the remote's uploadpack command ran"
  fi
else
  bad "partial clone: test setup is wrong, plain git did not run the uploadpack marker command"
fi

# --- failure paths, with fake tools first on PATH -------------------------------
REAL_GIT=$(command -v git)
REAL_AWK=$(command -v awk)
export REAL_GIT REAL_AWK
mkdir "$WORK/fake-grep" "$WORK/fake-list" "$WORK/fake-kill" "$WORK/fake-awk" "$WORK/fake-ds" "$WORK/fake-ds-fail"
# a git whose content searches fail
cat > "$WORK/fake-grep/git" <<'FAKE'
#!/bin/sh
for a in "$@"; do
  if [ "$a" = "grep" ]; then
    case " $* " in *" -l "*) ;; *) echo "fatal: made to fail by the test" >&2; exit 128 ;; esac
  fi
done
exec "$REAL_GIT" "$@"
FAKE
# a git whose file-listing searches fail
cat > "$WORK/fake-list/git" <<'FAKE'
#!/bin/sh
for a in "$@"; do
  if [ "$a" = "grep" ]; then
    case " $* " in *" -l -z "*) echo "fatal: made to fail by the test" >&2; exit 128 ;; esac
  fi
done
exec "$REAL_GIT" "$@"
FAKE
# a git that stops the scan part way through
cat > "$WORK/fake-kill/git" <<'FAKE'
#!/bin/sh
case " $* " in *" -e /Users/"*|*"Users"*)
  for a in "$@"; do
    if [ "$a" = "grep" ]; then kill -TERM "$PPID"; sleep 1; fi
  done ;;
esac
exec "$REAL_GIT" "$@"
FAKE
# an awk that fails on the SQL reading step only
cat > "$WORK/fake-awk/awk" <<'FAKE'
#!/bin/sh
for a in "$@"; do
  case "$a" in *"function hasorgcol"*) cat > /dev/null; echo "awk: made to fail by the test" >&2; exit 2 ;; esac
done
exec "$REAL_AWK" "$@"
FAKE
# a detect-secrets that reports one finding and records how it was called
cat > "$WORK/fake-ds/detect-secrets" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$DS_ARGS_FILE"
# the real tool runs git itself, like this, to list the files
git rev-parse --show-toplevel > /dev/null 2>&1
git ls-files > /dev/null 2>&1
git status > /dev/null 2>&1
cat <<'JSON'
{
  "version": "0.0.0",
  "results": {
    "notes/cli.py": [
      {
        "type": "Made Up Kind",
        "filename": "notes/cli.py",
        "hashed_secret": "0000",
        "is_verified": false,
        "line_number": 7
      }
    ]
  }
}
JSON
FAKE
printf '#!/bin/sh\necho "made to fail by the test" >&2\nexit 1\n' > "$WORK/fake-ds-fail/detect-secrets"
chmod +x "$WORK"/fake-*/*

PATH="$WORK/fake-grep:$PATH" bash "$SCAN" "$WORK/dirty" --packs all --secret-scanner builtin > "$WORK/fake-grep.out" 2> /dev/null
rc=$?
n=0
for c in hard-path hard-host secret-shape env-undocumented outside-import overlay private-terms superuser-login scattered-permission direct-vendor-call; do
  grep -q "^CHECK	$c	not-checked	0	0	.*a search command failed" "$WORK/fake-grep.out" && n=$((n + 1))
done
if [ "$rc" -eq 0 ] && [ "$n" -eq 10 ] && ! grep -q "^FINDING	hard-" "$WORK/fake-grep.out" \
  && grep -q "^HINT	logins	-	-	not checked: a search command failed" "$WORK/fake-grep.out"; then
  ok "failing search: every check that searches file contents says not-checked"
else
  bad "failing search: expected 10 checks to say not-checked, got $n (exit status $rc)"
fi
PATH="$WORK/fake-list:$PATH" bash "$SCAN" "$WORK/dirty" --packs all --secret-scanner builtin > "$WORK/fake-list.out" 2> /dev/null
if grep -q "^CHECK	hard-path	not-checked	" "$WORK/fake-list.out" && grep -q "^CHECK	no-backup-doc	not-checked	" "$WORK/fake-list.out"; then
  ok "failing file listing: the content checks say not-checked"
else
  bad "failing file listing: expected hard-path and no-backup-doc to say not-checked"
fi
PATH="$WORK/fake-kill:$PATH" bash "$SCAN" "$WORK/dirty" --secret-scanner builtin > "$WORK/fake-kill.out" 2> /dev/null
rc=$?
if [ "$rc" -eq 2 ] && grep -q "^ERROR	the scan was interrupted" "$WORK/fake-kill.out" && ! grep -q "^DONE" "$WORK/fake-kill.out"; then
  ok "interrupted scan: exit status 2, an ERROR line and no DONE line"
else
  bad "interrupted scan: exit status $rc; expected 2, an ERROR line and no DONE line"
fi
PATH="$WORK/fake-awk:$PATH" bash "$SCAN" "$WORK/data" --packs all --secret-scanner builtin > "$WORK/fake-awk.out" 2> /dev/null
n=0
for c in table-no-org no-row-security unique-no-org counting-id; do
  grep -q "^CHECK	$c	not-checked	0	0	the SQL files could not be read" "$WORK/fake-awk.out" && n=$((n + 1))
done
if [ "$n" -eq 4 ] && grep -q "^CHECK	superuser-login	ran	" "$WORK/fake-awk.out"; then
  ok "failing SQL reading step: the four table checks say not-checked"
else
  bad "failing SQL reading step: expected the four table checks to say not-checked, got $n"
fi
DS_ARGS_FILE="$WORK/ds.args"
export DS_ARGS_FILE
: > "$DS_ARGS_FILE"
PATH="$WORK/fake-ds:$PATH" bash "$SCAN" "$WORK/clean" --secret-scanner auto > "$WORK/fake-ds.out" 2> /dev/null
if grep -q "^FINDING	secret-shape	notes/cli.py	7	Made Up Kind (found by detect-secrets, value not shown)" "$WORK/fake-ds.out" \
  && grep -q "^INFO	secret-scanner	detect-secrets, plus the built-in list" "$WORK/fake-ds.out"; then
  ok "detect-secrets: its findings are reported and the output names it"
else
  bad "detect-secrets: the finding from the (fake) scanner is missing"
fi
if [ "$(cat "$DS_ARGS_FILE")" = "scan --no-verify" ]; then
  ok "detect-secrets: called with --no-verify, so no found secret is sent anywhere"
else
  bad "detect-secrets: expected the arguments 'scan --no-verify', got '$(cat "$DS_ARGS_FILE")'"
fi
: > "$DS_ARGS_FILE"
PATH="$WORK/fake-ds:$PATH" bash "$SCAN" "$WORK/clean" --secret-scanner builtin > /dev/null 2>&1
if [ ! -s "$DS_ARGS_FILE" ]; then
  ok "detect-secrets: not called when the built-in list is asked for"
else
  bad "detect-secrets: called although --secret-scanner builtin was given"
fi
# a tool the scan starts runs git too: the project's git config must not get
# a command run that way either
(cd "$WORK/gitcfg" && git config --unset core.worktree)
rm -f "$WORK/marks"/*
touch -t 200201010000 "$WORK/gitcfg/notes/config.py"
: > "$DS_ARGS_FILE"
PATH="$WORK/fake-ds:$PATH" bash "$SCAN" "$WORK/gitcfg" --secret-scanner auto > "$WORK/gitcfg-ds.out" 2> /dev/null
ran1=$(ls -A "$WORK/marks")
if [ -s "$DS_ARGS_FILE" ] && [ -z "$ran1" ]; then
  ok "git config: git run by detect-secrets runs no command from the project's git config either"
else
  bad "git config: detect-secrets was not called, or its git ran a command from the project's git config: $(printf '%s' "$ran1" | tr '\n' ' ')"
fi
# with a git too old to pass the settings on, detect-secrets is not started
mkdir "$WORK/fake-oldgit"
cat > "$WORK/fake-oldgit/git" <<'FAKE'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "git version 2.30.9"; exit 0; fi
exec "$REAL_GIT" "$@"
FAKE
chmod +x "$WORK/fake-oldgit/git"
: > "$DS_ARGS_FILE"
PATH="$WORK/fake-oldgit:$WORK/fake-ds:$PATH" bash "$SCAN" "$WORK/clean" --secret-scanner auto > "$WORK/oldgit.out" 2> /dev/null
if [ ! -s "$DS_ARGS_FILE" ] && grep -q "^CHECK	secret-shape	ran	0	0	detect-secrets was not used, because the installed git is too old" "$WORK/oldgit.out" \
  && grep -q "^INFO	secret-scanner	built-in list" "$WORK/oldgit.out"; then
  ok "old git: detect-secrets is not started, and the scan says why"
else
  bad "old git: detect-secrets was started, or the scan does not say why it was not"
fi
# a detect-secrets that never finishes is stopped at the time limit, together
# with the child it started. The scan runs in the background here and is
# given 40 seconds, so that this test cannot hang if the limit is broken.
mkdir "$WORK/fake-ds-slow"
cat > "$WORK/fake-ds-slow/detect-secrets" <<'FAKE'
#!/bin/sh
printf '{\n  "results": {\n    "notes/cli.py": [\n      {\n        "type": "Half Written",\n        "filename": "notes/cli.py",\n        "line_number": 3\n      }\n'
sleep 300 &
echo "$! $$" > "$DS_PIDS_FILE"
sleep 300
FAKE
chmod +x "$WORK/fake-ds-slow/detect-secrets"
DS_PIDS_FILE="$WORK/ds.pids"
export DS_PIDS_FILE
: > "$DS_PIDS_FILE"
started=$SECONDS
PATH="$WORK/fake-ds-slow:$PATH" bash "$SCAN" "$WORK/dirty" --secret-scanner auto --secret-timeout 1 > "$WORK/slow.out" 2> /dev/null &
slow_pid=$!
while kill -0 "$slow_pid" 2> /dev/null && [ $((SECONDS - started)) -lt 40 ]; do sleep 1; done
if kill -0 "$slow_pid" 2> /dev/null; then
  kill -TERM "$slow_pid" 2> /dev/null
  sleep 2
  bad "time limit: the scan was still running 40 seconds after a 1 second limit"
else
  wait "$slow_pid"
  rc=$?
  if [ "$rc" -eq 0 ] && tail -n 1 "$WORK/slow.out" | grep -q "^DONE" \
    && grep -q "^CHECK	secret-shape	partly-checked	[1-9][0-9]*	[0-9]*	detect-secrets was stopped after 1 seconds (the time limit; change it with --secret-timeout) and its partial output was discarded; used the built-in list" "$WORK/slow.out" \
    && grep -q "^INFO	secret-scanner	built-in list" "$WORK/slow.out" \
    && grep -q "^FINDING	secret-shape	" "$WORK/slow.out" && ! grep -q "Half Written" "$WORK/slow.out"; then
    ok "time limit: detect-secrets is stopped, the check says partly-checked, and the built-in findings are reported"
  else
    bad "time limit: exit status $rc, or the note, status or findings are wrong after detect-secrets was stopped"
  fi
fi
left=0
# shellcheck disable=SC2013  # two process ids on one line: words are wanted
for p in $(cat "$DS_PIDS_FILE"); do
  if kill -0 "$p" 2> /dev/null; then left=$((left + 1)); kill -KILL "$p" 2> /dev/null; fi
done
if [ -s "$DS_PIDS_FILE" ] && [ "$left" -eq 0 ]; then
  ok "time limit: the stopped tool and the child it started are both gone"
else
  bad "time limit: $left process(es) of the stopped tool were still running (or the stand-in never started)"
fi
# a tool that finishes in time is not touched by the limit
: > "$DS_ARGS_FILE"
PATH="$WORK/fake-ds:$PATH" bash "$SCAN" "$WORK/clean" --secret-scanner auto --secret-timeout 30 > "$WORK/fast.out" 2> /dev/null
if grep -q "^CHECK	secret-shape	ran	1	1	used detect-secrets, plus the short built-in list" "$WORK/fast.out"; then
  ok "time limit: a detect-secrets that finishes in time is unaffected"
else
  bad "time limit: a detect-secrets that finished in time was not used"
fi
n=0
for v in 0 -5 abc 1.5 "" 007; do
  bash "$SCAN" "$WORK/clean" --secret-timeout "$v" > "$WORK/badopt.out" 2> /dev/null
  rc=$?
  if [ "$rc" -eq 2 ] && grep -q "^ERROR	--secret-timeout" "$WORK/badopt.out"; then n=$((n + 1)); fi
done
if [ "$n" -eq 6 ]; then
  ok "time limit: a value that is not a whole number of 1 or more gives exit status 2"
else
  bad "time limit: only $n of 6 bad --secret-timeout values were refused"
fi
PATH="$WORK/fake-ds-fail:$PATH" bash "$SCAN" "$WORK/dirty" --secret-scanner auto > "$WORK/fake-ds-fail.out" 2> /dev/null
if grep -q "^CHECK	secret-shape	ran	[1-9][0-9]*	[0-9]*	detect-secrets is installed but did not run cleanly; used the built-in list" "$WORK/fake-ds-fail.out" \
  && grep -q "^INFO	secret-scanner	built-in list" "$WORK/fake-ds-fail.out"; then
  ok "detect-secrets failing: the scan says so and falls back to the built-in list"
else
  bad "detect-secrets failing: expected a note that it did not run cleanly, and built-in findings"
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
