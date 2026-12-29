#!/usr/bin/env python3
"""Pattern census: count "same job, many ways" text patterns per area.

  python3 -I pattern_census.py <checkout> <out.md> [--patterns <patterns.json>]

The function index only finds copies that are FUNCTIONS. This script asks a
different question: for each recurring job (a button, a pop-up, a settings
read, a date format), how many ways is it done, and is a shared version being
bypassed? It answers with plain regex counts over git-tracked files.

The patterns come from a JSON file (default: patterns.example.json next to this
script). The example is a generic starting list for a React + Python project.
Copy it, then add your project's own shared components and helpers, because the
useful rows are always "shared thing X" against "hand-built version of X".

Counts are LEADS, not findings: comments and strings can match, and aliased
imports or classes built in code are missed. Open real examples before a count
drives a decision. Read-only; standard library only; never runs the code.
"""
import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
from collections import defaultdict

TEST = re.compile(
    r"(^|/)(tests?|__tests__|e2e|fixtures)/|(^|/)test_[^/]*\.py$|\.(test|spec)\.[jt]sx?$"
    r"|(^|/)conftest\.py$|_test\.(py|sh|go)$"
)


def main():
    ap = argparse.ArgumentParser(description="Count same-job-many-ways text patterns per area.")
    ap.add_argument("root")
    ap.add_argument("out")
    ap.add_argument("--patterns", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "patterns.example.json"))
    args = ap.parse_args()

    try:
        with open(args.patterns, encoding="utf-8") as fh:
            cfg = json.load(fh)
    except (OSError, ValueError) as exc:
        sys.exit(f"ERROR: cannot read patterns file {args.patterns}: {exc}")

    if not isinstance(cfg, dict):
        sys.exit(f"ERROR: {args.patterns} must be a JSON object with a 'patterns' list")

    # -z: NUL-separated and unquoted, so file names with spaces or non-ASCII
    # characters are not skipped.
    ls = subprocess.run(["git", "-C", args.root, "ls-files", "-z"], capture_output=True, text=True)
    if ls.returncode != 0:
        sys.exit(f"ERROR: git ls-files failed in {args.root}: {ls.stderr.strip()}")
    files = [f for f in ls.stdout.split("\0") if f]

    def str_list(value, what, i):
        if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
            sys.exit(f"ERROR: pattern {i} in {args.patterns}: '{what}' must be a list of strings")
        return value

    # areas: ordered list of [path prefix, area name]; first match wins.
    areas = []
    for a in cfg.get("areas", []):
        if not (isinstance(a, list) and len(a) == 2 and all(isinstance(v, str) for v in a)):
            sys.exit(f"ERROR: each entry of 'areas' in {args.patterns} must be [path prefix, area name]")
        areas.append((a[0], a[1]))

    def area(path):
        for prefix, name in areas:
            if path.startswith(prefix):
                return name
        return path.split("/", 1)[0] if "/" in path else "(root)"

    patterns = []
    for i, row in enumerate(cfg.get("patterns", [])):
        try:
            rx = re.compile(row["regex"], re.M)
            patterns.append((str(row["group"]), str(row["label"]), str_list(row.get("files", ["*"]), "files", i),
                             str_list(row.get("under", [""]), "under", i), rx))
        except (KeyError, TypeError, re.error) as exc:
            sys.exit(f"ERROR: pattern {i} in {args.patterns} is invalid: {exc}")
    if not patterns:
        sys.exit(f"ERROR: no patterns in {args.patterns}")

    def wanted(path, globs, under):
        name = path.rsplit("/", 1)[-1]
        return any(path.startswith(u) for u in under) and any(fnmatch.fnmatch(name, g) for g in globs)

    res = [{"n": 0, "files": 0, "by": defaultdict(lambda: [0, 0]), "ex": [], "tn": 0} for _ in patterns]
    for path in files:
        idx = [i for i, (_, _, globs, under, _) in enumerate(patterns) if wanted(path, globs, under)]
        if not idx:
            continue
        try:
            with open(os.path.join(args.root, path), encoding="utf-8", errors="replace") as fh:
                src = fh.read()
        except OSError:
            continue
        is_test = bool(TEST.search(path))
        a = area(path)
        for i in idx:
            hits = list(patterns[i][4].finditer(src))
            if not hits:
                continue
            r = res[i]
            if is_test:
                r["tn"] += len(hits)
                continue
            r["n"] += len(hits)
            r["files"] += 1
            r["by"][a][0] += len(hits)
            r["by"][a][1] += 1
            if len(r["ex"]) < 40:
                line = src.count("\n", 0, hits[0].start()) + 1
                r["ex"].append((a, f"{path}:{line}"))

    try:
        o = open(args.out, "w", encoding="utf-8")
    except OSError as exc:
        sys.exit(f"ERROR: cannot write {args.out}: {exc}")
    with o:
        o.write("# Pattern census: text-pattern counts per job, per area\n\n")
        o.write("Non-test files only (the last column shows matches in test files, for scale). ")
        o.write("`sites/files`. Regex on source text: leads, not findings.\n")
        cur = None
        for i, (group, label, _, _, _) in enumerate(patterns):
            if group != cur:
                cur = group
                o.write(f"\n## {group}\n\n| Pattern | Total sites / files | By area (sites/files) | Examples | In tests |\n|---|---|---|---|---|\n")
            r = res[i]
            by = ", ".join(f"{a} {v[0]}/{v[1]}" for a, v in sorted(r["by"].items(), key=lambda kv: -kv[1][0]))
            seen, ex = set(), []
            for a, e in r["ex"]:
                if a not in seen:
                    seen.add(a)
                    ex.append(e)
            o.write(f"| {label} | {r['n']} / {r['files']} | {by} | {'; '.join(ex[:4])} | {r['tn']} |\n")
    print("wrote", args.out)


if __name__ == "__main__":
    main()
