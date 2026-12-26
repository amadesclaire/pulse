# Pulse Architecture & Design Decisions

## Language & Representation Decisions (Blood 0.0.24)

Because Blood 0.0.24 has no GC, no `dyn` trait objects, no capturing stored closures, and affine/linear ownership, Pulse adopts clean, idiomatic Blood patterns that preserve Flutter's exact observable behavior:

1. **Identity & Tree Storage (Arena/Slab + `NodeId`):**
   - Widgets, Elements, RenderObjects, Layers, and SemanticsNodes are stored in typed arena/slot tables owned by their binding (`BuildOwner`, `PipelineOwner`, `SemanticsOwner`) and addressed by `pulse_foundation.NodeId` (non-zero monotonic `u64`).
   - Eliminates cyclic pointers, makes lifecycle disposal deterministic, and gives O(1) parent/child/dirty-list traversal.
2. **Polymorphism (Closed/Extensible Enums & Services):**
   - Render objects, widgets, display-list ops, and gesture recognizers are represented via tagged enums (plus `service` + `layer` effects for platform/host injection such as `Clock`, `PlatformDispatcher`, `AccessibilityBridge`, `SurfaceHost`).
   - Avoids unsupported `dyn` trait objects while keeping exhaustive pattern matching.
3. **Callbacks & Listeners:**
   - Because stored `fn(...)` pointers in Blood cannot capture state, callback registrations (scheduler frame callbacks, gesture handlers, `ChangeNotifier` listeners, button `onPressed`) use explicit callback IDs (`CallbackId`) / typed event dispatches or app-owned action/state tables.
4. **Errors & Invariants:**
   - Recoverable contract violations return typed `fails { ... }` errors (`FoundationError`, etc.); invariant checks in debug/tests use `assert` / `requires`.
5. **Deterministic Time & Testing:**
   - All scheduling (`SchedulerBinding`, `Ticker`) runs against an injectable clock/time-source (`FakeClock` in tests, monotonic host clock in embedders) so headless tests verify exact frame ordering, gesture timeouts, and state transitions deterministically.

## Milestone 1 Vertical Slice (macOS Counter Window + Headless Parity)

Target end-to-end path with zero hard-coded frames or shortcuts:
1. Pointer press (`PointerDownEvent`) and release (`PointerUpEvent`) arrive from macOS AppKit `NSView` (or headless test driver).
2. `RendererBinding` performs `RenderBox` hit testing down the layout tree (`BoxConstraints` -> `Size` -> `Offset`).
3. `GestureBinding` routes pointer events through `GestureArenaManager` + `TapGestureRecognizer` (`onTapDown` -> `onTapUp` -> `onTap`).
4. Counter widget `State.setState` marks the `Element` dirty and calls `SchedulerBinding.scheduleFrame`.
5. On the next vsync / pumped frame, `SchedulerBinding.handleBeginFrame` + `handleDrawFrame` runs `BuildOwner.buildScope` -> `PipelineOwner.flushLayout` -> `flushCompositingBits` -> `flushPaint` (emitting DisplayList ops) -> `flushSemantics` (updating the semantics tree and macOS NSAccessibility value).
6. The macOS host rasterizes the DisplayList into the window backing surface (CoreGraphics/CoreText initially, Metal later) and presents the updated counter number.
7. An equivalent headless test drives the exact same framework/engine pipeline with `FakeClock` and compares traces (events, layout sizes, semantics labels/values, frame count) against pinned Flutter fixtures in `reference/traces/`.

## Integration Wave Plan

- **Wave 0 (Baseline — Done):** Workspace, `pulse_foundation`, Blood 0.0.24 reference, upstream inventory, verification script, CI/supervisor setup.
- **Wave 1 (Parallel Independent Foundations):**
  - `T-001`: `packages/pulse_geometry` (`Offset`, `Size`, `Rect`, `Radius`, `RRect`, `EdgeInsets`, `Alignment`, `BoxConstraints`, `Matrix4`)
  - `T-002`: `packages/pulse_scheduler` (`SchedulerPhase`, `Priority`, `SchedulerBinding`, `Ticker`, `FakeClock` / deterministic frame pump)
  - `T-003`: `embedders/pulse_macos_probe` (macOS AppKit window, CoreGraphics/CoreText drawing, pointer callback into Blood, NSAccessibility value probe, headless smoke test)
  - `T-004`: `reference/traces/` (executable pinned Flutter reference counter app + JSON trace generator & committed golden fixtures)
- **Wave 2 (Core Engine & Framework Vertical Slice):**
  - `packages/pulse_painting` + `packages/pulse_display_list` (`Color`, `Paint`, `TextStyle`, `TextPainter` interface, `Canvas` / `DisplayList` recorder)
  - `packages/pulse_gestures` (`PointerEvent`, `HitTestResult`, `GestureArenaManager`, `TapGestureRecognizer`)
  - `packages/pulse_rendering` (`RenderBox` tree, `RenderView`, `RenderPositionedBox`/`Center`, `RenderConstrainedBox`, `RenderPadding`, `RenderFlex`/`Column`, `RenderParagraph`, `RenderPointerListener`, `PipelineOwner`)
  - `packages/pulse_semantics` (`SemanticsNode`, `SemanticsConfiguration`, `SemanticsOwner`, tree diffing)
  - `packages/pulse_widgets` (`Widget`, `Element`, `StatefulElement`, `RenderObjectElement`, `BuildOwner`, `WidgetsBinding`, `Text`, `Center`, `Column`, `Padding`, `GestureDetector`, `Semantics`)
- **Wave 3 (Milestone 1 End-to-End Integration):**
  - Wire `embedders/pulse_macos` (CoreGraphics/CoreText DisplayList rasterizer + AppKit event loop + NSAccessibility bridge) + `apps/counter` + headless Flutter-parity integration test suite.
- **Wave 4+ (Full Flutter Expansion):**
  - Scrolling (`Scrollable`, `Viewport`, `ListView`, `Sliver`), editable text & IME, animation & physics curves/springs, navigation/routing, Material & Cupertino themes/widgets, localization, platform channels, `pulse_cli` (`create`, `run`, `test`, `build`, hot reload via Blood `--emit dylib`), multi-platform embedders (iOS, Web/Wasm, Linux, Windows, Android).
