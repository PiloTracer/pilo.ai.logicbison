# Agent OS integration with sibling frameworks

**Status:** In review · 2026-12-20
**Needs:** Owner direction before deploying to any other sibling.

## Result

Agent OS can provide live engineering context, planning, change safety, review and session tracking beside a domain framework. The actual Bidder OS checkout at `/mnt/data/pilo.ai.bidder.logicbison` was integrated and mechanically verified. The other six family framework checkouts were inspected read-only. They require rules-aware merges and project-specific verification before deployment can be certified.

Source snapshot: `6163db2 AIOS-1: Install startup pointer for thin clients`. Bidder snapshot: `3fd1a66 feat: profiles tree with personal/business core profiles and per-platform profiles (v0.3.0)`. Both were clean before the integration.

## Sibling readiness (measured)

Each row was inspected at `/mnt/work/Projects/pilo.ai.<slot>.logicbison` using `git status --short`, directory and rules checks, and this source's `bash scripts/deploy-basic.sh --status <sibling>`. All six have readable rules and local skill registries, no local Agent OS `.ai/skills/` copy, no root AGENTS.md and no OpenCode configuration. Each status currently fails on the missing or unfilled Agent OS pointer.

| Sibling | Existing local engineering memory | Source-marker conflict | Before future deployment |
|---------|-----------------------------------|------------------------|--------------------------|
| biz | No .work | No marker | Preserve .work.biz contract and existing dirty files; scope rules by framework |
| cto | No .work | Marker present | Merge .work.cto and engineering routing; confirm desired commit scope; preserve dirty files |
| flutter | No .work | Marker present | Merge Flutter-specific identity, workflow and source resolution; confirm commit scope |
| mlt | No .work | Marker present | Merge .work.mlt and engineering routing; confirm commit scope; preserve dirty files |
| soc | Existing populated .work with HANDOFF and NEXT | Marker present | Preserve and use existing engineering plans/standards; check local verifier commands and commit scope |
| ui | No .work | Marker present | Preserve UI-specific cohabitation rules; confirm commit scope |

The five marker files use the same filename `agent.os.framework.md` as Agent OS. The current `skills/session-control/skill.md` § Parse invocation treats any repo bearing that marker as the Agent OS source, so default commit mode stages all safe repo changes. Confirm intended commit scope and resolve this distinction before future deployments. A sibling may legitimately desire whole-repository framework maintenance, but the roles must be explicit.

## Bidder integration (measured)

- The existing foreign `.cursorrules` required a source-resolution and engineering routing merge. The live canonical Agent OS template is referenced from a scoped integration section, with local stack commands and project-memory bindings. The Bidder rules, source deployment templates, AGENTS pointer, examples and domain skills remain available. The source deployer refreshed the shared axioms and consolidated the duplicate attribution rule.
- `bash scripts/deploy-basic.sh /mnt/data/pilo.ai.bidder.logicbison --update` returned 0, created the thin-client memory and client configuration, and installed hooks. A repeat after customization returned 0 and preserved all 96 content files byte-for-byte.
- The new local gate wrappers resolve the current Agent OS source and allow its installed pre-commit hook to find the checks. No source framework scripts were changed.
- Agent OS is used for maintenance of Bidder OS itself. Bidder OS domain work in downstream consumers uses `.work.bidder/` and `profiles/`. Neither exists in the integrated Bidder source checkout. A scratch Bidder bootstrap and repeat preserved all 12 files including a synthetic handoff marker.
- Agent OS session-control baseline context, Git snapshot and open-session bookmark were exercised in the bidder checkout. No local registry existed for a new exploratory task, no task ref was invented, and no commit or push was executed. The project is brownfield and has no approved Agent OS master plan.

## Verification evidence (measured)

| Check | Actual result |
|-------|---------------|
| Source `bash scripts/framework-verify.sh` | `framework-verify: all checks passed` |
| Source `python3 scripts/skill-functional-verify.py` | `skill-functional-verify: PASS` |
| Bidder source deploy-basic update and status | `cursorrules-verify: PASS`, OpenCode source path ok |
| Bidder `bash scripts/framework-verify.sh` before and after | `RESULT: PASS` |
| Bidder `bash scripts/framework-verify.sh --self-test` | `RESULT: PASS`, seven planted defects caught |
| Bidder shell syntax for bootstrap and all scripts | Exit 0 |
| Bidder `bash scripts/touch-scope-verify.sh --strict-fail` | `touch-scope: pass (all changed files in declared scope)` |
| Bidder `bash scripts/blast-radius-check.sh` | Exit 2, `risk: high`, `verdict: warn — high blast radius but all files in declared scope (touch-scope pass)` |
| Bidder installed pre-commit hook | Exit 0, emitted high-risk warning |
| Bidder source skill and OpenCode paths | Reachability assertions passed; both registries available |
| Bidder MOD-06 output | `mod06-output: pass (all required sections present)` |

## Remaining limits

- The source deploy-basic script preserves existing foreign rules and reports them as merge candidates. Each sister needs a merge, with its own actual test commands, scoped memory bindings and protected surfaces. A generic deployment alone cannot certify coexistence.
- The runtime routing behavior of different coding-agent clients and the optional tools-project MCP connection have not been exercised. The absolute source path must remain reachable in the intended environment.
- Bidder is integrated for engineering maintenance; the Agent OS master-plan gate remains uncertified until its roadmap is assessed. No real bids, profiles or external actions were executed.

## Next action

In the Bidder OS checkout, run `@plan-verify brownfield` to assess the existing framework roadmap before broad implementation. Other sibling deployments await owner direction.
