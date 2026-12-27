---
name: multi-provider-overnight
description: >-
  Orchestrate unattended, multi-hour or overnight software engineering runs across
  multiple external AI CLI providers (Claude Code, OpenAI Codex CLI, Grok CLI,
  DeepSeek/OpenCode, or similar) plus capped native Neon subagents, with automatic
  5-hour rate-limit cooldown wakeups, isolated git worktrees, zero-LLM-token local
  supervision, budget guardrails, and adversarial cross-provider code review. Use
  whenever the user wants to coordinate multiple AI subscriptions/providers on one
  repository, run an overnight or long-running agent swarm, handle 5-hour usage
  limits automatically, keep the coordinator from running out of tokens, or route
  tasks across models by strength.
---

# Multi-Provider Overnight Orchestration

Coordinate multiple external CLI coding agents (`claude`, `codex`, `grok`, `deepseek` via `opencode`, etc.) on a single repository for hours without exhausting coordinator tokens, causing merge conflicts, or stalling on 5-hour subscription limits.

This workflow is distilled from a verified 11-hour unattended run (50 tickets, 253 worker invocations, 0 git merge conflicts, 1,169 passing tests, 5 automatic rate-limit recoveries, and $14.68 spent on a $20 pay-as-you-go cap).

---

## 1. Core Architecture: Thin Coordinator + Zero-Token Supervisor

Never poll workers from the coordinator LLM in a loop — polling re-sends the full conversation every few minutes and burns through coordinator tokens long before morning.

Split the system into two strict layers:

1. **Deterministic local Python supervisor** (`.orchestrator/supervisor.py` or `.pulse/supervisor.py`, stdlib-only, gitignored):
   - Owns persistent JSON state (`state.json`), append-only event log (`events.jsonl`), provider configs (`config.json`), per-run logs (`logs/`), and isolated git worktrees (`worktrees/`).
   - Dispatches ready tickets to ready providers up to each provider's `max_concurrency`, enforces `reviewer != implementer`, runs each ticket's deterministic `acceptance_cmd`, parses review verdicts and rate-limit reset timestamps, and exits **only** on a real checkpoint:
     - `ready_to_merge:<TID>` (independently approved)
     - `needs_coordinator:<TID>` (exhausted attempts or escalated review)
     - `all_providers_cooling_down` (returns `next_wakeup_seconds`)
     - `queue_empty` / `max_seconds`
2. **Sole Coordinator (you) + Capped Native Specialist Lane (Neon subagents):**
   - Launches the supervisor in the background (`run-until-checkpoint --max-seconds 2400`) and ends its turn immediately (0 coordinator tokens spent while workers run).
   - Wakes only on checkpoints to: inspect diffs, `git merge --no-ff`, run combined-`main` verification, update project inventory/issue tracker, push `main`, resolve escalations, scaffold the next wave's shared manifests, and relaunch the supervisor.
   - Uses **fresh isolated subagents (`invoke_subagent`)** — never the main coordinator thread — for a strictly capped **1–2 high-leverage Neon tasks per wave** (wave-ahead spec/contract tightening, fallback adversarial review on complex tickets when Claude + Codex are cooling down, surgical escalation rescues, or 1 flagship architectural ticket), preserving coordinator quota headroom at all times.
   - If `all_providers_cooling_down`, sets a single one-shot timer (`schedule(DurationSeconds=next_wakeup_seconds, ...)`) and ends its turn until a provider wakes up.

On macOS laptops, start a background daemon `caffeinate -ims` (`IsDaemon: true`) before Wave 1 and cancel it cleanly when the run finishes so the machine does not sleep mid-run.

---

## 2. Pre-Flight Checklist & Provider CLI Self-Test

Before dispatching Wave 1, confirm three things with the user:
1. Unattended auto-approval flags are authorized inside isolated git worktrees.
2. Issue tracker choice (e.g., GitHub Issues via `gh`) and whether `main` should be pushed after each verified merge.
3. Any hard dollar budget on pay-as-you-go APIs (e.g., DeepSeek).

### Known CLI Flags & Traps (Verify Before Wave 1)

Every provider CLI has non-interactive edge cases that waste early attempts if unchecked:

| Provider | Recommended Invocation Pattern | Known Traps to Avoid |
|---|---|---|
| **Claude Code** | `claude -p --model opus --output-format stream-json --verbose --permission-mode bypassPermissions` | User's `~/.claude/settings.json` may default to a paid-credit model (e.g., `fable`) that returns `credits_required` (429) on a subscription — always pin `--model` explicitly. Use `bypassPermissions` for reviews too so reviewers can run test suites. |
| **OpenAI Codex** | `codex exec --json --approve-for-me --add-dir <repo>/.git` | `--approve-for-me` implies `workspace-write` and **conflicts** with `--sandbox` (exit 2). Do **not** use `--sandbox read-only` for reviews if the compiler/test runner writes to `/tmp` caches — use `--approve-for-me` and verify `git status` is clean after review. |
| **Grok CLI** | `grok --prompt-file <path> --model grok-4.7 --max-turns 100 --output-format json --permission-mode bypassPermissions --always-approve` | Do **not** combine `-p`/`--single` with `--prompt-file` (exit 2). Do **not** use `--permission-mode plan` for reviews if reviewers must run shell tests. Without `--max-turns`, large packages hit `Error: max turns reached` (exit 1) mid-task — raise `--max-turns` and/or auto-resume via `--resume <session_id>` when that message appears. Output may be pretty-printed multi-line JSON — parse full JSON, not line-by-line JSONL. Poll `grok usage` to track weekly quota percentage and avoid burning through a weekly cap unexpectedly. |
| **DeepSeek (`opencode`)** | `opencode run --model deepseek/deepseek-v4-pro --format json` | Only resume sessions whose ID starts with `ses`; clear `provider_session_id` whenever switching providers or retrying after `REQUEST_CHANGES`. |

### Mandatory 10-Second Pre-Flight Self-Test

Before launching Wave 1, run a trivial 1-turn probe against every enabled provider (both implement and review flag combinations) confirming exit code `0`, valid JSON parsing, and ability to run a shell command in a scratch worktree. Fixing CLI flags up front eliminates nearly all Wave 1 failures.

---

## 3. Zero-Conflict Git & Shared-Manifest Protocol

Parallel branches stay conflict-free when ownership boundaries are strict:

1. **Coordinator exclusively owns shared manifests & cross-module contracts.** Before dispatching a wave, scaffold new packages and update root workspace files, dependency manifests, and shared registries directly on `main` and commit. Workers must never edit shared manifests unless explicitly delegated.
2. **Non-overlapping `allowed_paths` per ticket.** Every ticket in a parallel wave declares explicit `allowed_paths` (e.g., `packages/foo/`, `docs/evidence/T-012.md`). The supervisor checks `git diff --name-only` against `allowed_paths` before accepting a run.
3. **Isolated worktree per ticket:** Create `.orchestrator/worktrees/<task-id>` on branch `<prefix>/<task-id>-<session>`. Never switch the main checkout.
4. **Fresh base for dependent tickets:** When a ticket has non-empty `depends_on`, create its worktree from current `main` `HEAD` (not the earlier `base_commit` recorded when the ticket was queued) so it immediately sees its merged dependencies.
5. **Preserve worktrees across retries:** If a worker exits non-zero mid-task leaving uncommitted files or gets `REQUEST_CHANGES`, keep the branch/worktree so the next provider builds on the existing work instead of starting from scratch.
6. **Shared language/toolchain cheat sheet:** If working in an unfamiliar or evolving language/toolchain, commit a verified reference doc on `main` (syntax gotchas, build/lint quirks, forbidden filenames) and inject its path into every worker prompt.

---

## 4. Empirical Role-Based Routing & Budget Guardrails

Different models have sharply different speed, cost, rate-limit, and review profiles. Route work by role rather than round-robin:

| Role | Recommended Provider Priority | Why |
|---|---|---|
| **Bulk first-pass implementation** | Fast high-quota (`grok`) → low-cost API (`deepseek`) → `claude` → `codex` | Maximizes throughput and uses cheap/unlimited capacity for big initial drafts while preserving tighter 5-hour subscription quotas (`claude`, `codex`) and native `neon` quota. |
| **Wave-ahead spec & flagship architecture** | Fresh `neon` subagent *(capped 1–2/wave)* → `claude` | Reading upstream references and tightening Wave *N+1* contracts while external CLIs run Wave *N* dramatically raises first-pass approval rates and avoids 2–3 external retry cycles per ticket. |
| **Post-review surgical fixes & escalations** | `codex` → `claude` → fresh `neon` subagent *(for tiny 5-line escalations)* → `grok` | High-precision models close concrete reviewer findings in 2–4 minutes with the highest review-survival rate (Codex 66.7%, Claude 56.5%). Fresh Neon subagents can resolve clean `needs_coordinator` escalations or cross-branch integration fixes directly before external re-review. |
| **Independent adversarial review** | `claude` → `grok` → `codex` *(round 1 only)* → fresh `neon` subagent *(fallback when Claude + Codex cool down on complex code)* | Claude (63% catch rate) and Grok (44% catch rate) write strong adversarial reproducers and converge cleanly. Codex is ultra-fast (~60s) and ruthlessly strict (~100% defect-finding rate), ideal for Round 1 catches — rotate to Claude/Grok on Round 2. Use a fresh Neon subagent on high-risk engine/GPU/FFI reviews rather than falling back to `deepseek`. |
| **Avoid as sole reviewer on complex code** | `deepseek` | Tends to verify acceptance commands without writing novel adversarial tests (~11% catch rate). Reserve for implementation or lightweight docs/formatting reviews. |

### Pay-as-You-Go & Native Quota Protection

- **Weekly-quota subscriptions (e.g., Grok Premium):**
  - Keep `max_concurrency: 1` for long overnight runs unless `grok usage` confirms plenty of weekly headroom.
  - Poll `grok usage` in the supervisor and pause or throttle dispatches once weekly usage crosses a configured ceiling (e.g., `85%`).
  - Pass `--max-turns 100` (and auto-resume via `--resume <session_id>` on `Error: max turns reached`) so large tasks don't waste weekly quota restarting from scratch.
- **Metered APIs (e.g., DeepSeek with a $20 balance):** enforce hard supervisor caps in `config.json`:
  - `max_concurrency: 1`
  - `max_runs_per_session: 20` (reset only on deliberate coordinator resume)
  - `timeout_seconds: 1200` (20 min; prevents runaway reasoning loops)
  - Track cumulative cost from provider step/result JSON events and halt dispatch before the cap.
- **Native Neon subagents (protecting coordinator headroom):**
  - **Never** assign Neon to bulk first-pass generation (let Grok/DeepSeek absorb raw line volume).
  - **Always** dispatch via a fresh `invoke_subagent` (small clean context) rather than doing deep file reading or fixes in the main coordinator conversation.
  - **Hard-cap to 1–2 subagent dispatches per wave** and immediately pause Neon worker/reviewer dispatches if any quota/capacity warning appears, keeping the thin coordinator + local supervisor safely operational.

---

## 5. Cross-Provider Adversarial Review Protocol

Unit tests written by the implementer often share the implementer's blind spots. Enforce independent review on every ticket:

1. **Strict separation:** `reviewer != last_implementer`.
2. **Adversarial testing requirement:** Instruct the reviewer to:
   - Verify scope (`git diff` strictly inside `allowed_paths`), toolchain versions, and upstream/spec fidelity.
   - Re-run the exact `acceptance_cmd` cleanly.
   - Write at least one temporary adversarial test targeting edge cases the author did not test, run it, report exact repro steps if it fails, and **delete temporary test files** so `git status` stays clean.
   - End with a machine-parseable final line: `VERDICT: APPROVE` or `VERDICT: REQUEST_CHANGES`.
3. **Preserve full review feedback:** Store at least **4,000 characters** ending at `VERDICT:` when routing `REQUEST_CHANGES` back to the next implementer. Truncating feedback to 15 lines strips line numbers and repro steps and causes multi-round thrashing.
4. **Reset session state on retry:** Always clear `provider_session_id` and `reviewer_provider` on requeue so the fixer starts with clean context plus the full review findings, and never passes another provider's session ID across CLIs.

---

## 6. Rate-Limit Detection & Automatic Cooldown Wakeups

To survive 5-hour subscription limits unattended:

1. **Detect all rate-limit signatures** across stdout/stderr/JSON: `rate_limit_error`, `credits_required`, `usage limit`, `429`, `try again at`, `resets at`.
2. **Parse explicit reset timestamps** with local-timezone awareness:
   - Time-only hints (e.g., `try again at 11:27 AM` or `resets 4:20 AM`) → next occurrence of that wall-clock time.
   - Date + optional year + time hints (e.g., `Dec 27th, 2026 1:18 AM` or `Dec 27 1:18 AM`) → parse with optional year regex `(?:\s+20\d{2})?`.
   - Always add a **+90 second safety buffer** after the stated reset time.
   - Fall back to exponential backoff (15m → 30m → 60m) only if no timestamp is present.
3. **Unit-test the timestamp parser** before launching the run.
4. **Never stall while any provider is ready:** Mark only the rate-limited provider `cooldown`, requeue its interrupted ticket without burning an attempt (or bump `max_attempts`), and keep dispatching on the remaining ready providers. Only call `schedule(DurationSeconds=next_wakeup_seconds)` when **all** eligible providers are cooling down.

---

## 7. Coordinator Checkpoint Loop

Repeat until all waves are complete:

1. **On `ready_to_merge`:**
   - Inspect `git diff --stat main...<branch>` (three dots — merge-base to branch) to verify scope.
   - Merge with `git merge --no-ff <branch>`.
   - Run the full repository verification script on combined `main` (catches cross-branch semantic issues such as exhaustive enum matches added in parallel).
   - Update coverage/inventory docs, commit, push `main`, and run `supervisor.py mark-merged <TID>` (closes tracker issue + removes worktree).
2. **On `needs_coordinator`:**
   - Read the reviewer's findings and `last_acceptance_output`.
   - If the findings are valid and actionable, bump `max_attempts` (e.g., `3 → 5`), clear stale session IDs, and requeue cleanly with feedback preserved.
   - If a ticket spec is ambiguous or blocked on a shared manifest, fix the manifest on `main` first, then requeue.
3. **When a wave nears completion:**
   - Scaffold the next wave's shared manifests on `main` and register the new tickets **before** the current wave hits zero queued work so fast providers never sit idle.
4. **End-of-run handoff & telemetry report:**
   - Cancel `caffeinate` daemon, verify `git status` is clean and all tracker issues are closed, run the full verification matrix, and optionally summarize `events.jsonl` + `logs/` (runs, authored lines per commit, review catch matrix, rate-limit recoveries, and API spend).
