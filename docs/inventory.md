# Pulse Upstream Coverage Inventory

- **Pinned Flutter Reference:** `flutter/flutter` commit `6655482ec06e547f90abf8ae7590466f4415978d` (`flutter-3.47-candidate.0`, engine sync `5d531788691ec3404cac0cee66ead4007b177363`)
- **Local Reference Checkout (read-only):** `/opt/homebrew/share/flutter`
- **Blood Toolchain:** `blood 0.0.24 (store vintage #e480e909)`
- **Status Legend:** `missing` | `blocked` | `bridged` | `implemented` | `verified`

## 1. Framework (`packages/flutter/lib/src/*`)

| Upstream Component | Upstream Files (src / test) | Pulse Target Package | Owner Ticket | Status | Evidence |
|---|---:|---|---|---|---|
| `foundation` | 42 / 32 | `packages/pulse_foundation` | T-000, T-032 | verified (`Duration`, `NodeId`, `Key`, `near_equal`, `ChangeNotifier`/`ValueNotifier`, `ObserverList`, `DiagnosticsNode`/`Diagnosticable`, `WriteBuffer`/`ReadBuffer`, `LicenseRegistry`) | [T-000-bootstrap.md](evidence/T-000-bootstrap.md), [T-032.md](evidence/T-032.md) |
| `scheduler` | 5 / 9 | `packages/pulse_scheduler` | T-002 | verified (`SchedulerPhase`, `Priority`, `SchedulerBinding`, `Ticker`, `FakeClock`, `TestScheduler`) | [T-002.md](evidence/T-002.md) |
| `physics` | 7 / 9 | `packages/pulse_physics` | T-011 | verified (`Tolerance`, `SpringSimulation`, `ScrollSpringSimulation`, `FrictionSimulation`, `BoundedFrictionSimulation`, `GravitySimulation`, `ClampedSimulation`, `Simulation`) | [T-011.md](evidence/T-011.md) |
| `animation` | 8 / 12 | `packages/pulse_animation` | T-012 | verified (`Curve`/`Curves`, `Double`/`Int`/`Step`/`Offset`/`Size`/`Rect`/`Color`/`Alignment`/`EdgeInsets`/`Curve` tweens, `AnimationStatus`, `Ticker`-driven `AnimationController`) | [T-012.md](evidence/T-012.md) |
| `gestures` | 27 / 32 | `packages/pulse_gestures` | T-006, T-026 | verified (`PointerEvent`, `HitTestResult`, `GestureArenaManager`, `TapGestureRecognizer`, `GestureBinding`, `VelocityTracker`, `DragGestureRecognizer`, `LongPressGestureRecognizer`, `DoubleTapGestureRecognizer`, `ScaleGestureRecognizer`) | [T-006.md](evidence/T-006.md), [T-026.md](evidence/T-026.md) |
| `painting` | 48 / 52 | `packages/pulse_painting`, `packages/pulse_geometry`, `packages/pulse_display_list` | T-001, T-005, T-034 | verified (`EdgeInsets`, `Alignment`, `Color`, `Paint`, `TextStyle`, `TextMeasurer`, `BoxFit`/`apply_box_fit`, `BorderRadius`, `BorderSide`, `BoxBorder`/`Border`, `BoxShadow`, `LinearGradient`/`RadialGradient`, `ShapeBorder`/`RoundedRectangleBorder`/`CircleBorder`/`StadiumBorder`) | [T-001.md](evidence/T-001.md), [T-005.md](evidence/T-005.md), [T-034.md](evidence/T-034.md) |
| `rendering` | 48 / 81 | `packages/pulse_rendering`, `packages/pulse_geometry` | T-001, T-008, T-037 | verified (`BoxConstraints`, `PipelineOwner`, `RenderView`, `PositionedBox`, `ConstrainedBox`, `Padding`, `Flex` with `Expanded`/`Flexible`, `RenderStack`/`StackFit`/`Position`, `Opacity`, `ClipRect`/`ClipRRect`, `Transform`, `Paragraph`, `DecoratedBox`, `PointerListener`, `SemanticsAnnotations`, hit test, paint, semantics flush) | [T-001.md](evidence/T-001.md), [T-008.md](evidence/T-008.md), [T-037.md](evidence/T-037.md) |
| `semantics` | 5 / 10 | `packages/pulse_semantics` | T-007 | verified (`SemanticsFlags`, `SemanticsAction`, `SemanticsConfiguration`, `SemanticsNode`, `SemanticsOwner`, `SemanticsDiff`, `shouldFormSemanticsNode` parity) | [T-007.md](evidence/T-007.md) |
| `services` | 53 / 43 | `packages/pulse_services` | T-013, T-042 | verified (`StandardMessageCodec`, `StandardMethodCodec`, `BinaryCodec`, `StringCodec`, `JsonMessageCodec`, `BinaryMessenger`, `MethodChannel`, `BasicMessageChannel`, `EventChannel`, `AssetBundle`/`CachingAssetBundle`/`MemoryAssetBundle`, `Clipboard`, `HapticFeedback`, `SystemChrome`, `SystemNavigator`, `RestorationManager`/`RestorationBucket`, `TextEditingValue`/`TextSelection`, `HardwareKeyboard`/`KeyEvent`) | [T-013.md](evidence/T-013.md), [T-042.md](evidence/T-042.md) |
| `widgets` | 186 / 387 | `packages/pulse_widgets`, `packages/pulse_navigation`, `packages/pulse_scrolling`, `packages/pulse_text_input` | T-009, T-019, T-022, T-023, T-037 | verified (`WidgetNode`/`Element`/`BuildOwner`/`WidgetsBinding`/`StatefulHost`, `Stack`/`Positioned`, `Expanded`/`Flexible`, `Opacity`, `ClipRect`/`ClipRRect`, `Transform`, `SizedBox`, `Align`/`Center`, `InheritedData`, `Overlay`/`OverlayEntry`, `Form`/`FormField`, `AnimatedOpacity`/`AnimatedContainer`, headless counter parity, `Navigator`/`Route`/`update_pages`, `ScrollPhysics`/`ScrollPosition`/`Sliver`/virtualized `ListView`, `FocusManager`/`TextEditingController`/`EditableText`/IME/`TextField`) | [T-009.md](evidence/T-009.md), [T-019.md](evidence/T-019.md), [T-022.md](evidence/T-022.md), [T-023.md](evidence/T-023.md), [T-037.md](evidence/T-037.md) |
| `material` | 198 / 195 | `packages/pulse_material` | T-020, T-038, T-047 | verified (Material 3: `ThemeData`, `ColorScheme`, `MaterialColors`, `TextTheme`, `AppBar`, `Scaffold`, `ElevatedButton`, `TextButton`, `FAB`, `Card`, `Checkbox`, `Switch`, `AlertDialog`/`Dialog`, `SnackBar`/`ScaffoldMessenger`, `TabController`/`TabBar`/`TabBarView`, `Drawer`, `Slider`, `ListTile`, `IconButton`, `LinearProgressIndicator`/`CircularProgressIndicator`, `Chip`, `Divider`, `NavigationBar`, `BottomSheet`, `DropdownMenu`/`PopupMenu`, `Radio`, `Tooltip`, `Badge`, `ExpansionTile`, `Stepper`, `DataTable`) | [T-020.md](evidence/T-020.md), [T-038.md](evidence/T-038.md), [T-047.md](evidence/T-047.md) |
| `cupertino` | 52 / 55 | `packages/pulse_cupertino` | T-021, T-038, T-047 | verified (`CupertinoColors`, `CupertinoThemeData`, `CupertinoNavigationBar`, `CupertinoPageScaffold`, `CupertinoButton`, `CupertinoSwitch`, `CupertinoAlertDialog`, `CupertinoTabController`/`CupertinoTabBar`/`CupertinoTabScaffold`, `CupertinoSlider`, `CupertinoTextField`, `CupertinoActivityIndicator`, `CupertinoListTile`, `CupertinoActionSheet`, `CupertinoContextMenu`, `CupertinoPicker`/`CupertinoDatePicker`, `CupertinoSegmentedControl`) | [T-021.md](evidence/T-021.md), [T-038.md](evidence/T-038.md), [T-047.md](evidence/T-047.md) |
| `widget_previews` | 1 / 0 | `packages/pulse_widget_previews` | T-048 | scaffolded | — |

## 2. Other Upstream Dart Packages (`packages/*`)

| Upstream Package | Upstream Files (lib / test) | Pulse Target | Owner Ticket | Status | Evidence |
|---|---:|---|---|---|---|
| `flutter_test` | 40 / 51 | `packages/pulse_test` | T-017 | verified (`WidgetTester`, `Finder`, `WidgetMatcher`, `tap`/`tap_at`/`drag`, `pump`/`pump_and_settle`) | [T-017.md](evidence/T-017.md) |
| `flutter_localizations` | 9 / 12 | `packages/pulse_localizations` | T-016 | verified (`Locale`, BCP-47 parse/format, `basic_locale_list_resolution`, RTL detection, `WidgetsLocalizations` & `MaterialLocalizations` for 7 locales) | [T-016.md](evidence/T-016.md) |
| `flutter_tools` (CLI) | 365 / 461 | `tools/pulse_cli` | T-015, T-039 | verified (`--version`, `--help`, `doctor`, `devices`, `create`, `analyze`, `test`, `build` target packaging, `run` with hot reload, `reload`, `attach`, `inspect`) | [T-015.md](evidence/T-015.md), [T-039.md](evidence/T-039.md) |
| `flutter_driver` | 42 / 13 | `packages/pulse_driver` | T-039 | verified (`SerializableFinder`, `DriverCommand`/`DriverResponse`, `DriverSession` automation: tap, scroll, enter_text, get_text, get_semantics, wait_for, reassemble, health) | [T-039.md](evidence/T-039.md) |
| `integration_test` | 12 / 7 | `apps/gallery`, `packages/pulse_integration_test` | T-028, T-044 | verified (61-step end-to-end multi-package gallery walkthrough across Material, Cupertino, Scrolling, Text Input/IME, Navigation, Localizations, Layout/Stack/Opacity/Clip/Translate, `pulse_ui`, Hot Reload, and `GoldenDiff`) | [T-028.md](evidence/T-028.md), [T-044.md](evidence/T-044.md) |
| `flutter_goldens` | 2 / 2 | `packages/pulse_rasterizer`, `apps/gallery` | T-018, T-028 | implemented (`GoldenDiff` RGBA8888 surface comparison & PPM export verified across gallery screens) | [T-018.md](evidence/T-018.md), [T-028.md](evidence/T-028.md) |
| `flutter_web_plugins` | 8 / 5 | `packages/pulse_web_plugins`, `embedders/pulse_web` | T-045 | verified (`HashUrlStrategy`, `PathUrlStrategy`, `PlatformLocation`/`InMemoryPlatformLocation`, `WebPluginRegistry` + `flutter/navigation` channel wiring + Node.js `host_verify.js` Canvas2D/DOM ARIA verification) | [T-045.md](evidence/T-045.md) |
| `fuchsia_remote_debug_protocol` | 7 / 4 | `tools/pulse_vm_service` | T-039 | verified (JSON-RPC 2.0 service dispatcher: `ext.flutter.reassemble`, `ext.flutter.inspector.getRootWidgetSummaryTree`, `ext.flutter.inspector.getSemanticsTree`, `ext.flutter.driver`, `getVM`, frame stats) | [T-039.md](evidence/T-039.md) |

## 3. Engine & `dart:ui` (`engine/src/flutter/*`)

| Upstream Engine Area | Upstream Files | Pulse Target | Owner Ticket | Status | Evidence |
|---|---:|---|---|---|---|
| `lib/ui` (`dart:ui` geometry, canvas, text, pointer, semantics, platform_dispatcher) | 184 | `packages/pulse_geometry`, `packages/pulse_ui` | T-001, T-041 | verified (`Offset`, `Size`, `Rect`, `Radius`, `RRect`, vector `Path`/bounds/even-odd & non-zero hit-test, `UiImage`/`ImageDescriptor`/`ImageCodec` with PNG/BMP/PPM decode+encode, `BlendMode` pixel math, `ColorFilter`/`MaskFilter`/`ImageFilter`, `FontWeight`/`FontStyle`/`TextDecoration`, `Brightness`/`AccessibilityFeatures`/`FrameTiming`) | [T-001.md](evidence/T-001.md), [T-041.md](evidence/T-041.md) |
| `display_list` | 171 | `packages/pulse_display_list` | T-005 | verified (core `Canvas`/`DisplayList` recorder, save/restore, clip/translate bounds, `Color`/`Paint`/`TextStyle`/`TextMeasurer` + pinned Flutter fixture parity) | [T-005.md](evidence/T-005.md) |
| `flow` (layer tree & compositor) | 123 | `packages/pulse_compositor` | T-014 | verified (`LayerNode`/`LayerKind`, `SceneBuilder`, `Scene`, `compute_paint_bounds`, `flatten`, `compute_damage_rect`) | [T-014.md](evidence/T-014.md) |
| `impeller` / rasterizer & shaders | 903 | `packages/pulse_rasterizer`, `embedders/pulse_metal` | T-018, T-043 | implemented (pure-Blood software RGBA8888 `DisplayList`/`Scene` rasterizer, SrcOver blending, bitmap font, PPM export, `GoldenDiff` verified; macOS Metal GPU backend + gradients/shadows in T-043) | [T-018.md](evidence/T-018.md) |
| `txt` (text layout & shaping) | 51 | `packages/pulse_text` | T-033 | verified (`TextSpan`, `ParagraphBuilder`, `TextPainter`, word wrap, ellipsis, caret/selection geometry + pinned Flutter text fixture generator & parity tests) | [T-033.md](evidence/T-033.md) |
| `runtime` & `shell/common` | 142 | `packages/pulse_engine` | T-027 | verified (`ViewConfiguration`, `AppLifecycleState`, `PlatformDispatcher`, unified `PulseEngine` shell, hot-reload `reassemble` preserving `StatefulHost` state) | [T-027.md](evidence/T-027.md) |

## 4. Platform Embedders & Runners (`engine/src/flutter/shell/platform/*`)

| Platform | Upstream Files | Pulse Target | Owner Ticket | Status | Evidence |
|---|---:|---|---|---|---|
| macOS (`darwin/macos` + `darwin/common`) | 313 (shared darwin) | `embedders/pulse_macos_probe`, `embedders/pulse_macos` | T-003, T-010, T-036 | verified (host probe + Milestone 1 CoreGraphics/CoreText DisplayList rasterizer, AppKit `NSWindow`/`NSView`, pointer ring, `NSAccessibility` bridge, macOS keycode/modifier mapping, `NSTextInputClient`/IME composing, scroll wheel, and dynamic resize/backingScaleFactor; Metal GPU backend pending) | [T-003.md](evidence/T-003.md), [T-010.md](evidence/T-010.md), [T-036.md](evidence/T-036.md) |
| iOS (`darwin/ios`) | (in darwin) | `embedders/pulse_ios` | T-031 | verified (UIKit touch/safe-area/trait/VoiceOver/accessibility bridge, `IosEmbedderHost`, Obj-C `PulseIosViewController` + Simulator smoke app; live device runtime untested) | [T-031.md](evidence/T-031.md) |
| Web (`web_sdk` + `skwasm`) | 50 | `embedders/pulse_web` | T-024 | verified (`@export` Web/Wasm ABI, `WebSurfaceHost`, Canvas2D/DOM ARIA runner `index.html` + `pulse_host.js`; temporary C state slot `native/slot.c` bridged & tracked; live browser run untested) | [T-024.md](evidence/T-024.md) |
| Linux (`linux`) | 220 | `embedders/pulse_linux` | T-029 | verified (GDK keysym map, POSIX locale parser, DisplayMetrics, ATK semantics mapper/diff, `LinuxEmbedderHost`, GTK3/Cairo C host verified headlessly + `-DHAVE_GTK3` stub syntax check; live GTK3 window execution untested on macOS) | [T-029.md](evidence/T-029.md) |
| Windows (`windows`) | 187 | `embedders/pulse_windows` | T-030 | verified (Win32 VK keymap, DPI scaling, UIA a11y mapper, `WindowsEmbedderHost`, Win32/DIBSection C host; live Windows host runtime untested on macOS) | [T-030.md](evidence/T-030.md) |
| Android (`android`) | 367 | `embedders/pulse_android` | T-031 | verified (Android `MotionEvent`/`KeyEvent`/Back/TalkBack `AccessibilityEvent` bridge, `AndroidEmbedderHost`, JNI `pulse_jni.c` + Kotlin `PulseActivity`/`SurfaceMapping`; live Android runtime untested on macOS) | [T-031.md](evidence/T-031.md) |
| C Embedder API (`embedder`) | 108 | `embedders/pulse_embedder_abi` | T-025 | verified (`@export` C Embedder ABI, `--emit staticlib --emit-header`, verified end-to-end with `clang` C host binary; temporary C state store tracked) | [T-025.md](evidence/T-025.md) |

## 5. Reference Fixtures & Benchmarks

| Deliverable | Target | Owner Ticket | Status | Evidence |
|---|---|---|---|---|
| Pinned Flutter reference traces (counter app, hit test, tap gesture, frame order, semantics) | `reference/traces/` | T-004 | verified (3 deterministic JSON fixtures + byte-for-byte `--verify` harness) | [T-004.md](evidence/T-004.md) |
| Milestone 1 macOS Counter App + headless parity test | `embedders/pulse_macos`, `apps/counter/` | T-010 | verified (real macOS AppKit window + `--headless-check` full pointer→hit-test→tap arena→setState→scheduled frame→DisplayList rasterization→NSAccessibility value update verified against `counter_tap_trace.json`) | [T-010.md](evidence/T-010.md) |
| Reproducible performance benchmark suite | `packages/pulse_benchmarks/` | T-035 | verified (6 kernels: geometry/constraints, render layout+paint, virtualized ListView scroll, software rasterizer, StandardMessageCodec, semantics diff; `--release` JSON timing output verified) | [T-035.md](evidence/T-035.md) |
| Expanded pinned Flutter differential parity suite | `reference/traces/`, `packages/pulse_parity_tests/` | T-040 | verified (9 deterministic JSON fixtures verified byte-for-byte against pinned Flutter `6655482ec` + Blood differential parity tests for springs, curves, flex layout, scrolling physics, semantics, and navigation) | [T-040.md](evidence/T-040.md) |
| Developer docs, API mapping, deviations, and release workflow | `README.md`, `docs/{api-mapping,deviations,release-workflow}.md` | T-044 | verified (quickstart, Dart→Blood API mapping with examples, documented Blood 0.0.24 deviations & temporary C slots, debug/release packaging workflow) | [T-044.md](evidence/T-044.md) |

## 6. External SDK & OS Dependencies Inventory

| Dependency | Layer | Purpose | Status |
|---|---|---|---|
| macOS Cocoa / AppKit, CoreGraphics, CoreText, QuartzCore, NSAccessibility | OS Framework (macOS) | Windowing, input events, 2D/text backing surface, VoiceOver accessibility | Planned (probed in T-003) |
| macOS Metal | OS Framework (macOS/iOS) | GPU rasterizer backend | Planned |
| Clang / Apple SDK | Host build toolchain | Compiles Blood native binaries and minimal OS C/Obj-C FFI shims | Available on founding Mac |
| Pinned Flutter SDK (`/opt/homebrew/share/flutter`) | Reference oracle ONLY | Generates reference traces & behavioral comparisons; never linked into Pulse | Verified (`6655482ec06e547f90abf8ae7590466f4415978d`) |
