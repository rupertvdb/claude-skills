#!/usr/bin/env python3
"""Whole-codebase function index: duplicates, near-duplicates, hotspots.

Why this exists: a model reviewing a codebase area by area cannot see that the
same helper was written again in a different area. This script indexes EVERY
function across the whole tree so duplication that crosses area boundaries is
visible, and gives the reviewers hard evidence instead of impressions.

  python3 -I function_index.py <root> --out <dir> [--include-tests] [--min-lines 6]

Writes into <dir>:
  function-index.json   every function: file, line, length, complexity, hashes
  duplicates.md         exact copies, near copies (same shape, renamed
                        variables/constants) and same-name helpers across files
  hotspots.md           longest and most complex functions, largest files

Functions shorter than --min-lines are kept when they do enough to be worth
sharing (MIN_TOKENS below), and copies made only of those get their own sections,
so small copies are seen without burying the big ones.

Python is analysed with the real AST (exact). JavaScript/TypeScript is
best-effort (regex + brace matching): treat its results as leads, not proof.
Read-only; standard library only; never executes the code it analyses.
"""
import argparse
import ast
import collections
import copy
import hashlib
import json
import os
import re
import subprocess
import sys

SKIP_DIRS = {
    ".git", "node_modules", ".venv", "venv", "__pycache__", "dist", "build",
    ".next", ".mypy_cache", ".pytest_cache", "coverage", ".tox", "site-packages",
}
SKIP_PATH_PARTS = ("alembic/versions", "migrations/versions")
# A short function is judged by how much it does, not by its line count. Below the
# first number it is a stub or a getter. Below the second, "same shape" means
# nothing: every one-line wrapper looks like every other.
MIN_TOKENS = 8
MIN_TOKENS_NEAR = 20
TEST_HINTS = ("/tests/", "/test/", "__tests__", "/e2e/", "/fixtures/")


def is_test(path):
    base = os.path.basename(path)
    return (
        base.startswith("test_") or base.endswith("_test.py")
        or ".test." in base or ".spec." in base
        or any(h in path for h in TEST_HINTS)
    )


def tracked_files(root):
    """Files git tracks (respects .gitignore, skips worktree copies). None if not a repo."""
    try:
        r = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True,
                           timeout=60, check=True)
    except (OSError, subprocess.SubprocessError):
        return None
    return [p for p in r.stdout.decode("utf-8", "ignore").split("\0") if p]


def walk(root, include_tests):
    tracked = tracked_files(root)
    if tracked is not None:
        candidates = tracked
    else:  # not a git repo: fall back to a directory walk
        candidates = []
        for dp, dns, fns in os.walk(root):
            dns[:] = [d for d in dns if d not in SKIP_DIRS and not d.startswith(".")]
            candidates += [os.path.relpath(os.path.join(dp, f), root).replace(os.sep, "/")
                           for f in fns]
    for relp in candidates:
        ext = os.path.splitext(relp)[1]
        if ext not in (".py", ".js", ".jsx", ".ts", ".tsx"):
            continue
        parts = relp.split("/")
        if any(d in SKIP_DIRS for d in parts[:-1]):
            continue
        if any(p in relp for p in SKIP_PATH_PARTS):
            continue
        if not include_tests and is_test("/" + relp):
            continue
        path = os.path.join(root, relp)
        if os.path.isfile(path):
            yield path, relp, ext


# ---------------------------------------------------------------- python

class Normalizer(ast.NodeTransformer):
    """Alpha-rename locals and blank literals so copy-with-tweaks hash equal."""

    def __init__(self):
        self.names = {}

    def _n(self, name):
        return self.names.setdefault(name, f"v{len(self.names)}")

    def visit_Name(self, node):
        return ast.copy_location(ast.Name(id=self._n(node.id), ctx=node.ctx), node)

    def visit_arg(self, node):
        node.arg = self._n(node.arg)
        node.annotation = None
        return node

    def visit_Constant(self, node):
        v = node.value
        kind = type(v).__name__ if not isinstance(v, (bool, type(None))) else repr(v)
        return ast.copy_location(ast.Constant(value=f"<{kind}>"), node)


def strip_doc(fn):
    body = fn.body
    if (body and isinstance(body[0], ast.Expr)
            and isinstance(getattr(body[0], "value", None), ast.Constant)
            and isinstance(body[0].value.value, str)):
        return body[1:]
    return body


def complexity(fn):
    c = 1
    for n in ast.walk(fn):
        if isinstance(n, (ast.If, ast.For, ast.AsyncFor, ast.While, ast.ExceptHandler,
                          ast.IfExp, ast.comprehension, ast.With, ast.AsyncWith)):
            c += 1
        elif isinstance(n, ast.BoolOp):
            c += len(n.values) - 1
    return c


def make_fn(args, body):
    kw = dict(name="f", args=args, body=body, decorator_list=[], returns=None)
    if sys.version_info >= (3, 12):
        kw["type_params"] = []
    return ast.FunctionDef(**kw)


def sha(s):
    return hashlib.sha1(s.encode("utf-8", "ignore")).hexdigest()[:12]


STRING = re.compile(r"""'(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*"|`(?:\\.|[^`\\])*`""")


def count_tokens(code):
    """Words and symbols in a piece of code; a string literal counts as one."""
    return len(re.findall(r"\w+|[^\w\s]", STRING.sub(" S ", code)))


def analyse_py(path, relp, min_lines, out):
    try:
        src = open(path, encoding="utf-8", errors="ignore").read()
        tree = ast.parse(src)
    except (SyntaxError, ValueError, OSError):
        return 0
    loc = src.count("\n") + 1

    def visit(node, owner):
        for child in ast.iter_child_nodes(node):
            if isinstance(child, ast.ClassDef):
                visit(child, child.name)
            elif isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)):
                emit(child, owner)
                visit(child, owner)
            else:
                visit(child, owner)

    def emit(fn, owner):
        end = getattr(fn, "end_lineno", fn.lineno)
        length = end - fn.lineno + 1
        body = strip_doc(fn)
        if not body:
            return
        short = length < min_lines
        tokens = count_tokens("\n".join(ast.unparse(s) for s in body)) if short else None
        if short and tokens < MIN_TOKENS:
            return
        shell = make_fn(fn.args, body)
        exact_full = sha(ast.dump(ast.fix_missing_locations(shell)))
        try:
            norm = Normalizer().visit(copy.deepcopy(shell))
            near = sha(ast.dump(ast.fix_missing_locations(norm)))
        except Exception:
            near = exact_full
        out.append({
            "lang": "py", "file": relp, "line": fn.lineno, "name": fn.name,
            "owner": owner, "length": length, "complexity": complexity(fn),
            "exact": exact_full, "near": near, "short": short, "tokens": tokens,
        })

    visit(tree, None)
    return loc


# ------------------------------------------------------------- js / ts

JS_FN = re.compile(
    r"(?:^|\n)[ \t]*(?:export\s+)?(?:default\s+)?(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)\s*\("
    r"|(?:^|\n)[ \t]*(?:export\s+)?(?:const|let)\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*(?:async\s*)?"
    r"(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*(?::[^=]+)?=>"
)


def strip_js(s):
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    s = re.sub(r"(?m)(^|[^:])//.*$", r"\1", s)
    return re.sub(r"\s+", " ", s).strip()


def match_brace(src, i):
    """Index of the '}' closing the '{' at src[i], skipping strings/comments. -1 if none."""
    depth, j, n = 0, i, len(src)
    while j < n:
        ch = src[j]
        if ch in "'\"`":
            q = ch
            j += 1
            while j < n and src[j] != q:
                j += 2 if src[j] == "\\" else 1
        elif ch == "/" and src[j:j + 2] == "//":
            while j < n and src[j] != "\n":
                j += 1
        elif ch == "/" and src[j:j + 2] == "/*":
            j = src.find("*/", j + 2)
            if j == -1:
                return -1
            j += 1
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return j
        j += 1
    return -1


def body_start(src, pos, is_arrow):
    """Where the function body's '{' is, or -1 (an arrow with no braces: see expression_end)."""
    if is_arrow:
        k = pos
        while k < len(src) and src[k] in " \t\r\n":
            k += 1
        return k if k < len(src) and src[k] == "{" else -1
    depth, k = 1, pos  # pos is just after the opening '(' of the parameter list
    while k < len(src) and depth:
        if src[k] == "(":
            depth += 1
        elif src[k] == ")":
            depth -= 1
        k += 1
    i = src.find("{", k)
    return i if i != -1 and i - k < 200 and src.find(";", k, i) == -1 else -1


def expression_end(src, pos):
    """End of a brace-less arrow body (`=> a + b`): the ';' or line end outside brackets."""
    depth, j, n = 0, pos, len(src)
    while j < n:
        ch = src[j]
        if ch in "'\"`":
            m = STRING.match(src, j)
            if not m:
                return -1
            j = m.end()
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth < 0:
                return j
        elif depth == 0 and ch in ";,":
            return j
        elif depth == 0 and ch == "\n" and src[pos:j].strip():
            if not re.match(r"\s*(?:[.?:+*%&|<>=-]|/(?![/*]))", src[j:j + 200]):
                return j
        j += 1
    return n


def analyse_js(path, relp, min_lines, out):
    try:
        src = open(path, encoding="utf-8", errors="ignore").read()
    except OSError:
        return 0
    loc = src.count("\n") + 1
    covered_until = -1
    for m in JS_FN.finditer(src):
        name = m.group(1) or m.group(2)
        start = m.start() + (1 if src[m.start():m.start() + 1] == "\n" else 0)
        if start < covered_until:  # nested inside a function already indexed
            continue
        is_arrow = m.group(2) is not None
        i = body_start(src, m.end(), is_arrow)
        if i != -1:
            j = match_brace(src, i)
            if j == -1:
                continue
            text = src[start:j + 1]
            body = strip_js(src[i:j + 1])
        elif is_arrow:
            j = expression_end(src, m.end())
            if j == -1:
                continue
            text = src[start:j]
            body = "{ return " + strip_js(src[m.end():j]) + "; }"
        else:
            continue
        length = text.count("\n") + 1
        short = length < min_lines
        if i == -1 and not short:  # long brace-less arrows are mostly markup
            continue
        tokens = count_tokens(body[1:-1]) if short else None
        if short and tokens < MIN_TOKENS:
            continue
        covered_until = j
        branches = len(re.findall(r"\b(if|for|while|catch|case)\b|\?\s|&&|\|\|", text)) + 1
        out.append({
            "lang": "js", "file": relp, "line": src.count("\n", 0, start) + 1,
            "name": name, "owner": None, "length": length, "complexity": branches,
            "exact": sha(body), "near": sha(re.sub(r"\b[A-Za-z_$][\w$]*\b", "x", body)),
            "short": short, "tokens": tokens,
        })
    return loc


# --------------------------------------------------------------- report

def main():
    ap = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    ap.add_argument("root")
    ap.add_argument("--out", required=True)
    ap.add_argument("--include-tests", action="store_true")
    ap.add_argument("--min-lines", type=int, default=6,
                    help="shorter functions are listed separately (default 6)")
    ap.add_argument("--top", type=int, default=40)
    a = ap.parse_args()

    root = os.path.abspath(a.root)
    os.makedirs(a.out, exist_ok=True)
    funcs, files = [], {}
    for path, relp, ext in walk(root, a.include_tests):
        fn = analyse_py if ext == ".py" else analyse_js
        files[relp] = fn(path, relp, a.min_lines, funcs)

    json.dump({"root": root, "files": files, "functions": funcs},
              open(os.path.join(a.out, "function-index.json"), "w"), indent=0)

    def loc(f):
        return f"{f['file']}:{f['line']}"

    def label(f):
        return f"{f['owner']+'.' if f['owner'] else ''}{f['name']}"

    # Long functions first, so a row cut off at its first few places still names them.
    funcs.sort(key=lambda f: f["short"])

    exact = collections.defaultdict(list)
    for f in funcs:
        exact[f["exact"]].append(f)
    exact_groups = [g for g in exact.values() if len(g) > 1]
    # A long function whose only exact copies are short ones stays eligible as a near
    # copy, so adding short functions never hides a pair of long ones.
    exact_ids = {id(x) for g in exact_groups for x in g
                 if x["short"] or sum(not y["short"] for y in g) > 1}

    near = collections.defaultdict(list)
    for f in funcs:
        if id(f) not in exact_ids and (not f["short"] or f["tokens"] >= MIN_TOKENS_NEAR):
            near[f["near"]].append(f)
    near_groups = [g for g in near.values() if len(g) > 1
                   and len({x["exact"] for x in g}) > 1]

    names = collections.defaultdict(list)
    for f in funcs:
        if f["owner"] is None and len(f["name"]) > 3 and not f["name"].startswith("__"):
            names[f["name"]].append(f)

    def reinvented(g):
        return len({x["file"] for x in g}) >= 3 and len({x["exact"] for x in g}) > 1

    same_name = [g for g in names.values() if reinvented(g)]
    same_long = [g for g in same_name if reinvented([x for x in g if not x["short"]])]
    same_short = [g for g in same_name if g not in same_long]

    def weight(g):
        return sum(x["length"] for x in g[1:])

    def split(groups):
        """(groups with a function of --min-lines or more, groups of short ones only)."""
        ranked = sorted(groups, key=weight, reverse=True)
        return ([g for g in ranked if not all(x["short"] for x in g)],
                [g for g in ranked if all(x["short"] for x in g)])

    def exact_rows(groups):
        return [f"- **{label(g[0])}** x{len(g)}, {g[0]['length']} lines each "
                f"(~{weight(g)} removable): " + "; ".join(loc(x) for x in g[:8])
                + (" ..." if len(g) > 8 else "") for g in groups[:a.top]]

    def near_rows(groups):
        return [f"- x{len(g)}, ~{g[0]['length']} lines: "
                + "; ".join(f"{label(x)} ({loc(x)})" for x in g[:8])
                + (" ..." if len(g) > 8 else "") for g in groups[:a.top]]

    exact_long, exact_short = split(exact_groups)
    near_long, near_short = split(near_groups)
    n_short = sum(f["short"] for f in funcs)

    L = ["# Duplicate and near-duplicate functions\n",
         f"Indexed {len(funcs)} functions in {len(files)} files under `{root}`: "
         f"{len(funcs) - n_short} of {a.min_lines}+ lines, and {n_short} shorter ones that do "
         f"enough to be worth sharing. Python is exact (AST); JS/TS is best-effort (leads, "
         f"not proof).\n",
         f"Ranked by lines that could be removed if consolidated. At most {a.top} are listed "
         f"per section; the number in each heading is the full count.\n",
         f"## Exact copies ({len(exact_long)} groups)\n",
         "Identical bodies (docstrings ignored, names ignored).\n"]
    L += exact_rows(exact_long)
    L.append(f"\n## Near copies ({len(near_long)} groups)\n")
    L.append("Same structure with renamed variables or different literals: the "
             "copy-and-tweak pattern.\n")
    L += near_rows(near_long)
    L.append(f"\n## Short exact copies, under {a.min_lines} lines ({len(exact_short)} groups)\n")
    L.append("Few lines to remove, but the copies drift apart: a fix lands in one and not "
             "the others. Check the ones that format, parse or decide something first.\n")
    L += exact_rows(exact_short)
    L.append(f"\n## Short near copies, under {a.min_lines} lines ({len(near_short)} groups)\n")
    L.append("The weakest leads here: short functions can share a shape by chance.\n")
    L += near_rows(near_short)
    for title, groups in (("", same_long), (", mostly short", same_short)):
        L.append(f"\n## Same-named helper in 3+ files with different bodies{title} "
                 f"({len(groups)})\n")
        L.append("Often a helper re-invented per module (a `_now`, `_slugify`, `_clamp`).\n")
        for g in sorted(groups, key=lambda g: len(g), reverse=True)[:a.top]:
            L.append(f"- **{g[0]['name']}** in {len({x['file'] for x in g})} files, "
                     f"{len({x['exact'] for x in g})} distinct bodies: "
                     + "; ".join(loc(x) for x in g[:6]) + (" ..." if len(g) > 6 else ""))
    open(os.path.join(a.out, "duplicates.md"), "w").write("\n".join(L) + "\n")

    H = ["# Hotspots\n", f"## Most complex functions (top {a.top})\n",
         "Complexity = branches + loops + handlers + boolean operators + 1.\n"]
    for f in sorted(funcs, key=lambda f: f["complexity"], reverse=True)[:a.top]:
        H.append(f"- {label(f)} ({loc(f)}): complexity {f['complexity']}, {f['length']} lines")
    H.append(f"\n## Longest functions (top {a.top})\n")
    for f in sorted(funcs, key=lambda f: f["length"], reverse=True)[:a.top]:
        H.append(f"- {label(f)} ({loc(f)}): {f['length']} lines, complexity {f['complexity']}")
    H.append(f"\n## Largest files (top {a.top})\n")
    for p, n in sorted(files.items(), key=lambda kv: kv[1], reverse=True)[:a.top]:
        H.append(f"- {p}: {n} lines")
    open(os.path.join(a.out, "hotspots.md"), "w").write("\n".join(H) + "\n")

    print(f"functions={len(funcs)} files={len(files)} exact_groups={len(exact_groups)} "
          f"near_groups={len(near_groups)} same_name={len(same_name)}")


if __name__ == "__main__":
    main()
