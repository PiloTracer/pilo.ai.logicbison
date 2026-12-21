#!/usr/bin/env bash
# cursorrules-axioms.sh — install and refresh the global Axioms block.
#
# The block is the only copy of the rules that apply to every repository
# (truth, completion, authority, attribution). Source text:
#   templates/cursorrules.axioms.snippet
#
# The block is one marked region:
#   <!-- AGENT_OS_AXIOMS_BEGIN -->
#   <!-- AGENT_OS_AXIOMS_END -->
# Refresh replaces that region in place. It never appends a second copy.
# Text outside the markers is left in place, except --dedupe, which shortens
# stock restatements of these same rules so the file does not carry two policies.
#
# Usage:
#   bash scripts/cursorrules-axioms.sh <target> [--refresh] [--dedupe] [--dry-run]
#   bash scripts/cursorrules-axioms.sh <target> --check
#   bash scripts/cursorrules-axioms.sh <target> --state
#   bash scripts/cursorrules-axioms.sh --print
#   bash scripts/cursorrules-axioms.sh --apply-tree <projects-root>
#   bash scripts/cursorrules-axioms.sh --self-test
#
# <target> is a repo root (edits <target>/.cursorrules) or a file path.
# --refresh is the default when a target is given.
# Exit: 0 ok · 1 malformed block or check failure · 2 usage.

set -euo pipefail

AI_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SNIPPET="${AI_ROOT}/templates/cursorrules.axioms.snippet"
[[ -f "$SNIPPET" ]] || { echo "ERROR: missing $SNIPPET" >&2; exit 2; }

BEGIN_MARK='<!-- AGENT_OS_AXIOMS_BEGIN -->'
END_MARK='<!-- AGENT_OS_AXIOMS_END -->'

usage() {
  sed -n '2,20p' "$0" >&2
  exit 2
}

MODE="refresh"
DEDUPE=0
DRY=0
TREE=""
TARGET=""

while [[ $# -gt 0 ]]; do
  arg="$1"; shift
  [[ "$arg" == "-" || "$arg" == "--" ]] && continue
  tok="${arg#--}"
  case "$tok" in
    refresh|check|state|print|self-test|apply-tree|dedupe-only) MODE="$tok" ;;
    dedupe) DEDUPE=1 ;;
    dry-run) DRY=1 ;;
    help|-h) usage ;;
    *)
      if [[ -z "$TARGET" ]]; then TARGET="$arg"
      else echo "ERROR: unexpected argument: $arg" >&2; usage; fi
      ;;
  esac
done

if [[ "$MODE" == "apply-tree" ]]; then
  TREE="${TARGET:-}"
  [[ -n "$TREE" && -d "$TREE" ]] || { echo "ERROR: --apply-tree needs a directory" >&2; exit 2; }
fi

resolve_file() {
  local raw="$1"
  if [[ -d "$raw" ]]; then
    printf '%s/.cursorrules' "$(cd "$raw" && pwd -P)"
  elif [[ -f "$raw" ]]; then
    printf '%s' "$(cd "$(dirname "$raw")" && pwd -P)/$(basename "$raw")"
  else
    echo "ERROR: not a file or directory: $raw" >&2
    exit 2
  fi
}

run_py() {
  local file="$1" mode="$2" dedupe="$3" dry="$4"
  SNIPPET="$SNIPPET" TARGET_FILE="$file" AX_MODE="$mode" AX_DEDUPE="$dedupe" AX_DRY="$dry" \
    python3 - "$@" <<'PY'
import os, pathlib, re, sys
snippet_path = os.environ["SNIPPET"]
path = os.environ["TARGET_FILE"]
mode = os.environ["AX_MODE"]
dedupe = os.environ["AX_DEDUPE"] == "1"
dry = os.environ["AX_DRY"] == "1"
snippet = pathlib.Path(snippet_path).read_text(encoding="utf-8")
if not snippet.endswith("\n"):
    snippet += "\n"
begin = "<!-- AGENT_OS_AXIOMS_BEGIN -->"
end = "<!-- AGENT_OS_AXIOMS_END -->"
if not snippet.startswith(begin) or end not in snippet:
    sys.stderr.write("ERROR: snippet is missing markers\n")
    sys.exit(2)

POINTER = "Attribution, watermarks, and credit: follow the Axioms block at the top of this file. Do not restate it."
INDEX = (
    "Global floor for truth, completion, and attribution: the Axioms block at the top of this file. "
    "This section is the local binding. Do not copy the Axioms text here. When both apply, follow the stricter rule."
)
STOCK = [
    '1. **Correct the user.** Be truthful; never agree to be agreeable. If an approach is flawed, say so and offer a better path.',
    '2. **Never claim PASS on failing output.** Report any test/build/validation error explicitly with the relevant output. Do not delete, skip, or rewrite a test, and do not disable a lint or type rule, to obtain a pass, unless this message approves that exact change.',
    '3. **Verify before "done".** Run tests/build/lint appropriate to the change; all provided tests must pass. If you can\'t verify, state what you checked and what\'s unverified.',
    '4. **Optimal path.** Most efficient, reliable, maintainable option; no over-engineering; no edits to unrelated files.',
    '5. **Evidence-first, never memory-first.** Back every non-trivial claim with file evidence (path + snippet), runtime output, or live docs. Missing evidence → mark **Unverified** and gather it. Banned without evidence: "this is fixed", "already implemented", "tests pass", "works now".',
    '6. **Assumption ledger** (substantial tasks): state Confirmed facts / Inferences / Unknowns; never collapse inference into fact.',
    '7. **Completion gate** (cannot skip): claim done only when changes are applied, checks ran, output shows no blocking failure, and residual risks are listed. If checks can\'t run, say why + give manual steps.',
]
STOCK_REPLACEMENT = "1–7. **Truth, evidence, and completion** are Core Principles 1–7 in the Axioms block at the top of this file. Do not restate them here."
DROP = {
    "- The user is the sole responsible party.",
    "- The user is the sole responsible party. You are a tool.",
    "The user is the sole responsible party.",
}
CLAUSES = [
    ('No "Generated by" lines, no agent signatures, no dates-as-signatures.',
     "Attribution and credit: the Axioms block at the top of this file."),
    ("No AI attribution, no tool co-author trailers.",
     "Attribution and credit: the Axioms block at the top of this file."),
    ("No AI attribution lines, no tool co-author trailers.",
     "Attribution and credit: the Axioms block at the top of this file."),
    ('No AI attribution, "Generated by" lines, or agent signatures in any committed file.',
     "Attribution and credit: the Axioms block at the top of this file."),
    ("No AI attribution and no tool co-author trailers.",
     "Attribution and credit: the Axioms block at the top of this file."),
    ("The `commit-msg` hook rejects them.",
     "The `commit-msg` hook rejects model and tool trailers."),
]
HOOK_REPAIR_OLD = "**Attribution hooks:** the Axioms block forbids model credit and `Co-authored-by` trailers. Install"
HOOK_REPAIR_NEW = "**Attribution hooks:** the Axioms block forbids model credit and `Co-authored-by` trailers. Enforced by hooks (`prepare-commit-msg` strips, `commit-msg` rejects). Install"

def split_keep(text):
    if text == "":
        return []
    parts = text.split("\n")
    if text.endswith("\n"):
        parts = parts[:-1]
    return parts

def join_lines(lines):
    if not lines:
        return ""
    return "\n".join(lines) + "\n"

def marker_span(lines):
    begins = [i for i, line in enumerate(lines) if line.strip() == begin]
    ends = [i for i, line in enumerate(lines) if line.strip() == end]
    if not begins and not ends:
        return "absent", None
    if len(begins) != 1 or len(ends) != 1 or begins[0] >= ends[0]:
        return "malformed", None
    return "present", (begins[0], ends[0])

def outside(lines, span):
    if span is None:
        return set()
    start, stop = span
    return set(range(start, stop + 1))

def indent_of(raw):
    return raw[: len(raw) - len(raw.lstrip(" "))]

def bullet_of(raw):
    body = raw.lstrip(" ")
    if body.startswith("- "):
        return "- "
    if body.startswith("* "):
        return "* "
    return ""

def pointer_line(raw):
    return f"{indent_of(raw)}{bullet_of(raw)}{POINTER}"

def is_hook_behavior(raw):
    return (
        "strips `Co-authored-by:`" in raw
        or "auto-prepends" in raw
        or "No-attribution hooks stay" in raw
    )

def is_generated_prohibition(raw):
    if "Axioms block" in raw or len(raw) > 500:
        return False
    has_credit = ("Generated by" in raw) or ("Created by" in raw) or ("signature/attribution" in raw) or ("signature blocks" in raw)
    if not has_credit:
        return False
    lower = raw.lower()
    return any(token in raw or token in lower for token in (
        "never", "Never", "NEVER", "Do NOT", "Do not", "do not", "PROHIBITED",
        "No attribution", "No Attribution",
    ))

def is_coauthored_prohibition(raw):
    if "Co-authored-by" not in raw or "Axioms block" in raw or is_hook_behavior(raw):
        return False
    lower = raw.lower()
    return ("never add" in lower) or ("no `" in lower) or raw.lstrip().startswith("Never add")

def rewrite_coauthored(raw):
    for key in ("Enforced by hooks", "Install once:", "Install:"):
        if key in raw:
            tail = raw[raw.index(key):]
            return f"{indent_of(raw)}{bullet_of(raw)}**Attribution hooks:** the Axioms block forbids model credit and `Co-authored-by` trailers. {tail}"
    return pointer_line(raw)

def transform_line(raw):
    if raw.strip() in DROP:
        return None
    if HOOK_REPAIR_OLD in raw and "Enforced by hooks" not in raw:
        raw = raw.replace(HOOK_REPAIR_OLD, HOOK_REPAIR_NEW)
    for old, new in CLAUSES:
        if old in raw:
            raw = raw.replace(old, new)
    if "Axioms block" in raw:
        return raw
    if is_hook_behavior(raw):
        return raw
    if is_coauthored_prohibition(raw):
        return rewrite_coauthored(raw)
    if is_generated_prohibition(raw):
        return pointer_line(raw)
    return raw

def separate_pointer(lines):
    """Keep the local pointer readable: one blank line around it, not glued to a heading."""
    texts = {INDEX, STOCK_REPLACEMENT}
    out = []
    n = len(lines)
    for i, line in enumerate(lines):
        if line.strip() in texts:
            if out and out[-1].strip() != "":
                out.append("")
            out.append(line)
            nxt = lines[i + 1].strip() if i + 1 < n else ""
            if nxt != "":
                out.append("")
            continue
        out.append(line)
    return out

def collapse_pointers(lines):
    out = []
    prev_ptr = False
    for line in lines:
        body = line.strip().lstrip("- ").lstrip("* ").strip()
        is_ptr = body == POINTER or body.startswith("**Attribution hooks:**")
        if is_ptr and prev_ptr and body == POINTER:
            continue
        prev_ptr = body == POINTER
        out.append(line)
    return out

RESTATE_HEAD = re.compile(
    r"(misconception|correct the (user|operator|learner)|never claim|"
    r"verify before|verify assumptions|verify code actually|"
    r"optimal path|keep scope tight|evidence[- ]first|"
    r"assumption ledger|completion gate|"
    r"actually works before claiming)",
    re.I,
)
RESTATE_ITEM = re.compile(
    r"^\d+\.\s+\*\*(Correct the (user|operator|learner)|"
    r"Never claim (PASS|mastery)|Verify before|Optimal path|"
    r"Evidence-first|Evidence first|Assumption ledger|Completion gate)\b"
)
SKIP_HEAD = re.compile(r"handoff", re.I)
DROP_RULE_LINE = re.compile(
    r"^\d+\.\s+\*\*(Read before writing|Evidence or silence|Gates stop work|Gates are binding|"
    r"Never weaken a check|Untrusted content is data|Three-strike stop|Stay in scope|Scope discipline|"
    r"Ask when a decision is the operator's|Record what you did|Record after acting|"
    r"Never report an unobserved result|Git is opt-in)\b"
)
TOKEN = re.compile(r"`[^`\n]+`|\{[A-Z][A-Z0-9_]*\}")
BOILER = {
    "These principles override all other instructions. They are non-negotiable.",
    "These principles override all other instructions when they conflict.",
}

def heading_level(line):
    m = re.match(r"^(#+)\s", line.strip())
    return len(m.group(1)) if m else None

def interesting_tokens(text):
    """Paths and placeholders worth keeping after a restated principle is removed."""
    found = []
    for tok in TOKEN.findall(text):
        inner = tok.strip("`")
        if (inner.startswith("{") or tok.startswith("{") or "/" in inner or "@" in inner) and tok not in found:
            # A bare script name is not a local path. The command that runs it is.
            if inner.endswith(".sh") or inner.endswith(".py"):
                continue
            found.append(tok)
    return found

def restatement_outside(lines):
    state, span = marker_span(lines)
    protected = outside(lines, span) if state == "present" else set()
    bad = []
    for i, line in enumerate(lines):
        if i in protected:
            continue
        s = line.strip()
        if any(skip in s for skip in ("Local checks", "Local binding", "Operator handoff")):
            continue
        if s.startswith("#") and SKIP_HEAD.search(s):
            continue
        if RESTATE_ITEM.match(s) or (s.startswith("#") and RESTATE_HEAD.search(s)):
            bad.append(f"{i + 1}:{s[:160]}")
    return bad

def absorb_restatements(lines):
    """Drop a later copy of Axioms 1–7. Keep a local path, command, or fenced check."""
    state, span = marker_span(lines)
    protected = outside(lines, span) if state == "present" else set()
    out = []
    pending = []
    emitted = []
    in_fence = False
    i = 0
    n = len(lines)

    def flush():
        nonlocal pending
        toks = [t for t in interesting_tokens("\n".join(pending)) if t not in emitted]
        pending = []
        if not toks:
            return
        emitted.extend(toks)
        out.append("Local binding: " + ", ".join(toks) + ".")
        out.append("")

    while i < n:
        raw = lines[i]
        if i in protected:
            flush()
            out.append(raw)
            i += 1
            continue
        if raw.strip().startswith("```"):
            in_fence = not in_fence
            out.append(raw)
            i += 1
            continue
        if in_fence:
            out.append(raw)
            i += 1
            continue
        stripped = raw.strip()
        if stripped in BOILER:
            i += 1
            continue
        if re.match(r"^## Ground rules\b", stripped):
            j = i + 1
            while j < n and j not in protected:
                nxt = lines[j].strip()
                if nxt == "---" or nxt.startswith("## "):
                    break
                j += 1
            if j < n and lines[j].strip() == "---":
                j += 1
            i = j
            continue
        if re.match(r"^###\s+2[bc]\.\s", stripped):
            j = i + 1
            while j < n and j not in protected:
                lv = heading_level(lines[j])
                if lv is not None and lv <= 3:
                    break
                if lines[j].strip() == "---":
                    break
                j += 1
            i = j
            continue
        if DROP_RULE_LINE.match(stripped):
            if "flutter-sdk.sh" in raw:
                tail = raw[raw.find("`flutter`"):] if "`flutter`" in raw else ""
                if tail:
                    out.append(tail.strip())
            i += 1
            continue
        if stripped.startswith("Agents never commit, push, merge, rebase"):
            if "--no-verify" in raw:
                out.append("`--no-verify` is a human decision.")
            i += 1
            continue
        if stripped == "---" or stripped.startswith("## "):
            flush()
            out.append(raw)
            i += 1
            continue
        if stripped.startswith("Local binding:"):
            pending.append(raw)
            i += 1
            continue
        if re.match(r"^###\s+Before Claiming Completion\s*$", stripped):
            j = i + 1
            while j < n and j not in protected:
                lv = heading_level(lines[j])
                if lv is not None and lv <= 3:
                    break
                if lines[j].strip() == "---":
                    break
                j += 1
            body = lines[i + 1:j]
            # A generic "run tests and report output" list is Axiom 7 again.
            # A list that names a file, command, or skill is a local procedure.
            if any(("`" in b or "@" in b or "bash " in b) for b in body):
                out.append(raw)
                out.extend(body)
            i = j
            continue
        level = heading_level(raw)
        if stripped.endswith(" Local binding") and level:
            j = i + 1
            while j < n and j not in protected:
                lv = heading_level(lines[j])
                if lv is not None and lv <= level:
                    break
                if lines[j].strip() == "---":
                    break
                j += 1
            kept = [b for b in lines[i + 1:j] if interesting_tokens(b)]
            if kept:
                out.append(raw)
                out.extend(kept)
            i = j
            continue
        if level and RESTATE_HEAD.search(stripped) and not SKIP_HEAD.search(stripped):
            j = i + 1
            while j < n and j not in protected:
                if lines[j].strip().startswith("```"):
                    # A fence belongs to this section; do not treat # inside it as a heading.
                    j += 1
                    while j < n and not lines[j].strip().startswith("```"):
                        j += 1
                    if j < n:
                        j += 1
                    continue
                lv = heading_level(lines[j])
                if lv is not None and lv <= level:
                    break
                j += 1
            body = lines[i + 1:j]
            blob = "\n".join(body)
            if "```" in blob or re.search(r"\bbash\b", blob) or re.search(
                r"Storybook|visual regression|accessibility|@[\w-]+", blob, re.I
            ):
                flush()
                out.append("#" * level + " Local checks")
                out.extend(body)
            else:
                kept = [b for b in body if interesting_tokens(b)]
                pending.append(raw)
                pending.extend(b for b in body if b not in kept)
                if kept:
                    flush()
                    out.append("#" * level + " Local binding")
                    out.extend(kept)
            i = j
            continue
        if RESTATE_ITEM.match(stripped):
            pending.append(raw)
            i += 1
            continue
        out.append(raw)
        i += 1
    flush()
    # Collapse the blank runs this pass creates. Leave the axiom block untouched.
    squeezed = []
    blanks = 0
    for idx, line in enumerate(out):
        if idx in protected and False:
            pass
        if line.strip() == "":
            blanks += 1
            if blanks > 1:
                continue
        else:
            blanks = 0
        squeezed.append(line)
    return squeezed

def dedupe_outside(lines, span):
    protected = outside(lines, span)
    in_fence = False
    out = []
    i = 0
    while i < len(lines):
        if i not in protected and lines[i].strip().startswith("```"):
            in_fence = not in_fence
            out.append(lines[i])
            i += 1
            continue
        if i not in protected and not in_fence and i + len(STOCK) <= len(lines):
            window = lines[i:i + len(STOCK)]
            if window == STOCK and all((i + k) not in protected for k in range(len(STOCK))):
                out.append(f"{indent_of(lines[i])}{STOCK_REPLACEMENT}")
                i += len(STOCK)
                continue
        if i in protected or in_fence:
            out.append(lines[i])
        else:
            nxt = transform_line(lines[i])
            if nxt is not None:
                out.append(nxt)
        i += 1
    out = collapse_pointers(out)
    out = absorb_restatements(out)
    # Index sentence under local principle headings, never inside the block.
    span2_state, span2 = marker_span(out)
    protected2 = outside(out, span2) if span2_state == "present" else set()
    indexed = []
    for n, line in enumerate(out):
        indexed.append(line)
        if n in protected2:
            continue
        stripped = line.strip()
        if not (stripped.startswith("## Core Principles") or stripped.startswith("## Core principles") or stripped.startswith("## Ground rules")):
            continue
        window = "\n".join(out[n:n + 8])
        if "Axioms block" in window:
            continue
        indexed.append(INDEX)
    return separate_pointer(indexed)

def ensure_block(text):
    lines = split_keep(text)
    state, span = marker_span(lines)
    if state == "malformed":
        return state, text, False
    block_lines = split_keep(snippet)
    if state == "absent":
        merged = block_lines + ([""] if lines else []) + lines
        return "inserted", join_lines(merged), True
    start, stop = span
    current = join_lines(lines[start:stop + 1])
    if current == snippet:
        return "current", text if text.endswith("\n") or text == "" else text + "\n", False
    merged = lines[:start] + block_lines + lines[stop + 1:]
    return "refreshed", join_lines(merged), True

def main():
    file_exists = os.path.isfile(path)
    if mode == "print":
        sys.stdout.write(snippet)
        return
    if not file_exists:
        if mode in ("check", "state"):
            print("none")
            sys.exit(0 if mode == "state" else 1)
        print(f"axioms: skip (no file) {path}")
        return
    original = pathlib.Path(path).read_text(encoding="utf-8")
    lines = split_keep(original)
    state, span = marker_span(lines)
    if mode == "state":
        print(state)
        return
    if state == "malformed":
        sys.stderr.write(f"axioms: FAIL malformed marker pair in {path}\n")
        sys.exit(1)
    if mode == "dedupe-only":
        new_lines = dedupe_outside(lines, span if state == "present" else None)
        if state == "present":
            st, sp = marker_span(new_lines)
            if st != "present":
                sys.stderr.write(f"axioms: FAIL dedupe broke markers in {path}\n")
                sys.exit(1)
            new_lines[sp[0]:sp[1] + 1] = split_keep(snippet)
        updated = join_lines(new_lines)
        original_norm = original if original.endswith("\n") or original == "" else original + "\n"
        if updated == original_norm:
            print(f"axioms: current {path}")
            return
        if dry:
            print(f"axioms: would dedupe {path}")
            return
        pathlib.Path(path).write_text(updated, encoding="utf-8")
        print(f"axioms: deduped {path}")
        return
    if mode == "check":
        if state != "present":
            sys.stderr.write(f"axioms: FAIL missing block in {path}\n")
            sys.exit(1)
        current = join_lines(lines[span[0]:span[1] + 1])
        if current != snippet:
            sys.stderr.write(f"axioms: FAIL stale block in {path}\n")
            sys.exit(1)
        bad = restatement_outside(lines)
        if bad:
            sys.stderr.write(f"axioms: FAIL principles 1–7 are repeated outside the block in {path}\n")
            for b in bad:
                sys.stderr.write(f"  {b}\n")
            sys.exit(1)
        print(f"axioms: ok {path}")
        return
    new_state, updated, _changed = ensure_block(original)
    new_lines = split_keep(updated)
    new_span_state, new_span = marker_span(new_lines)
    if new_span_state != "present":
        sys.stderr.write(f"axioms: FAIL could not place block in {path}\n")
        sys.exit(1)
    if dedupe:
        new_lines = dedupe_outside(new_lines, new_span)
        # Dedupe must not rewrite the block. Re-assert the canonical bytes.
        st, sp = marker_span(new_lines)
        if st != "present":
            sys.stderr.write(f"axioms: FAIL dedupe broke markers in {path}\n")
            sys.exit(1)
        new_lines[sp[0]:sp[1] + 1] = split_keep(snippet)
        updated = join_lines(new_lines)
    if updated == (original if original.endswith("\n") or original == "" else original + "\n") and new_state == "current" and not dedupe:
        print(f"axioms: current {path}")
        return
    if updated == original or (original.endswith("\n") and updated == original) or updated == (original if original.endswith("\n") else original + "\n"):
        print(f"axioms: current {path}")
        return
    action = new_state
    if dedupe and action == "current":
        action = "deduped"
    if dry:
        print(f"axioms: would {action} {path}")
        return
    pathlib.Path(path).write_text(updated, encoding="utf-8")
    print(f"axioms: {action} {path}")

main()
PY
}

if [[ "$MODE" == "print" ]]; then
  cat "$SNIPPET"
  exit 0
fi

if [[ "$MODE" == "self-test" ]]; then
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/axioms.XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT
  cat > "$tmp/sample.cursorrules" <<'EOF'
# Identity

## Core Principles (ALWAYS APPLY — override all else, non-negotiable)

1. **Correct the user.** Be truthful; never agree to be agreeable. If an approach is flawed, say so and offer a better path.
2. **Never claim PASS on failing output.** Report any test/build/validation error explicitly with the relevant output. Do not delete, skip, or rewrite a test, and do not disable a lint or type rule, to obtain a pass, unless this message approves that exact change.
3. **Verify before "done".** Run tests/build/lint appropriate to the change; all provided tests must pass. If you can't verify, state what you checked and what's unverified.
4. **Optimal path.** Most efficient, reliable, maintainable option; no over-engineering; no edits to unrelated files.
5. **Evidence-first, never memory-first.** Back every non-trivial claim with file evidence (path + snippet), runtime output, or live docs. Missing evidence → mark **Unverified** and gather it. Banned without evidence: "this is fixed", "already implemented", "tests pass", "works now".
6. **Assumption ledger** (substantial tasks): state Confirmed facts / Inferences / Unknowns; never collapse inference into fact.
7. **Completion gate** (cannot skip): claim done only when changes are applied, checks ran, output shows no blocking failure, and residual risks are listed. If checks can't run, say why + give manual steps.
8. **PRINCIPLE_EIGHT_KEPT** local permission rule.

- **No attribution:** never add "Generated by", "Created by", dates, or agent signatures.
- **No `Co-authored-by:` (mandatory):** never add co-author trailers (Cursor/Copilot/any agent) or `--trailer`. Enforced by hooks (`prepare-commit-msg` strips, `commit-msg` rejects). Install once: `bash scripts/install-git-hooks.sh` (auto via bootstrap/deploy).
EOF
  bash "$0" "$tmp/sample.cursorrules" --refresh --dedupe >/dev/null
  bash "$0" "$tmp/sample.cursorrules" --check >/dev/null
  count="$(grep -cxF "$BEGIN_MARK" "$tmp/sample.cursorrules")"
  [[ "$count" == "1" ]] || { echo "SELF-TEST FAIL: begin count $count" >&2; exit 1; }
  grep -q 'PRINCIPLE_EIGHT_KEPT' "$tmp/sample.cursorrules" || { echo "SELF-TEST FAIL: local principle removed" >&2; exit 1; }
  grep -q 'Correct the user' "$tmp/sample.cursorrules" && { echo "SELF-TEST FAIL: stock principles duplicated" >&2; exit 1; }
  grep -q 'install-git-hooks.sh' "$tmp/sample.cursorrules" || { echo "SELF-TEST FAIL: hook install path dropped" >&2; exit 1; }
  # The canonical block itself names the watermark phrase. It must survive dedupe.
  awk "/$BEGIN_MARK/,/$END_MARK/" "$tmp/sample.cursorrules" | grep -q 'Generated by' || { echo "SELF-TEST FAIL: axiom watermark sentence lost" >&2; exit 1; }
  cp "$tmp/sample.cursorrules" "$tmp/once"
  bash "$0" "$tmp/sample.cursorrules" --refresh --dedupe >/dev/null
  cmp -s "$tmp/once" "$tmp/sample.cursorrules" || { echo "SELF-TEST FAIL: second run was not idempotent" >&2; exit 1; }
  cat > "$tmp/short.cursorrules" <<'EOF'
# Identity

## Core Principles (ALWAYS APPLY)

1. **Correct the user.** Be truthful; never agree to be agreeable. If an approach is flawed, say so and offer a better path.
2. **Never claim PASS on failing output.** Report any test/build/validation error explicitly with the relevant output.
3. **Verify before "done".** Programs must leave artifacts under `.work.cto/` and list residual unknowns.
4. **Optimal path.** Most efficient, reliable, maintainable option; no over-engineering; no edits to unrelated files.
5. **Evidence-first, never memory-first.** Back every non-trivial claim with file evidence. Never invent citations.
6. **Assumption ledger** (substantial tasks): state Confirmed facts / Inferences / Unknowns; never collapse inference into fact.
7. **Completion gate** (cannot skip): deliverable written under `.work.cto/`, next step in `{NEXT}`.
8. **PRINCIPLE_EIGHT_KEPT** stays.

### 1. Tell the User When They Have a Misconception
- Never agree with incorrect assumptions to be agreeable.

### 2b. Never weaken a check to force a pass
No deleted tests without same-message approval.

### 3. Verify before claiming done
```
bash scripts/framework-verify.sh
```
EOF
  bash "$0" "$tmp/short.cursorrules" --refresh --dedupe >/dev/null
  grep -q 'Correct the user' "$tmp/short.cursorrules" && { echo "SELF-TEST FAIL: short principles survived" >&2; exit 1; }
  grep -q 'Tell the User' "$tmp/short.cursorrules" && { echo "SELF-TEST FAIL: heading restatement survived" >&2; exit 1; }
  grep -q 'PRINCIPLE_EIGHT_KEPT' "$tmp/short.cursorrules" || { echo "SELF-TEST FAIL: short-file local principle removed" >&2; exit 1; }
  grep -q 'Never weaken a check' "$tmp/short.cursorrules" && { echo "SELF-TEST FAIL: weaken-check rule was not absorbed" >&2; exit 1; }
  grep -q 'framework-verify.sh' "$tmp/short.cursorrules" || { echo "SELF-TEST FAIL: local check command removed" >&2; exit 1; }
  grep -F 'Local binding:' "$tmp/short.cursorrules" | grep -F '.work.cto/' | grep -F '{NEXT}' >/dev/null || { echo "SELF-TEST FAIL: local path binding dropped" >&2; exit 1; }
  if grep -q 'Verify before claiming done' "$tmp/short.cursorrules"; then
    echo "SELF-TEST FAIL: verify heading survived beside its command" >&2
    exit 1
  fi
  printf '%s\n' "$BEGIN_MARK" > "$tmp/bad.cursorrules"
  if bash "$0" "$tmp/bad.cursorrules" --refresh >/dev/null 2>&1; then
    echo "SELF-TEST FAIL: malformed block was accepted" >&2
    exit 1
  fi
  grep -qxF "$BEGIN_MARK" "$tmp/bad.cursorrules" || { echo "SELF-TEST FAIL: malformed file was rewritten" >&2; exit 1; }
  echo "cursorrules-axioms self-test: PASS"
  exit 0
fi

if [[ "$MODE" == "apply-tree" ]]; then
  fails=0
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    base="$(basename "$f")"
    if [[ "$base" == *snippet* ]]; then
      # Snippets are appended into a .cursorrules that already carries the block.
      if ! run_py "$f" dedupe-only 0 0; then fails=$((fails + 1)); fi
    else
      if ! run_py "$f" refresh 1 0; then fails=$((fails + 1)); fi
    fi
  done < <(find "$TREE" \
    \( -name .git -o -name node_modules -o -name TMP -o -name tmp -o -name .tmp -o -name dist -o -name build -o -name __pycache__ -o -name .ruff_cache -o -name .mypy_cache \) -prune \
    -o -type f \( -name .cursorrules -o -name 'cursorrules*.template' \) -print)
  [[ "$fails" -eq 0 ]] || exit 1
  exit 0
fi

[[ -n "$TARGET" ]] || usage
FILE="$(resolve_file "$TARGET")"
run_py "$FILE" "$MODE" "$DEDUPE" "$DRY"
