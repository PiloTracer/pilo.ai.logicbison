#!/usr/bin/env bash
# Agent OS framework verification - run locally or in CI.
# Usage: bash scripts/framework-verify.sh   (from repo root)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

failures=0
note() { echo "==> $*"; }
ok() { echo "    OK: $*"; }
die() { echo "    FAIL: $*" >&2; failures=$((failures + 1)); }

# Host portability helpers (interpreter discovery by execution probe).
if [[ -f "${REPO_ROOT}/scripts/lib/portability.sh" ]]; then
  source "${REPO_ROOT}/scripts/lib/portability.sh"
fi
if [[ -z "${PY:-}" ]]; then
  PY="$(command -v python3 || command -v python || command -v py || true)"
fi

# Sister-discovery lib (unit-asserted in section 2i).
source "${REPO_ROOT}/scripts/sister-discovery.sh"

# Skill context budget (bytes) - the file an agent loads first must stay cheap.
# SOFT = reported as tech debt (non-failing); HARD = ratchet ceiling (fails).
# HARD sits just above today's largest skill so the ceiling can only move DOWN.
SKILL_SOFT_BUDGET=24576   # 24 KB
SKILL_HARD_CEILING=42000  # ~41 KB

# --- 0. Portability preflight (the verifiers assume a POSIX+GNU toolchain) ---
# Fail fast with an actionable message instead of a confusing mid-run error on a
# host (e.g. bare Windows/PowerShell or a minimal container) that lacks a tool.
note "Toolchain preflight"
missing_tools=()
for t in git rsync awk sed grep find; do
  command -v "${t}" >/dev/null 2>&1 || missing_tools+=("${t}")
done
if [[ ${#missing_tools[@]} -gt 0 ]]; then
  echo "    FAIL: missing required tool(s): ${missing_tools[*]}" >&2
  echo "          Agent OS shell verifiers need: bash, git, rsync, awk, sed, grep, find." >&2
  echo "          On macOS/BSD: 'brew install rsync gawk' (BSD awk also needs section 12 leniency)." >&2
  echo "          Install them, or run verification from a POSIX shell with these on PATH." >&2
  exit 3
fi
ok "required tools present (git, rsync, awk, sed, grep, find)"

# bash >= 3.2: Agent OS scripts are deliberately bash-3.2 clean so stock macOS
# (/bin/bash 3.2) works. This asserts that contract rather than assuming it.
portable_require_bash
ok "bash >= 3.2 (found ${BASH_VERSION})"

# Interpreter discovery must PROBE EXECUTION, never `command -v` alone: on
# Windows `python3` is often a Microsoft Store alias stub that exists on PATH
# but exits non-zero. PY is used by every embedded-Python step below.
if [[ -z "${PY:-}" ]]; then
  PY="$(portable_require_python)"
fi
ok "python interpreter: ${PY}"

# --- 0b. Line-ending guard (.gitattributes contract) ---------------------
# CRLF in a shell script or hook yields "bad interpreter: /bin/sh^M", and
# hooks/* are copied verbatim into .git/hooks/ by install-git-hooks.sh, so a
# CRLF source hook installs a broken hook. Covers tracked + untracked-not-ignored
# so a pre-commit run catches the file before it is committed; CI catches it at
# blob level (local hooks are bypassable via --no-verify).
note "Line-ending guard (LF contract)"
crlf_hits=""
while IFS= read -r -d '' _f; do
  if grep -qU $'\r' "${_f}" 2>/dev/null; then
    crlf_hits="${crlf_hits}${_f}"$'\n'
  fi
done < <(git ls-files -z --cached --others --exclude-standard -- \
  '*.sh' '*.bash' '*.py' 'hooks/*' 'templates/*' 2>/dev/null || true)
if [[ -n "${crlf_hits}" ]]; then
  echo "    FAIL: CRLF detected in LF-mandatory files (see .gitattributes):" >&2
  printf '%s' "${crlf_hits}" | sed 's/^/          /' >&2
  echo "          Fix: git add --renormalize . && git commit" >&2
  failures=$((failures + 1))
else
  ok "no CRLF in LF-mandatory files"
fi


note "Agent OS framework-verify (root=${REPO_ROOT})"

# --- 1. Self-hosted layout (this repo IS the .ai tree) ---
note "Self-hosted layout"
for f in START_HERE.md README.md skills/README.md skills/SKILL_DEPENDENCIES.md templates/bootstrap.sh; do
  if [[ -f "${REPO_ROOT}/${f}" ]]; then
    ok "${f}"
  else
    die "missing ${f}"
  fi
done

# Derived count + registry cross-check (no hardcoded magic number - prevents
# the silent drift that left smoke-consumer asserting a stale count).
skill_dirs=()
while IFS= read -r d; do skill_dirs+=("$(basename "${d}")"); done \
  < <(find skills -mindepth 1 -maxdepth 1 -type d ! -name '.*' | sort)
skill_count="${#skill_dirs[@]}"
[[ "${skill_count}" -ge 1 ]] || die "no skill directories found under skills/"
for n in "${skill_dirs[@]}"; do
  s="skills/${n}/skill.md"
  if [[ ! -f "${s}" ]]; then die "missing ${s}"; continue; fi
  grep -Eq "^name: ${n}[[:space:]]*$" "${s}" || die "${s}: frontmatter name does not match folder '${n}'"
  grep -q "${n}" skills/README.md || die "skill '${n}' not registered in skills/README.md"
  grep -q "${n}" skills/SKILL_DEPENDENCIES.md || die "skill '${n}' not in SKILL_DEPENDENCIES.md matrix"
done
ok "${skill_count} skills: skill.md + matching frontmatter + README + DEPS rows (derived)"

# Prose drift guard: any "<N> skill(s)" mention in landing docs must match the derived count.
prose_before="${failures}"
for doc in README.md START_HERE.md skills/README.md; do
  while IFS= read -r num; do
    [[ -z "${num}" ]] && continue
    if [[ "${num}" -ne "${skill_count}" ]]; then
      die "${doc} mentions '${num} skills' but ${skill_count} skill dirs exist (stale prose count)"
    fi
  done < <(sed 's/[*`]//g' "${doc}" | grep -oE '[0-9]+ skills?' | grep -oE '^[0-9]+' || true)
done
if [[ "${failures}" -eq "${prose_before}" ]]; then
  ok "skill-count prose matches derived count in landing docs"
fi

# --- 1c. Trimmed skill integrity (reference links + moved content) ---
note "skill-functional-verify (trim integrity)"
if "$PY" "${REPO_ROOT}/scripts/skill-functional-verify.py" >/dev/null; then
  ok "trimmed skills: reference anchors + required protocol sections"
else
  die "skill-functional-verify failed - run: <python> scripts/skill-functional-verify.py"
fi

# Intake contract guard: classification is agent-judged (no executable classifier),
# so we structurally assert the feature-spec intake table keeps all 4 classes + the
# force override - preventing the routing contract from being silently gutted.
intake_md="skills/feature-spec/skill.md"
intake_before="${failures}"
for cls in local cross-cutting brownfield underspecified; do
  grep -qE "\*\*${cls}\*\*" "${intake_md}" || die "feature-spec intake table missing class '${cls}'"
done
grep -qE 'force=<class>' "${intake_md}" || die "feature-spec intake missing 'force=<class>' override"
if [[ "${failures}" -eq "${intake_before}" ]]; then
  ok "feature-spec intake contract: 4 classes + force override present"
fi

# --- 1b. Skill context budget (dogfood the framework's own context discipline) ---
# A skill.md is the first thing an agent loads to act; an oversized one burns the
# very context budget Agent OS exists to protect. HARD ceiling fails (ratchet);
# SOFT budget is reported as tracked debt without failing the build.
note "Skill context budget (soft ${SKILL_SOFT_BUDGET}B / hard ${SKILL_HARD_CEILING}B)"
over_soft=0
for n in "${skill_dirs[@]}"; do
  s="skills/${n}/skill.md"
  [[ -f "${s}" ]] || continue
  bytes="$(wc -c < "${s}" | tr -d ' ')"
  if [[ "${bytes}" -gt "${SKILL_HARD_CEILING}" ]]; then
    die "${s} is ${bytes}B > hard ceiling ${SKILL_HARD_CEILING}B - move examples/edge cases to skills/${n}/reference.md"
  elif [[ "${bytes}" -gt "${SKILL_SOFT_BUDGET}" ]]; then
    echo "    DEBT: ${s} is ${bytes}B > soft budget ${SKILL_SOFT_BUDGET}B (trim toward reference.md)"
    over_soft=$((over_soft + 1))
  fi
done
ok "no skill.md over hard ceiling ${SKILL_HARD_CEILING}B (${over_soft} over soft budget, tracked as debt)"

# --- 2. Consumer bootstrap smoke ---
note "Consumer bootstrap smoke"
SMOKE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
trap 'rm -rf "${SMOKE_ROOT}"' EXIT

mkdir -p "${SMOKE_ROOT}/.ai"
rsync -a --no-group \
  --exclude='.git' \
  --exclude='.work' \
  --exclude='.github' \
  --exclude='.private' \
  --exclude='.credentials' \
  --exclude='scripts/smoke-consumer.sh' \
  "${REPO_ROOT}/" "${SMOKE_ROOT}/.ai/"

(
  cd "${SMOKE_ROOT}"
  git init -q
  bash .ai/templates/bootstrap.sh >/dev/null
  for f in .work/context/HANDOFF.md .work/plans/NEXT.md .work/standards/.gitkeep .work/docs/integration/.gitkeep .cursorrules DOCS_TECH_STACK.md; do
    if [[ -f "${f}" ]]; then
      ok "consumer created ${f}"
    else
      die "consumer missing ${f}"
    fi
  done
  if [[ -d .ai/.work ]]; then
    die "bootstrap placed .work inside .ai/ (expected repo root)"
  fi
  if [[ -d standards ]] || [[ -d docs/integration ]]; then
    die "bootstrap created deprecated repo-root standards/ or docs/integration/ (must be under .work/ only)"
  fi
)

# --- 2b. deploy-files in-place must create .cursorrules ---
note "deploy-files in-place scaffold"
DF_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
mkdir -p "${DF_SMOKE}"
(
  cd "${DF_SMOKE}"
  bash "${REPO_ROOT}/scripts/deploy-files.sh" . >/dev/null
  if [[ ! -f .cursorrules ]]; then
    die "deploy-files in-place did not create .cursorrules (BOOTSTRAP_SKIP_CURSERRULES leak?)"
  fi
  if [[ ! -f .work/context/HANDOFF.md ]]; then
    die "deploy-files in-place did not create .work/context/HANDOFF.md"
  fi
  if [[ -e .ai/AGENTS.md ]]; then
    die "deploy-files copied the source startup pointer under .ai/"
  fi
  bash "${REPO_ROOT}/scripts/golden-deploy-verify.sh" "${DF_SMOKE}" deploy-files-inplace
)
ok "deploy-files in-place creates .cursorrules + .work/"

# --- 2c. install-opencode-config via deploy-basic (thin-client) ---
note "install-opencode-config (thin-client via deploy-basic)"
OC_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${OC_SMOKE}" >/dev/null
bash "${REPO_ROOT}/scripts/golden-deploy-verify.sh" "${OC_SMOKE}" deploy-basic-thin
cmp -s "${REPO_ROOT}/AGENTS.md" "${OC_SMOKE}/AGENTS.md" \
  || die "deploy-basic did not install the startup pointer"
ok "deploy-basic creates the root AGENTS.md pointer"
if [[ ! -f "${OC_SMOKE}/opencode.json" ]]; then
  die "deploy-basic did not create opencode.json"
fi
"$PY" -c "
import json
c=json.load(open('${OC_SMOKE}/opencode.json'))
paths=c.get('skills',{}).get('paths',[])
assert any('${REPO_ROOT}' in p for p in paths), paths
"
"$PY" - <<PY
import json, os, shutil
c=json.load(open('${OC_SMOKE}/opencode.json'))
cmd=(c.get('mcp') or {}).get('tools-project',{}).get('command')
assert all(os.path.basename(p) not in ('AGENTS.md', '.cursorrules') for p in c.get('instructions', [])), 'duplicate rules-loading config'
assert cmd, 'tools-project not registered by deploy-basic'
assert shutil.which(cmd[0]) or os.path.isabs(cmd[0]), f'interpreter not executable: {cmd[0]}'
srv=os.path.join('${OC_SMOKE}', '.opencode/mcp/project-mcp/mcp_server.py')
assert os.path.isfile(srv), 'mcp server missing at consumer root'
assert 'SERVER_VERSION = "1.1.0"' in open(srv, encoding='utf-8').read(), 'stale mcp server copy'
PY
ok "deploy-basic creates thin-client opencode.json with AGENT_OS_SOURCE paths"
ok "deploy-basic: MCP server at consumer root + executable registration (1.1.0)"
mv "${OC_SMOKE}/AGENTS.md" "${OC_SMOKE}/startup-pointer.expected"
bash "${REPO_ROOT}/scripts/deploy-basic.sh" status "${OC_SMOKE}" >/dev/null
[[ ! -e "${OC_SMOKE}/AGENTS.md" ]] || die "deploy-basic status created AGENTS.md"
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${OC_SMOKE}" update >/dev/null
cmp -s "${OC_SMOKE}/startup-pointer.expected" "${OC_SMOKE}/AGENTS.md" \
  || die "deploy-basic update did not install missing AGENTS.md"
ok "deploy-basic update installs the pointer in existing thin clients"
printf "# stale copy\n" > "${OC_SMOKE}/.opencode/mcp/project-mcp/mcp_server.py"
printf '# Consumer-specific instructions\n' > "${OC_SMOKE}/AGENTS.md"
cp "${OC_SMOKE}/AGENTS.md" "${OC_SMOKE}/custom-agents.expected"
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${OC_SMOKE}" update >/dev/null
cmp -s "${OC_SMOKE}/AGENTS.md" "${OC_SMOKE}/custom-agents.expected" \
  || die "deploy-basic update replaced existing AGENTS.md"
if ! cmp -s "${REPO_ROOT}/.opencode/mcp/project-mcp/mcp_server.py" "${OC_SMOKE}/.opencode/mcp/project-mcp/mcp_server.py"; then
  die "deploy-basic update did not refresh the MCP client artifact"
fi
ok "deploy-basic --update refreshes the MCP client artifact"
for mode in skip force; do
  bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${OC_SMOKE}" "$mode" confirm-overwrite-cursorrules >/dev/null
  cmp -s "${OC_SMOKE}/AGENTS.md" "${OC_SMOKE}/custom-agents.expected" \
    || die "deploy-basic $mode replaced existing AGENTS.md"
done
ok "deploy-basic preserves existing AGENTS.md in all deployment modes"
rm -rf "${OC_SMOKE}"

# --- 2d. install-opencode-config --sync-paths (source moved) ---
note "install-opencode-config --sync-paths"
FW_ROOT="${REPO_ROOT}"
SYNC_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
bash "${FW_ROOT}/scripts/deploy-basic.sh" "${SYNC_SMOKE}" >/dev/null
OLD_SRC="/tmp/old-agent-os-path"
"$PY" << PY
import json
p = "${SYNC_SMOKE}/opencode.json"
with open(p) as f:
    c = json.load(f)
for i, path in enumerate(c["skills"]["paths"]):
    if "${FW_ROOT}" in path:
        c["skills"]["paths"][i] = path.replace("${FW_ROOT}", "${OLD_SRC}")
c.setdefault("mcp", {})["tools-project"] = {
    "type": "local",
    "command": ["python", ".opencode/mcp/project-mcp/mcp_server.py"],
    "enabled": True,
}
with open(p, "w") as f:
    json.dump(c, f, indent=2)
    f.write("\n")
PY
REPO_ROOT="${SYNC_SMOKE}" AI_SOURCE="${FW_ROOT}" OLD_SOURCE="${OLD_SRC}" \
  bash "${FW_ROOT}/scripts/install-opencode-config.sh" --sync-paths >/dev/null
"$PY" -c "
import json, shutil
c=json.load(open('${SYNC_SMOKE}/opencode.json'))
assert any('${FW_ROOT}' in p for p in c['skills']['paths']), c['skills']['paths']
assert 'tools-project' in c.get('mcp', {}), 'mcp block must be preserved'
cmd=c['mcp']['tools-project']['command']
assert cmd[-1].endswith('mcp_server.py'), cmd
assert cmd[0] != 'python' or shutil.which('python'), f'bare python not repaired: {cmd}'
"
bash "${FW_ROOT}/scripts/deploy-basic.sh" --status "${SYNC_SMOKE}" 2>&1 | grep -q "skills.paths\[0\].*ok"
ok "install-opencode-config --sync-paths realigns stale paths and preserves mcp"
ok "install-opencode-config --sync-paths repairs the python -> probed interpreter"
rm -rf "${SYNC_SMOKE}"

# --- 2e. install-opencode-config --sync-paths (fat-client) ---
note "install-opencode-config --sync-paths (fat-client)"
FC_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
(
  cd "${FC_SMOKE}"
  bash "${REPO_ROOT}/scripts/deploy-files.sh" . >/dev/null
  "$PY" << PY
import json
p = "opencode.json"
bad = f".ai\n${REPO_ROOT}"
with open(p, "w") as f:
    json.dump({
        "\$schema": "https://opencode.ai/config.json",
        "instructions": [f"{bad}/START_HERE.md", ".cursorrules"],
        "references": {"ai": {"path": bad, "description": "Agent OS"}},
        "skills": {"paths": [f"{bad}/skills"]},
        "mcp": {"custom-block": {"enabled": True}},
    }, f, indent=2)
    f.write("\n")
PY
  REPO_ROOT="$(pwd)" bash "${REPO_ROOT}/scripts/install-opencode-config.sh" --sync-paths >/dev/null
  "$PY" -c "
import json, os, shutil
c=json.load(open('opencode.json'))
p0=c['skills']['paths'][0]
assert p0 == '.ai/skills', p0
assert all(chr(10) not in x for x in c['instructions']), c['instructions']
assert c['references']['ai']['path'] == '.ai'
assert 'custom-block' in c.get('mcp', {}), 'mcp must be preserved'
assert os.path.isfile('.opencode/mcp/project-mcp/mcp_server.py'), 'mcp server not at consumer root'
assert not os.path.exists('.ai/.opencode/mcp/project-mcp/mcp_server.py'), 'mcp server leaked under .ai/'
cmd=(c.get('mcp') or {}).get('tools-project',{}).get('command')
assert cmd, 'tools-project not registered for fat-client'
assert shutil.which(cmd[0]) or os.path.isabs(cmd[0]), cmd[0]
"
)
ok "install-opencode-config --sync-paths repairs fat-client paths"
ok "deploy-files: MCP server at consumer root, not under .ai/"
rm -rf "${FC_SMOKE}"

# --- 2f. install-opencode-config --sync-paths (self-hosted) ---
# Regression: infer_old_prefix must not treat ../.ai.ui/skills as Agent OS root and
# rewrite sister paths to ai_root on self-hosted sync.
note "install-opencode-config --sync-paths (self-hosted)"
SH_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
cp "${REPO_ROOT}/opencode.json" "${SH_SMOKE}/opencode.json"
REPO_ROOT="${SH_SMOKE}" AI_SOURCE="${REPO_ROOT}" \
  bash "${REPO_ROOT}/scripts/install-opencode-config.sh" --sync-paths >/dev/null
"$PY" -c "
import json, os
c=json.load(open('${SH_SMOKE}/opencode.json'))
ui=c['references'].get('ai-ui', {}).get('path', '')
assert ui == '../.ai.ui', ui
assert '../.ai.ui/skills' in c['skills']['paths'], c['skills']['paths']
assert not any('/.ai/skills' in p and '.ai.ui' not in p for p in c['skills']['paths']), c['skills']['paths']
assert 'custom-block' not in c.get('mcp', {}), 'unexpected mcp mutation'
"
ok "install-opencode-config --sync-paths preserves self-hosted sister paths"
rm -rf "${SH_SMOKE}" "${DF_SMOKE}"

# --- 2g. deploy arg normalization (bare verb ≡ --flag, '-' separator, any position) ---
note "deploy arg-form equivalence"
AV_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${AV_SMOKE}" >/dev/null
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${AV_SMOKE}" update >/dev/null
bash "${REPO_ROOT}/scripts/deploy-basic.sh" update "${AV_SMOKE}" >/dev/null
bash "${REPO_ROOT}/scripts/deploy-basic.sh" --update -- "${AV_SMOKE}" >/dev/null
bash "${REPO_ROOT}/scripts/deploy-basic.sh" status "${AV_SMOKE}" >/dev/null
bash "${REPO_ROOT}/scripts/deploy-basic.sh" --status "${AV_SMOKE}" >/dev/null
if bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${AV_SMOKE}" bogus >/dev/null 2>&1; then
  die "deploy-basic accepted an unknown argument"
fi
ok "deploy-basic: bare verbs ≡ --flags, '-'/'--' separators ignored, any arg position"

FILES_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
bash "${REPO_ROOT}/scripts/deploy-files.sh" copy - "${FILES_SMOKE}" >/dev/null
[[ -d "${FILES_SMOKE}/.ai/skills" ]] || die "deploy-files copy - <path> did not populate .ai/"
[[ ! -e "${FILES_SMOKE}/.ai/agent.os.framework.md" && ! -e "${FILES_SMOKE}/agent.os.framework.md" ]] \
  || die "deploy-files deployed the framework source marker (agent.os.framework.md) — forbidden"
bash "${REPO_ROOT}/scripts/deploy-files.sh" "${FILES_SMOKE}" update >/dev/null
bash "${REPO_ROOT}/scripts/deploy-files.sh" status "${FILES_SMOKE}" >/dev/null
ok "deploy-files: copy verb + bare update + status accepted; framework marker excluded"
rm -rf "${FILES_SMOKE}"

# --- 2h. cursorrules-verify detects + repairs stale thin-client state ---
note "cursorrules-verify repair cycle"
CV_SMOKE="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${CV_SMOKE}" >/dev/null
STALE="/tmp/agent-os-moved-away-$$"
perl -i -pe "s{AGENT_OS_SOURCE=\Q${REPO_ROOT}\E}{AGENT_OS_SOURCE=${STALE}}g" "${CV_SMOKE}/.cursorrules"
perl -i -pe "s{\Q${REPO_ROOT}\E/scripts/}{.ai/scripts/}g" "${CV_SMOKE}/.cursorrules"
UI_DIR="$(cd "${REPO_ROOT}/.." && pwd)/.ai.ui"
if [[ -f "${UI_DIR}/skills/README.md" ]]; then
  perl -i -pe 's{/[^ |]+/\.ai\.ui \(discovered at deploy time\)}{REPLACE:AI_UI_PATH (default `../.ai.ui`)}' "${CV_SMOKE}/.cursorrules"
  grep -q 'REPLACE:AI_UI_PATH' "${CV_SMOKE}/.cursorrules" || die "test setup: could not re-open sister token"
fi
if bash "${REPO_ROOT}/scripts/cursorrules-verify.sh" "${CV_SMOKE}" >/dev/null 2>&1; then
  die "cursorrules-verify passed a deliberately broken target"
fi
CV_OUT="$(bash "${REPO_ROOT}/scripts/cursorrules-verify.sh" "${CV_SMOKE}" 2>&1 || true)"
echo "${CV_OUT}" | grep -q "UNREACHABLE" \
  || die "cursorrules-verify did not flag stale AGENT_OS_SOURCE"
echo "${CV_OUT}" | grep -q "unbaked" \
  || die "cursorrules-verify did not flag literal .ai/scripts/ paths"
bash "${REPO_ROOT}/scripts/cursorrules-verify.sh" --fix "${CV_SMOKE}" >/dev/null
bash "${REPO_ROOT}/scripts/cursorrules-verify.sh" "${CV_SMOKE}" >/dev/null \
  || die "cursorrules-verify still failing after --fix"
grep -q "^AGENT_OS_SOURCE=${REPO_ROOT}\$" "${CV_SMOKE}/.cursorrules" \
  || die "--fix did not re-sync AGENT_OS_SOURCE"
# Illustrative rows (e.g. the template's "Concrete examples" mapping) are
# exempt — only command-position `bash .ai/scripts/` literals are failures.
if grep -qE '(^|[^/])bash[[:space:]]+\.ai/scripts/' "${CV_SMOKE}/.cursorrules"; then
  die "--fix left unbaked .ai/scripts/ literals"
fi
if [[ -f "${UI_DIR}/skills/README.md" ]] && grep -q 'REPLACE:AI_UI_PATH' "${CV_SMOKE}/.cursorrules"; then
  die "--fix did not re-fill installed sister .ai.ui cell"
fi
# End-to-end through the deploy skill itself (the operator flow):
bash "${REPO_ROOT}/scripts/deploy-basic.sh" "${CV_SMOKE}" update >/dev/null
bash "${REPO_ROOT}/scripts/cursorrules-verify.sh" "${CV_SMOKE}" >/dev/null \
  || die "post-update verification failed"
ok "cursorrules-verify detects stale source/unbaked paths/open sister cells; --fix + deploy update repair them"
rm -rf "${CV_SMOKE}" "${AV_SMOKE}"

# --- 2i. Renamed source dir + sister naming variants (family vs legacy) ---
# Regression for the .ai → pilo.ai.logicbison rename: deploy must bake the
# renamed source into AGENT_OS_SOURCE, discover sisters under BOTH the family
# name (pilo.ai.ui.logicbison — <fw> inserted before the last .segment) and
# the legacy name (.ai.ui), and verify clean.
note "deploy from renamed source dir + sister naming variants"
RN_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
RN_SRC="${RN_PARENT}/pilo.ai.logicbison"
mkdir -p "${RN_SRC}"
rsync -a --no-group \
  --exclude='.git' \
  --exclude='.work' \
  --exclude='.github' \
  --exclude='.private' \
  --exclude='.credentials' \
  "${REPO_ROOT}/" "${RN_SRC}/"
# Fixtures: one family-named sister (pilo.ai.ui.logicbison) + one legacy (.ai.ui).
mkdir -p "${RN_PARENT}/pilo.ai.ui.logicbison/skills" "${RN_PARENT}/.ai.ui/skills"
printf '# UI Design OS (family fixture)\n' > "${RN_PARENT}/pilo.ai.ui.logicbison/skills/README.md"
printf '# UI Design OS (legacy fixture)\n' > "${RN_PARENT}/.ai.ui/skills/README.md"
# Deploy targets must pre-exist (deploy-basic requires an existing target dir).
mkdir -p "${RN_PARENT}/family-target" "${RN_PARENT}/legacy-target"

# Family scenario: renamed source + family-named sister (both on disk — the
# family name must win over the legacy one).
git -C "${RN_SRC}" init -q
bash "${RN_SRC}/scripts/deploy-basic.sh" "${RN_PARENT}/family-target" >/dev/null
grep -q "^AGENT_OS_SOURCE=${RN_SRC}\$" "${RN_PARENT}/family-target/.cursorrules" \
  || die "renamed source: AGENT_OS_SOURCE not baked to the renamed source dir"
grep -qE "${RN_PARENT}/pilo\.ai\.ui\.logicbison \(discovered at deploy time\)" "${RN_PARENT}/family-target/.cursorrules" \
  || die "renamed source: AI_UI_PATH not filled with family-named sister (pilo.ai.ui.logicbison)"
bash "${RN_SRC}/scripts/cursorrules-verify.sh" "${RN_PARENT}/family-target" >/dev/null \
  || die "renamed source: cursorrules-verify FAILED after deploy"
# opencode.json must reference the family-named sister next to the source.
"$PY" -c "
import json
c=json.load(open('${RN_PARENT}/family-target/opencode.json'))
assert 'pilo.ai.ui.logicbison' in c.get('references',{}).get('ai-ui',{}).get('path',''), c.get('references')
assert any('pilo.ai.ui.logicbison' in p for p in c.get('skills',{}).get('paths',[])), c.get('skills')
" || die "renamed source: opencode.json missing family-named sister paths"

# Sync-paths staleness: a stale family-named sister path must be dropped by
# --sync-paths (regression: string markers only matched legacy .ui/skills).
"$PY" - "${RN_PARENT}/family-target/opencode.json" <<'PY'
import json, sys
p = sys.argv[1]
with open(p) as f:
    c = json.load(f)
c["skills"]["paths"][0] = "./skills"                                  # force stale → sync runs
c["skills"]["paths"].append("../pilo.ai.ui.logicbison.old/skills")    # stale family sister
with open(p, "w") as f:
    json.dump(c, f, indent=2)
    f.write("\n")
PY
REPO_ROOT="${RN_PARENT}/family-target" AI_SOURCE="${RN_SRC}" \
  bash "${RN_SRC}/scripts/install-opencode-config.sh" --sync-paths >/dev/null
"$PY" - "${RN_PARENT}/family-target/opencode.json" "${RN_SRC}" <<'PY'
import json, sys
p, src = sys.argv[1], sys.argv[2]
paths = json.load(open(p))["skills"]["paths"]
assert paths[0] == src + "/skills", paths
assert not any("pilo.ai.ui.logicbison.old" in x for x in paths), paths
assert "../pilo.ai.ui.logicbison/skills" in paths, paths
PY
[[ $? -eq 0 ]] || die "sync-paths kept a stale family-named sister path"

# Fat-client repair: deploy-files in-place from the renamed source, then
# cursorrules-verify --fix must re-fill a re-opened family-named cell.
mkdir -p "${RN_PARENT}/fat-inplace"
(
  cd "${RN_PARENT}/fat-inplace"
  bash "${RN_SRC}/scripts/deploy-files.sh" . >/dev/null
  perl -i -pe "s{/[^ |]+/pilo\.ai\.ui\.logicbison \(discovered at deploy time\)}{REPLACE:AI_UI_PATH (default \`../.ai.ui\`)}" .cursorrules
  grep -q 'REPLACE:AI_UI_PATH' .cursorrules || die "fat setup: could not re-open family sister token"
  bash "${RN_SRC}/scripts/cursorrules-verify.sh" --fix . >/dev/null \
    || die "fat: cursorrules-verify --fix FAILED"
  grep -qE "${RN_PARENT}/pilo\.ai\.ui\.logicbison \(discovered at deploy time\)" .cursorrules \
    || die "fat: --fix did not re-fill family-named sister cell"
  bash "${RN_SRC}/scripts/cursorrules-verify.sh" . >/dev/null \
    || die "fat: cursorrules-verify FAILED after --fix"
)

# Legacy scenario: source dir named .ai + legacy-named sister (.ai.ui).
mkdir -p "${RN_PARENT}/.ai"
rsync -a --no-group \
  --exclude='.git' \
  --exclude='.work' \
  --exclude='.github' \
  --exclude='.private' \
  --exclude='.credentials' \
  "${REPO_ROOT}/" "${RN_PARENT}/.ai/"
bash "${RN_PARENT}/.ai/scripts/deploy-basic.sh" "${RN_PARENT}/legacy-target" >/dev/null
grep -qE "${RN_PARENT}/\.ai\.ui \(discovered at deploy time\)" "${RN_PARENT}/legacy-target/.cursorrules" \
  || die "legacy source: AI_UI_PATH not filled with legacy .ai.ui sister"
bash "${RN_PARENT}/.ai/scripts/cursorrules-verify.sh" "${RN_PARENT}/legacy-target" >/dev/null \
  || die "legacy source: cursorrules-verify FAILED after deploy"

# Unit: candidate derivation (fixture dirs only — the repo's own dir name must
# never be asserted, CI checkouts vary).
[[ "$(sister_names ui "${RN_PARENT}/pilo.ai.logicbison")" == $'pilo.ai.ui.logicbison\n.ai.ui' ]] \
  || die "sister_names ui pilo.ai.logicbison: wrong candidates"
[[ "$(sister_names biz "${RN_PARENT}/pilo.ai.ui.logicbison")" == $'pilo.ai.biz.logicbison\n.ai.biz' ]] \
  || die "sister_names biz pilo.ai.ui.logicbison: slot not replaced"
[[ "$(sister_names cto "${RN_PARENT}/pilo.ai.ui.logicbison")" == $'pilo.ai.cto.logicbison\n.ai.cto' ]] \
  || die "sister_names cto pilo.ai.ui.logicbison: slot replace misses cto"
[[ "$(sister_names cto "${RN_PARENT}/pilo.ai.logicbison")" == $'pilo.ai.cto.logicbison\n.ai.cto' ]] \
  || die "sister_names cto pilo.ai.logicbison: six-slot insertion broken"
[[ "$(sister_names ui "${RN_PARENT}/.ai")" == ".ai.ui" ]] \
  || die "sister_names ui .ai: legacy dedupe broken"
[[ "$(sister_names ui "${RN_PARENT}/.ai.biz")" == ".ai.ui" ]] \
  || die "sister_names ui .ai.biz: legacy sibling source wrong"
[[ "$(sister_names ui "${RN_PARENT}/agent-os")" == $'agent-os.ui\n.ai.ui' ]] \
  || die "sister_names ui agent-os: append rule broken"
# Agent OS anchor helpers (promoted into the shared lib): family-named sister
# derives the family root by slot-strip; legacy source falls to .ai.
[[ "$(agent_os_names "${RN_PARENT}/pilo.ai.ui.logicbison" | head -1)" == "pilo.ai.logicbison" ]] \
  || die "agent_os_names: family root not derived from pilo.ai.ui.logicbison"
[[ "$(find_agent_os_dir "${RN_PARENT}/pilo.ai.ui.logicbison" "${RN_PARENT}")" == "${RN_SRC}" ]] \
  || die "find_agent_os_dir: family-named sister did not resolve the orchestrator"
[[ "$(find_agent_os_dir "${RN_PARENT}/.ai" "${RN_PARENT}")" == "${RN_SRC}" ]] \
  || die "find_agent_os_dir: family root must win over legacy .ai when both exist"
[[ -z "$(find_agent_os_dir "${RN_PARENT}/pilo.ai.ui.logicbison" "${RN_PARENT}/does-not-exist" || true)" ]] \
  || die "find_agent_os_dir: must exit empty when no Agent OS root exists"
AO_ONLY="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
mkdir -p "${AO_ONLY}/.ai/skills"
printf '# Agent OS (legacy-only fixture)\n' > "${AO_ONLY}/.ai/skills/README.md"
[[ "$(find_agent_os_dir "${AO_ONLY}/.ai" "${AO_ONLY}")" == "${AO_ONLY}/.ai" ]] \
  || die "find_agent_os_dir: legacy-only parent did not resolve .ai"
rm -rf "${AO_ONLY}"
rm -rf "${RN_PARENT}"
ok "deploy-basic + cursorrules-verify handle renamed source dir; family + legacy sister naming"

# --- 3. Removed vendor integration paths ---
note "No stale vendor integration paths"
if grep -rqE 'docs/integration/(hacienda|oidc|xades)' --include='*.md' . 2>/dev/null; then
  die "found reference to removed docs/integration vendor paths"
else
  ok "no hacienda/oidc/xades integration paths in markdown"
fi

# --- 4. Template placeholders present ---
note "REPLACE: token hygiene"
if grep -rq 'REPLACE:PROJECT_NAME' templates/cursorrules.template templates/work/ 2>/dev/null; then
  ok "REPLACE:PROJECT_NAME in templates"
else
  die "REPLACE:PROJECT_NAME missing from templates/"
fi
if grep -rq 'REPLACE:' standards/ 2>/dev/null; then
  ok "REPLACE: tokens in standards/"
else
  die "REPLACE: tokens missing from standards/"
fi

# --- 5. Markdown relative link check ---
note "Markdown relative links"
while IFS= read -r -d '' md; do
  dir="$(dirname "${md}")"
  while IFS= read -r link; do
    [[ -z "${link}" ]] && continue
    [[ "${link}" =~ ^https?:// ]] && continue
    [[ "${link}" =~ ^# ]] && continue
    target="${link%%#*}"
    target="${target%%\?*}"
    [[ -z "${target}" ]] && continue
    # A real relative link target has no whitespace or backticks; anything that
    # does is prose containing a literal "](" (e.g. inside inline code), not a link.
    [[ "${target}" =~ [[:space:]\`] ]] && continue
    resolved="${dir}/${target}"
    if [[ ! -e "${resolved}" ]]; then
      die "broken link in ${md}: (${link}) -> ${resolved}"
    fi
  done < <(grep -oE '\]\([^)]+\)' "${md}" 2>/dev/null | sed -E 's/^\]\(//; s/\)$//' | grep -v '^https\?://' | grep -v '^#' || true)
done < <(find . -name '*.md' \
  ! -path './.git/*' \
  ! -path './.work/*' \
  ! -path '*/node_modules/*' \
  ! -path './.opencode/*' \
  ! -path './.credentials/*' \
  ! -path './.private/*' \
  ! -path './tmp/*' \
  ! -path './.venv/*' \
  -print0 2>/dev/null)

ok "markdown link scan complete"

# --- 6. readiness-verify self-test (exercise the probe-ledger linter) ---
note "readiness-verify self-test"
RV_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
RV_LEDGER="${RV_ROOT}/PROBE_LEDGER.md"

# Honest ledger: D1 confirmed/high with a cite; computed = claimed = 100%.
cat > "${RV_LEDGER}" <<'EOF'
**Coverage:** 100% (target 85%)

| Dim | Topic | Status | Conf | Evidence / source | Iter |
|-----|-------|--------|------|-------------------|------|
| D1 ★ | Intent | confirmed | high | doc01 §scope | 1 |
EOF
if bash "${REPO_ROOT}/scripts/readiness-verify.sh" "${RV_LEDGER}" >/dev/null 2>&1; then
  ok "readiness-verify accepts an honest ledger"
else
  die "readiness-verify rejected an honest ledger"
fi

# Dishonest ledger: confirmed/high with no evidence -> must exit non-zero.
cat > "${RV_LEDGER}" <<'EOF'
**Coverage:** 100% (target 85%)

| Dim | Topic | Status | Conf | Evidence / source | Iter |
|-----|-------|--------|------|-------------------|------|
| D1 ★ | Intent | confirmed | high | — | 1 |
EOF
if bash "${REPO_ROOT}/scripts/readiness-verify.sh" "${RV_LEDGER}" >/dev/null 2>&1; then
  die "readiness-verify accepted a dishonest ledger (confirmed/high, no cite)"
else
  ok "readiness-verify rejects an uncited confirmed/high dimension"
fi
rm -rf "${RV_ROOT}"

# --- 7. traceability-verify self-test (exercise the FR->task linter) ---
note "traceability-verify self-test"
TV_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
TV_PLAN="${TV_ROOT}/x-full-plan.md"
# Orphan: FR-02 never on a task line -> must fail.
printf '## reqs\n- FR-01 - FR-02\n| signup | FR-01 | M2-T1 |\n' > "${TV_PLAN}"
if bash "${REPO_ROOT}/scripts/traceability-verify.sh" "${TV_PLAN}" >/dev/null 2>&1; then
  die "traceability-verify missed an orphan FR (FR-02 not on any task line)"
else
  ok "traceability-verify catches an FR with no task"
fi
# Fully mapped -> must pass.
printf '## reqs\n| signup | FR-01 | M2-T1 |\n| reset | FR-02 | M2-T2 |\n' > "${TV_PLAN}"
if bash "${REPO_ROOT}/scripts/traceability-verify.sh" "${TV_PLAN}" >/dev/null 2>&1; then
  ok "traceability-verify passes a fully-mapped plan"
else
  die "traceability-verify rejected a fully-mapped plan"
fi
rm -rf "${TV_ROOT}"

# --- 7b. master-plan-verify self-test (exercise the MASTER_PLAN_STANDARD linter) ---
note "master-plan-verify self-test"
MPV_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
MPV_PLAN="${MPV_ROOT}/x-full-plan.md"

# Reproduces the reported bug shape: only 12 of 25 mandatory H2 sections present.
{
  echo "# X"; echo; echo "**Status:** Draft"; echo
  for n in 1 2 3 4 5 6 7 8 9 19 20 21; do echo "## ${n}. Section ${n}"; done
} > "${MPV_PLAN}"
if bash "${REPO_ROOT}/scripts/master-plan-verify.sh" "${MPV_PLAN}" >/dev/null 2>&1; then
  die "master-plan-verify missed a plan with only 12/25 mandatory H2 sections"
else
  ok "master-plan-verify catches missing mandatory H2 sections"
fi

# Approved but Integrity (P5) still pending -> must fail.
{
  echo "# X"; echo; echo "**Status:** Approved"; echo
  for n in $(seq 1 25); do echo "## ${n}. Section ${n}"; done
  echo; echo "**Integrity (P5):** pending"
} > "${MPV_PLAN}"
if bash "${REPO_ROOT}/scripts/master-plan-verify.sh" "${MPV_PLAN}" >/dev/null 2>&1; then
  die "master-plan-verify accepted Status: Approved with Integrity (P5): pending"
else
  ok "master-plan-verify rejects Approved plan with pending integrity"
fi

# Fully conformant -> must pass.
sed 's/pending/pass/' "${MPV_PLAN}" > "${MPV_PLAN}.tmp" && mv "${MPV_PLAN}.tmp" "${MPV_PLAN}"
if bash "${REPO_ROOT}/scripts/master-plan-verify.sh" "${MPV_PLAN}" >/dev/null 2>&1; then
  ok "master-plan-verify passes a fully-conformant Approved plan"
else
  die "master-plan-verify rejected a fully-conformant Approved plan"
fi
rm -rf "${MPV_ROOT}"

# --- 8. gate-verify self-test (exercise the completion-gate evidence linter) ---
note "gate-verify self-test"
GV_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aos.XXXXXX")"
GV_NEXT="${GV_ROOT}/NEXT.md"
hdr='## Current iteration\n\n### Tasks\n| ID | Description | Files | Status | Notes |\n|----|-------------|-------|--------|-------|\n'
# Dishonest: a done task with empty Notes -> must fail.
printf "${hdr}| M1-T1 | do | a.py | done | |\n" > "${GV_NEXT}"
if bash "${REPO_ROOT}/scripts/gate-verify.sh" "${GV_NEXT}" >/dev/null 2>&1; then
  die "gate-verify accepted a done task with no recorded gate evidence"
else
  ok "gate-verify rejects a done task with empty Notes"
fi
# Honest: done task records gate evidence -> must pass.
printf "${hdr}| M1-T1 | do | a.py | done | tests pass; lint ok; exit 0 |\n" > "${GV_NEXT}"
if bash "${REPO_ROOT}/scripts/gate-verify.sh" "${GV_NEXT}" >/dev/null 2>&1; then
  ok "gate-verify accepts a done task that cites evidence"
else
  die "gate-verify rejected a done task that cites gate evidence"
fi
# AIOS-1-T pattern (framework maintenance iterations).
printf "${hdr}| AIOS-1-T1 | change safety | scripts/x.sh | done | framework-verify exit 0 |\n" > "${GV_NEXT}"
if bash "${REPO_ROOT}/scripts/gate-verify.sh" "${GV_NEXT}" >/dev/null 2>&1; then
  ok "gate-verify accepts AIOS-1-T{N} task ids"
else
  die "gate-verify rejected AIOS-1-T{N} task id with evidence"
fi
rm -rf "${GV_ROOT}"

# --- 9. change-safety script self-tests ---
note "change-safety self-tests"
chmod +x "${REPO_ROOT}/scripts/blast-radius-check.sh" \
  "${REPO_ROOT}/scripts/touch-scope-verify.sh" \
  "${REPO_ROOT}/scripts/golden-deploy-verify.sh" 2>/dev/null || true
bash "${REPO_ROOT}/scripts/blast-radius-check.sh" --self-test
bash "${REPO_ROOT}/scripts/touch-scope-verify.sh" --self-test
bash "${REPO_ROOT}/scripts/mod06-output-check.sh" --self-test
ok "blast-radius-check + touch-scope-verify + mod06-output-check self-tests"

# --- 10. prepare-commit-msg co-authored strip self-test ---
note "prepare-commit-msg co-authored strip"
PCM="${REPO_ROOT}/hooks/prepare-commit-msg"
pcm_before="${failures}"
if [[ ! -f "${PCM}" ]]; then
  die "missing ${PCM}"
else
  PCM_TMP="$(mktemp "${TMPDIR:-/tmp}/aos.XXXXXX")"
  printf 'feat: test subject\n\nCo-authored-by: Cursor <cursoragent@cursor.com>\n' > "${PCM_TMP}"
  sh "${PCM}" "${PCM_TMP}" message
  if grep -qiE '^[[:space:]]*Co-authored-by:' "${PCM_TMP}"; then
    die "prepare-commit-msg failed to strip Co-authored-by trailer"
  else
    ok "prepare-commit-msg strips Co-authored-by trailers"
  fi
  rm -f "${PCM_TMP}"
fi

# --- 11. env-sync + bootstrap smoke (regression) ---
note "env-sync-test suite"
if [[ -x "${REPO_ROOT}/scripts/env-sync-test.sh" ]]; then
  bash "${REPO_ROOT}/scripts/env-sync-test.sh" || die "env-sync-test.sh failed"
  ok "env-sync-test.sh"
else
  die "missing executable scripts/env-sync-test.sh"
fi

note "bootstrap-smoke"
chmod +x "${REPO_ROOT}/scripts/bootstrap-smoke.sh" \
  "${REPO_ROOT}/scripts/apply-stack-pack.sh" \
  "${REPO_ROOT}/scripts/last-gate-record.sh" 2>/dev/null || true
bash "${REPO_ROOT}/scripts/bootstrap-smoke.sh" || die "bootstrap-smoke.sh failed"
ok "bootstrap-smoke"

note "lifecycle script smokes"
if ! bash "${REPO_ROOT}/scripts/apply-stack-pack.sh" --list | grep -qx 'spring-boot'; then
  die "apply-stack-pack --list missing spring-boot"
else
  ok "apply-stack-pack --list"
fi
LG_TMP="$(mktemp -d "${TMPDIR:-/tmp}/aos-last-gate.XXXXXX")"
git -C "${LG_TMP}" init -q
LAST_GATE_ROOT="${LG_TMP}" bash "${REPO_ROOT}/scripts/last-gate-record.sh" \
  --verifier framework-verify-smoke --verdict pass \
  --command "true" --exit 0 || die "last-gate-record.sh failed"
LAST_GATE_ROOT="${LG_TMP}" bash "${REPO_ROOT}/scripts/last-gate-record.sh" \
  --verifier framework-verify-smoke-empty --verdict pass || die "last-gate-record.sh empty-command failed"
if ! "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["verifier"]=="framework-verify-smoke-empty" and d["commands"]==[]' \
  "${LG_TMP}/.work/reports/last-gate.json"; then
  die "last-gate.json invalid"
fi
rm -rf "${LG_TMP}"
ok "last-gate-record.sh"

if [[ "${failures}" -gt 0 ]]; then
  echo ""
  echo "framework-verify: ${failures} check(s) failed" >&2
  exit 1
fi

echo ""
echo "framework-verify: all checks passed"
