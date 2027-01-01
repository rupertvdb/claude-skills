#!/usr/bin/env bash
# Mutation check for the scan tests: breaks scan.sh in one place at a time
# and confirms that tests/run.sh notices. A mutant that run.sh does not
# notice ("SURVIVED") means a check or pattern is not really tested.
#
# Four kinds of mutant:
#   off     a whole check is switched off (it reports nothing)
#   never   one pattern is replaced by one that never matches
#   always  one pattern is replaced by one that matches every line
#   filter  one decision inside an awk filter is broken (see FILTERS below)
#
# Four patterns are only a cheap first pass, with an awk filter after them
# that makes the real decision (RE_HOST_FIRST, RE_ENV_READ, RE_ENV_SHELL,
# RE_CLIMB). Making those match every line changes nothing by design, so
# "always" skips them; the "filter" mutants cover the decisions instead.
#
#   tests/mutation-check.sh           all mutants
#   tests/mutation-check.sh off       only one kind
#   tests/mutation-check.sh filter masking   only the filter mutants whose
#                                     label holds that word
#
# Slow (one full test run per mutant). Run it by hand after changing scan.sh
# or the fixtures. It never changes scan.sh itself: mutants are temp copies.
set -u
LC_ALL=C
export LC_ALL

HERE=$(cd "$(dirname "$0")" && pwd)
SCAN=$HERE/../skills/lay-foundations/scan.sh
kinds=${1:-off never always filter}
only=${2:-}
M=$(mktemp -d "${TMPDIR:-/tmp}/lay-foundations-mutants.XXXXXX") || exit 2
trap 'rm -rf "$M"' EXIT

killed=0
survived=0

try() { # label, mutant file
  if cmp -s "$SCAN" "$2"; then
    printf 'ERROR     %s: the mutation changed nothing\n' "$1"
    survived=$((survived + 1))
    return
  fi
  if SCAN_SH="$2" FAIL_FAST=1 bash "$HERE/run.sh" > /dev/null 2>&1; then
    printf 'SURVIVED  %s\n' "$1"
    survived=$((survived + 1))
  else
    printf 'killed    %s\n' "$1"
    killed=$((killed + 1))
  fi
}

# label|sed expression. Each one breaks a single decision in scan.sh.
# shellcheck disable=SC2016
FILTERS='hard-host: every host name is flagged|s/^    if (h == "localhost") return 1$/    return 0/
hard-host: loopback and mask addresses are flagged|s/if (a\[1\] == 127 || a\[1\] == 255 || ip == "0.0.0.0") return 1/if (0) return 1/
hard-host: documentation address ranges are flagged|s/if (a\[1\] == 192 && a\[2\] == 0 && a\[3\] == 2) return 1/if (0) return 1/
hard-host: file names count as host names|s/^  function filelike(h,   n, a, tld) {$/  function filelike(h,   n, a, tld) { return 0/
env-undocumented: the documented list is ignored|s/^    if (nm in doc) return$/    if (0) return/
env-undocumented: system variables are flagged|s/^    if (nm ~ \/^(HOME|PATH|.*$/    if (0) return/
env-undocumented: every ${NAME} in a shell file is a read|s/^      if (nxt ~ .*) note(nm)$/      note(nm)/
outside-import: any climb counts|s/if (steps > depth) { hit = 1; break }/if (steps > 0) { hit = 1; break }/
outside-import: mid-path climbs count|s/^      if (pre == "\/" || pre == ".") continue$/      if (0) continue/
outside-import: every symlink is flagged|s/^      if (out) print path/      if (1) print path/
ci-runner: hosted runner labels are not recognised|s/^      else if (low ~ \/(ubuntu|windows|macos)-\/) hosted = 1$//
table checks: no column counts as the organisation|s/function isorg(c) { return (.*$/function isorg(c) { return 0 }/
table checks: every column counts as the organisation|s/function isorg(c) { return (.*$/function isorg(c) { return 1 }/
table checks: dropped tables are still reported|s/^      if (dropped\[t\]) continue$//
count checks: one file is enough to report|s/^    if (n < 2) exit$/    if (n < 1) exit/
masking: a URL password with no user name is not hidden|s#^        if (c) rest = #        if (c > 1) rest = #
masking: any value starting with $ < { or holding ( is shown|s#^      if (placeholder(v, q != "")) hide = 0$#      if (v ~ /^[$<{]/ || v ~ /[(]/) hide = 0#
masking: placeholders are hidden|s#^      if (placeholder(v, q != "")) hide = 0$##
masking: a quoted $NAME is shown|s#^    if (!quoted && v ~ #    if (v ~ #
masking: an unquoted function call is hidden|s#^      if (q == "" && strict != 1 && codelike(v, name)) hide = 0$##
masking: function calls are shown in strict mode too|s#^      if (q == "" && strict != 1 && codelike#      if (q == "" \&\& codelike#
secret-shape: a URL password needs a user name|s#^\(RE_SECRET_URL=.*://\[^/\[:space:\]:@\]\)\*:#\1+:#
file names: the example env file is passed to sed as an argument|s#< "./\$f" >> "\$T/env.doc"#"$f" >> "$T/env.doc"#
file names: the requirements file is passed to grep as an argument|s#< "./\$req" | grep#"$req" | grep#
file names: SQL files are passed to cat as an argument|s#^    cat < "./\$f"$#    cat "$f"#
file names: quoted names in search output are not read|s#^  if (substr(s, 1, 1) == "\\"") {$#  if (0) {#
file names: names with a newline are not reported|s#^    skipped odd-file-names .*$#    :#
git config: core.fsmonitor is left on|s# -c core.fsmonitor=false##
git config: filter commands are left on|s#^    GITC+=(-c "filter.\$name.clean=".*$#    :#
git config: a repo with core.worktree is accepted|s#^\[ -z "\$(g config --includes --get core.worktree 2>/dev/null)" \] \\$#[ -z "" ] \\#
nothing tracked: the scan carries on|s#^if \[ "\$N_TRACKED" -eq 0 \]; then$#if false; then#
skip-worktree files are not reported|s#^    skipped sparse-files .*$#    :#
environment: GIT_DIR is left set|s#^unset GIT_DIR .*$##
environment: the git settings are not passed to child processes|s#^export GIT_CONFIG_COUNT$##
old git: detect-secrets is started anyway|s#^    if \[ "\$GIT_ENV_OK" -ne 1 \]; then$#    if false; then#
partial clone: git is allowed to fetch|s# -c protocol.allow=never##;s#^GIT_ALLOW_PROTOCOL= .*$#unset GIT_ALLOW_PROTOCOL#;s#^GIT_NO_LAZY_FETCH=1 .*$#unset GIT_NO_LAZY_FETCH#
masking: private words are replaced before the secrets are hidden|s#t = maskurls(\$3)#t = maskurls(maskterms($3))#
time limit: detect-secrets may run for ever|s#if \[ \$((SECONDS - started)) -ge "\$secret_timeout" \]; then#if false; then#
time limit: only the tool itself is stopped, not what it started|s#kill -TERM -- "-\$DS_PID" 2>/dev/null#kill -TERM "$DS_PID" 2>/dev/null#;s#kill -KILL -- "-\$DS_PID" 2>/dev/null#kill -KILL "$DS_PID" 2>/dev/null#
time limit: a stopped run reads as a full check|s#^        STATUS=partly-checked$##
time limit: the partial output of a stopped run is kept|s#^      : > "\$T/ds.json"$##;s#^      return 2$#      return 0#
time limit: any --secret-timeout value is accepted|s#^  ""|\*\[!0-9\]\*|0\*) die "--secret-timeout must.*$#  "") : ;;#
which 50: every file counts as application code|s#^  function class(f,   l) {$#  function class(f,   l) { return 1#
which 50: no limit per file|s#if (taken\[file\[n\]\] < perfile)#if (1)#
which 50: places are not shared between folders|s#picked++; more = 1; break }#picked++; more = 1 }#
which 50: COUNT lines are not printed|s#^      sort -t "\$TAB" -k2,2nr -k1,1 "\$T/pick.count".*$##
which 50: the choosing step is skipped|s#^    if pick "\$FIND" 2>> "\$T/stderr"; then$#    if false; then#
CI database: a services image is not recognised|/# services: or a container image/{n;d;}
CI database: docker run is not recognised|/# docker run ... <database image>/{n;d;}
CI database: docker compose up is not recognised|/# docker compose up$/{n;d;}
CI database: an installed package is not recognised|/# installed as a package/{n;d;}
CI database: a started service is not recognised|/# started as a service, or made by hand/{n;d;}
CI database: continued lines are not joined|s#^        if (\$0 ~ /.*held = \$0; next }$##
CI database: a client-only package counts as a database|s#\[ \\t\](postgresql(@?\[0-9.\]+)?|#[ \\t](postgresql[a-z-]*|#
CI database: any compose command counts|s# \&\& l ~ /\[ \\t\]up(\[ \\t\]|\$)/) return "compose"#) return "compose"#
CI database: commented-out lines are read|s#^      /^\[ \\t\]\*\#/ { next }$##
untracked files are not reported|s#^    skipped untracked-files .*$#    :#
last line: no DONE line after the checks|s#^printf .DONE.t%s.t%s.t%s.n. "\$TOTAL_FINDINGS".*$##
interrupted: the message goes wherever output points|s#not checked\\n" >&9; stop_tool; exit 2#not checked\\n"; stop_tool; exit 2#
SQL: a comment block over several lines is not followed|s#else { line = substr(line, 1, cc - 1); incomment = 1; break }#else { line = substr(line, 1, cc - 1); break }#
SQL: psql commands are read as SQL|s#^      if (line ~ /^\[ \\t\]\*\\\\/) next$##
SQL: the up and down halves are read as one|s#^      section = (low ~ .*$#      section = "up"#
SQL: tables made in the down half count|s#if (section == "down") { seen\[f\]++; return }##
SQL: backstop for a file with no readable statement is off|s#rawct\[f\] > 0 \&\& stm\[f\] == 0#0#
SQL: backstop for one unreadable statement is off|s#!(f in unread) \&\& stm\[f\] > seen\[f\]#0#
SQL: a statement with no column list counts as a table|s#^      if (index(rest, "(") == 0) return$##
SQL: no size limit on a file|s#-gt "\$SQL_MAX_BYTES"#-gt 999999999999#
SQL: no length limit on a statement|s#if (slen + length(p) > maxstmt)#if (0)#
SQL: skipped tables are not mentioned|s#^  sql_check "\$1"$#  sql_check "$1"; return 0#
SQL: a check that skipped every table still says it ran|s#"\$SQL_NO_ORG" -eq "\$SQL_TABLES"#1 -eq 0#
SQL: tables that never count are in the tally|s#^      if (dropped\[t\]) continue$#      if (dropped[t]) { counted++; continue }#
SQL: a failing reading step goes unnoticed|s#2>> "\$T/stderr" || SQL_OK=0#2>> "$T/stderr"#
SQL: DISABLE ROW LEVEL SECURITY is ignored|s#if (rest ~ /disable row level security/) rls\[t\] = 0#if (0) rls[t] = 0#
SQL: NO FORCE ROW LEVEL SECURITY is ignored|s#if (rest ~ /no force row level security/) force\[t\] = 0#if (0) force[t] = 0#
attributes: text marked as binary is not searched|s#^  if \[ "\$N_HIDDEN" -gt 0 \]; then$#  if false; then#
attributes: a marked file is never tested for content|s#^        if is_binary "\$f"; then$#        if true; then#
attributes: binary files are not reported|s#^if \[ "\$N_BINARY" -gt 0 \]; then$#if false; then#
search: a failing search goes unnoticed|s#^  \[ "\$rc" -le 1 \] || SEARCH_FAILED=1$##
search: a failing file listing goes unnoticed|s#^  rc=\$?; \[ "\$rc" -le 1 \] || LIST_FAILED=1$##
search: a failed hint search reads as no sign|s#^    printf .HINT.t%s.t-.t-.tnot checked: a search command failed.n. "\$1"$#    printf "HINT\\t%s\\t-\\t-\\tno sign found\\n" "$1"#
detect-secrets: run without --no-verify|s#detect-secrets scan --no-verify#detect-secrets scan#
detect-secrets: its findings are dropped|s#print fn "\\t" v "\\t" ty " (found by detect-secrets, value not shown)"##
detect-secrets: a failure is not mentioned|s#else why="detect-secrets is installed but did not run cleanly; "; : > "\$FIND"#else : > "$FIND"#
hard-host: bare IP addresses are not looked at|s#^    while (!bad \&\& match(s, /\[0-9\]+.*$#    while (0) {#
private words: the list in .overlay/ is not used|s#^elif \[ -f .overlay/.private-terms \].*$#elif false; then TERMS_FILE=.overlay/.private-terms#
private words: Windows line ends stay on the words|s#tr -d .\\r\\000. < "./\$TERMS_FILE"#cat < "./$TERMS_FILE"#
private words: every word is searched alone, the list is ignored|s#search "\$T/raw.term" -i -F -f "\$T/terms"#search "$T/raw.term" -i -F -e ZZ_NEVER_ZZ#
masking: private words are printed by other checks|s#^    t = maskterms(t)$##
masking: URLs are left as they are|s#^    t = maskurls(\$3)$#    t = $3#
masking: a long key used as the user name of a URL is shown|s#^        else if (length(ui) >= 16) rest = .*$##
masking: a URL password with a slash in it is shown|s#^        if (c \&\& c < sl \&\& first .*$##
masking: a port number counts as a password|s#if (c \&\& c < sl \&\& first !~ /^\[^:\]\*:\[0-9\]\*\$/) rest#if (c \&\& c < sl) rest#
masking: a webhook path is shown|s#if (tolower(rest) ~ /hook/) {#if (0) {#
masking: query values are shown|s#^    t = maskquery(t)$##
masking: a placeholder in a query string is hidden|s#if (length(v) >= 4 \&\& !placeholder(v, 0)) out#if (length(v) >= 4) out#
masking: Bearer and Basic values are shown|s#^    t = maskauth(t)$##
masking: any word after Basic is hidden|s#if (length(v) >= 8 \&\& (v ~ /\[0-9=+\\/_\]/ || length(v) >= 20)) m = w#if (length(v) >= 8) m = w#
masking: an unquoted value without a digit is shown|s#hide = (length(v) >= 6)$#hide = (length(v) >= 6 \&\& (q != "" || strict == 1 || v ~ /[0-9]/))#
masking: values are printed as they are|s/if (hide) out = out substr(v, 1, 2) "\*\*\*\*"; else out = out v/out = out v/'

bash "$HERE/run.sh" > /dev/null 2>&1 || { echo "run.sh fails before any mutation; fix that first" >&2; exit 2; }

for kind in $kinds; do
  case "$kind" in
    off)
      sed -n 's/^\(check_[a-z_]*\)() {.*/\1/p' "$SCAN" > "$M/names"
      while IFS= read -r fn; do
        sed "s/^$fn() {/$fn() { return 0;/" "$SCAN" > "$M/scan.sh"
        try "off     $fn" "$M/scan.sh"
      done < "$M/names"
      ;;
    never|always)
      if [ "$kind" = "never" ]; then new="ZZ_NEVER_MATCHES_ZZ"; else new="."; fi
      sed -n 's/^\(RE_[A-Z_]*\)=.*/\1/p' "$SCAN" > "$M/names"
      while IFS= read -r re; do
        if [ "$kind" = "always" ]; then
          case "$re" in
            RE_HOST_FIRST|RE_ENV_READ|RE_ENV_SHELL|RE_CLIMB)
              printf 'skipped   always  %s (first pass only; see the filter mutants)\n' "$re"
              continue ;;
          esac
        fi
        sed "s/^$re=.*/$re='$new'/" "$SCAN" > "$M/scan.sh"
        try "$kind  $re" "$M/scan.sh"
      done < "$M/names"
      ;;
    filter)
      printf '%s\n' "$FILTERS" > "$M/filters"
      while IFS='|' read -r label expr; do
        [ -n "$label" ] || continue
        case "$label" in *"$only"*) ;; *) continue ;; esac
        sed "$expr" "$SCAN" > "$M/scan.sh"
        try "filter  $label" "$M/scan.sh"
      done < "$M/filters"
      ;;
    *) echo "unknown kind: $kind" >&2; exit 2 ;;
  esac
done

printf '\n%s killed, %s survived\n' "$killed" "$survived"
[ "$survived" -eq 0 ]
