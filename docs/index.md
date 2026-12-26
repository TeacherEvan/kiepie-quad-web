# Kiepie Quad — Documentation Index

Navigation hub for every doc in this repository. Start here.

## Core docs

| Doc | What it covers |
| --- | --- |
| [README.md](../README.md) | Player-facing overview: modes, controls, combat, mobile, rebuild commands, QA verdict, trademarks |
| [AGENTS.md](../AGENTS.md) | Agent/engineer invariants: pipeline boundaries, gate suite, deploy gotchas, model rules, Godot conventions |
| [SOURCE.md](../SOURCE.md) | Original Blender source/QA documentation for the Kiepie Bike model |
| [plans/lea-unicorn-plan.md](plans/lea-unicorn-plan.md) | Lea Unicorn build plan — references, rig, weapons, trust boundary, verification |
| [project-plan.md](project-plan.md) | **Canonical project plan** — current state, architecture pointers, canonical constants table, roadmap |
| [task-status.md](task-status.md) | **Done-vs-pending ledger** — audit remediation per finding (with commit evidence), blocked items, deferred work |

## Audits & plans

| Doc | What it covers |
| --- | --- |
| [audits/kiepie-quad-surgical-audit-2026-12-26.md](audits/kiepie-quad-surgical-audit-2026-12-26.md) | Dashboard plastic surgery 2026-12-26: slim card (20 → 10 children) + `WindowLayer` parent windows (`PlayWindow`/`MenuWindow`), back/Esc closing, 600 px window cap — gates 36/36, bundle redeployed |
| [audits/kiepie-quad-surgical-audit-2026-12-25.md](audits/kiepie-quad-surgical-audit-2026-12-25.md) | Surgical audit 2026-12-25 (89 → 91/100, LOW): red payment gate, stale web bundle (EvanSkeleton gate), paywall handshake budget — all fixed and redeployed |
| [audits/kiepie-quad-surgical-audit-2026-12-24.md](audits/kiepie-quad-surgical-audit-2026-12-24.md) | Payment-surface audit 2026-12-24: dead PayPal rail dropped, EvanSkeleton $10/R200 unlock added (export follow-up closed 2026-12-25) |
| [audits/kiepie-quad-surgical-audit-2026-12-07.md](audits/kiepie-quad-surgical-audit-2026-12-07.md) | 10-lens audit & remediation 2026-12-07 (67 → 84/100): paywall FSM, purchase retention, HUD/track/offline-PWA fixes |
| [audits/10 Principal Engineer.txt](audits/10%20Principal%20Engineer.txt) | External 10-principal-engineer audit, 2026-11-18 (81 files, score 78/100). Remediation status: [task-status.md](task-status.md) |
| [audits/kiepie-quad-surgical-audit-2026-11-25-swarm.md](audits/kiepie-quad-surgical-audit-2026-11-25-swarm.md) | Full-codebase swarm surgical audit 2026-11-25 (89/100, LOW; 0 P0 / 0 P1 / 7 P2 / 22 P3); SARIF companion: [kiepie-quad-surgical-audit-2026-11-25-swarm.sarif](audits/kiepie-quad-surgical-audit-2026-11-25-swarm.sarif) |
| [audits/kiepie-quad-surgical-audit-2026-11-25.md](audits/kiepie-quad-surgical-audit-2026-11-25.md) | Full-codebase surgical audit 2026-11-25 (88/100, LOW; 0 P0 / 1 P1 / 8 P2 / 13 P3); SARIF companion: [kiepie-quad-surgical-audit-2026-11-25.sarif](audits/kiepie-quad-surgical-audit-2026-11-25.sarif) |
| [audits/kiepie-quad-surgical-audit-evan-2026-11-25.md](audits/kiepie-quad-surgical-audit-evan-2026-11-25.md) | Evan the Skeleton vehicle + integration audit (62/100, HIGH; 0 P0 / 3 P1 / 10 P2 / 9 P3); remediation in [task-status.md](task-status.md#2026-11-25--evan-audit-remediation) |
| [audits/kiepie-quad-surgical-audit-2026-11-24-rev2.md](audits/kiepie-quad-surgical-audit-2026-11-24-rev2.md) | Surgical audit 2026-11-24 Rev 2; SARIF companion: [kiepie-quad-surgical-audit-2026-11-24-rev2.sarif](audits/kiepie-quad-surgical-audit-2026-11-24-rev2.sarif) |
| [audits/kiepie-quad-surgical-audit-2026-11-23-rev2.md](audits/kiepie-quad-surgical-audit-2026-11-23-rev2.md) | Surgical audit 2026-11-23 Rev 2 (post-Track A/B + remediation); SARIF companion: [kiepie-quad-surgical-audit-2026-11-23-rev2.sarif](audits/kiepie-quad-surgical-audit-2026-11-23-rev2.sarif) |
| [audits/kiepie-quad-surgical-audit-2026-11-22.md](audits/kiepie-quad-surgical-audit-2026-11-22.md) | Surgical audit 2026-11-22 (Rev 2: static + live Chrome/29-gate probe); SARIF companion: [kiepie-quad-surgical-audit-2026-11-22.sarif](audits/kiepie-quad-surgical-audit-2026-11-22.sarif) |
| [plans/audit/opencode/inkling 2 small/kiepie-quad-surgical-audit-2026-11-17.md](plans/audit/opencode/inkling%202%20small/kiepie-quad-surgical-audit-2026-11-17.md) | Earlier surgical audit pass (2026-11-17, historical) |

Scratch remediation notes (`docs/.scratch-audit/`) are git-ignored run artifacts;
their durable content is distilled into [task-status.md](task-status.md).

## Cross-reference map

- Plan ↔ ledger: [project-plan.md](project-plan.md) roadmap items carry the same
  TS-xxx IDs as [task-status.md](task-status.md#pending-and-blocked).
- Ledger ↔ evidence: every fixed finding cites its commit (`1494b0d`, `60a8b82`,
  the INP-3 arbitration fix `b35bae7`, and web deploys `f09c80e` / `a3ec39c`) and file;
  every gate claim names the gate script in `godot/tools/`.
- Constants: the single canonical table lives in
  [project-plan.md](project-plan.md#canonical-constants-table); README/AGENTS
  mention values by reference and must be swept together when a value changes.
- Requirements ↔ gates: gameplay contracts are locked by the 33-gate suite
  (`godot/tools/run_gates.sh`); AGENTS.md "Verification quirks" lists what each gate locks.

## Maintenance checklist

Every change that affects behavior, dependencies, or plans (per the
documentation-maintenance discipline):

1. **Plan sync** — update [project-plan.md](project-plan.md).
2. **Content docs** — update affected README/AGENTS/SOURCE sections and source comments.
3. **Legal check** — LICENSE/NOTICE/dependency notes (this repo has no LICENSE/NOTICE
   file; the trademark constraint lives in README "Trademarks / licence" and AGENTS.md).
4. **Scaffolding** — this index, README links, TOC intact.
5. **Cross-ref** — docs ↔ plan ↔ ledger ↔ gates connected, nothing orphaned.
6. **Verify** — links resolve, constants consistent, gates green where code changed.