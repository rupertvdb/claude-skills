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
masking: a URL password with no user name is not hidden|s#^    while (match(t, /:.*$#    while (match(t, /:\\/\\/[^\\/ \\t:@]+:[^\\/ \\t:@]+@/)) {#
masking: any value starting with $ < { or holding ( is shown|s#^      if (placeholder(v, q != "")) hide = 0$#      if (v ~ /^[$<{]/ || v ~ /[(]/) hide = 0#
masking: placeholders are hidden|s#^      if (placeholder(v, q != "")) hide = 0$##
masking: a quoted $NAME is shown|s#^    if (!quoted && v ~ #    if (v ~ #
masking: an unquoted function call is hidden|s#^      if (q == "" && strict != 1 && v ~ .*$##
masking: function calls are shown in strict mode too|s#^      if (q == "" && strict != 1 && v ~ #      if (q == "" \&\& v ~ #
secret-shape: a URL password needs a user name|s#^\(RE_SECRET_URL=.*://\[^/\[:space:\]:@\]\)\*:#\1+:#
file names: the example env file is passed to sed as an argument|s#< "./\$f" >> "\$T/env.doc"#"$f" >> "$T/env.doc"#
file names: the requirements file is passed to grep as an argument|s#< "./\$req" | grep#"$req" | grep#
file names: SQL files are passed to awk without the ./ prefix|s#"./\$f" >> "\$T/sql.args"#"$f" >> "$T/sql.args"#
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
