# Pulse Overnight Multi-Provider Orchestration Report

**Date:** December 26–27, 2026 (`23:22:53Z` – `10:24:14Z`, **11 hours 1 minute** wall-clock)  
**Repository:** `amadesclaire/pulse` (`main` @ `e48e452292b21bd581f7dbea5f87763be1a34d9a`)  
**Coordinator:** Antigravity (`lead-01`) + zero-LLM-token Python supervisor (`.pulse/supervisor.py`)  
**Worker Providers:** Claude (`opus`), OpenAI Codex CLI, Grok (`grok-4.7`), DeepSeek (`deepseek/deepseek-v4-pro` via `opencode`)

---

## 1. Executive Summary

Over an 11-hour unattended overnight session, four independent CLI agent providers collaborated under a single coordinator and a deterministic local supervisor to build **Pulse** (a Flutter port in Blood `0.0.24`, pinned against read-only `flutter/flutter` `6655482ec06e547f90abf8ae7590466f4415978d`).

| Outcome Metric | Observed Result |
|---|---|
| Wall-clock elapsed time | **11h 01m** (`23:22:53Z` → `10:24:14Z`) |
| Total worker compute time (across 4 providers) | **19.40 hours** (1.76× effective concurrency despite rate-limit cooldowns) |
| Total worker invocations | **253 runs** (`144` implement, `109` independent review) |
| Tickets merged & closed on GitHub Issues | **50 / 50** (`T-001`–`T-050`, plus `T-000` baseline) |
| Packages & codebase delivered | **42 Blood packages**, **466 tracked files**, **63,996 lines of Blood** (+ 2,465 lines Obj-C, 1,448 lines C, 645 lines JS, 327 lines Kotlin, 2,282 lines Dart reference harnesses, 8,303 lines Markdown) |
| Total commits landed | **208 commits** (`113` worker feature/fix commits + merge/coordinator commits) |
| Final verification (`scripts/verify_full.sh`) | **1,169 / 1,169 Blood tests passing**, `0` failed, `0` lint warnings, **9/9** pinned Flutter trace fixtures byte-identical, **61/61** Gallery steps, **10/10** Apple M5 Metal GPU checks, **37/37** Node web host checks, C ABI + Linux host + CLI live hot-reload all passing |
| DeepSeek cash API spend (budget: `$20.00`) | **$14.68** (`73.4%` of budget; **$5.32 remaining**) |
| Claude equivalent API value (on subscription) | **$91.51** across 66 runs |

The single most important takeaway: **multi-provider diversity was not just a throughput multiplier — it was a dramatic quality multiplier.** Across the 50 tickets, **56% (28/50)** benefited from a multi-provider relay on the same branch (one model drafting, a second model writing adversarial tests to find real bugs, and often a third model landing the surgical fix). Each provider exhibited a genuinely distinct engineering personality.

---

## 2. Provider-by-Provider Breakdown

### 2.1 Overall Workload & Output

> **Note on attribution:** *"Final Tickets Owned"* counts who made the last commit before merge. *"Per-Commit Authored"* matches every individual feature/fix commit timestamp against `.pulse/logs/` so first-pass authors keep full credit even when another provider landed a 20-line review fixup afterward.

| Provider (Model) | Total Runs (Impl / Rev) | Active Compute | Feature Commits Authored | Lines Authored (`+` / `-`) | Final Tickets Owned | Final Approvals Given | Rate Limits Hit | Impl Timeouts |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Grok** (`grok-4.7`) | **87** (`50` / `37`) | 5.04h | **39** (`34.5%`) | **+34,821** (`38.0%`) / -1,409 | **19** (`38%`) | **20** (`40%`) | 0 | 0 |
| **Claude** (`opus`) | **66** (`27` / `39`) | 3.93h | **25** (`22.1%`) | **+23,755** (`25.9%`) / -2,128 | **13** (`26%`) | **14** (`28%`) | 2 | 0 |
| **DeepSeek** (`v4-pro`) | **58** (`40` / `18`) | 8.60h | **28** (`24.8%`) | **+22,715** (`24.8%`) / -976 | **4** (`8%`) | **16** (`32%`) | 0 | 4 |
| **Codex** (GPT) | **42** (`27` / `15`) | 1.83h | **21** (`18.6%`) | **+10,353** (`11.3%`) / -451 | **14** (`28%`) | **0** (`0%`) | 3 | 0 |
| **Total** | **253** (`144` / `109`) | **19.40h** | **113** (`100%`) | **+91,644** / -4,964 | **50** (`100%`) | **50** (`100%`) | **5** | **4** |

### 2.2 Speed, Efficiency & Token / Cost Telemetry

| Provider | Impl Median / Mean / Max | Review Median / Mean / Max | Impl Acceptance Pass Rate (`impl_passed / impl_runs`) | Logged Tokens / Cost |
|---|---:|---:|---:|---|
| **Codex** | **203s** / 210s / 488s | **63s** / 62s / 74s | **77.8%** (`21 / 27`) | 26.9M input (25.7M cached), 192K output *(subscription)* |
| **Grok** | **241s** / 227s / 428s | **171s** / 184s / 304s | **72.0%** (`36 / 50`) | 266.7M total (11.8M in, 2.65M out, 1.18M reasoning) *(subscription)* |
| **Claude** | **321s** / 364s / 927s | **100s** / 111s / 428s | **85.2%** (`23 / 27`) | 113.2M cache-read, 5.27M cache-create, 1.33M out — **$91.51 API equiv.** *(subscription)* |
| **DeepSeek** | **542s** / 635s / 1,204s | **271s** / 308s / 525s | **65.0%** (`26 / 40`) | 306.1M cache-read, 4.03M in, 836K out, 1.83M reasoning — **$14.68 actual cash** |

> Note: `impl_runs` includes 11 early bootstrap CLI-flag/setup errors (<15s) across all four providers during Wave 1 startup and 5 rate-limit interruptions. Excluding those, Claude and Codex cleared local acceptance checks on ~90%+ of real implementation runs.

---

## 3. Quality & Adversarial Review Dynamics

Every ticket required an **independent cross-provider review** (`reviewer != implementer`) with explicit adversarial testing against the pinned Flutter source tree before the coordinator would merge.

### 3.1 Review Strictness by Reviewer

| Reviewer | Total Reviews | `APPROVE` | `REQUEST_CHANGES` | Other (RL/Err) | Rejection Rate | Empirical Persona |
|---|---:|---:|---:|---:|---:|---|
| **Codex** | 15 | **0** | **15** | 0 | **100.0%** | **The Ruthless Auditor.** Only 1 of 15 was the early `--sandbox read-only` block (`T-009` r2); the other 14/14 ran real adversarial tests in ~63s and found genuine defects every single time. |
| **Claude** | 39 | **14** | **24** | 1 | **63.2%** | **The Principal Architect.** Consistently wrote scratch Blood tests to reproduce subtle layout, GPU, and upstream Flutter parity bugs. High signal-to-noise ratio. |
| **Grok** | 37 | **20** | **16** | 1 | **44.4%** | **The Balanced Senior Reviewer.** Caught real cross-platform/C-host/metrics defects (e.g., 5 real bugs on `T-029` Linux embedder) while approving clean work reliably. |
| **DeepSeek** | 18 | **16** | **2** | 0 | **11.1%** | **The Lenient Rubber-Stamp Risk.** Verified acceptance commands faithfully, but rarely wrote novel adversarial reproducers to break edge cases. |

### 3.2 Implementer Review Pass Rate (How Often Their Code Survived Independent Review)

| Author of Reviewed Commit | Reviews Received | `APPROVE` | `REQUEST_CHANGES` | Review Approval Rate |
|---|---:|---:|---:|---:|
| **Codex** | 21 | **14** | 7 | **66.7%** |
| **Claude** | 23 | **13** | 10 | **56.5%** |
| **Grok** | 36 | **19** | 17 | **52.8%** |
| **DeepSeek** | 27 | **4** | 23 | **14.8%** |

### 3.3 Cross-Provider "Who Caught Whom" (`REQUEST_CHANGES` Matrix)

| Reviewer \ Author | Caught Claude | Caught Codex | Caught DeepSeek | Caught Grok | Total Catches |
|---|---:|---:|---:|---:|---:|
| **Claude** | — | 3 | **12** | **9** | **24** |
| **Grok** | 6 | 4 | **6** | — | **16** |
| **Codex** | 4 | — | **5** | **6** | **15** |
| **DeepSeek** | 0 | 0 | — | 2 | **2** |

### 3.4 Representative Real Bugs Caught by Cross-Provider Review

These were not style nits — reviewers wrote temporary adversarial tests, proved failures, and forced genuine fixes before merge:

1. **Claude reviewing Grok (`T-046` `FittedBox`):** Wrote a scratch test with `Center > SizedBox(200, 200) > FittedBox(contain) > Image(100, 50)` and proved that both `paint.blood` and `semantics.blood` double-scaled `parent_data.offset`, rendering the child at `y=300` instead of `y=250` while `local_to_global` reported `250`.
2. **Claude reviewing DeepSeek/Grok (`T-043` Apple Metal GPU):** Nested 9 `save + clip_rrect` calls and proved `metal_backend.m` silently truncated clips past `PULSE_METAL_MAX_CLIP_RRECTS = 8` (`max_delta == 255` vs software); also caught an overclaimed "bit-identical" diagonal gradient with `max_delta == 1`.
3. **Codex reviewing Claude (`T-031` Android embedder):** Caught 4 P1/P2 defects in 63 seconds, including `PulseActivity.kt` leaving a blank display on surface recreation when idle `nativePumpFrame()` returned `0`, unscaled touch coordinates relative to SurfaceView, and an orphan Back key-up popping a route (reproduced with a temporary Blood test).
4. **Codex reviewing Claude (`T-037` `InheritedBuilder` & parent data):** Caught `binding.blood` caching a new configuration before a failing builder call (causing retry after registration to skip rebuild via equality check) and `layers.blood` failing to distinguish absent parent data from `expanded(0, child)`.
5. **Grok reviewing DeepSeek (`T-029` Linux GTK3/ATK embedder):** Caught 5 real bugs: `LinuxEmbedderHost.new` accepting `20000×600` metrics that `PulseEngine` clamped to `0×0`, `GDK_DOUBLE_BUTTON_PRESS`/`TRIPLE` injected as `PHASE_UP`, missing `gtk_widget_get_scale_factor` / `cairo_surface_set_device_scale`, and evidence overstating stub checks.
6. **Claude reviewing Codex (`T-034` `pulse_painting`):** Caught `paint_non_uniform_border` failing to zero out width for `BorderStyle.None` sides before computing rounded-border insets, matching `box_border.dart:695–698`.

### 3.5 Multi-Provider Relay / Rescue Pattern

On **28 of 50 tickets (56%)**, a different provider finished the ticket than started it. The most common handoff paths were:
- `grok → claude` (6 tickets) — Grok scaffolded large subsystems fast; Claude hardened edge cases after review.
- `deepseek → codex` (5 tickets) & `deepseek → grok` (4 tickets) & `deepseek → claude` (2 tickets) — DeepSeek wrote large, comprehensive first implementations (24.8% of total authored lines at pennies on the dollar), and when strict reviewers surfaced 2–4 surgical bugs, Codex/Grok/Claude patched them in 2–4 minutes.
- `codex → grok` (3 tickets) — When Codex hit its 5-hour rate limit mid-ticket, Grok seamlessly picked up the worktree and finished.

**Ticket attempt distribution across all 50 tickets:**
- **1 attempt:** 18 tickets (`36%`) — passed acceptance + independent review on the very first shot
- **2 attempts:** 10 tickets (`20%`)
- **3 attempts:** 8 tickets (`16%`)
- **4 attempts:** 9 tickets (`18%`)
- **5–8 attempts:** 5 tickets (`10%`) — mostly early Wave 1–3 tickets (`T-009` hit 8 attempts during the early Codex sandbox & review-feedback-truncation bugs, before the supervisor fixes landed)

---

## 4. Provider Profiles: Strengths & Weaknesses

### Grok (`grok-4.7`) — *The Unstoppable Workhorse*
- **Strengths:** Highest total output (**38.0% of all lines**, **34.5% of commits**, **19 owned tickets**, **87 runs**), zero rate limits, zero timeouts, fast (~4 min impl), strong at huge multi-file packages (`pulse_ui` 3,522 lines with PNG decoder + zero lint advices; `pulse_services` 3,218 lines; `pulse_material`/`pulse_cupertino` expansions; `pulse_parity_tests` + 6 new Flutter trace fixtures; `apps/gallery` + Metal wiring). Balanced, high-value reviewer (16 real catches). Post-run `grok usage` showed **88% of the weekly Premium limit used** (resetting `21:48` same day) — meaning `max_concurrency: 1` paced Grok into a near-exact sweet spot without hitting lockout.
- **Weaknesses:** All 10 `exit_code=1` runs (`T-024` ×3, `T-025`, `T-033`, `T-039`, `T-041`, `T-043`, `T-046`, `T-004` review) were caused by Grok CLI's default `--max-turns` cutoff (`Error: max turns reached`), leaving uncommitted edits in the worktree and costing ~10–15% extra weekly quota in retries. Passing `--max-turns 100` (or auto-resuming via `--resume <session_id>`) and polling `grok usage` eliminates this leak. Slightly lower first-pass review survival (`52.8%`) than Codex/Claude because it moved fast on big scopes.

### Claude (`opus`) — *The Architectural Backbone & Top Reviewer*
- **Strengths:** Highest local acceptance pass rate (**85.2%**), second-highest code volume (**25.9% of all lines**, **$91.51** equivalent API value), and the **best overall reviewer** (**24 genuine bug catches**, median 100s, consistently writing adversarial Blood reproducers). Excelled at subtle low-level/FFI/GPU/C-ABI work (`pulse_macos_probe`, `pulse_embedder_abi`, `pulse_windows`, `pulse_engine`, `pulse_metal` GPU fixes, `docs` + `verify_full.sh`).
- **Weaknesses:** Hit 5-hour usage cap twice (`02:15Z → 04:21Z`, `08:35Z → 09:21Z`), and initial CLI default pointed to `fable` (requiring extra credits) until pinned to `"model": "opus"` in `.pulse/config.json`.

### Codex (OpenAI GPT) — *The Precision Sniper & Strictest Reviewer*
- **Strengths:** Fastest implementer (median **3.4 min**) and fastest reviewer (median **63s**), **highest review survival rate (66.7%)**, and **100% defect-finding rate as a reviewer** (14/14 post-fix reviews caught genuine bugs). Ideal for tight, surgical fixes after review escalations and well-scoped framework modules (`pulse_compositor`, `pulse_test`, `pulse_rasterizer`, `pulse_navigation`, `pulse_scrolling`, `pulse_benchmarks`, `pulse_macos` keyboard/IME fixes).
- **Weaknesses:** Tightest 5-hour quota — hit rate limits **3 times** (`23:36Z`, `03:37Z`, `08:34Z`), accounting for only `1.83h` of active compute across the 11h window. As a reviewer, its extreme strictness (`0%` approval rate) meant pairing Codex solely as reviewer without rotating to Claude/Grok could create infinite polish loops — rotating reviewers solved this cleanly.

### DeepSeek (`deepseek/deepseek-v4-pro` via `opencode`) — *The Budget Bulk-Builder*
- **Strengths:** Amazing cost efficiency — wrote **22,715 lines (24.8% of the entire codebase)** across **58 runs** for **$14.68 cash**, zero rate limits, and handled large first-draft scaffolding (`T-004` Flutter reference harness, `T-015` CLI, `T-026` multi-gestures, `T-029` Linux GTK3/ATK embedder, `T-034` painting, `T-036` macOS input). Massive prompt cache reuse (`306M` cache-read tokens vs `4M` uncached input).
- **Weaknesses:** Slowest per run (median **9.0 min** impl, **4.5 min** review; hit the `1200s` timeout 4 times), lowest first-pass review survival (**14.8%** — 23 of 27 reviews requested changes), and weakest as an adversarial reviewer (**11.1%** rejection rate, only 2 catches in 18 reviews). **Key lesson:** DeepSeek is high-ROI for first-pass implementation when paired with Claude/Codex/Grok as reviewers, but should *not* be trusted as the sole reviewer on subtle/safety-critical code.

---

## 5. Rate-Limit & Cooldown Wakeup Performance

A primary goal of the setup was handling 5-hour subscription limits unattended overnight.

| Event (UTC) | Provider | Raw Reset Hint | Scheduled Wakeup | Outcome |
|---|---|---|---|---|
| `23:36:09Z` | `codex` | `Dec 27th, 2026 1:18 AM` | `23:51:09Z` *(fallback 15m before regex fix)* | Caught missing optional year in date regex; patched `parse_reset_epoch` + added unit test |
| `02:15:36Z` | `claude` | `4:20 AM` | `04:21:30Z` | Parsed cleanly (+90s safety buffer), auto-woke on schedule and resumed work |
| `03:37:12Z` | `codex` | `6:21 AM` | `06:22:30Z` | Parsed cleanly, auto-woke on schedule and resumed work |
| `08:34:15Z` | `codex` | `11:27 AM` | `11:28:30Z` | Parsed cleanly; other 3 providers finished Waves 10–12 before it even expired |
| `08:35:24Z` | `claude` | `9:20 AM` | `09:21:30Z` | Parsed cleanly, auto-woke 46 min later and ran 5 more tasks immediately |

Because all four providers had staggered rate-limit windows (and Grok + DeepSeek never rate-limited at all), the swarm achieved **zero total stall time** — at no point after Wave 1 were all four providers simultaneously cooling down.

---

## 6. Coordinator Self-Evaluation: How the Orchestration Went

### What Worked Exceptionally Well
1. **Zero-LLM-token Python supervisor (`.pulse/supervisor.py`) + checkpoint wakeups:** Instead of having the coordinator poll every minute (which would have burned through coordinator context/tokens within an hour), `run-until-checkpoint` handled all dispatching, worktree isolation, acceptance execution, review routing, and rate-limit parsing locally at zero token cost. The coordinator only woke up to merge approved branches, resolve escalations, update `docs/inventory.md`, and scaffold the next wave's shared manifests.
2. **Strict manifest ownership (`AGENTS.md` rule):** Only the coordinator edited `workspace.blood` and `package.blood` manifests on `main` before dispatching a wave. Result: across **50 parallel branch merges**, there were **zero git merge conflicts**! Only a single cross-branch semantic conflict occurred all night (`T-037` adding 7 `WidgetKind` variants while `T-039` matched `WidgetKind` exhaustively in `pulse_driver/session.blood`), caught instantly by `blood check` at merge time and fixed in 2 minutes.
3. **Blood `0.0.24` reference sheet (`docs/blood-0.0.24-reference.md`):** Maintaining a verified language-gotchas cheat sheet (especially the `*_test.blood` filename pitfall, `allow_ffi: true`, no `dyn`/capturing closures, borrow/mut rules) prevented workers from repeatedly guessing Dart/Rust syntax.
4. **Cross-provider adversarial review mandate:** Requiring `reviewer != implementer` and instructing reviewers to write temporary adversarial tests caught dozens of subtle bugs that passed initial unit tests.
5. **Budget protection for DeepSeek:** `max_concurrency: 1`, `max_runs_per_session: 20`, and `timeout_seconds: 1200` kept DeepSeek at **$14.68 / $20.00** while still extracting 22.7K lines of code.

### What Went Wrong & Got Fixed Mid-Flight (Lessons for Next Time)
1. **Provider CLI flag mismatches (Wave 1):** All 4 CLIs had subtle non-interactive flag traps discovered in the first 30 minutes (`claude` defaulting to `fable`, `codex --sandbox` conflicting with `--approve-for-me` and `--sandbox read-only` blocking `/tmp/blood-cache-501`, `grok -p` conflicting with `--prompt-file` and `--permission-mode plan` blocking shell tests, `opencode` rejecting non-`ses` session IDs across provider switches).
   - *Takeaway:* Add a 10-second `supervisor.py selftest-providers` smoke probe (1 trivial impl + 1 trivial review per provider) *before* launching Wave 1.
2. **Truncated review feedback (`T-009` loop):** Early `extract_review_verdict` kept only the last 15 lines of a review, stripping out the actual file/line findings and causing `T-009` to bounce 8 times. Expanding it to 4,000 chars immediately dropped average ticket attempts from ~4 down to ~1.5–2.
3. **DeepSeek as sole reviewer on complex tickets:** DeepSeek's 11.1% rejection rate (`16 APPROVE` vs `2 REQUEST_CHANGES`) was noticeably softer than Claude (63%), Grok (44%), and Codex (100%).
   - *Takeaway:* In future runs, add a `review_weight` / `review_allowed` policy in `.pulse/config.json` — route **DeepSeek primarily to first-pass implementation** and reserve **Claude, Codex, and Grok for independent adversarial reviews** (or pair DeepSeek reviews only on docs/smaller tickets).
4. **Codex's 100% rejection rate as reviewer:** While Codex's findings were genuinely high-value, its zero-approval threshold meant a ticket reviewed exclusively by Codex could keep escalating to `max_attempts`. Rotating reviewers across rounds (`codex → claude` or `codex → grok`) captured Codex's sharp first-round catches while still converging cleanly to merge.
5. **Worktree drift on dependent tickets:** Early dependent tickets branched from a stale recorded `base_commit` rather than current `main` HEAD until `ensure_worktree` was patched to branch from `git_head()` when `depends_on` is non-empty.
6. **Stale `reviewer_provider` display field on requeue:** After `REQUEST_CHANGES`, `state.json` kept the previous reviewer name until the next review ran, occasionally making `status` print `"provider": "codex", "reviewer": "codex"` while in `review_queued` (harmless because the dispatcher enforced `reviewer != assigned_provider`, but worth clearing on requeue for cleaner status output).

---

## 7. Recommended Configuration for Future Overnight Runs

Based on tonight's empirical data, the optimal 5-provider routing policy (4 external CLIs + capped native Neon subagents) is:

| Role | Recommended Priority Order | Rationale |
|---|---|---|
| **First-pass heavy implementation** | `grok` → `deepseek` → `claude` → `codex` | Maximizes Grok's zero-limit speed and DeepSeek's low-cost bulk generation while conserving Claude, Codex, and native Neon quotas. |
| **Wave-ahead spec tightening & flagship architecture** | Fresh `neon` subagent *(capped 1–2/wave)* → `claude` | Uses isolated fresh subagent contexts (protecting coordinator headroom) to research upstream refs for Wave *N+1* while external CLIs run Wave *N*, cutting review retries. |
| **Post-review surgical fixes & escalations** | `codex` → `claude` → fresh `neon` subagent *(5-line escalations)* → `grok` | Codex (66.7% approval, 3.4 min median) and Claude (85.2% acceptance) close review findings cleanly on the first retry; fresh Neon subagents can quickly rescue crisp `needs_coordinator` bugs before external re-review. |
| **Independent adversarial review** | `claude` → `grok` → `codex` *(round 1 only)* → fresh `neon` subagent *(cooldown fallback)* | Claude (63% catch rate, best reproducers) + Grok (44% catch rate, zero limits) + Codex (100% catch rate in 63s on round 1). Use a fresh Neon subagent on complex GPU/FFI/rendering reviews when Claude + Codex are cooling down, rather than falling back to `deepseek` as sole reviewer. |
