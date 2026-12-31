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
# head, wc, tr, cut, cat and mktemp. Nothing to install.
#
# Usage:
#   scan.sh [project-path] [--packs LIST] [--secret-scanner auto|builtin]
#           [--secret-timeout SECONDS]
#   scan.sh [project-path] --info
#
#   project-path      a folder inside a git repo (default: the current folder).
#                     The whole repo is scanned from its root.
#   --packs LIST      which add-on packs are on, comma separated:
#                     customer-data, logins, hosted, paid-ai, all, none.
#                     Default: none (core checks only).
#   --secret-scanner  auto (default): use detect-secrets when it is installed,
#                     together with the short built-in list.
#                     builtin: use the built-in list only.
#   --secret-timeout  how many seconds detect-secrets may run before it is
#                     stopped (default 60; a whole number, 1 or more). When
#                     it is stopped, only the built-in list is used and the
#                     secret-shape check says partly-checked.
#   --info            print only the INFO and SKIPPED lines (which repo, which
#                     branch and commit, how many files) and run no check.
#
# Output, tab separated:
#   INFO     <key> <value>
#   FINDING  <check> <file> <line> <matched text, secrets masked>
#   CHECK    <check> <ran|not-checked|off> <total findings> <shown> <note>
#   COUNT    <check> <top-level folder> <number of findings there>
#   HINT     <pack> <file> <line> <text>      (signs that a pack may apply)
#   SKIPPED  <what> <count> <why>             (things the scan did not read)
#   DONE     <total findings> <checks not fully run> <SKIPPED lines>
# The DONE line is always the last line of a scan that finished. Output with
# no DONE line comes from a scan that was stopped or failed: none of it is a
# result, and it must be treated as "not checked".
# A check with more than 50 findings prints 50 of them, chosen so that the
# list is useful: application code first, then build, deploy and config
# files, then CI, docs, tests, dot-folders, and generated or baseline files
# last; at most 5 from one file while other files still have some; and turn
# by turn across top-level folders. COUNT lines then give the number of
# findings per top-level folder, for all of them, shown or not. Nothing is
# left out of the totals. The choice is the same on every run.
# CHECK status: "ran" = the check read everything it could; "partly-checked" =
# it has findings but could not read some files (see its note); "not-checked"
# = it could not run at all; "off" = its pack is off. Only "ran" with a total
# of 0 means the check found nothing.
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
PER_FILE=5      # when a check has more than CAP findings: most shown from one file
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
RE_SECRET_URL='[A-Za-z][A-Za-z0-9+.-]*://[^/[:space:]:@]*:[^/[:space:]"'"'"']{3,}@'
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
secret_timeout=60
info_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --packs) [ $# -ge 2 ] || die "--packs needs a value"; packs_arg=$2; shift 2 ;;
    --packs=*) packs_arg=${1#--packs=}; shift ;;
    --secret-scanner) [ $# -ge 2 ] || die "--secret-scanner needs a value"; scanner_arg=$2; shift 2 ;;
    --secret-scanner=*) scanner_arg=${1#--secret-scanner=}; shift ;;
    --secret-timeout) [ $# -ge 2 ] || die "--secret-timeout needs a value"; secret_timeout=$2; shift 2 ;;
    --secret-timeout=*) secret_timeout=${1#--secret-timeout=}; shift ;;
    --info) info_only=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *) [ -z "$target" ] || die "give one project path, not several"; target=$1; shift ;;
  esac
done
[ -n "$target" ] || target=.
case "$secret_timeout" in
  ""|*[!0-9]*|0*) die "--secret-timeout must be a whole number of seconds, 1 or more: $secret_timeout" ;;
esac
[ "${#secret_timeout}" -le 6 ] || die "--secret-timeout is too large: $secret_timeout"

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
for tool in grep awk sed sort head wc tr cut cat mktemp; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
done
[ -d "$target" ] || die "not a folder: $target"
cd "$target" 2>/dev/null || die "cannot enter: $target"

# ---------------------------------------------------------------------------
# Git, made safe for a repo that is not trusted. A project's own .git/config
# can name commands that git runs for it. Every git call below goes through
# g(), which switches those off:
#   core.fsmonitor     a command git runs to ask which files changed
#   core.hooksPath     hooks (pointed at nothing; no hook can run)
#   core.pager         never used (--no-pager), and set to cat
#   core.sshCommand    never used (no network command is run), and set to false
#   diff.external      set to nothing
#   filter.<name>.*    clean, smudge and process commands set to nothing
#   diff.<name>.*      textconv and command set to nothing
#   protocol.allow     never: git may not fetch anything. A repo set up as a
#                      partial clone could otherwise make git fetch a missing
#                      object, running the remote's "uploadpack" command.
# The same settings are also put in the environment (GIT_CONFIG_COUNT and
# friends, git 2.31 or newer), because a tool the scan starts, such as
# detect-secrets, runs git itself and does not go through g().
# The filter and diff drivers are found by reading the repo's own config
# (reading config runs nothing). GIT_OPTIONAL_LOCKS=0 stops git from quietly
# rewriting the index, so the repo's .git folder is left as it was.
# Not covered: a repo whose config sets core.worktree is refused.
# ---------------------------------------------------------------------------
# A GIT_DIR or GIT_WORK_TREE left in the environment would point git at some
# other repo than the folder that was asked for.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_NAMESPACE
GIT_OPTIONAL_LOCKS=0
GIT_PAGER="cat"
GIT_TERMINAL_PROMPT=0
GIT_NO_LAZY_FETCH=1   # never fetch a missing object (git 2.45, and older builds that carry the fix)
GIT_ALLOW_PROTOCOL=   # set and empty: no transport is allowed at all
export GIT_OPTIONAL_LOCKS GIT_PAGER GIT_TERMINAL_PROMPT GIT_NO_LAZY_FETCH GIT_ALLOW_PROTOCOL
GITC=(--no-pager -c core.fsmonitor=false -c core.hooksPath=/dev/null -c core.pager=cat
  -c core.sshCommand=false -c diff.external= -c submodule.recurse=false
  -c protocol.allow=never
  -c color.ui=never -c core.quotePath=false
  -c grep.patternType=default -c grep.fullName=false -c grep.column=false
  -c grep.heading=false -c grep.break=false -c grep.lineNumber=false)
g() { git "${GITC[@]}" "$@"; }

# Asked before anything else: with core.worktree set, git would read the
# files of some other folder.
[ -z "$(g config --includes --get core.worktree 2>/dev/null)" ] \
  || die "this repo's config sets core.worktree (its files live in another folder), which the scan does not support"
ROOT=$(g rev-parse --show-toplevel 2>/dev/null) || die "not inside a git repo: $target"
cd "$ROOT" 2>/dev/null || die "cannot enter the repo root"
while IFS= read -r key; do
  case "$key" in
    filter.*.clean|filter.*.smudge|filter.*.process|diff.*.textconv|diff.*.command) ;;
    *) continue ;;
  esac
  kind=${key%%.*}
  name=${key#*.}
  name=${name%.*}
  case "$name" in
    *=*) die "a $kind driver in this repo's config has a name with = in it, so its command cannot be switched off" ;;
  esac
  if [ "$kind" = "filter" ]; then
    GITC+=(-c "filter.$name.clean=" -c "filter.$name.smudge=" -c "filter.$name.process=" -c "filter.$name.required=false")
  else
    GITC+=(-c "diff.$name.textconv=" -c "diff.$name.command=")
  fi
done < <(g config --includes --name-only --get-regexp '^(filter|diff)\..*\.(clean|smudge|process|textconv|command)$' 2>/dev/null)

# Hand every "-c key=value" above to child processes too, through the
# environment. Needs git 2.31 or newer; with an older git no other tool that
# runs git is started (see check_secret_shape).
GIT_ENV_OK=0
gitver=$(git --version 2>/dev/null | sed -n 's/^git version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p')
gitmajor=${gitver%% *}
gitminor=${gitver##* }
if [ -n "$gitver" ] && { [ "$gitmajor" -gt 2 ] || { [ "$gitmajor" -eq 2 ] && [ "$gitminor" -ge 31 ]; }; }; then
  GIT_ENV_OK=1
fi
n_env=0
i_arg=0
while [ "$i_arg" -lt "${#GITC[@]}" ]; do
  if [ "${GITC[$i_arg]}" = "-c" ]; then
    kv=${GITC[$((i_arg + 1))]}
    export "GIT_CONFIG_KEY_$n_env=${kv%%=*}"
    export "GIT_CONFIG_VALUE_$n_env=${kv#*=}"
    n_env=$((n_env + 1))
    i_arg=$((i_arg + 2))
  else
    i_arg=$((i_arg + 1))
  fi
done
GIT_CONFIG_COUNT=$n_env
export GIT_CONFIG_COUNT

# The temp folder must not land inside the project, so a TMPDIR that is not
# an absolute path is ignored.
case "${TMPDIR:-}" in /*) tmp_base=$TMPDIR ;; *) tmp_base=/tmp ;; esac
T=$(mktemp -d "$tmp_base/lay-foundations-scan.XXXXXX") || die "cannot create a temp folder"
# DS_PID is the process group of a running detect-secrets, when there is one.
DS_PID=""
stop_tool() { # stops detect-secrets and everything it started
  local n=0
  [ -n "$DS_PID" ] || return 0
  kill -TERM -- "-$DS_PID" 2>/dev/null
  while kill -0 -- "-$DS_PID" 2>/dev/null && [ "$n" -lt 10 ]; do
    sleep 0.2 2>/dev/null || sleep 1
    n=$((n + 1))
  done
  kill -KILL -- "-$DS_PID" 2>/dev/null
  wait "$DS_PID" 2>/dev/null
  DS_PID=""
}
trap 'stop_tool; rm -rf "$T"' EXIT
# Stopped half way: say so. Without a DONE line the output is not a result.
# The message goes to a copy of the scan's own output (9), because the signal
# can arrive while the output of a search is pointed at a temp file.
exec 9>&1
trap 'printf "ERROR\tthe scan was interrupted before it finished; treat everything above as not checked\n" >&9; stop_tool; exit 2' INT TERM HUP

# File names in the scanned repo are not trusted. A name may start with "-"
# (a tool would read it as an option) or hold "=" (awk would read it as a
# variable assignment). So a repo file is never handed to a tool as a bare
# argument: it is fed on stdin as "./name". git grep is only ever given fixed
# path patterns after "--".
# Names are read from git with NUL separators, so quotes, backslashes and
# spaces in a name are kept exactly. A name holding a newline or a tab cannot
# be kept in a list of lines: such files are counted and reported as SKIPPED
# for the checks that go by file name (git grep still searches their text).
SKIPPED_LINES=0
skipped() { # what, count, why
  printf 'SKIPPED\t%s\t%s\t%s\n' "$1" "$2" "$3"
  SKIPPED_LINES=$((SKIPPED_LINES + 1))
}
TAB=$(printf '\t')
SOH=$(printf '\001')
# zlines: a NUL-separated list on stdin becomes one name per line; a newline
# inside a name becomes the byte 001, which marks the name as odd.
zlines() { tr '\n\000' '\001\n'; }
g ls-files -z > "$T/files.z" 2>/dev/null || die "git ls-files failed"
zlines < "$T/files.z" > "$T/files.all"
grep -v "[$SOH$TAB]" "$T/files.all" > "$T/files" || true
N_TRACKED=$(wc -l < "$T/files.all" | tr -d ' ')
N_ODD=$(grep -c "[$SOH$TAB]" "$T/files.all" || true)
g ls-files -z --others --exclude-standard 2>/dev/null | zlines > "$T/untracked" || die "git ls-files failed"
N_UNTRACKED=$(wc -l < "$T/untracked" | tr -d ' ')
# Tracked files that git has been told to leave out of the work tree (a
# sparse checkout, or a "skip-worktree" flag set by hand). git grep passes
# over them without a word, so they are counted here and reported.
N_SPARSE=$(g ls-files -t -z 2>/dev/null | zlines | grep -c '^S ')

BRANCH=$(g symbolic-ref --short -q HEAD 2>/dev/null) || BRANCH="(no branch: detached)"
COMMIT=$(g rev-parse --short -q --verify HEAD 2>/dev/null) || COMMIT="(no commits yet)"
if g status --porcelain --untracked-files=no --ignore-submodules=all > "$T/status" 2>/dev/null; then
  N_CHANGED=$(wc -l < "$T/status" | tr -d ' ')
else
  N_CHANGED="an unknown number of (git status failed)"
fi

print_info() {
  printf 'INFO\tscan\tlay-foundations scan.sh %s\n' "$VERSION"
  printf 'INFO\troot\t%s\n' "$ROOT"
  printf 'INFO\tbranch\t%s\n' "$BRANCH"
  printf 'INFO\tcommit\t%s\n' "$COMMIT"
  printf 'INFO\ttracked-files\t%s\n' "$N_TRACKED"
  printf 'INFO\tchanged-files\t%s tracked files differ from the last commit; the scan reads them as they are now\n' "$N_CHANGED"
  printf 'INFO\tread-only\tnothing in the project was run or changed\n'
  if [ "$N_UNTRACKED" -gt 0 ]; then
    skipped untracked-files "$N_UNTRACKED" "not tracked by git and not ignored; the scan reads tracked files only, so these were not scanned"
  fi
  if [ "$N_SPARSE" -gt 0 ]; then
    skipped sparse-files "$N_SPARSE" "tracked files flagged to be left out of the work tree (sparse checkout or skip-worktree); their content was not searched"
  fi
  if [ "$N_ODD" -gt 0 ]; then
    skipped odd-file-names "$N_ODD" "tracked files with a newline or tab in the name; the checks that go by file name did not see them"
  fi
}

if [ "$N_TRACKED" -eq 0 ]; then
  print_info
  die "nothing to check: this repo has no tracked files ($N_UNTRACKED untracked files were not scanned). This is not a clean result."
fi
if [ "$info_only" -eq 1 ]; then
  print_info
  printf 'DONE\t0\t0\t%s\n' "$SKIPPED_LINES"
  exit 0
fi

# Path filters for git grep. "." first, because an exclude needs a positive.
X_LOCK=(':(exclude)*.lock' ':(exclude)*.lockb' ':(exclude)*package-lock.json' ':(exclude)*npm-shrinkwrap.json' ':(exclude)*pnpm-lock.yaml' ':(exclude)*go.sum')
X_DOCS=(':(exclude)*.md' ':(exclude)*.rst' ':(exclude)*.adoc' ':(exclude)docs/*' ':(exclude)*/docs/*')
X_ENVEX=(':(exclude)*env.example' ':(exclude)*env.sample' ':(exclude)*env.template' ':(exclude)*env.dist' ':(exclude)*example.env')
X_IGNOREFILES=(':(exclude)*.gitignore' ':(exclude)*.dockerignore')
X_LICENCE=(':(exclude)LICENSE*' ':(exclude)LICENCE*' ':(exclude)COPYING*')
X_TESTS=(':(exclude)test/*' ':(exclude)tests/*' ':(exclude)*/test/*' ':(exclude)*/tests/*' ':(exclude)*__tests__/*' ':(exclude)*test_*' ':(exclude)*_test.*' ':(exclude)*.test.*' ':(exclude)*.spec.*')
CODE=('*.py' '*.js' '*.jsx' '*.ts' '*.tsx' '*.mjs' '*.cjs' '*.go' '*.rb' '*.php' '*.java' '*.kt' '*.cs' '*.rs')

# ---------------------------------------------------------------------------
# Binary files, and text files a project marks as binary.
# git grep -I skips binary files. It also skips any file the project's own
# .gitattributes marks as binary ("-diff", "binary"), which would let a
# project hide text from every check. So the scan works out for itself which
# files really are binary (a zero byte in the first 8000 bytes, the same test
# git uses) and searches the rest whatever the attributes say.
#   $T/binary   files that really are binary: counted, reported, not searched
#   $T/hidden   text files marked binary by attributes: searched anyway
# ---------------------------------------------------------------------------
N_BINARY=0
N_HIDDEN=0
N_HIDDEN_ODD=0
LIST_FAILED=0
is_binary() { # a repo file name; true when its first 8000 bytes hold a zero byte
  local all kept
  all=$(head -c 8000 < "./$1" | wc -c | tr -d ' ')
  kept=$(head -c 8000 < "./$1" | tr -d '\000' | wc -c | tr -d ' ')
  [ "$all" != "$kept" ]
}
binary_lists() {
  local rc f attr value
  : > "$T/binary"; : > "$T/hidden"
  g grep --no-color --no-textconv -a -l -z -e '' -- . > "$T/all.z" 2>> "$T/stderr"
  rc=$?; [ "$rc" -le 1 ] || LIST_FAILED=1
  g grep --no-color --no-textconv -I -l -z -e '' -- . > "$T/text.z" 2>> "$T/stderr"
  rc=$?; [ "$rc" -le 1 ] || LIST_FAILED=1
  zlines < "$T/all.z" > "$T/all.l"
  zlines < "$T/text.z" > "$T/text.l"
  # files git grep -I would skip
  awk 'NR == FNR { t[$0] = 1; next } !($0 in t)' "$T/text.l" "$T/all.l" > "$T/skipcand"
  [ -s "$T/skipcand" ] || return 0
  # Which of them are skipped because of an attribute, not because of content?
  tr '\n\001' '\000\n' < "$T/skipcand" | g check-attr -z --stdin diff 2>> "$T/stderr" | zlines > "$T/attr.l" || LIST_FAILED=1
  # shellcheck disable=SC2034  # the attribute name is read and not used
  while IFS= read -r f && IFS= read -r attr && IFS= read -r value; do
    case "$value" in
      unspecified|set) printf '%s\n' "$f" >> "$T/binary" ;;
      *)
        # an attribute forces "binary": look at the content ourselves
        if [ -L "./$f" ] || [ ! -f "./$f" ]; then continue; fi
        case "$f" in *"$SOH"*) N_HIDDEN_ODD=$((N_HIDDEN_ODD + 1)); continue ;; esac
        if is_binary "$f"; then
          printf '%s\n' "$f" >> "$T/binary"
        else
          # shellcheck disable=SC1003  # a lone backslash is meant
          case "$f" in
            *'"'*|*'\'*|*"$TAB"*) N_HIDDEN_ODD=$((N_HIDDEN_ODD + 1)) ;;
            *) printf '%s\n' "$f" >> "$T/hidden" ;;
          esac
        fi ;;
    esac
  done < "$T/attr.l"
  N_BINARY=$(wc -l < "$T/binary" | tr -d ' ')
  N_HIDDEN=$(wc -l < "$T/hidden" | tr -d ' ')
}

SEARCH_FAILED=0
# search <outfile> <git grep arguments>: appends raw "file:line:text" lines.
# Never run this inside a pipe, or the failure flag is lost.
search() {
  local out=$1 rc
  shift
  g grep --no-color --no-textconv -n -I "$@" > "$T/s.main" 2>> "$T/stderr"
  rc=$?
  [ "$rc" -le 1 ] || SEARCH_FAILED=1
  if [ "$N_HIDDEN" -gt 0 ]; then
    # the same search with every file read as text, kept only for the
    # text files that the project's attributes mark as binary
    g grep --no-color --no-textconv -n -a "$@" > "$T/s.all" 2>> "$T/stderr"
    rc=$?
    [ "$rc" -le 1 ] || SEARCH_FAILED=1
    awk 'NR == FNR { h[$0] = 1; next } { i = index($0, ":"); if (i > 1 && (substr($0, 1, i - 1) in h)) print }' "$T/hidden" "$T/s.all" > "$T/s.hid"
    sort -t : -k1,1 -k2,2n "$T/s.main" "$T/s.hid" >> "$out"
  else
    cat "$T/s.main" >> "$out"
  fi
  [ "$LIST_FAILED" -eq 0 ] || SEARCH_FAILED=1
  return 0
}
# search_files <outfile> <git grep arguments>: the names of matching files
search_files() {
  local out=$1 rc
  shift
  g grep --no-color --no-textconv -l -I "$@" > "$T/s.main" 2>> "$T/stderr"
  rc=$?
  [ "$rc" -le 1 ] || SEARCH_FAILED=1
  if [ "$N_HIDDEN" -gt 0 ]; then
    g grep --no-color --no-textconv -l -a "$@" > "$T/s.all" 2>> "$T/stderr"
    rc=$?
    [ "$rc" -le 1 ] || SEARCH_FAILED=1
    awk 'NR == FNR { h[$0] = 1; next } ($0 in h)' "$T/hidden" "$T/s.all" > "$T/s.hid"
    sort -u "$T/s.main" "$T/s.hid" >> "$out"
  else
    cat "$T/s.main" >> "$out"
  fi
  [ "$LIST_FAILED" -eq 0 ] || SEARCH_FAILED=1
  return 0
}

has_file() { grep -E -q -- "$1" "$T/files"; }
has_file_i() { grep -E -i -q -- "$1" "$T/files"; }

# raw "file:line:text" -> "file<TAB>line<TAB>text" (a file name holding a
# colon is split in the wrong place; the scan does not try to handle that).
AWK_SPLIT='
function splitgg(s,   i, r, j, c, n) {
  if (substr(s, 1, 1) == "\"") {
    # git puts a name that holds a quote, a backslash or a control character
    # in quotes, with backslash escapes. Read up to the closing quote.
    GF = ""; n = length(s)
    for (i = 2; i <= n; i++) {
      c = substr(s, i, 1)
      if (c == "\\") { i++; c = substr(s, i, 1); if (c != "\"" && c != "\\") c = "\\" c }
      else if (c == "\"") break
      GF = GF c
    }
    r = substr(s, i + 2)
  } else {
    i = index(s, ":"); GF = substr(s, 1, i - 1); r = substr(s, i + 1)
  }
  j = index(r, ":"); GL = substr(r, 1, j - 1); GT = substr(r, j + 1)
  gsub(/\t/, " ", GT); sub(/^ +/, "", GT); sub(/\r$/, "", GT)
}
'
to_tab() { awk "$AWK_SPLIT"'{ splitgg($0); print GF "\t" GL "\t" GT }'; }

add() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$FIND"; }

# The private word list, if the project has one. It is read once, here, so
# that every printed line can have those words hidden, whichever check found
# the line. Blank lines are dropped (an empty search pattern matches all).
TERMS_FILE=""
N_TERMS=0
: > "$T/terms"
if [ -f .private-terms ] && [ ! -L .private-terms ]; then TERMS_FILE=.private-terms
elif [ -f .overlay/.private-terms ] && [ ! -L .overlay/.private-terms ] && [ ! -L .overlay ]; then TERMS_FILE=.overlay/.private-terms
fi
if [ -n "$TERMS_FILE" ]; then
  tr -d '\r\000' < "./$TERMS_FILE" | awk 'length($0) > 0' > "$T/terms"
  N_TERMS=$(wc -l < "$T/terms" | tr -d ' ')
fi

# Hides secret-shaped values and private words in the text column and cuts
# long lines. Every FINDING and HINT line goes through here.
# strict=1 (secret-shape) hides every value that follows a secret-like name.
mask() {
  awk -F '\t' -v strict="$1" -v max="$TEXT_MAX" -v termsfile="$T/terms" '
  BEGIN {
    nt = 0
    while ((getline line < termsfile) > 0) if (length(line) > 0) term[++nt] = tolower(line)
    close(termsfile)
  }
  # a private word is never printed, whichever check found the line
  function maskterms(s,   k, out, low, i, n) {
    for (k = 1; k <= nt; k++) {
      out = ""; low = tolower(s); n = length(term[k])
      while ((i = index(low, term[k])) > 0) {
        out = out substr(s, 1, i - 1) "[private word]"
        s = substr(s, i + n); low = substr(low, i + n)
      }
      s = out s
    }
    return s
  }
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
  # 1 = an unquoted value that reads as code, not as a literal: a call, a
  # dotted or subscripted name, a common keyword, or the name itself
  # (password=password).
  function codelike(v, name,   l) {
    l = tolower(v)
    if (v ~ /^[A-Za-z_][A-Za-z0-9_.]*[(]/) return 1
    if (v ~ /^[A-Za-z_][A-Za-z0-9_]*[.[][A-Za-z_"\047$]/) return 1
    if (l ~ /^(none|null|nil|true|false|undefined|str|string|int|bool|boolean|text|varchar|bytes)$/) return 1
    if (l == name) return 1
    return 0
  }
  function maskkv(s,   out, low, v, q, hide, name, pre) {
    out = ""
    low = tolower(s)
    while (match(low, /(password|passwd|pwd|secret|token|api[_-]?key|apikey|access[_-]?key|private[_-]?key|credential)[a-z0-9_]*["\047]?[ \t]*[:=][ \t]*/)) {
      name = substr(low, RSTART, RLENGTH); sub(/["\047]?[ \t]*[:=][ \t]*$/, "", name)
      pre = substr(low, 1, RSTART - 1)
      if (match(pre, /[a-z0-9_]+$/)) name = substr(pre, RSTART) name
      match(low, /(password|passwd|pwd|secret|token|api[_-]?key|apikey|access[_-]?key|private[_-]?key|credential)[a-z0-9_]*["\047]?[ \t]*[:=][ \t]*/)
      out = out substr(s, 1, RSTART + RLENGTH - 1)
      s = substr(s, RSTART + RLENGTH); low = substr(low, RSTART + RLENGTH)
      q = substr(s, 1, 1)
      if (q == "\"" || q == "\047") { out = out q; s = substr(s, 2); low = substr(low, 2) } else q = ""
      v = s
      if (q != "") { if (index(v, q) > 0) v = substr(v, 1, index(v, q) - 1) }
      else { if (match(v, /[ \t"\047,;)]/)) v = substr(v, 1, RSTART - 1) }
      # A value of 6 or more characters is hidden. Left readable: a complete
      # placeholder, and (outside strict mode) an unquoted value that reads
      # as code. A quoted literal is always hidden, whatever it holds.
      hide = (length(v) >= 6)
      if (placeholder(v, q != "")) hide = 0
      if (q == "" && strict != 1 && codelike(v, name)) hide = 0
      if (hide) out = out substr(v, 1, 2) "****"; else out = out v
      s = substr(s, length(v) + 1); low = substr(low, length(v) + 1)
    }
    return out s
  }
  # One URL: hides the password (it may hold @ : or /), a long key used as
  # the user name, and the whole path of a webhook address.
  function maskurl(u,   i, scheme, rest, at, p, ui, sl, c, first) {
    i = index(u, "://"); scheme = substr(u, 1, i + 2); rest = substr(u, i + 3)
    at = 0
    for (p = length(rest); p > 0; p--) if (substr(rest, p, 1) == "@") { at = p; break }
    if (at > 0) {
      ui = substr(rest, 1, at - 1)
      sl = match(ui, /[\/?#]/)
      c = index(ui, ":")
      if (!sl) {
        if (c) rest = substr(ui, 1, c) "****" substr(rest, at)
        else if (length(ui) >= 16) rest = substr(ui, 1, 2) "****" substr(rest, at)
      } else {
        # the @ may sit in the path or query (host:8080/x?mail=a@b), or the
        # password may hold a slash; only "host" or "host:port" before the
        # first slash reads as the first case
        first = substr(ui, 1, sl - 1)
        if (c && c < sl && first !~ /^[^:]*:[0-9]*$/) rest = substr(ui, 1, c) "****" substr(rest, at)
      }
    }
    if (tolower(rest) ~ /hook/) {
      p = index(rest, "/")
      if (p && length(rest) > p) rest = substr(rest, 1, p) "****"
    }
    return scheme rest
  }
  function maskurls(s,   out, a, n) {
    out = ""
    while (match(s, /[A-Za-z][A-Za-z0-9+.-]*:\/\/[^ \t"\047<>]+/)) {
      a = RSTART; n = RLENGTH   # maskurl runs match() itself
      out = out substr(s, 1, a - 1) maskurl(substr(s, a, n))
      s = substr(s, a + n)
    }
    return out s
  }
  # ?key=value and &token=value in a query string
  function maskquery(s,   out, low, v) {
    out = ""; low = tolower(s)
    while (match(low, /[?&][a-z0-9_.-]*(key|token|secret|sig|signature|password|passwd|pwd|auth)[a-z0-9_.-]*=/)) {
      out = out substr(s, 1, RSTART + RLENGTH - 1)
      s = substr(s, RSTART + RLENGTH); low = substr(low, RSTART + RLENGTH)
      v = s
      if (match(v, /[&# \t"\047<>)]/)) v = substr(v, 1, RSTART - 1)
      if (length(v) >= 4 && !placeholder(v, 0)) out = out "****"; else out = out v
      s = substr(s, length(v) + 1); low = substr(low, length(v) + 1)
    }
    return out s
  }
  # "Bearer abc123..." and "Basic dXNlcjpw..." in a header
  function maskauth(s,   out, low, m, v, w) {
    out = ""; low = tolower(s)
    while (match(low, /(bearer|basic)[ \t]+[a-z0-9._~+\/=-]+/)) {
      m = substr(s, RSTART, RLENGTH)
      v = m; sub(/^[A-Za-z]+[ \t]+/, "", v)
      w = substr(m, 1, length(m) - length(v))
      if (length(v) >= 8 && (v ~ /[0-9=+\/_]/ || length(v) >= 20)) m = w "****"
      out = out substr(s, 1, RSTART - 1) m
      s = substr(s, RSTART + RLENGTH); low = substr(low, RSTART + RLENGTH)
    }
    return out s
  }
  {
    # Secrets first, private words last: the "[private word]" marker holds a
    # space, which would cut a URL or a value in two and leave half unmasked.
    t = maskurls($3)
    t = maskquery(t)
    t = maskauth(t)
    t = maskkv(t)
    t = maskre(t, "(AKIA|ASIA)[0-9A-Z]+", 16, 4)
    t = maskre(t, "gh[pousr]_[A-Za-z0-9]+", 20, 4)
    t = maskre(t, "github_pat_[A-Za-z0-9_]+", 20, 11)
    t = maskre(t, "xox[baprs]-[A-Za-z0-9-]+", 14, 4)
    t = maskre(t, "[sr]k_live_[A-Za-z0-9]+", 16, 8)
    t = maskre(t, "sk-[A-Za-z0-9_-]+", 20, 3)
    t = maskre(t, "AIza[0-9A-Za-z_-]+", 30, 4)
    t = maskre(t, "eyJ[A-Za-z0-9_-]+\\.eyJ[A-Za-z0-9_.-]+", 20, 3)
    t = maskterms(t)
    if (length(t) > max) t = substr(t, 1, max) " ..."
    print $1 "\t" $2 "\t" t
  }'
}

TOTAL_FINDINGS=0
NOT_RUN=0
FIND=""
STATUS=ran
NOTE=""

# pick <find file>: for a check with more than CAP findings. Writes the CAP
# findings to show to $T/pick.show and "folder<TAB>count" lines, for every
# finding, to $T/pick.count. One pass; each finding is looked at once or twice.
pick() {
  awk -F '\t' -v cap="$CAP" -v perfile="$PER_FILE" -v showfile="$T/pick.show" -v countfile="$T/pick.count" '
  # 1 application code, 2 build, deploy and config, 3 CI, 4 docs, 5 tests,
  # 6 dot-folders, 7 generated and baseline files
  function class(f,   l) {
    l = tolower(f)
    if (l ~ /(^|\/)\.secrets\.baseline$/ || l ~ /baseline[^\/]*\.json$/) return 7
    if (l ~ /\.lock$/ || l ~ /-lock\.(json|ya?ml)$/ || l ~ /(^|\/)(go\.sum|bun\.lockb|npm-shrinkwrap\.json)$/) return 7
    if (l ~ /\.min\.(js|css)$/ || l ~ /\.(map|snap)$/ || l ~ /(^|\/)(dist|build|node_modules|vendor|third_party)\//) return 7
    if (l ~ /^\.github\// || l ~ /^\.gitlab-ci\.yml$/ || l ~ /^\.circleci\// || l ~ /^jenkinsfile$/ || l ~ /^azure-pipelines\.yml$/ || l ~ /^bitbucket-pipelines\.yml$/) return 3
    if (l ~ /(^|\/)\.[^\/]+\//) return 6
    if (l ~ /(^|\/)(tests?|__tests__|spec|specs|fixtures|testdata)\// || l ~ /(^|\/)test_[^\/]*$/ || l ~ /_test\.[a-z]+$/ || l ~ /\.(test|spec)\.[a-z]+$/) return 5
    if (l ~ /\.(md|rst|adoc|txt)$/ || l ~ /(^|\/)docs?\//) return 4
    if (l ~ /(^|\/)(dockerfile[^\/]*|makefile|procfile|[^\/]*\.(ya?ml|toml|ini|cfg|conf|json|tf|sh|env)|\.env[^\/]*)$/) return 2
    if (l ~ /(^|\/)(deploy|deployment|infra|ops|scripts|config|k8s|helm|terraform|ansible)\//) return 2
    return 1
  }
  function top(f,   i) {
    if (f == "-") return "(whole repo)"
    i = index(f, "/")
    return (i > 0) ? substr(f, 1, i - 1) : "(repo root)"
  }
  {
    n = NR; line[n] = $0; file[n] = $1
    c = class($1); t = top($1); cl[n] = c
    if (!(t in total)) torder[++nt] = t
    total[t]++
    k = c SUBSEP t
    if (!(k in qn)) { fl[c, ++nf[c]] = t; qp[k] = 1 }
    q[k, ++qn[k]] = n
  }
  END {
    picked = 0
    # first pass: class by class, one finding from each top-level folder in
    # turn, and no more than "perfile" from any one file
    for (c = 1; c <= 7 && picked < cap; c++) {
      more = 1
      while (more && picked < cap) {
        more = 0
        for (j = 1; j <= nf[c] && picked < cap; j++) {
          k = c SUBSEP fl[c, j]
          while (qp[k] <= qn[k]) {
            n = q[k, qp[k]++]
            if (taken[file[n]] < perfile) { taken[file[n]]++; sel[n] = 1; picked++; more = 1; break }
          }
        }
      }
    }
    # second pass: if the list is still short (a few files hold everything),
    # fill it in the same class order
    for (c = 1; c <= 7 && picked < cap; c++)
      for (j = 1; j <= nf[c] && picked < cap; j++) {
        k = c SUBSEP fl[c, j]
        for (i = 1; i <= qn[k] && picked < cap; i++) { n = q[k, i]; if (!sel[n]) { sel[n] = 1; picked++ } }
      }
    # printed class by class, and in file order inside a class
    for (c = 1; c <= 7; c++) for (n = 1; n <= NR; n++) if (sel[n] && cl[n] == c) print line[n] > showfile
    for (i = 1; i <= nt; i++) print torder[i] "\t" total[torder[i]] > countfile
  }' "$1"
}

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
  if [ "$total" -gt "$CAP" ]; then
    # too many to print: choose which to show, and count them all by folder
    : > "$T/pick.show"; : > "$T/pick.count"
    if pick "$FIND" 2>> "$T/stderr"; then
      shown=$(wc -l < "$T/pick.show" | tr -d ' ')
      mask "$strict" < "$T/pick.show" | awk -v c="$name" '{ print "FINDING\t" c "\t" $0 }'
      sort -t "$TAB" -k2,2nr -k1,1 "$T/pick.count" | awk -F '\t' -v c="$name" '{ print "COUNT\t" c "\t" $1 "\t" $2 }'
      NOTE="showing $shown of $total, application code first and at most $PER_FILE from one file where possible; the COUNT lines give the totals per top-level folder${NOTE:+; $NOTE}"
    else
      shown=$CAP
      head -n "$CAP" "$FIND" | mask "$strict" | awk -v c="$name" '{ print "FINDING\t" c "\t" $0 }'
      NOTE="showing the first $CAP of $total in file-name order (the step that chooses which to show failed)${NOTE:+; $NOTE}"
    fi
  elif [ "$total" -gt 0 ]; then
    mask "$strict" < "$FIND" | awk -v c="$name" '{ print "FINDING\t" c "\t" $0 }'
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
      if (u ~ /^[0-9.]+$/) continue   # an IP address: rule 2 decides
      if (!allowed(u)) bad = 1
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
  # It runs with a time limit: on a large repo it can take many minutes.
  # "set -m" gives it a process group of its own, so that it and the worker
  # processes it starts can all be stopped together. Returns 2 when stopped.
  local started=$SECONDS rc
  set -m
  detect-secrets scan --no-verify > "$T/ds.json" 2>> "$T/stderr" < /dev/null 9>&- &
  DS_PID=$!
  set +m
  while kill -0 "$DS_PID" 2>/dev/null; do
    if [ $((SECONDS - started)) -ge "$secret_timeout" ]; then
      stop_tool
      : > "$T/ds.json"
      return 2
    fi
    sleep 0.2 2>/dev/null || sleep 1
  done
  wait "$DS_PID" 2>/dev/null
  rc=$?
  DS_PID=""
  [ "$rc" -eq 0 ] || return 1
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

# Keeps the first finding for each file and line, in file order.
secret_merge() {
  awk -F '\t' '{ k = $1 "\t" $2; if (!(k in seen)) { seen[k] = 1; print } }' "$FIND" \
    | sort -t "$(printf '\t')" -k1,1 -k2,2n > "$T/sec.merged"
  cat "$T/sec.merged" > "$FIND"
}

check_secret_shape() {
  local used="" why="" rc
  if [ "$scanner_arg" = "auto" ] && command -v detect-secrets >/dev/null 2>&1; then
    if [ "$GIT_ENV_OK" -ne 1 ]; then
      # detect-secrets runs git itself; without the environment settings the
      # project's own git config could make that git run a command
      why="detect-secrets was not used, because the installed git is too old (before 2.31) to pass the scan's safety settings on to it; "
    else
      secret_detect_secrets
      rc=$?
      if [ "$rc" -eq 0 ]; then used="detect-secrets"
      elif [ "$rc" -eq 2 ]; then
        # stopped at the time limit: its partial output is thrown away, and
        # the check must not read as a full one
        : > "$FIND"
        STATUS=partly-checked
        why="detect-secrets was stopped after $secret_timeout seconds (the time limit; change it with --secret-timeout) and its partial output was discarded; "
      else why="detect-secrets is installed but did not run cleanly; "; : > "$FIND"
      fi
    fi
  fi
  # The built-in list always runs as well: detect-secrets and the list each
  # catch things the other does not.
  secret_builtin
  secret_merge
  if [ -n "$used" ]; then
    SECRET_SCANNER="$used, plus the built-in list"
    NOTE="used $used, plus the short built-in list"
  else
    NOTE="${why}used the built-in list, which is shallow: a few well-known key shapes and secret-like names only"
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
  g ls-files -s -z | zlines | grep -v "$SOH" | awk '$1 == "120000"' > "$T/links" || true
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
    # Signs that a workflow starts a database: a services image, docker run,
    # docker compose up, or a database installed or started as a package.
    # Lines that end in a backslash are joined first, so a "docker run" that
    # names its image some lines further down is still seen.
    : > "$T/ci.db"
    while IFS= read -r wf; do
      [ -f "./$wf" ] || continue
      awk -v dbfile="$T/ci.db" '
      function sign(s,   l) {
        l = tolower(s)
        # services: or a container image
        if (l ~ /image:[ \t]*["\047]?[a-z0-9.\/_-]*(postgres|postgis|mysql|mariadb|timescale|pgvector)/) return "image"
        # docker run ... <database image>
        if (l ~ /docker[ \t]+(container[ \t]+)?run[ \t]/ && l ~ /(^|[ \t\/"\047=])(postgres|postgis|mysql|mariadb|timescale|timescaledb|pgvector)([:@ \t"\047]|$)/) return "docker run"
        # docker compose up
        if (l ~ /docker[ -]compose([ \t]|$)/ && l ~ /[ \t]up([ \t]|$)/) return "compose"
        # installed as a package (the server, not only the client)
        if (l ~ /(apt|apt-get|dnf|yum|apk|brew|choco)[ \t]+(-[a-z-]+[ \t]+)*(install|add)[ \t]/ && l ~ /[ \t](postgresql(@?[0-9.]+)?|postgresql-server|postgresql-[0-9]+|mysql-server|mariadb-server|mariadb|mysql)([ \t]|$)/) return "package"
        # started as a service, or made by hand
        if (l ~ /(systemctl|service)[ \t]+(start[ \t]+)?(postgresql|mysql|mysqld|mariadb)/ || l ~ /brew[ \t]+services[ \t]+start[ \t]+(postgresql|mysql|mariadb)/) return "service"
        if (l ~ /(^|[^a-z0-9_])(initdb|createdb|pg_ctl|pg_ctlcluster)([^a-z0-9_]|$)/) return "service"
        return ""
      }
      { sub(/\r$/, "") }
      /^[ \t]*#/ { next }
      {
        if (held != "") { sub(/^[ \t]+/, ""); $0 = held " " $0; held = "" }
        if ($0 ~ /\\[ \t]*$/) { sub(/\\[ \t]*$/, ""); held = $0; next }
        if (sign($0) != "") print sign($0) >> dbfile
      }
      END { if (held != "" && sign(held) != "") print sign(held) >> dbfile }' < "./$wf" 2>> "$T/stderr" || SEARCH_FAILED=1
    done < "$T/workflows"
    [ -s "$T/ci.db" ] || add .github/workflows - "SQL migrations exist, but found no sign that a CI job starts a database (a services image, docker run, compose up, or a database package), so perhaps nothing builds the schema from empty"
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
  if [ -z "$TERMS_FILE" ]; then
    STATUS=not-checked
    NOTE="no .private-terms file in the repo root or in .overlay/"
    return 0
  fi
  if grep -q -x -F -- "$TERMS_FILE" "$T/files"; then
    add "$TERMS_FILE" - "the private word list itself is tracked by git"
  fi
  if [ "$N_TERMS" -gt 0 ]; then
    # one search for the whole list; awk then says which word each line holds
    search "$T/raw.term" -i -F -f "$T/terms" -- . ':(exclude).private-terms' ':(exclude).overlay/.private-terms'
    awk "$AWK_SPLIT"'
      NR == FNR { if (length($0) > 0) { n++; low[n] = tolower($0); len[n] = length($0); show[n] = substr($0, 1, (length($0) <= 3) ? 1 : 2) "***" } next }
      { splitgg($0); l = tolower(GT)
        for (k = 1; k <= n; k++) if (index(l, low[k]) > 0)
          print GF "\t" GL "\tprivate word " k " (" show[k] ", " len[k] " characters) appears on this line" }
    ' "$T/terms" "$T/raw.term" | sort -t "$TAB" -k1,1 -k2,2n >> "$FIND"
  fi
  NOTE="private words read from $TERMS_FILE: $N_TERMS; they are never printed in full"
}

# ---------------------------------------------------------------------------
# Pack checks
# ---------------------------------------------------------------------------

SQL_DONE=0
SQL_OK=0
SQL_NOTE=""
SQL_UNREAD=0
SQL_TABLES=0
SQL_NO_ORG=0
SQL_MAX_BYTES=10000000   # a .sql file larger than this is not read
SQL_MAX_STMT=200000      # a single statement longer than this is not read
# Reads every tracked .sql file once and writes "check<TAB>file<TAB>line<TAB>text"
# to sql.find, and "file<TAB>reason" to sql.unread for each file it could not
# read. The files reach awk on stdin, each after a marker line that carries
# its name, so no file name is ever an awk argument and awk can never sit
# waiting on the terminal.
sql_analyse() {
  local mark f size
  [ "$SQL_DONE" -eq 0 ] || return 0
  SQL_DONE=1
  : > "$T/sql.find"
  : > "$T/sql.unread"
  : > "$T/raw.sqlt"
  search "$T/raw.sqlt" -i -E -e "$RE_SQL_CREATE" -- '*.sql'
  if [ ! -s "$T/raw.sqlt" ]; then
    : > "$T/raw.orm"
    search "$T/raw.orm" -E -e "$RE_ORM_MIGRATION" -- .
    if [ -s "$T/raw.orm" ]; then
      SQL_NOTE="migrations found in a tool's own format, not SQL (for example Alembic, or another tool's Python or JavaScript migration files); the scan only understands SQL migrations for Postgres, so no table was checked"
    else
      SQL_NOTE="no SQL migrations found (no tracked .sql file creates a table)"
    fi
    return 0
  fi
  grep -E '\.sql$' "$T/files" | sort > "$T/sqlfiles"
  mark="@@lay-foundations-sql-file-$$-${RANDOM:-0}@@"
  : > "$T/sql.out"
  SQL_OK=1
  while IFS= read -r f; do
    if [ -L "./$f" ]; then
      printf '%s\t%s\n' "$f" "it is a symlink, which the scan does not follow" >> "$T/sql.unread"
      continue
    fi
    [ -f "./$f" ] || continue
    size=$(wc -c < "./$f" | tr -d ' ')
    if [ "${size:-0}" -gt "$SQL_MAX_BYTES" ]; then
      printf '%s\t%s\n' "$f" "too large to read ($size bytes; the limit is $SQL_MAX_BYTES)" >> "$T/sql.unread"
      continue
    fi
    printf '%s%s\n' "$mark" "$f"
    cat < "./$f"
    printf '\n'
  done < "$T/sqlfiles" | awk -v mark="$mark" -v maxstmt="$SQL_MAX_STMT" '
  function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
  function clean(nm) { gsub(/["`]/, "", nm); sub(/^.*\./, "", nm); return nm }
  function isorg(c) { return (c ~ /^(org|organi[sz]ation|tenant|workspace)_id$/) }
  function hasorgcol(list,   n, a, i, c, m, w, j) {
    n = split(list, a, ",")
    for (i = 1; i <= n; i++) {
      c = trim(a[i]); gsub(/["`()]/, " ", c); c = trim(c)
      m = split(c, w, " ")
      for (j = 1; j <= m; j++) if (isorg(w[j])) return 1
    }
    return 0
  }
  function adduniq(t, cols, f, l) { nu[t]++; ucols[t, nu[t]] = cols; ufile[t, nu[t]] = f; uline[t, nu[t]] = l }
  function parens(s,   i, d, c, start, n) {
    # the text inside the first top-level ( ... )
    d = 0; start = 0; n = length(s)
    for (i = 1; i <= n; i++) {
      c = substr(s, i, 1)
      if (c == "(") { d++; if (d == 1) start = i + 1 }
      else if (c == ")") { d--; if (d == 0) return substr(s, start, i - start) }
    }
    return (start ? substr(s, start) : "")
  }
  function process(s, f, l,   t, body, n, i, d, c, item, w, rest, cols, k, blen) {
    gsub(/[ \t\r\n]+/, " ", s); s = trim(tolower(s))
    if (s ~ /^create ((global |local )?(temporary|temp|unlogged) )?table /) {
      stm[f]++
      # In the "down" half of a migration nothing is built, so nothing counts.
      if (section == "down") { seen[f]++; return }
      t = s; sub(/^create ((global |local )?(temporary|temp|unlogged) )?table (if not exists )?/, "", t)
      rest = t; sub(/[ (].*$/, "", t); t = clean(t)
      if (t == "") return
      if (rest ~ /^[^ (]+ partition of / || rest ~ /^[^ (]+ as /) { seen[f]++; return }
      # no column list: not a statement this reader understands
      if (index(rest, "(") == 0) return
      seen[f]++
      if (!(t in tfile)) { order[++nt] = t }
      tfile[t] = f; tline[t] = l; dropped[t] = 0
      body = parens(rest)
      # split the body on top-level commas
      n = 0; d = 0; item = ""; blen = length(body)
      for (i = 1; i <= blen; i++) {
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
    if (section == "down") return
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
  # A statement is gathered piece by piece. Only statements that start with
  # create, alter or drop are kept; the rest (inserts, data) are skipped
  # without being stored, so a large data file costs little.
  function resetstmt() { stmt = ""; slen = 0; have = 0; keep = 0; toolong = 0 }
  function addpiece(p,   low) {
    if (!have) {
      if (p ~ /^[ \t]*$/) return
      have = 1; sl = ln
      low = tolower(substr(p, 1, 40))
      keep = (low ~ /^[ \t]*(create|alter|drop)([ \t]|$)/)
    }
    if (!keep) return
    if (toolong) return
    if (slen + length(p) > maxstmt) { toolong = 1; stmt = substr(stmt " " p, 1, 300); return }
    stmt = stmt " " p; slen += length(p) + 1
  }
  function endstmt() {
    if (have && keep) {
      if (toolong) {
        if (tolower(substr(stmt, 1, 300)) ~ /^ *(create|alter|drop) [^;]*(table|unique index)/) unread[file] = "a statement in it is too long to read"
      } else process(stmt, file, sl)
    }
    resetstmt()
  }
  BEGIN { resetstmt(); section = "up"; mlen = length(mark) }
  substr($0, 1, mlen) == mark {
    if (file != "") endstmt()
    file = substr($0, mlen + 1); forder[++nf] = file
    ln = 0; incomment = 0; indollar = 0; section = "up"; resetstmt()
    next
  }
  {
    ln++
    line = $0; sub(/\r$/, "", line)
    low = tolower(line)
    if (low ~ /create[ \t]+([a-z]+[ \t]+)*table/) rawct[file]++
    # "-- migrate:up", "-- +goose Down", "-- +migrate Up": one file, two halves
    if (low ~ /^[ \t]*--[ \t]*(migrate:|\+goose[ \t]+|\+migrate[ \t]+)(up|down)([^a-z]|$)/) {
      endstmt()
      section = (low ~ /(migrate:|goose[ \t]+|migrate[ \t]+)down/) ? "down" : "up"
      incomment = 0; indollar = 0
      next
    }
    if (!indollar) {
      if (incomment) {
        p = index(line, "*/")
        if (!p) next
        line = substr(line, p + 2); incomment = 0
      }
      while (1) {
        dd = index(line, "--"); cc = index(line, "/*")
        if (dd && (!cc || dd < cc)) { line = substr(line, 1, dd - 1); break }
        if (!cc) break
        q = index(substr(line, cc + 2), "*/")
        if (q) line = substr(line, 1, cc - 1) " " substr(line, cc + 2 + q + 1)
        else { line = substr(line, 1, cc - 1); incomment = 1; break }
      }
      # a psql command such as \set or \connect: not SQL, and it has no ";"
      if (line ~ /^[ \t]*\\/) next
    }
    nd = gsub(/\$[A-Za-z_]*\$/, "&", line)
    if (indollar || nd > 0) {
      addpiece(line)
      if (nd % 2 == 1) indollar = !indollar
      if (!indollar && line ~ /;[ \t]*$/) endstmt()
      next
    }
    while ((p = index(line, ";")) > 0) {
      addpiece(substr(line, 1, p - 1)); endstmt()
      line = substr(line, p + 1)
    }
    addpiece(line)
  }
  END {
    if (file != "") endstmt()
    # Backstop: a file that mentions CREATE TABLE, from which no table
    # statement could be read, was not understood. Say so; never stay silent.
    for (i = 1; i <= nf; i++) {
      f = forder[i]
      if (!(f in unread) && rawct[f] > 0 && stm[f] == 0) unread[f] = "it mentions CREATE TABLE, but no table statement in it could be read"
      if (!(f in unread) && stm[f] > seen[f]) unread[f] = "a CREATE TABLE statement in it could not be read"
      if (f in unread) print "UNREAD\t" f "\t" unread[f]
    }
    for (i = 1; i <= nt; i++) {
      t = order[i]
      if (dropped[t]) continue
      if (t ~ /^(schema_migrations|alembic_version|migrations|flyway_schema_history|django_migrations|ar_internal_metadata)$/) continue
      if (t ~ /^knex_migrations/) continue
      if (t ~ /^(orgs?|organi[sz]ations?|tenants?|workspaces?)$/) continue
      counted++
      if (!hasorg[t]) {
        noorg++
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
    print "TALLY\t" (counted + 0) "\t" (noorg + 0)
  }' > "$T/sql.out" 2>> "$T/stderr" || SQL_OK=0
  if [ "$SQL_OK" -ne 1 ]; then
    SQL_NOTE="the SQL files could not be read (the reading step failed)"
    return 0
  fi
  awk -F '\t' '$1 == "UNREAD" { print $2 "\t" $3 }' "$T/sql.out" >> "$T/sql.unread"
  awk -F '\t' '$1 != "UNREAD" && $1 != "TALLY"' "$T/sql.out" > "$T/sql.find"
  SQL_TABLES=$(awk -F '\t' '$1 == "TALLY" { print $2 }' "$T/sql.out")
  SQL_NO_ORG=$(awk -F '\t' '$1 == "TALLY" { print $3 }' "$T/sql.out")
  SQL_UNREAD=$(wc -l < "$T/sql.unread" | tr -d ' ')
  if [ "$SQL_UNREAD" -gt 0 ]; then
    skipped sql-files "$SQL_UNREAD" "SQL files the table checks could not read: $(awk -F '\t' 'NR <= 3 { printf "%s%s (%s)", (NR > 1 ? "; " : ""), $1, $2 } END { if (NR > 3) printf "; and %d more", NR - 3 }' "$T/sql.unread")"
  fi
}

sql_check() {
  sql_analyse
  if [ "$SQL_OK" -ne 1 ]; then
    STATUS=not-checked
    NOTE=$SQL_NOTE
    return 0
  fi
  awk -F '\t' -v c="$1" '$1 == c { print $2 "\t" $3 "\t" $4 }' "$T/sql.find" >> "$FIND"
  NOTE="read as Postgres SQL; migrations in any other format (for example Alembic or another tool's own files) were not read"
  if [ "$SQL_UNREAD" -gt 0 ]; then
    STATUS=partly-checked
    NOTE="$SQL_UNREAD SQL file(s) could not be read, so tables in them were not checked (see the SKIPPED sql-files line); $NOTE"
  fi
}

# The checks that need an organisation column pass over a table without one.
# Say so: a silent 0 would read as a pass for tables nobody looked at.
sql_org_check() {
  local why were
  sql_check "$1"
  [ "$SQL_OK" -eq 1 ] && [ "$SQL_NO_ORG" -gt 0 ] || return 0
  why="for having no organisation column (table-no-org lists them)"
  if [ "$SQL_NO_ORG" -eq "$SQL_TABLES" ]; then
    STATUS=not-checked
    were="all $SQL_TABLES tables were"
    [ "$SQL_TABLES" -ne 1 ] || were="the only table was"
    NOTE="$were skipped $why, so this check looked at none; $NOTE"
  else
    were=were
    [ "$SQL_NO_ORG" -ne 1 ] || were=was
    NOTE="$SQL_NO_ORG of $SQL_TABLES tables $were skipped $why; $NOTE"
  fi
}

check_table_no_org() { sql_check table-no-org; }
check_no_row_security() { sql_org_check no-row-security; }
check_unique_no_org() { sql_org_check unique-no-org; }
check_counting_id() { sql_org_check counting-id; }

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
  search_files "$T/raw.bk" -i -E -e "$RE_BACKUP" -- '*.md' '*.rst' '*.adoc' '*.txt' 'docs/*' ':(exclude)READINESS.md'
  search_files "$T/raw.rs" -i -E -e "$RE_RESTORE" -- '*.md' '*.rst' '*.adoc' '*.txt' 'docs/*' ':(exclude)READINESS.md'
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
  if [ "$SEARCH_FAILED" -ne 0 ]; then
    printf 'HINT\t%s\t-\t-\tnot checked: a search command failed\n' "$1"
    SEARCH_FAILED=0
  elif [ -s "$2" ]; then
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

print_info
binary_lists
if [ "$N_BINARY" -gt 0 ]; then
  skipped binary-files "$N_BINARY" "binary files (a zero byte near the start); their content was not searched"
fi
if [ "$N_HIDDEN" -gt 0 ]; then
  printf 'INFO\tmarked-binary\t%s text files are marked as binary by the project (.gitattributes); they were searched anyway\n' "$N_HIDDEN"
fi
if [ "$N_HIDDEN_ODD" -gt 0 ]; then
  skipped marked-binary-odd-names "$N_HIDDEN_ODD" "text files marked as binary by the project whose names hold a quote, backslash, tab or newline; their content was not searched"
fi
packs_on="core"
[ "$P_CUSTOMER" -eq 1 ] && packs_on="$packs_on customer-data"
[ "$P_LOGINS" -eq 1 ] && packs_on="$packs_on logins"
[ "$P_HOSTED" -eq 1 ] && packs_on="$packs_on hosted"
[ "$P_PAID" -eq 1 ] && packs_on="$packs_on paid-ai"
printf 'INFO\tpacks\t%s\n' "$packs_on"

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

printf 'DONE\t%s\t%s\t%s\n' "$TOTAL_FINDINGS" "$NOT_RUN" "$SKIPPED_LINES"
exit 0
