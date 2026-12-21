# Sourced by every *deploy-basic.sh.
# Refreshes the global Axioms block in a target .cursorrules.
# The text lives in templates/cursorrules.axioms.snippet (this framework).
# Only the marked region is replaced. A second copy is never appended.
apply_agent_os_axioms() {
  local target="$1"
  local dry="${2:-0}"
  local sh
  sh="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)/cursorrules-axioms.sh"
  [[ -f "$sh" ]] || { echo "  axioms: FAIL — missing $sh" >&2; return 1; }
  if [[ "$dry" == "1" ]]; then
    bash "$sh" "$target" --dry-run
  else
    bash "$sh" "$target" --refresh --dedupe
  fi
}
