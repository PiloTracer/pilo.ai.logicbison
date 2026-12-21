# Startup pointer review (MOD-06 and MOD-07)

**Status:** In review, 2026-12-18. Thin-client startup instructions and preservation checks.
**Needs:** Nothing for the deployment change. CLI startup adherence remains unmeasured.

## AI change risk summary

- AI-assisted: yes.
- Boundaries crossed: 1 — framework startup and deployment. Documentation and tests describe the same contract.
- New cross-boundary deps: `scripts/deploy-basic.sh` reads the source root `AGENTS.md` and creates a target copy exclusively when its path is absent. No runtime dependency on an additional rules file beyond that pointer.
- Test isolation: ok — `bash scripts/framework-verify.sh` exercises fresh deployment, update of a missing pointer, status, byte-for-byte preservation in all deploy modes, fat-client copy exclusion, and OpenCode configuration. Measured exit 0, `framework-verify: all checks passed`.
- Human architectural review: optional — the operator authorized thin-client pointer deployment with existing files preserved.
- Blast radius: if the copy is wrong, new thin clients may fail to discover rules at startup. Existing `AGENTS.md` files are preserved. `bash scripts/blast-radius-check.sh` reported high risk with warning exit 2 because the scoped change spans protected framework files.

## Recommendation

merge_ok — regression checks and scope verification passed. Actual startup behavior depends on harness discovery and model adherence to the pointer.

## Conditions if merge_with_conditions

None.

## Prompt architecture audit

- Prompt construction sites: `AGENTS.md`, `.cursorrules`, `templates/cursorrules.template`, and `opencode.json.template` / `scripts/install-opencode-config.sh` for OpenCode workflow guides.
- Structure score: structured — the startup pointer references one canonical rule file and that file resolves skills from the framework registry.
- Rule isolation: yes — the existing rules and axioms remain in `.cursorrules`; the pointer contains only startup and source-resolution guidance.
- Recency bias utilized: yes — the startup instruction explicitly addresses the next task and reuse of current context.
- Stage separation: multi — instruction discovery, rule loading and skill resolution are distinct operations.
- Post-generation validation: yes for deployment artifacts in `scripts/framework-verify.sh`; CLI adherence is unknown.

## Recommendations

- Preserve existing consumer startup instructions and manual configuration. Observed — deployment tests compare file bytes and prevent explicit duplicate startup entries in freshly generated OpenCode configuration.
- Potential risk — an unsupported harness or an agent that ignores the pointer may not load the rules. Installation does not establish universal model compliance.

## Priority

- Critical: none.
- High: none.
- Medium: CLI-specific discovery and adherence remain unmeasured.
- Low: none.
