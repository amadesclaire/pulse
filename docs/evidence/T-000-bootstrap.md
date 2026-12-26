# Evidence: T-000 Bootstrap Baseline

- **Owner:** Coordinator (`lead-01`)
- **Date:** 2026-12-26
- **Pinned Flutter Checkout:** `/opt/homebrew/share/flutter` at `6655482ec06e547f90abf8ae7590466f4415978d` (`flutter-3.47-candidate.0`, engine sync `5d531788691ec3404cac0cee66ead4007b177363`)
- **Blood Toolchain:** `~/.blood/bin/blood` -> `blood 0.0.24 (store vintage #e480e909)`

## Delivered
1. Established Blood workspace (`workspace.blood`, toolchain pinned to `0.0.24`) with `packages/pulse_foundation` (`Duration`, `NodeId`, `IdGen`, `Key`, `FoundationError`, `near_equal`) and scaffolded Wave 1 packages (`packages/pulse_geometry`, `packages/pulse_scheduler`, `embedders/pulse_macos_probe`).
2. Preserved `AGENTS.md`, `SWARM.md`, and upstream BSD 3-Clause attribution in `THIRD_PARTY_NOTICES.md`.
3. Created verified Blood `0.0.24` quick reference (`docs/blood-0.0.24-reference.md`), reproducible upstream coverage inventory (`docs/inventory.md`), architecture & wave plan (`docs/architecture.md`), and repeatable verification script (`scripts/verify.sh`).

## Verification Commands & Outcomes
- `git -C /opt/homebrew/share/flutter rev-parse HEAD` -> `6655482ec06e547f90abf8ae7590466f4415978d`
- `~/.blood/bin/blood --version` -> `blood 0.0.24 (store vintage #e480e909)`
- `./scripts/verify.sh` -> verified `blood check`, `blood test` (7/7 passed), and `blood lint` exit 0.

## Untested / Gaps
- Only baseline `pulse_foundation` subset is implemented; all Wave 1+ modules are tracked as `missing` in `docs/inventory.md`.
