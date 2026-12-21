#!/usr/bin/env bash
# deploy-basic.sh — Thin-client bootstrap of Agent OS into a target project.
#
# Copies ONLY the minimal scaffold into the target:
#   - .cursorrules (from templates/cursorrules.template, with AGENT_OS_SOURCE
#     token substituted to the absolute path of THIS source framework root).
#     The marked Axioms block is refreshed in place on every run, including
#     when the rest of an existing .cursorrules is left untouched.
#   - AGENTS.md (startup pointer, only when absent, even in --force mode)
#   - .work/ skeleton (HANDOFF, NEXT, UNKNOWNS, plans dirs, READMEs)
#   - DOCS_TECH_STACK.md
#
# Framework assets (skills/, standards/, concepts/, docs/, scripts/, templates/)
# are NOT copied — the target's .cursorrules carries an AGENT_OS_SOURCE pointer so
# the agent resolves them from the source framework root at runtime (thin-client mode).
#
# Default = NO-OVERWRITE: existing target files are preserved by construction.
# An existing .cursorrules is never replaced without the explicit operator
# token `confirm-overwrite-cursorrules` (a wholesale replace would destroy
# every sister framework's block in the file).
# --update: no-overwrite + re-syncs the source pointer + lists existing-but-
#   differing local-surface files (.cursorrules, .work/*.template outputs,
#   DOCS_TECH_STACK.md) as merge candidates for agent rules-aware merge.
# --force: overwrite the local scaffold surface (legacy) — requires the
#   confirmation token when .cursorrules already exists.
#
# Source resolution: AI_ROOT is derived from this script's location, so the
# script can be invoked from a TARGET using an external source framework root:
#   bash /path/to/agent-os-source/scripts/deploy-basic.sh /path/to/target-project
# Override the source with AI_SOURCE=/abs/path/to/source-root if needed.
#
# Usage:
#   bash scripts/deploy-basic.sh <target-path>              # no-overwrite (skip existing)
#   bash scripts/deploy-basic.sh [status] [target-path]     # read-only report (+ verify)
#   bash scripts/deploy-basic.sh <target-path> [--update]   # no-overwrite + repair + merge candidates
#   bash scripts/deploy-basic.sh <target-path> --force confirm-overwrite-cursorrules
#                                                           # overwrite scaffold (explicit opt-in)
#   AI_SOURCE=/path/to/source-root bash scripts/deploy-basic.sh <target-path>
#
# Argument forms are equivalent: verbs accept the '--' prefix or bare form
# (`update` ≡ `--update`, `status` ≡ `--status`), '-' / '--' separators are
# ignored, and the target path may appear in any position:
#   deploy-basic.sh /path update   ≡   deploy-basic.sh /path --update
#
set -euo pipefail

# ── Argument normalization ─────────────────────────────────────────────
# Verbs with or without '--', in any position relative to the target path;
# '-' and '--' (skill parse-table separators) are ignored.
MODE=""
RAW_TARGET=""
CONFIRM_OVERWRITE=0
for arg in "$@"; do
  [[ "$arg" == "-" || "$arg" == "--" ]] && continue
  tok="${arg#--}"
  case "$tok" in
    status|update|force|skip) MODE="$tok" ;;
    confirm-overwrite-cursorrules) CONFIRM_OVERWRITE=1 ;;
    /*|./*|../*|~*|*/*|.)
      if [[ -z "$RAW_TARGET" ]]; then RAW_TARGET="$arg"
      else echo "ERROR: multiple target paths: '$RAW_TARGET' and '$arg'" >&2; exit 2; fi ;;
    *) echo "ERROR: unknown argument: $arg" >&2
       echo "Usage: $0 [status] <target-path> [--force confirm-overwrite-cursorrules|--update] (path must contain '/'; use ./name for local dirs)" >&2
       exit 2 ;;
  esac
done
MODE="${MODE:-skip}"
if [[ -z "$RAW_TARGET" ]]; then
  if [[ "$MODE" == "status" ]]; then
    RAW_TARGET="."
  else
    echo "Usage: $0 [status] <target-path> [--force|--update]" >&2
    exit 2
  fi
fi

# Source .ai root: explicit override wins, else derive from script location.
if [[ -n "${AI_SOURCE:-}" ]]; then
  AI_ROOT="$(cd "$AI_SOURCE" && pwd)"
else
  AI_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi

# Shared sister-framework discovery (family naming `pilo.ai.ui.logicbison` + legacy `.ai.ui`).
source "${AI_ROOT}/scripts/sister-discovery.sh"
# shellcheck disable=SC1091
source "${AI_ROOT}/scripts/lib/refresh-axioms.sh"

# Host portability helpers (interpreter discovery by execution probe).
if [[ -f "${AI_ROOT}/scripts/lib/portability.sh" ]]; then
  source "${AI_ROOT}/scripts/lib/portability.sh"
fi
# Fallback resolver when lib/portability.sh is unavailable (e.g. a script
# copied into a sandbox by a self-test). Probes EXECUTION, not existence:
# a Microsoft Store `python3` alias stub exists on PATH but exits non-zero.
portable_find_python() {
  local c
  for c in python3 python py; do
    if [ "$c" = "py" ]; then
      command -v py >/dev/null 2>&1 && py -3 -c "import sys" >/dev/null 2>&1 && { printf 'py -3\n'; return 0; }
      continue
    fi
    command -v "$c" >/dev/null 2>&1 && "$c" -c "import sys" >/dev/null 2>&1 && { printf '%s\n' "$c"; return 0; }
  done
  return 1
}
PY="$(portable_require_python 2>/dev/null || portable_find_python || true)"

# ── Status mode (read-only) ───────────────────────────────────────────
if [[ "$MODE" == "status" ]]; then
  if [[ "$RAW_TARGET" == "." || "$RAW_TARGET" == "$PWD" ]]; then
    DEST_ROOT="$(pwd)"
  else
    DEST_ROOT="$(cd "$RAW_TARGET" && pwd)"
  fi
  CURS_DEST="${DEST_ROOT}/.cursorrules"
  OC_DEST="${DEST_ROOT}/opencode.json"
  status_rc=0

  echo "=== deploy-basic status → $DEST_ROOT ==="

  # .cursorrules checks are delegated to the shared verifier (single source of
  # truth: AGENT_OS_SOURCE, gate-table script-path baking, sister cells).
  if [[ -f "$CURS_DEST" ]]; then
    src="$(grep -E '^AGENT_OS_SOURCE=' "$CURS_DEST" 2>/dev/null | head -1 | cut -d= -f2- || true)"
    if [[ -z "$src" ]]; then
      src="$(grep -oE 'AGENT_OS_SOURCE=[^[:space:]`]+' "$CURS_DEST" 2>/dev/null | head -1 | cut -d= -f2- || true)"
    fi
    AI_SOURCE="$AI_ROOT" bash "$AI_ROOT/scripts/cursorrules-verify.sh" "$DEST_ROOT" || status_rc=$?
  else
    echo "  .cursorrules: MISSING"
    src=""
    status_rc=1
  fi

  if [[ -e "${DEST_ROOT}/AGENTS.md" || -L "${DEST_ROOT}/AGENTS.md" ]]; then
    echo "  AGENTS.md: present (preserved)"
  else
    echo "  AGENTS.md: missing (run deploy-basic update)"
  fi

  if [[ -d "${DEST_ROOT}/.work/context" ]]; then
    echo "  .work/: present"
  else
    echo "  .work/: missing"
  fi

  if [[ -d "${DEST_ROOT}/.ai/skills" ]]; then
    echo "  local .ai/skills/: present (WARN — fat-client leak / mixed state)"
  else
    echo "  local .ai/skills/: absent (thin-client ok)"
  fi

  if [[ -f "$OC_DEST" ]]; then
    echo "  opencode.json: present"
    if [[ -n "${src:-}" && "$src" != "REPLACE_BASICSOURCE" && -d "$src" ]]; then
      export REPO_ROOT="$DEST_ROOT" AI_SOURCE="$src"
      "$PY" << 'PYEOF' || echo "  opencode.json: could not validate paths"
import json, os
repo = os.environ["REPO_ROOT"]
src = os.environ["AI_SOURCE"].rstrip("/")
with open(os.path.join(repo, "opencode.json")) as f:
    cfg = json.load(f)
paths = (cfg.get("skills") or {}).get("paths") or []
first = (paths[0] if paths else "").rstrip("/")
expected = src + "/skills"
if first.startswith("./") or first == ".ai/skills":
    ok = first in (".ai/skills", "./.ai/skills")
else:
    ok = first == expected
if ok:
    print(f"  opencode skills.paths[0]: {first!r}  ok")
else:
    print(f"  opencode skills.paths[0]: {first!r}  STALE (expected {expected!r})")
PYEOF
    else
      echo "  opencode.json: present (AGENT_OS_SOURCE unavailable — cannot check path drift)"
    fi
  else
    echo "  opencode.json: missing (run install-opencode-config.sh to create)"
  fi
  exit "$status_rc"
fi

# Target = repo root of the consumer (the dir that will hold .cursorrules + .work/).
if [[ "$RAW_TARGET" == "." || "$RAW_TARGET" == "$PWD" ]]; then
  DEST_ROOT="$(cd "$RAW_TARGET" && pwd)"
else
  DEST_ROOT="$(cd "$RAW_TARGET" && pwd)"
fi

if [[ ! -d "$DEST_ROOT" ]]; then
  echo "ERROR: target directory does not exist: $DEST_ROOT" >&2
  exit 1
fi

# .cursorrules template + .work/ skeleton templates come from source.
# The framework source marker identifies a valid Agent OS framework root.
if [[ ! -f "${AI_ROOT}/agent.os.framework.md" ]]; then
  echo "ERROR: source framework missing agent.os.framework.md (framework source marker) at $AI_ROOT" >&2
  exit 1
fi
TPL_CURS="${AI_ROOT}/templates/cursorrules.template"
if [[ ! -f "$TPL_CURS" ]]; then
  echo "ERROR: source framework missing templates/cursorrules.template at $AI_ROOT" >&2
  exit 1
fi
AGENTS_SRC="${AI_ROOT}/AGENTS.md"
AGENTS_DEST="${DEST_ROOT}/AGENTS.md"
if [[ ! -e "$AGENTS_DEST" && ! -L "$AGENTS_DEST" && ! -f "$AGENTS_SRC" ]]; then
  echo "ERROR: source framework missing startup pointer at $AGENTS_SRC" >&2
  exit 1
fi

# Scaffold file set (the thin-client local surface).
CURS_DEST="${DEST_ROOT}/.cursorrules"
STACK_DEST="${DEST_ROOT}/DOCS_TECH_STACK.md"
WORK_FILES=(
  "README.md" "context/HANDOFF.md" "plans/NEXT.md" "plans/ASSUMPTIONS.md"
  "plans/RISK_REGISTRY.md" "plans/UNKNOWNS.md" "decisions/README.md"
  "prompts/README.md" "features/README.md" "docs/README.md" "docs/features/README.md"
)
WORK_DIRS=(
  "plans/foundation" "plans/full" "plans/operations" "plans/proposals"
  "plans/archives" "analysis" "scripts" "docs/guides" "docs/tutorials" "docs/reference"
)

echo "=== deploy-basic → $DEST_ROOT (thin-client bootstrap) ==="
echo "  source: $AI_ROOT"
echo "  mode:   $MODE (no-overwrite by default; force needs confirm-overwrite-cursorrules)"

# ── Pre-check: fat-client leak ───────────────────────────────────────
# If the target already has a local .ai/skills/ directory, warn and block
# (thin-client would create a mixed state; skills resolve locally first).
# --force skips the block (operator explicitly confirmed).
if [[ -d "${DEST_ROOT}/.ai/skills" ]]; then
  echo "  WARN: target has local .ai/skills/ directory (fat-client leak)"
  echo "    Thin-client bootstrap would create a mixed state where skills"
  echo "    resolve locally first instead of from \$AGENT_OS_SOURCE."
  if [[ "$MODE" != "force" ]]; then
    echo "  BLOCKED: use --force to confirm you want thin-client on a fat-client target,"
    echo "    or remove the local .ai/ directory first."
    exit 1
  else
    echo "  --force: proceeding (mixed state accepted by operator)"
  fi
fi

# Build the substituted .cursorrules content.
# Substitutes:
#   1. AGENT_OS_SOURCE=REPLACE_BASICSOURCE → absolute AI_ROOT
#   2. REPLACE:AI_UI_PATH → absolute path if a sister framework dir exists as
#      sibling — family name (source basename with `<fw>` inserted before its
#      last .segment, e.g. `pilo.ai.ui.logicbison` for a `pilo.ai.logicbison`
#      source) or legacy `.ai.ui` — else leave the token and print what was
#      checked + how to adjust (manual fill)
#   3. REPLACE:AI_BIZ_PATH → same for biz
#   4. REPLACE:AI_SOC_PATH → same for soc
#   5. `.ai/scripts/<name>` → `<AI_ROOT>/scripts/<name>` (Change-safety gate table +
#      Co-authored-by hook install line). These commands live inside .cursorrules
#      itself, not inside a skill doc, so the general "any .ai/<x> inside a skill
#      resolves to $AGENT_OS_SOURCE/<x>" rule doesn't unambiguously cover them —
#      bake the resolved absolute path here instead of relying on read-time
#      interpretation (this is what a prior false "scripts not present" report
#      against a thin-client target traced back to).
subst_cursorrules() {
  local AI_ROOT_ESC="${AI_ROOT//\//\\/}"
  local SIBLING_PARENT
  SIBLING_PARENT="$(cd "$AI_ROOT/.." && pwd)"
  local tmpfile
  tmpfile="$(mktemp "${TMPDIR:-/tmp}/aos.XXXXXX")"

  # Step 1: substitute AGENT_OS_SOURCE
  perl -pe "s/AGENT_OS_SOURCE=REPLACE_BASICSOURCE/AGENT_OS_SOURCE=${AI_ROOT_ESC}/" "$TPL_CURS" > "$tmpfile"

  # Step 2: discover and fill sister framework paths at bootstrap time.
  # Sister dir names: family naming (source basename with `<fw>` inserted before
  # its last .segment, e.g. `pilo.ai.ui.logicbison` for a `pilo.ai.logicbison`
  # source; `.ai`-prefixed sources use `.ai.<fw>`; sister-framework sources
  # replace their own slot) then legacy `.ai.<fw>`. If a sister exists on disk,
  # write its absolute path. If absent, leave the REPLACE: token and tell the
  # user what was checked + how to adjust (manual cell fill; see .cursorrules
  # § Frameworks registry).
  local fw
  for fw in $FRAMEWORK_SLOTS; do
    local token_upper token fw_dir_abs fw_esc
    token_upper="$(echo "$fw" | tr '[:lower:]' '[:upper:]')"
    token="REPLACE:AI_${token_upper}_PATH"
    fw_dir_abs="$(find_sister_dir "$AI_ROOT" "$fw" "$SIBLING_PARENT" || true)"
    if [[ -n "$fw_dir_abs" ]]; then
      fw_esc="${fw_dir_abs//\//\\/}"
      perl -i -pe "s{${token} \\(default:? \\\`[^)]*\\)}{${fw_esc} (discovered at deploy time)}" "$tmpfile"
      if grep -q "$token" "$tmpfile"; then
        echo "  frameworks: WARN ${token} cell did not match expected template shape — left for runtime auto-discover" >&2
      else
        echo "  frameworks: resolved ${token} → ${fw_dir_abs}" >&2
      fi
    else
      local checked
      checked="$(sister_names "$fw" "$AI_ROOT" | paste -sd' ' -)"
      echo "  frameworks: ${token} not found (checked ${checked} in $SIBLING_PARENT) —" >&2
      echo "    if the sister exists under another dir name, fill ${token} manually in" >&2
      echo "    the target .cursorrules; naming conventions: legacy .ai.<fw> or family" >&2
      echo "    <source-name with <fw> before its last .segment> (e.g. pilo.ai.ui.logicbison)." >&2
    fi
  done

  # Step 3: bake resolved script paths (Change-safety gate table + Co-authored-by
  # hook install line) — see comment above subst_cursorrules() for why this can't
  # be left to read-time interpretation.
  perl -i -pe "s{\.ai/scripts/}{${AI_ROOT_ESC}/scripts/}g" "$tmpfile"

  cat "$tmpfile"
  rm -f "$tmpfile"
}

write_cursorrules() {
  # $1 = force | skip
  if [[ "$1" == "force" ]] || [[ ! -f "$CURS_DEST" ]]; then
    subst_cursorrules > "$CURS_DEST"
    echo "  cursorrules: wrote (subst AGENT_OS_SOURCE=$AI_ROOT)"
  else
    echo "  cursorrules: skip (exists) — keeping existing target .cursorrules"
  fi
}

# Pre-scan: detect whether target already has a thin-client pointer set, so the
# report can flag a stale source path (e.g. source moved) for --update.
existing_source=""
if [[ -f "$CURS_DEST" ]]; then
  existing_source="$(grep -E '^AGENT_OS_SOURCE=' "$CURS_DEST" 2>/dev/null | head -1 | cut -d= -f2- || true)"
fi

# Step 1: .cursorrules (no-overwrite by default; --force overwrites — and only
# after the operator has named `confirm-overwrite-cursorrules`, because a
# wholesale replace destroys every sister framework's block in the file).
if [[ "$MODE" == "force" ]]; then
  if [[ -f "$CURS_DEST" && "$CONFIRM_OVERWRITE" -ne 1 ]]; then
    lost="$(grep -oE '(SOC_DESIGN_OS_BEGIN|UI_DESIGN_OS_BEGIN|FLUTTER_AGENT_OS_BEGIN|Core Principles|Source resolution)' "$CURS_DEST" 2>/dev/null | sort -u | paste -sd, - | sed 's/,/, /g' || true)"
    echo "  BLOCKED: --force would replace .cursorrules wholesale ($(wc -l < "$CURS_DEST") lines)"
    [[ -n "$lost" ]] && echo "    content that would be LOST: ${lost}"
    echo "    to proceed, name the confirmation token explicitly:"
    echo "      bash ${AI_ROOT}/scripts/deploy-basic.sh ${DEST_ROOT} --force confirm-overwrite-cursorrules"
    echo "    otherwise use --update (self-heal + merge candidates) — the normal, non-destructive path."
    exit 1
  fi
  write_cursorrules force
else
  if [[ -f "$CURS_DEST" ]]; then
    echo "  cursorrules: skip (exists) — keeping existing target .cursorrules"
  else
    write_cursorrules skip  # creates it (no existing → fallthrough to write)
  fi
fi

# Existing agent instructions belong to the target, even in --force mode.
# Noclobber also protects a file created between the existence check and write.
if [[ -e "$AGENTS_DEST" || -L "$AGENTS_DEST" ]]; then
  echo "  AGENTS.md: skip (exists)"
elif (set -o noclobber; cat "$AGENTS_SRC" > "$AGENTS_DEST"); then
  echo "  AGENTS.md: created (startup pointer to .cursorrules)"
else
  echo "ERROR: could not create startup pointer at $AGENTS_DEST" >&2
  exit 1
fi
# --update: re-sync the source pointer, re-bake gate-table script paths, and
# repair sister-framework cells (fill open tokens for installed sisters;
# re-point stale baked absolutes). Single source of truth: cursorrules-verify.sh
# --fix — idempotent, in-place, preserves all other target edits and tokens.
if [[ "$MODE" == "update" ]] && [[ -f "$CURS_DEST" ]] && grep -q 'AGENT_OS_SOURCE=' "$CURS_DEST"; then
  fix_rc=0
  AI_SOURCE="$AI_ROOT" bash "$AI_ROOT/scripts/cursorrules-verify.sh" --fix --thin "$DEST_ROOT" || fix_rc=$?
  if [[ "$fix_rc" -ne 0 ]]; then
    echo "  cursorrules: $fix_rc verification finding(s) not auto-repairable (see [FAIL] above)"
  fi
fi
# If --update AND existing .cursorrules came from a fat-client template (no
# AGENT_OS_SOURCE line at all), flag it — the source-resolution section is a
# merge candidate, handled by the agent (see skill § update-merge protocol).
if [[ "$MODE" == "update" ]] && [[ -f "$CURS_DEST" ]] && ! grep -q 'AGENT_OS_SOURCE=' "$CURS_DEST"; then
  echo "  cursorrules: MERGE CANDIDATE — existing .cursorrules lacks the Source-resolution section"
  echo "    (agent merges the section from the current template; preserves target REPLACE tokens)"
fi

# MCP client artifact: one stdio server shared by every harness. Placed before
# the scaffold so install-opencode-config sees the file and registers it. The
# consumer-root path is the one every client config uses; no-overwrite by
# default; --update and --force refresh it (framework-owned client artifact).
MCP_SRC="${AI_ROOT}/.opencode/mcp/project-mcp/mcp_server.py"
MCP_DEST="${DEST_ROOT}/.opencode/mcp/project-mcp/mcp_server.py"
if [[ -f "$MCP_SRC" ]]; then
  mkdir -p "$(dirname "$MCP_DEST")"
  if [[ ! -f "$MCP_DEST" ]]; then
    cp "$MCP_SRC" "$MCP_DEST"
    chmod 755 "$MCP_DEST"
    echo "  mcp: copied .opencode/mcp/project-mcp/mcp_server.py"
  elif [[ "$MODE" == "force" ]]; then
    cp "$MCP_SRC" "$MCP_DEST"
    chmod 755 "$MCP_DEST"
    echo "  mcp: refreshed .opencode/mcp/project-mcp/mcp_server.py (--force)"
  elif [[ "$MODE" == "update" ]] && ! cmp -s "$MCP_SRC" "$MCP_DEST"; then
    cp "$MCP_SRC" "$MCP_DEST"
    chmod 755 "$MCP_DEST"
    echo "  mcp: refreshed .opencode/mcp/project-mcp/mcp_server.py (--update)"
  else
    echo "  mcp: present (.opencode/mcp/project-mcp/mcp_server.py)"
  fi
fi

# Step 2: .work/ skeleton + DOCS_TECH_STACK.md via bootstrap.sh (no-overwrite).
# Tell bootstrap.sh not to write .cursorrules (we did it ourselves with the
# AGENT_OS_SOURCE substitution).
BOOTSTRAP_SKIP_CURSERRULES=1 REPO_ROOT="$DEST_ROOT" bash "$AI_ROOT/templates/bootstrap.sh" \
  > /tmp/deploy-basic-bootstrap.$$.log 2>&1 || { cat /tmp/deploy-basic-bootstrap.$$.log; rm -f /tmp/deploy-basic-bootstrap.$$.log; exit 1; }
# Surface a trimmed version of bootstrap output (created/skip lines).
grep -E '^(created:|skip |scaffold:|removed )' /tmp/deploy-basic-bootstrap.$$.log | sed 's/^/  work: /'
rm -f /tmp/deploy-basic-bootstrap.$$.log

# Patch stale repo-root standards/docs paths in existing .cursorrules (pre-v0.5.2 layout).
# Preserves filled REPLACE: tokens and AGENT_OS_SOURCE; only rewrites known path literals.
patch_cursorrules_project_paths() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/aos.XXXXXX")"
  cp "$f" "$tmp"
  perl -i -pe '
    s{\| `standards/|\| `.work/standards/|g;
    s{\| `docs/integration/|\| `.work/docs/integration/|g;
    s/\{BOUNDARY_MAP\}` \| standards\//{BOUNDARY_MAP}` | .work\/standards\//;
    s/under `docs\/integration\`/under `.work\/docs\/integration\`/g;
    s/log every download in `docs\/integration\/MANIFEST/log every download in `.work\/docs\/integration\/MANIFEST/g;
    s/- \*\*`standards\/\*\* and \*\*`docs\/integration\/\*\* \(project root, sibling of `\.work\/`\):/- **`.work\/standards\/`** and **`.work\/docs\/integration\/`** (under `.work\/`):/;
    s/\| `standards\/` \| This project.s own binding/\| `.work\/standards\/` | This project.s own binding/;
    s/\| `docs\/integration\/` \| This project.s vendor/\| `.work\/docs\/integration\/` | This project.s vendor/;
    s/## Documentation layout \(`\.ai\/` vs `\.work\/` vs project root\)/## Documentation layout (`.ai\/` vs `.work\/`)/;
    s/- \*\*`\.work\/`\:\*\* project-specific — plans/- **`.work\/`:** **all project-specific memory and customization** — plans/;
  ' "$f" 2>/dev/null || true
  if ! grep -q '{STANDARDS_ROOT}' "$f"; then
    perl -i -0777 -pe 's/(\| `\{TOUCH_SCOPE\}` \| `\.work\/touch-scope` \|\n)/$1| `{STANDARDS_ROOT}` | `.work\/standards\/` |\n| `{INTEGRATION_ROOT}` | `.work\/docs\/integration\/` |\n/s' "$f" 2>/dev/null || true
  fi
  if ! cmp -s "$tmp" "$f"; then
    echo "  cursorrules: patched deprecated repo-root standards/docs paths → .work/"
  fi
  rm -f "$tmp"
}
patch_cursorrules_project_paths "$CURS_DEST"

# Global axioms — marked region only. Runs even when the rest of the file was kept.
apply_agent_os_axioms "$DEST_ROOT"

REPO_ROOT="$DEST_ROOT" bash "$AI_ROOT/scripts/install-git-hooks.sh" 2>/dev/null || true
REPO_ROOT="$DEST_ROOT" AI_SOURCE="$AI_ROOT" bash "$AI_ROOT/scripts/install-opencode-config.sh" 2>/dev/null || true

# --update: surgical opencode path sync when AGENT_OS_SOURCE moved (preserves mcp + custom entries).
if [[ "$MODE" == "update" ]]; then
  sync_rc=0
  REPO_ROOT="$DEST_ROOT" AI_SOURCE="$AI_ROOT" OLD_SOURCE="${existing_source}" \
    bash "$AI_ROOT/scripts/install-opencode-config.sh" --sync-paths 2>/dev/null || sync_rc=$?
  if [[ "$sync_rc" -eq 0 ]]; then
    :
  elif [[ "$sync_rc" -eq 2 ]]; then
    echo "  opencode.json: paths still stale after --sync-paths (listed under merge candidates)"
  fi
fi

# Step 3: --update — list existing-but-differing local-surface files as merge candidates.
if [[ "$MODE" == "update" ]]; then
  echo ""
  echo "=== update merge candidates ==="
  # .cursorrules vs the freshly-substituted template
  if [[ -f "$CURS_DEST" ]]; then
    tmp_cur="$(mktemp "${TMPDIR:-/tmp}/aos.XXXXXX")"
    subst_cursorrules > "$tmp_cur"
    if ! cmp -s "$tmp_cur" "$CURS_DEST"; then
      echo "  merge: .cursorrules  (differs from current template-with-source)"
    fi
    rm -f "$tmp_cur"
  fi
  # .work/ skeleton files vs source templates (strip .template suffix)
  TPL_WORK="${AI_ROOT}/templates/work"
  for f in "${WORK_FILES[@]}"; do
    src="${TPL_WORK}/${f}.template"
    dest="${DEST_ROOT}/.work/${f}"
    [[ -f "$src" && -f "$dest" ]] || continue
    if ! cmp -s "$src" "$dest"; then
      echo "  merge: .work/${f}  (target has user content — agent appends new template sections only; preserves user edits)"
    fi
  done
  # DOCS_TECH_STACK.md vs source template
  if [[ -f "${AI_ROOT}/templates/DOCS_TECH_STACK.md.template" && -f "$STACK_DEST" ]] && \
     ! cmp -s "${AI_ROOT}/templates/DOCS_TECH_STACK.md.template" "$STACK_DEST"; then
    echo "  merge: DOCS_TECH_STACK.md  (preserve target stack pins)"
  fi
  # opencode.json — stale framework paths vs current AGENT_OS_SOURCE
  if [[ -f "${DEST_ROOT}/opencode.json" && -f "$CURS_DEST" ]]; then
    export REPO_ROOT="$DEST_ROOT" AI_SOURCE="$AI_ROOT"
    if ! "$PY" << 'PYEOF' 2>/dev/null; then
import json, os, sys
repo = os.environ["REPO_ROOT"]
src = os.environ["AI_SOURCE"].rstrip("/")
with open(os.path.join(repo, "opencode.json")) as f:
    cfg = json.load(f)
paths = (cfg.get("skills") or {}).get("paths") or []
first = (paths[0] if paths else "").rstrip("/")
expected = src + "/skills"
if first.startswith("./") or first == ".ai/skills":
    sys.exit(0 if first in (".ai/skills", "./.ai/skills") else 1)
sys.exit(0 if first == expected else 1)
PYEOF
      echo "  merge: opencode.json  (skills.paths stale vs AGENT_OS_SOURCE — run install-opencode-config.sh --sync-paths or edit manually)"
    fi
  fi
  echo "  (agent performs rules-aware merge — append new sections, preserve target"
  echo "   customizations + REPLACE tokens + AGENT_OS_SOURCE. See skill deploy-basic § update-merge.)"
fi

echo ""
echo "=== Done: thin-client bootstrap → $DEST_ROOT ==="
echo "  .cursorrules: $([ -f "$CURS_DEST" ] && echo present || echo MISSING)"
echo "  AGENTS.md: $([[ -e "$AGENTS_DEST" || -L "$AGENTS_DEST" ]] && echo present || echo MISSING)"
echo "  AGENT_OS_SOURCE: $(grep -oE 'AGENT_OS_SOURCE=[^ ]*' "$CURS_DEST" 2>/dev/null | head -1 | cut -d= -f2- || echo '<unset — fat-client>')"
echo "  .work/: $([ -d "${DEST_ROOT}/.work" ] && echo present || echo MISSING)"
echo "  skills (local): $([ -d "${DEST_ROOT}/.ai/skills" ] && echo "present — fat-client (deploy-basic does NOT create this; use @deploy-files if intentional)" || echo 'absent — thin-client (correct; skills load from source)')"
if [[ -d "${DEST_ROOT}/.ai" ]] && [[ ! -d "${DEST_ROOT}/.ai/skills" ]]; then
  echo "  WARN: .ai/ exists but lacks skills/ — unexpected; review target layout"
fi
echo ""
echo "Next steps in target project:"
echo "  1. Edit ${DEST_ROOT}/.cursorrules — fill every REPLACE: token EXCEPT AGENT_OS_SOURCE (deploy-basic set it)"
echo "  2. Verify source is reachable:  test -d \"\$(grep -oE 'AGENT_OS_SOURCE=[^ ]*' $CURS_DEST | cut -d= -f2-)\""
echo "  3. Run @session-control start  (skill loads from \$AGENT_OS_SOURCE/skills/session-control/skill.md)"
echo "  4. First skill besides session-control? Just invoke it — e.g. @plan-foundation status"
echo "  5. Using opencode? Review opencode.json (created from template if missing) — paths must match thin-client (\$AGENT_OS_SOURCE) layout"

# ── Post-deploy verification: every deploy proves the target .cursorrules ──
# update already repaired via --fix above; skip/force verifies read-only
# (repair is update's job — no-overwrite mode must not edit an existing file).
echo ""
echo "=== post-deploy verification ==="
final_rc=0
AI_SOURCE="$AI_ROOT" bash "$AI_ROOT/scripts/cursorrules-verify.sh" "$DEST_ROOT" || final_rc=$?
if [[ "$final_rc" -ne 0 ]]; then
  if [[ "$MODE" == "update" ]]; then
    echo "  update could not auto-repair all findings — review [FAIL] lines above"
    exit "$final_rc"
  fi
  echo "  (findings are pre-existing; run @deploy-basic update to repair)"
fi
