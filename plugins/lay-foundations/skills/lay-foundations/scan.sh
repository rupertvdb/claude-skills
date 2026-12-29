#!/usr/bin/env bash
# scan.sh: the mechanical scan behind "/lay-foundations check".
#
# It reads a git project and prints candidate findings, one per line. It is
# text matching, so every finding is a CANDIDATE for a person (or the skill)
# to confirm, never a verdict.
#
# What it promises:
#   - Read-only. It never writes inside the project. Its scratch files go in a
#     temp folder that is removed on exit.
#   - It only reads files git tracks (through "git ls-files" and "git grep").
#     One exception: a ".private-terms" word list, which is normally ignored.
#   - It runs nothing from the project and sends nothing anywhere.
#
# Needs: bash 3.2 or newer, git, and the standard tools grep, awk, sed, sort,
# head, wc, tr and mktemp. Nothing to install.
#
# Usage:
#   scan.sh [project-path] [--packs LIST] [--secret-scanner auto|builtin]
#
#   project-path      a folder inside a git repo (default: the current folder).
#                     The whole repo is scanned from its root.
#   --packs LIST      which add-on packs are on, comma separated:
#                     customer-data, logins, hosted, paid-ai, all, none.
#                     Default: none (core checks only).
#   --secret-scanner  auto (default): use gitleaks or detect-secrets when one
#                     is installed, else the short built-in list.
#                     builtin: always use the built-in list.
#
# Output, tab separated:
#   INFO     <key> <value>
#   FINDING  <check> <file> <line> <matched text, secrets masked>
#   CHECK    <check> <ran|not-checked|off> <total findings> <shown> <note>
#   HINT     <pack> <file> <line> <text>      (signs that a pack may apply)
#   DONE     <total findings> <checks not run>
# A file-level finding has "-" for the line (and for the file, when the
# finding is about the whole repo).
#
# Exit status: 0 = the scan ran (with or without findings).
#              2 = the scan could not run. That is "not checked", never clean.

set -u
LC_ALL=C
export LC_ALL

VERSION=0.1.0
CAP=50          # findings printed per check; the true total is always printed
TEXT_MAX=200    # longest matched text printed

# ---------------------------------------------------------------------------
# Patterns. Each one is exercised by the fixtures in ../../tests: at least one
# line that must match and one that must not.
# ---------------------------------------------------------------------------

# files-present (matched against the list of tracked file names)
RE_README='^readme(\.[a-z0-9]+)?$'
RE_LICENCE='^(licen[cs]e|copying|unlicense)([.-][a-z0-9.-]+)?$'
RE_ENV_EXAMPLE='(^|/)\.?env\.(example|sample|template|dist)$|(^|/)example\.env$'
RE_TESTS='(^|/)(tests?|__tests__|spec)/|(^|/)(test_[^/]*\.py|[^/]*_test\.(py|go|rb)|[^/]*\.(test|spec)\.[jt]sx?|[^/]*\.bats|[^/]*_spec\.rb)$'
RE_CI_GITHUB='^\.github/workflows/[^/]+\.ya?ml$'
RE_CI_OTHER='^\.gitlab-ci\.yml$|^\.circleci/config\.yml$|^Jenkinsfile$|^azure-pipelines\.yml$|^bitbucket-pipelines\.yml$|^\.woodpecker(\.yml|/)|^\.(forgejo|gitea)/workflows/'
RE_MANIFEST='(^|/)(package\.json|pyproject\.toml|Pipfile|requirements[^/]*\.(txt|in)|setup\.py|Cargo\.toml|go\.mod|Gemfile|composer\.json)$'
RE_LOCK='(^|/)(package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|poetry\.lock|uv\.lock|pdm\.lock|Pipfile\.lock|requirements[^/]*\.lock|Cargo\.lock|go\.sum|Gemfile\.lock|composer\.lock)$'
RE_REQ_TXT='(^|/)requirements[^/]*\.txt$'

# hard-path: a home folder, the usual machine-wide install folders, a drive letter
RE_HARD_PATH='(^|[^A-Za-z0-9_./~$}-])(/home/[A-Za-z0-9_.-]+|/Users/[A-Za-z0-9_.-]+|/root(/|$|[^A-Za-z0-9_.-])|/opt/[A-Za-z0-9_.-]+|/srv/[A-Za-z0-9_.-]+)|(^|[^A-Za-z0-9])[A-Za-z]:\\[A-Za-z0-9_.-]|(^|[^A-Za-z0-9])[A-Za-z]:/[A-Za-z0-9_]'

# hard-host: a cheap first pass; the awk filter in check_hard_host decides
RE_HOST_FIRST='://|[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+|[Hh][Oo][Ss][Tt]|[Ss][Ee][Rr][Vv][Ee][Rr]|[Dd][Oo][Mm][Aa][Ii][Nn]'

# secret-file (matched against tracked file names)
RE_SECRET_FILE='(^|/)(\.env(\.[^/]*)?|[^/]*\.(pem|key|p12|pfx|jks|keystore)|id_(rsa|dsa|ecdsa|ed25519)|\.netrc|\.pgpass|\.htpasswd|credentials(\.[a-z]+)?|secrets?\.(json|ya?ml|toml|env)|service[-_]account[^/]*\.json)$'

# secret-shape, built-in list (shallow on purpose)
RE_SECRET_PROVIDER='-----BEGIN [A-Z ]*PRIVATE KEY-----|(^|[^A-Za-z0-9])(AKIA|ASIA)[0-9A-Z]{16}($|[^A-Za-z0-9])|(^|[^A-Za-z0-9])gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22}|(^|[^A-Za-z0-9])xox[baprs]-[A-Za-z0-9-]{10}|(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20}|(^|[^A-Za-z0-9])[sr]k_live_[A-Za-z0-9]{16}|(^|[^A-Za-z0-9])AIza[0-9A-Za-z_-]{35}|(^|[^A-Za-z0-9])eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.'
RE_SECRET_ASSIGN='(password|passwd|secret|token|api[_-]?key|apikey|access[_-]?key|private[_-]?key)[A-Za-z0-9_]*["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"'][^"'"'"'[:space:]]{12,}["'"'"']'
RE_SECRET_ENVLINE='^[[:space:]]*(export[[:space:]]+)?[A-Z0-9_]*(PASSWORD|PASSWD|SECRET|TOKEN|API_?KEY|ACCESS_?KEY|PRIVATE_?KEY)[A-Z0-9_]*=[^[:space:]"'"'"'$<{]{12,}[[:space:]]*$'
RE_SECRET_URL='[A-Za-z][A-Za-z0-9+.-]*://[^/[:space:]:@]*:[^/[:space:]:@]{3,}@'
RE_SECRET_PLACEHOLDER='change[-_]?me|your[-_]|<[^>]+>|\$\{|\{\{|x{6,}|\*{4,}'

# env-undocumented: a cheap first pass; the awk in check_env_undocumented extracts names
RE_ENV_READ='environ\[|environ\.get\(|getenv\(|Getenv\(|LookupEnv\(|ENV\[|ENV\.fetch\(|process\.env[.[]|import\.meta\.env\.'
RE_ENV_SHELL='\$\{[A-Za-z_][A-Za-z0-9_]*(:?[?-]|\})'

# outside-import
RE_CLIMB='../'

# overlay
RE_OVERLAY_IGNORE='^/?\.overlay/?[[:space:]]*$'
RE_OVERLAY_USE='(^|[^A-Za-z0-9_])\.overlay/'

# ci-runner: a database started in CI
RE_CI_DATABASE='image:[[:space:]]*["'"'"']?[A-Za-z0-9./_-]*(postgres|postgis|mysql|mariadb|timescale)|docker[ -]compose[^#]* up|(^|[^A-Za-z0-9_])(initdb|createdb|pg_ctl)([^A-Za-z0-9_]|$)'

# pack signs and pack checks
RE_SQL_CREATE='create[[:space:]]+((global[[:space:]]+|local[[:space:]]+)?(temporary|temp|unlogged)[[:space:]]+)?table'
RE_ORM_MIGRATION='op\.create_table\(|create_table[[:space:]]+:|\.createTable\(|migrations\.CreateModel\('
RE_SUPERUSER='postgres(ql)?(\+[a-z0-9]+)?://postgres[:@]|psql[^#|;]*[[:space:]](-U|--username)[= ]?[[:space:]]*postgres([^A-Za-z0-9_]|$)|(PGUSER|DB_USER|DATABASE_USER|POSTGRES_USER)["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"']?postgres(["'"'"']|[[:space:]]|$)'
RE_PERMISSION='role[[:space:]]*(===?|!==?)[[:space:]]*["'"'"']|["'"'"'][[:space:]]*(===?|!==?)[[:space:]]*[A-Za-z_.]*role([^A-Za-z0-9_]|$)|is_admin|isAdmin|is_superuser|has_role\(|hasRole\(|has_permission\(|hasPermission\(|(roles|permissions)\.includes\('
VENDORS='openai|anthropic|stripe|cohere|mistralai|replicate|twilio|sendgrid|mailgun|braintree'
RE_VENDOR='(^|[^A-Za-z0-9_])(import|from)[[:space:]]+["'"'"']?@?('"$VENDORS"')([^A-Za-z0-9_]|$)|require\(["'"'"']@?('"$VENDORS"')[/"'"'"'-]|(^|[^A-Za-z0-9_.-])api\.('"$VENDORS"')\.(com|ai)([^A-Za-z0-9_]|$)'
RE_LOGIN_SIGN='(^|[^A-Za-z0-9])(login|log_in|signin|sign_in|password_hash|bcrypt|argon2|set_password|check_password)([^A-Za-z0-9]|$)'
RE_HOSTED_FILE='(^|/)(Dockerfile[^/]*|docker-compose[^/]*\.ya?ml|compose\.ya?ml|Procfile|fly\.toml|render\.yaml|app\.yaml|[^/]*\.tf)$'
RE_BACKUP='back[ -]?ups?|backing up'
RE_RESTORE='restor(e|es|ed|ing)'

# ---------------------------------------------------------------------------
# Plumbing
# ---------------------------------------------------------------------------

die() {
  printf 'ERROR\t%s\n' "$1"
  printf 'scan.sh: %s\n' "$1" >&2
  exit 2
}

usage() {
  # the comment block at the top of this file, without the leading "# "
  sed -n '2,/^set -u$/p' "$0" | grep '^#' | sed 's/^# \{0,1\}//'
}

target=""
packs_arg="none"
scanner_arg="auto"
while [ $# -gt 0 ]; do
  case "$1" in
    --packs) [ $# -ge 2 ] || die "--packs needs a value"; packs_arg=$2; shift 2 ;;
    --packs=*) packs_arg=${1#--packs=}; shift ;;
    --secret-scanner) [ $# -ge 2 ] || die "--secret-scanner needs a value"; scanner_arg=$2; shift 2 ;;
    --secret-scanner=*) scanner_arg=${1#--secret-scanner=}; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *) [ -z "$target" ] || die "give one project path, not several"; target=$1; shift ;;
  esac
done
[ -n "$target" ] || target=.

P_CUSTOMER=0; P_LOGINS=0; P_HOSTED=0; P_PAID=0
for p in $(printf '%s' "$packs_arg" | tr ',' ' '); do
  case "$p" in
    none|core) ;;
    all) P_CUSTOMER=1; P_LOGINS=1; P_HOSTED=1; P_PAID=1 ;;
    customer-data) P_CUSTOMER=1 ;;
    logins) P_LOGINS=1 ;;
    hosted) P_HOSTED=1 ;;
    paid-ai) P_PAID=1 ;;
    *) die "unknown pack: $p (use customer-data, logins, hosted, paid-ai, all or none)" ;;
  esac
done
case "$scanner_arg" in auto|builtin) ;; *) die "unknown --secret-scanner value: $scanner_arg" ;; esac

command -v git >/dev/null 2>&1 || die "git is not installed"
for tool in grep awk sed sort head wc tr mktemp; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
done
[ -d "$target" ] || die "not a folder: $target"
cd "$target" 2>/dev/null || die "cannot enter: $target"
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || die "not inside a git repo: $target"
cd "$ROOT" 2>/dev/null || die "cannot enter the repo root"

# The temp folder must not land inside the project, so a TMPDIR that is not
# an absolute path is ignored.
case "${TMPDIR:-}" in /*) tmp_base=$TMPDIR ;; *) tmp_base=/tmp ;; esac
T=$(mktemp -d "$tmp_base/lay-foundations-scan.XXXXXX") || die "cannot create a temp folder"
trap 'rm -rf "$T"' EXIT

# Every git call: no pager, no colour, plain file names, and none of the
# user's grep settings.
g() {
  git --no-pager -c color.ui=never -c core.quotePath=false \
    -c grep.patternType=default -c grep.fullName=false -c grep.column=false \
    -c grep.heading=false -c grep.break=false -c grep.lineNumber=false "$@"
}

g ls-files > "$T/files" 2>/dev/null || die "git ls-files failed"

# File names in the scanned repo are not trusted. A name may start with "-"
# (a tool would read it as an option) or hold "=" (awk would read it as a
# variable assignment). So a repo file is never handed to a tool as a bare
# argument: it is fed on stdin as "./name", or for awk file operands passed
# as "./name". git grep is only ever given fixed path patterns after "--".
# A name holding a newline, a double quote or a backslash is printed by git in
# quoted form; such a file is still searched by git grep, but the checks that
# open files by name (requirements, example env, workflows, SQL) skip it.

# Path filters for git grep. "." first, because an exclude needs a positive.
X_LOCK=(':(exclude)*.lock' ':(exclude)*.lockb' ':(exclude)*package-lock.json' ':(exclude)*npm-shrinkwrap.json' ':(exclude)*pnpm-lock.yaml' ':(exclude)*go.sum')
X_DOCS=(':(exclude)*.md' ':(exclude)*.rst' ':(exclude)*.adoc' ':(exclude)docs/*' ':(exclude)*/docs/*')
X_ENVEX=(':(exclude)*env.example' ':(exclude)*env.sample' ':(exclude)*env.template' ':(exclude)*env.dist' ':(exclude)*example.env')
X_IGNOREFILES=(':(exclude)*.gitignore' ':(exclude)*.dockerignore')
X_LICENCE=(':(exclude)LICENSE*' ':(exclude)LICENCE*' ':(exclude)COPYING*')
X_TESTS=(':(exclude)test/*' ':(exclude)tests/*' ':(exclude)*/test/*' ':(exclude)*/tests/*' ':(exclude)*__tests__/*' ':(exclude)*test_*' ':(exclude)*_test.*' ':(exclude)*.test.*' ':(exclude)*.spec.*')
CODE=('*.py' '*.js' '*.jsx' '*.ts' '*.tsx' '*.mjs' '*.cjs' '*.go' '*.rb' '*.php' '*.java' '*.kt' '*.cs' '*.rs')

SEARCH_FAILED=0
# search <outfile> <git grep arguments>: appends raw "file:line:text" lines.
# Never run this inside a pipe, or the failure flag is lost.
search() {
  local out=$1 rc
  shift
  g grep --no-color -n -I "$@" >> "$out" 2>> "$T/stderr"
  rc=$?
  [ "$rc" -le 1 ] || SEARCH_FAILED=1
  return 0
}

has_file() { grep -E -q -- "$1" "$T/files"; }
has_file_i() { grep -E -i -q -- "$1" "$T/files"; }

# raw "file:line:text" -> "file<TAB>line<TAB>text" (a file name holding a
# colon is split in the wrong place; the scan does not try to handle that).
AWK_SPLIT='
function splitgg(s,   i, r, j) {
  i = index(s, ":"); GF = substr(s, 1, i - 1); r = substr(s, i + 1)
  j = index(r, ":"); GL = substr(r, 1, j - 1); GT = substr(r, j + 1)
  gsub(/\t/, " ", GT); sub(/^ +/, "", GT); sub(/\r$/, "", GT)
}
'
to_tab() { awk "$AWK_SPLIT"'{ splitgg($0); print GF "\t" GL "\t" GT }'; }

add() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$FIND"; }

# Masks secret-shaped values in the text column and cuts long lines.
# strict=1 (secret-shape) hides every value that follows a secret-like name.
mask() {
  awk -F '\t' -v strict="$1" -v max="$TEXT_MAX" '
  function maskre(s, re, minlen, keep,   out, m) {
    out = ""
    while (match(s, re)) {
      m = substr(s, RSTART, RLENGTH)
      if (RLENGTH >= minlen) m = substr(m, 1, keep) "****"
      out = out substr(s, 1, RSTART - 1) m
      s = substr(s, RSTART + RLENGTH)
    }
    return out s
  }
  # 1 = the whole value is a placeholder, so it cannot be a literal secret:
  # ${NAME}, <some words>, {{ name }}, and $NAME when it is not in quotes
  # (inside quotes "$abc" may be a real password, so it is hidden).
  function placeholder(v, quoted) {
    if (v ~ /^[$][{][A-Za-z_][A-Za-z0-9_]*[}]$/) return 1
    if (v ~ /^<[^<>]+>$/) return 1
    if (v ~ /^[{][{][^{}]*[}][}]$/) return 1
    if (!quoted && v ~ /^[$][A-Za-z_][A-Za-z0-9_]*$/) return 1
    return 0
  }
  function maskkv(s,   out, low, rest, v, q, hide) {
    out = ""
    low = tolower(s)
    while (match(low, /(password|passwd|pwd|secret|token|api[_-]?key|apikey|access[_-]?key|private[_-]?key|credential)[a-z0-9_]*["\047]?[ \t]*[:=][ \t]*/)) {
      out = out substr(s, 1, RSTART + RLENGTH - 1)
      s = substr(s, RSTART + RLENGTH); low = substr(low, RSTART + RLENGTH)
      q = substr(s, 1, 1)
      if (q == "\"" || q == "\047") { out = out q; s = substr(s, 2); low = substr(low, 2) } else q = ""
      v = s
      if (q != "") { if (index(v, q) > 0) v = substr(v, 1, index(v, q) - 1) }
      else { if (match(v, /[ \t"\047,;)]/)) v = substr(v, 1, RSTART - 1) }
      hide = 0
      if (length(v) >= 6) {
        if (strict == 1 || q != "") hide = 1
        else if (length(v) >= 8 && v ~ /[0-9]/) hide = 1
      }
      # Left readable: a complete placeholder, and (outside strict mode) an
      # unquoted function call. A quoted literal is always hidden, whatever
      # characters it starts with or holds.
      if (placeholder(v, q != "")) hide = 0
      if (q == "" && strict != 1 && v ~ /^[A-Za-z_][A-Za-z0-9_.]*[(]$/) hide = 0
      if (hide) out = out substr(v, 1, 2) "****"; else out = out v
      s = substr(s, length(v) + 1); low = substr(low, length(v) + 1)
    }
    return out s
  }
  {
    t = $3
    # the password inside scheme://user:password@host (the user may be empty)
    while (match(t, /:\/\/[^\/ \t:@]*:[^\/ \t:@]+@/)) {
      u = substr(t, RSTART, RLENGTH); sub(/:[^:@]+@$/, ":****@", u); sub(/^:\/\//, ":\001\001", u)
      t = substr(t, 1, RSTART - 1) u substr(t, RSTART + RLENGTH)
    }
    gsub(/\001\001/, "//", t)
    t = maskkv(t)
    t = maskre(t, "(AKIA|ASIA)[0-9A-Z]+", 16, 4)
    t = maskre(t, "gh[pousr]_[A-Za-z0-9]+", 20, 4)
    t = maskre(t, "github_pat_[A-Za-z0-9_]+", 20, 11)
    t = maskre(t, "xox[baprs]-[A-Za-z0-9-]+", 14, 4)
    t = maskre(t, "[sr]k_live_[A-Za-z0-9]+", 16, 8)
    t = maskre(t, "sk-[A-Za-z0-9_-]+", 20, 3)
    t = maskre(t, "AIza[0-9A-Za-z_-]+", 30, 4)
    t = maskre(t, "eyJ[A-Za-z0-9_-]+\\.eyJ[A-Za-z0-9_.-]+", 20, 3)
    if (length(t) > max) t = substr(t, 1, max) " ..."
    print $1 "\t" $2 "\t" t
  }'
}

TOTAL_FINDINGS=0
NOT_RUN=0
FIND=""
STATUS=ran
NOTE=""

emit() {
  local name=$1 total shown strict=0
  [ "$name" = "secret-shape" ] && strict=1
  if [ "$SEARCH_FAILED" -ne 0 ]; then
    STATUS=not-checked
    NOTE="a search command failed, so this check did not finish"
    : > "$FIND"
  fi
  total=$(wc -l < "$FIND" | tr -d ' ')
  shown=$total
  [ "$shown" -le "$CAP" ] || shown=$CAP
  if [ "$total" -gt 0 ]; then
    head -n "$CAP" "$FIND" | mask "$strict" | awk -v c="$name" '{ print "FINDING\t" c "\t" $0 }'
  fi
  if [ "$total" -gt "$CAP" ]; then
    NOTE="showing the first $CAP of $total${NOTE:+; $NOTE}"
  fi
  printf 'CHECK\t%s\t%s\t%s\t%s\t%s\n' "$name" "$STATUS" "$total" "$shown" "$NOTE"
  TOTAL_FINDINGS=$((TOTAL_FINDINGS + total))
  [ "$STATUS" = "ran" ] || NOT_RUN=$((NOT_RUN + 1))
}

run_check() {
  local name=$1
  FIND="$T/$name.find"
  : > "$FIND"
  STATUS=ran
  NOTE=""
  SEARCH_FAILED=0
  case "$name" in
    files-present) check_files_present ;;
    hard-path) check_hard_path ;;
    hard-host) check_hard_host ;;
    secret-file) check_secret_file ;;
    secret-shape) check_secret_shape ;;
    env-undocumented) check_env_undocumented ;;
    outside-import) check_outside_import ;;
    ci-runner) check_ci_runner ;;
    overlay) check_overlay ;;
    private-terms) check_private_terms ;;
    table-no-org) check_table_no_org ;;
    no-row-security) check_no_row_security ;;
    unique-no-org) check_unique_no_org ;;
    superuser-login) check_superuser_login ;;
    counting-id) check_counting_id ;;
    scattered-permission) check_scattered_permission ;;
    no-backup-doc) check_no_backup_doc ;;
    direct-vendor-call) check_direct_vendor_call ;;
    *) die "internal error: no such check: $name" ;;
  esac
  emit "$name"
}

pack_off() {
  printf 'CHECK\t%s\toff\t0\t0\t%s\n' "$1" "the $2 pack is off"
}

# ---------------------------------------------------------------------------
# Core checks
# ---------------------------------------------------------------------------

check_files_present() {
  local req pinned=0 unpinned
  has_file_i "$RE_README" || add - - "no README in the repo root"
  has_file_i "$RE_LICENCE" || add - - "no licence file in the repo root"
  has_file "$RE_ENV_EXAMPLE" || add - - "no example env file (such as .env.example); needed if the project reads settings from the environment"
  has_file "$RE_TESTS" || add - - "no tests folder or test files"
  if ! has_file "$RE_CI_GITHUB" && ! has_file "$RE_CI_OTHER"; then
    add - - "no CI workflow"
  fi
  if has_file "$RE_MANIFEST" && ! has_file "$RE_LOCK"; then
    # A requirements file where every line is pinned with == counts as a lock.
    grep -E -- "$RE_REQ_TXT" "$T/files" > "$T/reqs" || true
    if [ -s "$T/reqs" ]; then
      pinned=1
      while IFS= read -r req; do
        [ -f "./$req" ] || continue
        unpinned=$(grep -v -E '^[[:space:]]*(#|-|$)' < "./$req" | grep -v -c '==' || true)
        [ "${unpinned:-0}" -eq 0 ] || pinned=0
      done < "$T/reqs"
    fi
    [ "$pinned" -eq 1 ] || add - - "dependencies are declared but there is no lock file (or fully pinned requirements file)"
  fi
  if ! has_file "$RE_MANIFEST"; then
    NOTE="no dependency manifest found, so no lock file is expected"
  fi
}

check_hard_path() {
  search "$T/raw.path" -E -e "$RE_HARD_PATH" -- . "${X_LOCK[@]}" "${X_IGNOREFILES[@]}"
  to_tab < "$T/raw.path" >> "$FIND"
}

check_hard_host() {
  search "$T/raw.host" -E -e "$RE_HOST_FIRST" -- . "${X_LOCK[@]}" "${X_DOCS[@]}" "${X_ENVEX[@]}" "${X_LICENCE[@]}"
  awk "$AWK_SPLIT"'
  function allowed(h) {
    h = tolower(h)
    if (h == "localhost") return 1
    if (h ~ /(^|\.)example\.(com|org|net)$/) return 1
    if (h ~ /\.(example|test|invalid|localhost)$/) return 1
    if (h ~ /(^|\.)(github\.com|githubusercontent\.com|w3\.org|json-schema\.org|schema\.org|pypi\.org|npmjs\.org|npmjs\.com)$/) return 1
    return 0
  }
  # 1 = not a real address or a harmless one (loopback, any-address, masks,
  # the ranges reserved for documentation)
  function okip(ip,   n, a, i) {
    n = split(ip, a, ".")
    if (n != 4) return 1
    for (i = 1; i <= 4; i++) if (length(a[i]) > 3 || a[i] + 0 > 255) return 1
    if (a[1] == 127 || a[1] == 255 || ip == "0.0.0.0") return 1
    if (a[1] == 192 && a[2] == 0 && a[3] == 2) return 1
    if (a[1] == 198 && a[2] == 51 && a[3] == 100) return 1
    if (a[1] == 203 && a[2] == 0 && a[3] == 113) return 1
    return 0
  }
  function filelike(h,   n, a, tld) {
    n = split(tolower(h), a, ".")
    tld = a[n]
    if (tld !~ /^[a-z][a-z]+$/) return 1
    if (tld ~ /^(py|js|ts|json|yml|yaml|txt|md|html|css|sql|sh|toml|cfg|ini|log|conf|env|lock|xml|go|rb|php|host|port|name|url|get|id)$/) return 1
    return 0
  }
  {
    splitgg($0)
    bad = 0
    # 1. hosts inside scheme://[user@]host
    s = GT
    while (!bad && match(s, /[A-Za-z][A-Za-z0-9+.-]*:\/\/[^\/ \t"\047<>)]*/)) {
      u = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
      sub(/^[^:]*:\/\//, "", u); sub(/^.*@/, "", u); sub(/[:?#,;].*$/, "", u)
      if (u !~ /^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/) continue
      if (u ~ /^[0-9.]+$/) { if (!okip(u)) bad = 1 }
      else if (!allowed(u)) bad = 1
    }
    # 2. bare IP addresses
    s = GT; off = 0
    while (!bad && match(s, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
      ip = substr(s, RSTART, RLENGTH)
      at = off + RSTART
      pre = (at > 1) ? substr(GT, at - 1, 1) : ""
      post = substr(GT, at + RLENGTH, 2)
      off = off + RSTART + RLENGTH - 1
      s = substr(s, RSTART + RLENGTH)
      if (pre ~ /[0-9A-Za-z._-]/ || post ~ /^[0-9A-Za-z_-]/ || post ~ /^\.[0-9]/) continue
      if (!okip(ip)) bad = 1
    }
    # 3. host = "name.with.dots" and "host: name.with.dots" settings
    if (!bad) {
      low = tolower(GT)
      if (match(low, /(host|hostname|server|domain)[a-z_]*["\047]?[ \t]*[:=][ \t]*["\047]?[a-z0-9-]+(\.[a-z0-9-]+)+/)) {
        v = substr(GT, RSTART, RLENGTH); after = substr(GT, RSTART + RLENGTH)
        quoted = (v ~ /[:=][ \t]*["\047][A-Za-z0-9.-]+$/)
        sub(/^.*[:=][ \t]*["\047]?/, "", v)
        if ((quoted && after ~ /^["\047]/) || (!quoted && after ~ /^[ \t]*$/ && low ~ /^[a-z_-]*:[ \t]/)) {
          if (v !~ /^[0-9.]+$/ && !filelike(v) && !allowed(v)) bad = 1
        }
      }
    }
    if (bad) print GF "\t" GL "\t" GT
  }' "$T/raw.host" >> "$FIND"
}

check_secret_file() {
  grep -E -- "$RE_SECRET_FILE" "$T/files" | grep -E -v -- "$RE_ENV_EXAMPLE" \
    | awk '{ print $0 "\t-\ttracked file that usually holds secrets (contents not shown)" }' >> "$FIND"
}

SECRET_SCANNER="built-in list"
secret_builtin() {
  : > "$T/sec.all"
  search "$T/raw.sec1" -E -e "$RE_SECRET_PROVIDER" -- . "${X_LOCK[@]}"
  awk '{ print "key or token shape\t" $0 }' "$T/raw.sec1" >> "$T/sec.all"
  search "$T/raw.sec2" -i -E -e "$RE_SECRET_ASSIGN" -- . "${X_LOCK[@]}"
  search "$T/raw.sec3" -E -e "$RE_SECRET_ENVLINE" -- . "${X_LOCK[@]}"
  search "$T/raw.sec4" -E -e "$RE_SECRET_URL" -- . "${X_LOCK[@]}"
  {
    grep -i -v -E -- "$RE_SECRET_PLACEHOLDER" "$T/raw.sec2" | awk '{ print "secret-like name with a literal value\t" $0 }'
    grep -i -v -E -- "$RE_SECRET_PLACEHOLDER" "$T/raw.sec3" | awk '{ print "secret-like setting with a literal value\t" $0 }'
    grep -i -v -E -- "$RE_SECRET_PLACEHOLDER" "$T/raw.sec4" | awk '{ print "password inside a URL\t" $0 }'
  } >> "$T/sec.all"
  # one finding per file and line, in file order
  awk -F '\t' "$AWK_SPLIT"'{ splitgg($2); k = GF ":" GL; if (!(k in seen)) { seen[k] = 1; print GF "\t" GL "\t" $1 ": " GT } }' "$T/sec.all" \
    | sort -t "$(printf '\t')" -k1,1 -k2,2n >> "$FIND"
}

secret_detect_secrets() {
  # --no-verify: without it detect-secrets checks some findings against the
  # provider's API, which would send a found secret off this machine.
  detect-secrets scan --no-verify > "$T/ds.json" 2>> "$T/stderr" || return 1
  grep -q '"results"' "$T/ds.json" || return 1
  awk '
    /"results"[ \t]*:/ { inres = 1 }
    !inres { next }
    /"type"[ \t]*:/ { v = $0; sub(/^[^:]*:[ \t]*"/, "", v); sub(/",?[ \t]*$/, "", v); ty = v }
    /"filename"[ \t]*:/ { v = $0; sub(/^[^:]*:[ \t]*"/, "", v); sub(/",?[ \t]*$/, "", v); fn = v }
    /"line_number"[ \t]*:/ { v = $0; sub(/^[^:]*:[ \t]*/, "", v); sub(/,?[ \t]*$/, "", v); print fn "\t" v "\t" ty " (found by detect-secrets, value not shown)" }
  ' "$T/ds.json" | sort -t "$(printf '\t')" -k1,1 -k2,2n >> "$FIND"
  return 0
}

secret_gitleaks() {
  # gitleaks reads the working folder; its findings are then cut down to
  # tracked files. --redact keeps secret values out of its report. gitleaks
  # only matches patterns: it has no step that checks a secret online.
  gitleaks detect --no-git --source . --redact --no-banner --exit-code 0 \
    --report-format json --report-path "$T/gl.json" > /dev/null 2>> "$T/stderr" || return 1
  [ -f "$T/gl.json" ] || return 1
  awk '
    /"StartLine"[ \t]*:/ { v = $0; sub(/^[^:]*:[ \t]*/, "", v); sub(/,?[ \t]*$/, "", v); ln = v }
    /"File"[ \t]*:/ { v = $0; sub(/^[^:]*:[ \t]*"/, "", v); sub(/",?[ \t]*$/, "", v); sub(/^\.\//, "", v); fn = v }
    /"RuleID"[ \t]*:/ { v = $0; sub(/^[^:]*:[ \t]*"/, "", v); sub(/",?[ \t]*$/, "", v); print fn "\t" ln "\t" v " (found by gitleaks, value not shown)" }
  ' "$T/gl.json" > "$T/gl.tab"
  awk -F '\t' 'NR == FNR { tracked[$0] = 1; next } ($1 in tracked)' "$T/files" "$T/gl.tab" \
    | sort -t "$(printf '\t')" -k1,1 -k2,2n >> "$FIND"
  return 0
}

# Keeps the first finding for each file and line, in file order.
secret_merge() {
  awk -F '\t' '{ k = $1 "\t" $2; if (!(k in seen)) { seen[k] = 1; print } }' "$FIND" \
    | sort -t "$(printf '\t')" -k1,1 -k2,2n > "$T/sec.merged"
  cat "$T/sec.merged" > "$FIND"
}

check_secret_shape() {
  local used="" tried=""
  if [ "$scanner_arg" = "auto" ]; then
    if command -v gitleaks >/dev/null 2>&1; then
      if secret_gitleaks; then used="gitleaks"; else tried="gitleaks"; : > "$FIND"; fi
    elif command -v detect-secrets >/dev/null 2>&1; then
      if secret_detect_secrets; then used="detect-secrets"; else tried="detect-secrets"; : > "$FIND"; fi
    fi
  fi
  # The built-in list always runs as well: the installed scanners and the
  # list each catch things the other does not.
  secret_builtin
  secret_merge
  if [ -n "$used" ]; then
    SECRET_SCANNER="$used, plus the built-in list"
    NOTE="used $used, plus the short built-in list"
  else
    NOTE="${tried:+$tried is installed but did not run cleanly; }used the built-in list, which is shallow: a few well-known key shapes and secret-like names only"
  fi
}

check_env_undocumented() {
  local have_example=1
  : > "$T/env.doc"
  grep -E -- "$RE_ENV_EXAMPLE" "$T/files" > "$T/env.examples" || true
  if [ -s "$T/env.examples" ]; then
    while IFS= read -r f; do
      [ -f "./$f" ] || continue
      sed -n -E 's/^[[:space:]]*#?[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' < "./$f" >> "$T/env.doc"
    done < "$T/env.examples"
  else
    have_example=0
  fi
  search "$T/raw.env1" -E -e "$RE_ENV_READ" -- . "${X_LOCK[@]}" "${X_DOCS[@]}" "${X_ENVEX[@]}"
  search "$T/raw.env2" -E -e "$RE_ENV_SHELL" -- '*.sh' '*.bash' '*compose*.yml' '*compose*.yaml' 'Makefile' '*/Makefile'
  awk "$AWK_SPLIT"'
  function note(nm) {
    if (nm ~ /^(HOME|PATH|USER|LOGNAME|PWD|SHELL|TMPDIR|TEMP|TMP|LANG|TERM|CI|HOSTNAME|NODE_ENV|MODE|DEV|PROD|BASE_URL|SSR)$/) return
    if (nm ~ /^(GITHUB|RUNNER)_/) return
    if (nm in doc) return
    if (!(nm in first)) { first[nm] = GF "\t" GL; order[++n] = nm }
    uses[nm]++
  }
  FILENAME == docfile { doc[$0] = 1; next }
  FILENAME == shellfile {
    splitgg($0); s = GT
    compose = (GF ~ /compose[^\/]*\.ya?ml$/)
    while (match(s, /\$\{[A-Za-z_][A-Za-z0-9_]*/)) {
      nm = substr(s, RSTART + 2, RLENGTH - 2); nxt = substr(s, RSTART + RLENGTH, 2)
      s = substr(s, RSTART + RLENGTH)
      if (nxt ~ /^(:[?-]|[?-])/ || (compose && nxt ~ /^\}/)) note(nm)
    }
    next
  }
  {
    splitgg($0); s = GT
    while (match(s, /(environ\[["\047]|environ\.get\([ \t]*["\047]|getenv\([ \t]*["\047]|Getenv\("|LookupEnv\("|ENV\[["\047]|ENV\.fetch\(["\047]|process\.env\.|process\.env\[["\047]|import\.meta\.env\.)/)) {
      s = substr(s, RSTART + RLENGTH)
      if (match(s, /^[A-Za-z_][A-Za-z0-9_]*/)) note(substr(s, 1, RLENGTH))
    }
  }
  END {
    for (i = 1; i <= n; i++) {
      nm = order[i]
      print first[nm] "\t" nm " is read here (" uses[nm] " place" (uses[nm] == 1 ? "" : "s") ") but " why
    }
  }' docfile="$T/env.doc" shellfile="$T/raw.env2" \
     why="$([ "$have_example" -eq 1 ] && printf 'is not in the example env file' || printf 'there is no example env file to list it')" \
     "$T/env.doc" "$T/raw.env1" "$T/raw.env2" >> "$FIND"
  if [ "$have_example" -eq 0 ]; then
    NOTE="no example env file, so every variable the code reads counts as undocumented"
  fi
  if [ ! -s "$T/raw.env1" ] && [ ! -s "$T/raw.env2" ]; then
    NOTE="${NOTE:+$NOTE; }no environment reads found in a form the scan understands (Python, JavaScript, Go, Ruby, PHP, Java, shell defaults, compose files)"
  fi
}

check_outside_import() {
  local mode sha path target
  # 1. symlinks that point outside the repo (the target is read from git)
  g ls-files -s | awk '$1 == "120000"' > "$T/links" || true
  while IFS= read -r line; do
    mode=${line%% *}
    sha=$(printf '%s' "$line" | awk '{ print $2 }')
    path=${line#*	}
    target=$(g cat-file -p "$sha" 2>/dev/null) || continue
    [ -n "$mode" ] || continue
    printf '%s\t%s\n' "$path" "$target"
  done < "$T/links" | awk -F '\t' '
    {
      path = $1; target = $2
      if (target ~ /^\// || target ~ /^[A-Za-z]:[\\\/]/) { print path "\t-\tsymlink to an absolute path: " target; next }
      depth = gsub(/\//, "/", path)
      n = split(target, part, "/")
      out = 0
      for (i = 1; i <= n; i++) {
        if (part[i] == "" || part[i] == ".") continue
        if (part[i] == "..") { depth--; if (depth < 0) { out = 1; break } }
        else depth++
      }
      if (out) print path "\t-\tsymlink that climbs out of the repo: " target
    }' >> "$FIND"
  # 2. relative paths with more "../" steps than the file is deep
  search "$T/raw.climb" -F -e "$RE_CLIMB" -- . "${X_LOCK[@]}"
  awk "$AWK_SPLIT"'
  {
    splitgg($0)
    depth = gsub(/\//, "/", GF)
    s = GT; hit = 0; off = 0
    while (match(s, /(\.\.\/)+/)) {
      steps = RLENGTH / 3
      at = off + RSTART
      pre = (at > 1) ? substr(GT, at - 1, 1) : ""
      off = off + RSTART + RLENGTH - 1
      s = substr(s, RSTART + RLENGTH)
      # "a/b/../../c" and ".../" are not a clean climb from this file: skip
      if (pre == "/" || pre == ".") continue
      if (steps > depth) { hit = 1; break }
    }
    if (hit) print GF "\t" GL "\t" GT
  }' "$T/raw.climb" >> "$FIND"
}

check_ci_runner() {
  local wf anyok=0
  grep -E -- "$RE_CI_GITHUB" "$T/files" > "$T/workflows" || true
  if [ ! -s "$T/workflows" ]; then
    STATUS=not-checked
    if has_file "$RE_CI_OTHER"; then
      NOTE="CI found, but not GitHub Actions; the scan only understands GitHub Actions workflow files"
    else
      NOTE="no CI workflow found (see files-present)"
    fi
    return 0
  fi
  : > "$T/ci.ok"
  while IFS= read -r wf; do
    [ -f "./$wf" ] || continue
    # The file comes in on stdin and its name through the environment, so the
    # name is never an awk argument.
    LF_WF="$wf" LF_OK="$T/ci.ok" awk '
    BEGIN { f = ENVIRON["LF_WF"]; okfile = ENVIRON["LF_OK"] }
    function ind(s) { match(s, /^ */); return RLENGTH }
    function classify(v, line,   low) {
      low = tolower(v)
      if (low ~ /self-hosted/) { self = line; selftext = v }
      else if (low ~ /\$\{\{/) hosted = 1
      else if (low ~ /(ubuntu|windows|macos)-/) hosted = 1
      else { odd = line; oddtext = v }
    }
    function endjob() {
      if (job == "") return
      if (wantlist) { sub(/^ /, "", listtext); classify(listtext, listline); wantlist = 0 }
      if (self) print f "\t" self "\tjob \"" job "\" runs only on a self-hosted runner: " selftext
      else if (odd) print f "\t" odd "\tjob \"" job "\" uses a runner label that is not a standard hosted one: " oddtext
      if (hosted && !self && checkout) print "ok" >> okfile
      job = ""
    }
    /^[ \t]*#/ || /^[ \t]*$/ { next }
    { sub(/\r$/, ""); i = ind($0) }
    /^jobs:/ { injobs = 1; jobind = -1; next }
    injobs && i == 0 { endjob(); injobs = 0 }
    !injobs { next }
    {
      if (jobind < 0) jobind = i
      if (i == jobind && $0 ~ /^ *["\047]?[A-Za-z0-9_-]+["\047]?:/) {
        endjob()
        job = $0; sub(/^ */, "", job); sub(/:.*$/, "", job); gsub(/["\047]/, "", job)
        self = 0; odd = 0; hosted = 0; checkout = 0; wantlist = 0
        next
      }
      if (wantlist) {
        if ($0 ~ /^ *- /) { v = $0; sub(/^ *- */, "", v); listtext = listtext " " v; next }
        sub(/^ /, "", listtext); classify(listtext, listline); wantlist = 0
      }
      if ($0 ~ /^ *runs-on:/) {
        v = $0; sub(/^ *runs-on:[ \t]*/, "", v); sub(/[ \t]+#.*$/, "", v)
        if (v == "") { wantlist = 1; listline = NR; listtext = "" }
        else classify(v, NR)
        next
      }
      if ($0 ~ /uses:[ \t]*["\047]?actions\/checkout/ || $0 ~ /git clone /) checkout = 1
    }
    END { endjob() }' < "./$wf" >> "$FIND"
  done < "$T/workflows"
  [ -s "$T/ci.ok" ] && anyok=1
  if [ "$anyok" -eq 0 ]; then
    add .github/workflows - "no job on a standard hosted runner starts from a clean checkout"
  fi
  # A project with SQL migrations should have a job that builds the database from empty.
  : > "$T/raw.sqlc"
  search "$T/raw.sqlc" -i -E -e "$RE_SQL_CREATE" -- '*.sql'
  if [ -s "$T/raw.sqlc" ]; then
    : > "$T/raw.cidb"
    search "$T/raw.cidb" -E -e "$RE_CI_DATABASE" -- '.github/workflows/*'
    [ -s "$T/raw.cidb" ] || add .github/workflows - "there are SQL migrations, but no CI job starts a database, so nothing builds the schema from empty"
  fi
}

check_overlay() {
  local hit=0
  grep -E '^\.overlay/' "$T/files" | awk '{ print $0 "\t-\ta file inside .overlay/ is tracked by git" }' >> "$FIND"
  if grep -q -x '.gitignore' "$T/files" && [ -f .gitignore ]; then
    grep -E -q -- "$RE_OVERLAY_IGNORE" .gitignore && hit=1
  fi
  [ "$hit" -eq 1 ] || add .gitignore - ".overlay/ is not listed in .gitignore (matters once private notes are kept there)"
  search "$T/raw.overlay" -E -e "$RE_OVERLAY_USE" -- . "${X_DOCS[@]}" "${X_IGNOREFILES[@]}" ':(exclude).overlay/*' ':(exclude)READINESS.md'
  to_tab < "$T/raw.overlay" >> "$FIND"
}

check_private_terms() {
  local tf="" n=0 term len show
  if [ -f .private-terms ]; then tf=.private-terms
  elif [ -f .overlay/.private-terms ]; then tf=.overlay/.private-terms
  fi
  if [ -z "$tf" ]; then
    STATUS=not-checked
    NOTE="no .private-terms file in the repo root or in .overlay/"
    return 0
  fi
  if grep -q -x -F -- "$tf" "$T/files"; then
    add "$tf" - "the private word list itself is tracked by git"
  fi
  while IFS= read -r term || [ -n "$term" ]; do
    term=${term%$'\r'}
    [ -n "$term" ] || continue
    n=$((n + 1))
    len=${#term}
    if [ "$len" -le 3 ]; then show="${term:0:1}***"; else show="${term:0:2}***"; fi
    : > "$T/raw.term"
    search "$T/raw.term" -i -F -e "$term" -- . ':(exclude).private-terms' ':(exclude).overlay/.private-terms'
    awk "$AWK_SPLIT"'{ splitgg($0); print GF "\t" GL "\tprivate word " n " (" show ", " len " characters) appears on this line" }' \
      n="$n" show="$show" len="$len" "$T/raw.term" >> "$FIND"
  done < "$tf"
  sort -t "$(printf '\t')" -k1,1 -k2,2n -o "$FIND" "$FIND"
  NOTE="private words read from $tf: $n; they are never printed in full"
}

# ---------------------------------------------------------------------------
# Pack checks
# ---------------------------------------------------------------------------

SQL_DONE=0
SQL_OK=0
SQL_NOTE=""
# Reads every tracked .sql file once and writes "check<TAB>file<TAB>line<TAB>text".
sql_analyse() {
  [ "$SQL_DONE" -eq 0 ] || return 0
  SQL_DONE=1
  : > "$T/sql.find"
  : > "$T/raw.sqlt"
  search "$T/raw.sqlt" -i -E -e "$RE_SQL_CREATE" -- '*.sql'
  if [ ! -s "$T/raw.sqlt" ]; then
    : > "$T/raw.orm"
    search "$T/raw.orm" -E -e "$RE_ORM_MIGRATION" -- .
    if [ -s "$T/raw.orm" ]; then
      SQL_NOTE="migrations found in a tool's own format, not SQL; the scan only understands SQL migrations for Postgres"
    else
      SQL_NOTE="no SQL migrations found (no tracked .sql file creates a table)"
    fi
    return 0
  fi
  SQL_OK=1
  grep -E '\.sql$' "$T/files" | sort > "$T/sqlfiles"
  : > "$T/sql.args"
  while IFS= read -r f; do
    [ -f "./$f" ] && printf '%s\n' "./$f" >> "$T/sql.args"
  done < "$T/sqlfiles"
  local IFS='
'
  set -f
  # shellcheck disable=SC2046
  awk '
  function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
  function clean(nm) { gsub(/["`]/, "", nm); sub(/^.*\./, "", nm); return nm }
  function isorg(c) { return (c ~ /^(org|organi[sz]ation|tenant|workspace)_id$/) }
  function hasorgcol(list,   n, a, i, c) {
    n = split(list, a, ",")
    for (i = 1; i <= n; i++) {
      c = trim(a[i]); gsub(/["`()]/, " ", c); c = trim(c)
      m = split(c, w, " ")
      for (j = 1; j <= m; j++) if (isorg(w[j])) return 1
    }
    return 0
  }
  function adduniq(t, cols, f, l) { nu[t]++; ucols[t, nu[t]] = cols; ufile[t, nu[t]] = f; uline[t, nu[t]] = l }
  function parens(s,   i, d, c, start) {
    # the text inside the first top-level ( ... )
    d = 0; start = 0
    for (i = 1; i <= length(s); i++) {
      c = substr(s, i, 1)
      if (c == "(") { d++; if (d == 1) start = i + 1 }
      else if (c == ")") { d--; if (d == 0) return substr(s, start, i - start) }
    }
    return (start ? substr(s, start) : "")
  }
  function process(s, f, l,   t, body, n, i, d, c, item, w, rest, cols, k) {
    gsub(/[ \t\r\n]+/, " ", s); s = trim(tolower(s))
    if (s ~ /^create ((global |local )?(temporary|temp|unlogged) )?table /) {
      t = s; sub(/^create ((global |local )?(temporary|temp|unlogged) )?table (if not exists )?/, "", t)
      rest = t; sub(/[ (].*$/, "", t); t = clean(t)
      if (rest ~ /^[^ (]+ partition of / || rest ~ /^[^ (]+ as /) return
      if (!(t in tfile)) { order[++nt] = t }
      tfile[t] = f; tline[t] = l; dropped[t] = 0
      body = parens(rest)
      # split the body on top-level commas
      n = 0; d = 0; item = ""
      for (i = 1; i <= length(body); i++) {
        c = substr(body, i, 1)
        if (c == "(") d++
        else if (c == ")") d--
        if (c == "," && d == 0) { items[++n] = item; item = "" } else item = item c
      }
      if (trim(item) != "") items[++n] = item
      for (i = 1; i <= n; i++) {
        item = trim(items[i])
        w = item; sub(/[ (].*$/, "", w); w = clean(w)
        if (w == "constraint" || w == "unique" || w == "primary" || w == "foreign" || w == "check" || w == "exclude" || w == "like") {
          if (item ~ /(^| )unique( nulls (not )?distinct)? ?\(/) {
            cols = item; sub(/^.*unique( nulls (not )?distinct)? ?/, "", cols)
            adduniq(t, parens(cols), f, l)
          }
          continue
        }
        if (isorg(w)) hasorg[t] = 1
        if (item ~ / (small|big)?serial( |$)/ || item ~ / generated (always|by default) as identity/) { if (!(t in counting)) counting[t] = w }
        if (item ~ / unique( |$)/) adduniq(t, w, f, l)
      }
      return
    }
    if (s ~ /^alter table /) {
      t = s; sub(/^alter table (if exists )?(only )?/, "", t)
      rest = t; sub(/ .*$/, "", t); t = clean(t); sub(/^[^ ]+ /, "", rest)
      if (rest ~ /disable row level security/) rls[t] = 0
      else if (rest ~ /enable row level security/) rls[t] = 1
      if (rest ~ /no force row level security/) force[t] = 0
      else if (rest ~ /force row level security/) force[t] = 1
      k = rest
      while (match(k, /add (column )?(if not exists )?[^ ,]+/)) {
        w = substr(k, RSTART, RLENGTH); k = substr(k, RSTART + RLENGTH)
        sub(/^add (column )?(if not exists )?/, "", w); w = clean(w)
        if (isorg(w)) hasorg[t] = 1
      }
      if (rest ~ /add (constraint [^ ]+ )?unique( nulls (not )?distinct)? ?\(/) {
        cols = rest; sub(/^.*unique( nulls (not )?distinct)? ?/, "", cols)
        adduniq(t, parens(cols), f, l)
      }
      return
    }
    if (s ~ /^create unique index /) {
      t = s
      if (t !~ / on /) return
      sub(/^.* on (only )?/, "", t)
      rest = t; sub(/[ (].*$/, "", t); t = clean(t)
      adduniq(t, parens(rest), f, l)
      return
    }
    if (s ~ /^drop table /) {
      t = s; sub(/^drop table (if exists )?/, "", t); sub(/[ ,].*$/, "", t); t = clean(t)
      dropped[t] = 1
      return
    }
  }
  FNR == 1 { if (stmt != "") process(stmt, sf, sl); stmt = ""; indollar = 0 }
  {
    line = $0
    sub(/--.*$/, "", line)
    gsub(/\/\*[^*]*\*\//, "", line)
    nd = gsub(/\$[A-Za-z_]*\$/, "&", line)
    if (indollar || nd > 0) {
      if (trim(stmt) == "") { sf = FILENAME; sub(/^\.\//, "", sf); sl = FNR }
      stmt = stmt " " line
      if (nd % 2 == 1) indollar = !indollar
      if (!indollar && line ~ /;[ \t]*$/) { process(stmt, sf, sl); stmt = "" }
      next
    }
    while ((p = index(line, ";")) > 0) {
      piece = substr(line, 1, p - 1); line = substr(line, p + 1)
      if (trim(stmt) == "" && trim(piece) != "") { sf = FILENAME; sub(/^\.\//, "", sf); sl = FNR }
      stmt = stmt " " piece
      process(stmt, sf, sl); stmt = ""
    }
    if (trim(line) != "") {
      if (trim(stmt) == "") { sf = FILENAME; sub(/^\.\//, "", sf); sl = FNR }
      stmt = stmt " " line
    }
  }
  END {
    if (stmt != "") process(stmt, sf, sl)
    for (i = 1; i <= nt; i++) {
      t = order[i]
      if (dropped[t]) continue
      if (t ~ /^(schema_migrations|alembic_version|migrations|flyway_schema_history|django_migrations|ar_internal_metadata)$/) continue
      if (t ~ /^knex_migrations/) continue
      if (t ~ /^(orgs?|organi[sz]ations?|tenants?|workspaces?)$/) continue
      if (!hasorg[t]) {
        print "table-no-org\t" tfile[t] "\t" tline[t] "\ttable " t " has no organisation column (org_id, organisation_id, tenant_id or workspace_id)"
        continue
      }
      if (!rls[t]) print "no-row-security\t" tfile[t] "\t" tline[t] "\trow-level security is not switched on for table " t
      else if (!force[t]) print "no-row-security\t" tfile[t] "\t" tline[t] "\trow-level security is switched on but not forced for table " t
      for (k = 1; k <= nu[t]; k++) {
        if (!hasorgcol(ucols[t, k])) print "unique-no-org\t" ufile[t, k] "\t" uline[t, k] "\tunique key (" trim(ucols[t, k]) ") on table " t " leaves the organisation out"
      }
      if (t in counting) print "counting-id\t" tfile[t] "\t" tline[t] "\ttable " t " uses a counting sequence (column " counting[t] ") where a random id is expected"
    }
  }' $(cat "$T/sql.args") > "$T/sql.find" 2>> "$T/stderr" || SQL_OK=0
  set +f
  [ "$SQL_OK" -eq 1 ] || SQL_NOTE="the SQL files could not be read"
}

sql_check() {
  sql_analyse
  if [ "$SQL_OK" -ne 1 ]; then
    STATUS=not-checked
    NOTE=$SQL_NOTE
    return 0
  fi
  awk -F '\t' -v c="$1" '$1 == c { print $2 "\t" $3 "\t" $4 }' "$T/sql.find" >> "$FIND"
  NOTE="read as Postgres SQL; migrations in any other format were not read"
}

check_table_no_org() { sql_check table-no-org; }
check_no_row_security() { sql_check no-row-security; }
check_unique_no_org() { sql_check unique-no-org; }
check_counting_id() { sql_check counting-id; }

check_superuser_login() {
  search "$T/raw.super" -E -e "$RE_SUPERUSER" -- . "${X_LOCK[@]}" "${X_DOCS[@]}"
  to_tab < "$T/raw.super" >> "$FIND"
  NOTE="looks for Postgres only"
}

# count_per_file <raw file> <label>: one line per file, biggest count first.
# Only reported when the matches sit in more than one file.
count_per_file() {
  awk "$AWK_SPLIT"'
  { splitgg($0); if (!(GF in cnt)) { first[GF] = GL; order[++n] = GF } cnt[GF]++ }
  END {
    if (n < 2) exit
    for (i = 1; i <= n; i++) print cnt[order[i]] "\t" order[i] "\t" first[order[i]] "\t" cnt[order[i]] " " label " in this file (first one on this line)"
  }' label="$2" "$1" | sort -t "$(printf '\t')" -k1,1nr -k2,2 | cut -f 2-
}

check_scattered_permission() {
  search "$T/raw.perm" -E -e "$RE_PERMISSION" -- "${CODE[@]}" "${X_TESTS[@]}"
  count_per_file "$T/raw.perm" "role or permission tests" >> "$FIND"
  NOTE="a count per file, reported only when the tests sit in more than one file"
}

check_no_backup_doc() {
  : > "$T/raw.bk"; : > "$T/raw.rs"
  local rc
  g grep --no-color -l -I -i -E -e "$RE_BACKUP" -- '*.md' '*.rst' '*.adoc' '*.txt' 'docs/*' ':(exclude)READINESS.md' > "$T/raw.bk" 2>> "$T/stderr"
  rc=$?
  [ "$rc" -le 1 ] || SEARCH_FAILED=1
  g grep --no-color -l -I -i -E -e "$RE_RESTORE" -- '*.md' '*.rst' '*.adoc' '*.txt' 'docs/*' ':(exclude)READINESS.md' > "$T/raw.rs" 2>> "$T/stderr"
  rc=$?
  [ "$rc" -le 1 ] || SEARCH_FAILED=1
  if [ -s "$T/raw.bk" ] && [ -s "$T/raw.rs" ] && grep -q -x -F -f "$T/raw.bk" "$T/raw.rs"; then
    return 0
  fi
  if [ -s "$T/raw.bk" ]; then
    add "$(head -n 1 "$T/raw.bk")" - "backups are mentioned in the docs, but no doc covers both backup and restore"
  else
    add - - "no documented backup and restore steps"
  fi
}

check_direct_vendor_call() {
  search "$T/raw.vendor" -E -e "$RE_VENDOR" -- "${CODE[@]}" "${X_TESTS[@]}"
  count_per_file "$T/raw.vendor" "paid or AI vendor imports or calls" >> "$FIND"
  NOTE="a count per file, reported only when the calls sit in more than one file; knows a short list of vendors"
}

# ---------------------------------------------------------------------------
# Signs that a pack may apply. Not findings: evidence for the pack questions
# and for spotting a pack that is marked off but looks needed.
# ---------------------------------------------------------------------------

hint() { # pack, raw git grep file
  if [ -s "$2" ]; then
    head -n 3 "$2" | to_tab | mask 0 | awk -v p="$1" '{ print "HINT\t" p "\t" $0 }'
  else
    printf 'HINT\t%s\t-\t-\tno sign found\n' "$1"
  fi
}

hints() {
  : > "$T/h.cd"; : > "$T/h.lg"; : > "$T/h.pa"
  search "$T/h.cd" -i -E -e "$RE_SQL_CREATE" -- '*.sql'
  [ -s "$T/h.cd" ] || search "$T/h.cd" -E -e "$RE_ORM_MIGRATION" -- .
  hint customer-data "$T/h.cd"
  search "$T/h.lg" -i -E -e "$RE_LOGIN_SIGN" -- "${CODE[@]}" '*.sql' "${X_TESTS[@]}"
  hint logins "$T/h.lg"
  if grep -E -- "$RE_HOSTED_FILE" "$T/files" > "$T/h.ho"; then
    head -n 3 "$T/h.ho" | awk '{ print "HINT\thosted\t" $0 "\t-\tdeployment file" }'
  else
    printf 'HINT\thosted\t-\t-\tno sign found\n'
  fi
  search "$T/h.pa" -E -e "$RE_VENDOR" -- "${CODE[@]}" "${X_TESTS[@]}"
  hint paid-ai "$T/h.pa"
}

# ---------------------------------------------------------------------------
# Run
# ---------------------------------------------------------------------------

printf 'INFO\tscan\tlay-foundations scan.sh %s\n' "$VERSION"
printf 'INFO\troot\t%s\n' "$ROOT"
printf 'INFO\ttracked-files\t%s\n' "$(wc -l < "$T/files" | tr -d ' ')"
packs_on="core"
[ "$P_CUSTOMER" -eq 1 ] && packs_on="$packs_on customer-data"
[ "$P_LOGINS" -eq 1 ] && packs_on="$packs_on logins"
[ "$P_HOSTED" -eq 1 ] && packs_on="$packs_on hosted"
[ "$P_PAID" -eq 1 ] && packs_on="$packs_on paid-ai"
printf 'INFO\tpacks\t%s\n' "$packs_on"
printf 'INFO\tread-only\tnothing in the project was run or changed\n'

for c in files-present hard-path hard-host secret-file secret-shape env-undocumented outside-import ci-runner overlay private-terms; do
  run_check "$c"
done
printf 'INFO\tsecret-scanner\t%s\n' "$SECRET_SCANNER"

if [ "$P_CUSTOMER" -eq 1 ]; then
  for c in table-no-org no-row-security unique-no-org superuser-login counting-id; do run_check "$c"; done
else
  for c in table-no-org no-row-security unique-no-org superuser-login counting-id; do pack_off "$c" customer-data; done
fi
if [ "$P_LOGINS" -eq 1 ]; then run_check scattered-permission; else pack_off scattered-permission logins; fi
if [ "$P_HOSTED" -eq 1 ]; then run_check no-backup-doc; else pack_off no-backup-doc hosted; fi
if [ "$P_PAID" -eq 1 ]; then run_check direct-vendor-call; else pack_off direct-vendor-call paid-ai; fi

SEARCH_FAILED=0
hints

printf 'DONE\t%s\t%s\n' "$TOTAL_FINDINGS" "$NOT_RUN"
exit 0
