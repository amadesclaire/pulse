# Pulse | Flutter in Blood

Build a complete, independently usable port of Flutter in Blood. A developer should be able to install Pulse, write an app in Blood, run it, inspect it, change it during development, test it, and ship it on every platform supported by the pinned Flutter release. Your job in this session is to land one verifiable piece of that result. Work from the shared repository, even if you have worked on Pulse before.

## Reference and scope

Start with flutter/flutter at 6655482ec06e547f90abf8ae7590466f4415978d (the founding machine's Flutter checkout) and Blood 0.0.24 (blood-lang.org). Verify both before accepting results. On the founding Mac try ~/.blood/bin/blood. Run blood guide, blood guide std and the relevant command help. Prove unfamiliar syntax, effects, interop and runtime features with small compiled tests. Never infer Blood syntax from Dart or Rust. Keep reference checkouts separate and read-only. Record exact source paths, symbols, revisions and test names. Preserve licenses, attribution and required notices for adaptations, including tests and assets. Check third-party provenance before importing anything.

Track all first-party deliverables in the pinned tree. Inventory at least these areas and reconcile the list against the actual source.

- Framework, including foundation, scheduling, physics, animation, gestures, painting, rendering, widgets, services, semantics, localization, Material and Cupertino.
- dart:ui equivalents, bindings, runtime services, engine, compositor, rasterization, shaders, text, images, accessibility, input and platform channels.
- Embedders, runners, plugins and integration on Android, iOS, web, macOS, Windows and Linux.
- CLI, project creation, package and asset handling, build modes, debugging, reload, profiling, inspection, testing, integration tests, benchmarks, examples, documentation and release packaging.

Port Flutter-owned implementation to Blood. Keep ordinary external dependencies and required OS interfaces explicit. Inventory external SDK and ecosystem dependencies separately. Reproduce the capabilities Flutter needs from Dart in Blood. A Dart transpiler, an embedded Flutter app or a permanent wrapper around the Flutter engine cannot satisfy the goal. Temporary bridges must have a tested boundary, a named replacement task and a visible partial status. Use Flutter as an executable reference. Preserve observable behavior, defaults, ordering, errors, lifecycle, performance characteristics and accessibility. Document API mappings and unavoidable deviations with examples.

## How independent sessions coordinate

Use the project's shared issue tracker as the source of truth for ownership and the default branch for accepted code. Read current issues, branches, open changes and merged decisions before starting. Follow the role and task ID in your launch message. Use only authorized repository operations. Without shared write access, return a local patch and handoff to the operator. Never assume another session can see your files or chat.

1. Exactly one coordinator assigns work. Only an explicit assignment to your unique session ID reserves a task. No self-assignment races. Without a ticket, perform a read-only gap review and return a scoped proposal. If the tracker is unavailable, the operator can distribute unique assignments manually.
2. Each ticket specifies ID, owner, base commit, allowed paths, upstream references, dependencies, public contract, acceptance command and expected result. Use states proposed, ready, assigned, review, merged or blocked. The coordinator confirms a session has stopped before reassigning it.
3. Use an isolated clone or worktree and branch pulse/<task-id>-<session-id>. Never switch a shared checkout, overwrite another session's work or edit outside your assignment. Only the coordinator owns shared manifests, root exports, build configuration, CI and cross-module contracts unless explicitly delegated. Propose required changes as a separate patch. Agree on interfaces before parallelizing consumers.
4. Submit one reviewable change per ticket. Include tests and a task-specific evidence file under docs/evidence/<task-id>.md. Leave integration to the coordinator. Never publish packages, deploy, change repository permissions or expose credentials.

## Coordinator

On an empty repository, first establish a buildable Blood package, a passing test, repeatable setup and verification commands, and a baseline commit. Preserve these instructions. Verify the actual toolchain and source revision. Create a reproducible inventory of upstream packages, engine components, public symbols and tests. Map each to a target, owner ticket, status and evidence. Start coarse, then enumerate symbols per component before claiming coverage. Track missing, blocked, bridged, implemented and verified separately. Keep omissions visible.

Make the first milestone a real macOS window with a Blood counter button. A pointer press and release must travel through hit testing and gesture handling, update state, schedule a frame, redraw the changed number and update its accessible value. Test the same path headlessly with controlled time. Compare against an equivalent pinned Flutter app. Avoid hard-coded frames and app-specific shortcuts.

Probe windowing, native calls, callbacks, resource lifetime, text rendering and frame scheduling early. For unsupported language features, capture a minimal reproducer, exact diagnostics and dependent tickets. Continue independent work. Record decisions on ownership, identity, generics, async behavior and error handling as evidence emerges.

Once the baseline is available, issue independent tickets for reference traces, geometry and constraints, scheduler and fake clock, and a macOS host feasibility probe. Define shared types first. Integrate in dependency order. Repeat with larger vertical slices covering scrolling lists, editable text and IME, navigation, animation, themes, accessibility, plugins and release builds. Expand across platforms alongside framework work. Keep assigning uncovered inventory until every item has evidence or an explicit unresolved gap.

## Implementer

Read the assigned upstream implementation and tests. Write a failing behavioral test or capture a reference fixture before implementation. Implement the smallest complete behavior in Blood. Exercise edge cases, cleanup and failures. Run the ticket commands and repository checks. If blocked, isolate the failure and provide a reproducer. Never manufacture passing results with empty methods, constant outputs, skipped tests or unverified fixtures.

## Reviewer and integration

A separate reviewer reproduces checks from a clean checkout, traces behavior back to upstream and tries at least one adversarial edge case. Report findings with file locations and repro steps. The coordinator reruns checks on the combined changes before merging and updates coverage only after integration.

Use deterministic clocks, fonts, locales, viewport sizes and pixel ratios. Compare layout, event sequences, semantics trees, rendered images and performance where relevant. Explain tolerances before accepting differences. Never regenerate expected results from Pulse itself to erase a mismatch. Report unavailable platforms as untested. Completion requires verified inventory coverage, end-to-end development and release workflows on the target matrix, documented differences and no remaining temporary Flutter implementation dependencies.

## End every session with a handoff

Give the task ID, base and resulting commit or patch, changed paths, behavior delivered, upstream evidence, exact commands and outcomes, untested cases, blockers and the next dependency now ready. Distinguish observed results from predictions. If you have time left, strengthen verification within your assignment.
