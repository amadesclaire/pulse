# Pulse API mapping

This document maps Flutter / Dart APIs at
`flutter/flutter@6655482ec06e547f90abf8ae7590466f4415978d` onto Pulse Blood
symbols. Per-ticket source lines and test names live in `docs/evidence/`.
Differences that change observable behavior are in [deviations.md](deviations.md).

Flutter's `examples/api/README.md` stores one runnable sample per documented
symbol. Pulse stores runnable samples in `apps/gallery` (full-stack routes)
and in each package `*_tests.blood` file. Gallery routes below were executed
by `blood test apps/gallery` and `/tmp/pulse_t044_gallery`.

## Mapping conventions

| Flutter / Dart | Pulse Blood |
| --- | --- |
| `package:flutter/...` libraries | Blood packages `pulse_*` with dotted names (`pulse_widgets.text`) |
| Dart getters (`rect.width`) | Zero-argument methods (`rect.width()`) or public fields (`rect.left`) |
| Named constructors (`Rect.fromLTWH`) | `Rect.from_ltwh` |
| `Widget` subclasses | `pulse_widgets.WidgetKind` variants and builder functions |
| `State.setState` | `WidgetsBinding.set_state` / `StatefulHost` `i64` table |
| Capturing `onPressed` closures | Non-capturing `fn` plus `action_id` / `TapHandler` |
| `Future` / `async` | Synchronous calls (`fails { ... }` for errors) |
| `dart:ui` `Picture` | `pulse_display_list.DisplayList` |
| `runApp` | `PulseEngine.attach_app` or `PulseEngine.mount_widget` |
| `flutter test` | `blood test` |
| `flutter run` | `pulse run` / `blood run` |

Blood has no imports. Call sites use the package namespace. See
[blood-0.0.24-reference.md](blood-0.0.24-reference.md).

## Package index

| Pulse package | Upstream | Evidence |
| --- | --- | --- |
| `pulse_foundation` | `packages/flutter/lib/src/foundation` | T-000, T-032 |
| `pulse_geometry` | `dart:ui` geometry, `painting` edges/constraints | T-001 |
| `pulse_scheduler` | `scheduler` | T-002 |
| `pulse_physics` | `physics` | T-011 |
| `pulse_animation` | `animation` | T-012 |
| `pulse_gestures` | `gestures` | T-006, T-026 |
| `pulse_display_list` | `dart:ui` painting/text, DisplayList | T-005 |
| `pulse_painting` | `painting` BoxFit, borders, shadows, gradients | T-034 |
| `pulse_rendering` | `rendering` | T-008, T-037, T-046 |
| `pulse_semantics` | `semantics` | T-007 |
| `pulse_services` | `services` codecs, channels, keyboard, text editing, assets, clipboard, haptics, chrome, restoration | T-013, T-042 |
| `pulse_widgets` | `widgets` framework and basic widgets | T-009, T-037, T-046 |
| `pulse_navigation` | `widgets/navigator.dart` | T-019 |
| `pulse_scrolling` | `widgets` scrollable / sliver / ListView / GridView | T-022, T-046 |
| `pulse_text_input` | `widgets` focus / editable text | T-023 |
| `pulse_material` | `material` | T-020, T-038, T-047 |
| `pulse_cupertino` | `cupertino` | T-021, T-038, T-047 |
| `pulse_localizations` | `flutter_localizations` | T-016 |
| `pulse_text` | `txt` / `TextPainter` | T-033 |
| `pulse_ui` | remaining `dart:ui` Path, Image, filters | T-041 |
| `pulse_compositor` | engine `flow` | T-014 |
| `pulse_rasterizer` | software raster, gradients, shadows, RRect clips, goldens | T-018, T-043 |
| `embedders/pulse_metal` | Impeller role: GPU rasterization on Apple Metal | T-043 |
| `pulse_engine` | engine shell, `PlatformDispatcher` | T-027 |
| `pulse_test` | `flutter_test` | T-017 |
| `pulse_driver` | `flutter_driver` | T-039 |
| `tools/pulse_cli` | `flutter_tools` | T-015, T-039 |
| `tools/pulse_vm_service` | VM service / inspector | T-039 |
| `pulse_web_plugins` | `flutter_web_plugins`, `dart:ui_web` URL strategies | T-045 |
| `pulse_widget_previews` | `widget_previews` (`@Preview`) | T-048 |
| `pulse_benchmarks` | `dev/benchmarks` microbenchmark role | T-035 |
| `pulse_parity_tests` | differential tests against pinned Flutter fixtures | T-040 |
| `embedders/pulse_embedder_abi` | engine `shell/platform/embedder` C API | T-025 |
| `embedders/pulse_{macos,ios,android,linux,windows,web}` | `shell/platform/*` embedders | T-010, T-024, T-029, T-030, T-031, T-036 |

## Foundation, geometry, scheduling

| Flutter | Pulse | Example |
| --- | --- | --- |
| `Duration` | `pulse_foundation.Duration` | `Duration.from_milliseconds(16)` |
| `ChangeNotifier` / `ValueNotifier` | same names in `pulse_foundation` | T-032 tests |
| `Offset`, `Size`, `Rect`, `RRect` | `pulse_geometry.*` | `Rect.from_ltwh(0.0, 0.0, 40.0, 20.0)` |
| `EdgeInsets.all` | `EdgeInsets.all` | gallery home padding |
| `BoxConstraints` | `pulse_geometry.BoxConstraints` | Material dialog min width 280 |
| `SchedulerBinding.scheduleFrame` | `pulse_scheduler.SchedulerBinding` | FakeClock pumps in tests |
| `Ticker` | `pulse_scheduler.Ticker` | animation controller tests |

`Rect.width` is a method (`bounds.width()`). `Rect.left` is a field
(`bounds.left`). Gallery `/layout` prints `Path 0,0 40x20` from those values.

## dart:ui painting and Pulse UI

| Flutter | Pulse |
| --- | --- |
| `Color` | `pulse_display_list.Color` (`to_argb32()`, `with_opacity`) |
| `Paint`, `Canvas`, `PictureRecorder` | `Canvas` value; `Canvas.build` yields `DisplayList` |
| `TextStyle`, `TextAlign`, `TextDirection` | `pulse_display_list` |
| `BlendMode` | `pulse_ui.BlendMode` (Clear=0 … Luminosity=28) |
| `blend_color` | `pulse_ui.blend_color(mode, src, dst)` |
| `Path` | `pulse_ui.Path` (`add_rect`, `get_bounds`, `contains`, `combine`) |
| `ColorFilter` / `ImageFilter` / `MaskFilter` | `pulse_ui.ColorFilter` and siblings; gallery `/layout` paints `Saturation` from `ColorFilter.saturation(0.0)` |
| `Image`, `Codec`, `ImageDescriptor` | `pulse_ui.Image` + explicit `ImageStore` |
| `Brightness` | `pulse_ui.Brightness` and engine `set_platform_brightness` |

Gallery `/layout` evaluates:

```blood
let path = pulse_ui.Path.new()
path.add_rect(pulse_geometry.Rect.from_ltwh(0.0, 0.0, 40.0, 20.0))
let mixed = pulse_ui.blend_color(pulse_ui.BlendMode.Multiply,
    pulse_display_list.Color { value: 0xFFFF0000 },
    pulse_display_list.Color { value: 0xFF00FF00 })
// mixed.to_argb32() == 0xFF000000
let primary = pulse_display_list.Color { value: 0xFF6750A4 }
let filtered = pulse_ui.ColorFilter.saturation(0.0).apply(primary) ?? primary
// /layout paints "Saturation ${filtered.to_argb32()}"
```

`ColorFilter.saturation` is the dart:ui factory at
`engine/src/flutter/lib/ui/painting.dart:4170`. Pulse builds the same
luminance matrix (`0.2126`, `0.7152`, `0.0722`) in
`packages/pulse_ui/filters.blood`. The gallery test
"Layout Demo renders the saturation ColorFilter result" checks the painted
label against that filter applied to the light theme primary `0xFF6750A4`.

## Widgets and rendering

| Flutter | Pulse | Gallery |
| --- | --- | --- |
| `Text` | `pulse_widgets.text` / `text_styled` | every route |
| `Padding`, `Align`, `Center`, `SizedBox` | same snake_case builders | home, kit screens |
| `Column` / `Row` | `column` / `row` | home, lists |
| `DecoratedBox` | `decorated_box` | text field chrome |
| `GestureDetector` | `gesture_detector` / `gesture_detector_with_behavior` | taps |
| `StatefulWidget` | `stateful_host` + `StatefulWidgetSpec` | `/counter` |
| `Stack` / `Positioned` | `stack` / `positioned` | `/layout`, Material dialog overlay |
| `Opacity` | `opacity` | `/layout` label `Faded` |
| `ClipRect` | `clip_rect` | `/layout` label `Clipped` |
| `Transform.translate` | `transform_translate` | `/layout` label `Shifted` |
| `Navigator` / `NavigatorState` | `pulse_navigation.NavigatorState` | all route pushes |
| `Navigator.maybePop` | `NavigatorState.maybe_pop` | root Back is refused |
| `ListView` (fixed extent) | `pulse_scrolling.build_list_view_widget` | `/list_and_input` |
| `ScrollController` | `pulse_scrolling.ScrollController` | gallery scroll |
| `TextField` / `EditableText` | `pulse_text_input.build_text_field_widget` | `/list_and_input` |
| `FocusNode` / `FocusManager` | `pulse_text_input.FocusManager` | field mount/dispose |

### Layout widgets added in T-046

| Flutter | Pulse | Notes |
| --- | --- | --- |
| `Wrap` | `pulse_widgets.wrap` / `wrap_aligned` | LTR, vertical-down runs only |
| `AspectRatio` | `aspect_ratio` | `RenderAspectRatio` sizing |
| `FractionallySizedBox` | `fractionally_sized_box` | |
| `FittedBox` / `applyBoxFit` | `fitted_box` / `pulse_rendering.apply_box_fit` | scale applied to recorded ops |
| `IndexedStack` | `indexed_stack` | paints and hit-tests the visible child only |
| `Image` | `image` | solid-colour placeholder, no decode |
| `MediaQuery.of` / `maybeOf` | `WidgetsBinding.media_query_of` / `media_query_maybe_of` | data via `media_query(...)` |
| `Hero` | `hero` + `HeroController.start_flight` / `flight_rect` / `end_flight` | linear rect tween |
| `Draggable` / `DragTarget` | `DragManager.start_drag` / `update_drag` / `finish_drag` | `i64` payloads |
| `GridView.count` / `SliverGridDelegate*` | `pulse_scrolling.grid_view_count`, `grid_layout_fixed`, `grid_layout_max_extent` | `SliverGridLayout.geometry_for_child_index` |

`SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2,
mainAxisSpacing: 10, crossAxisSpacing: 10)` in a 210px-wide viewport, from the
test "GridView spacing places tiles on the regular tile stride"
(`packages/pulse_scrolling/t046_tests.blood`):

```blood
let layout = pulse_scrolling.grid_layout_fixed(2, 10.0, 10.0, 1.0, .None, 210.0, false)
// layout.child_cross_axis_extent == 100.0, layout.cross_axis_stride == 110.0
// layout.geometry_for_child_index(1).cross_axis_offset == 110.0
// layout.geometry_for_child_index(2).scroll_offset == 110.0
```

Arguments are cross-axis count, main spacing, cross spacing, child aspect
ratio, optional `mainAxisExtent`, viewport cross extent and
`reverseCrossAxis`.

Pointer path used by the gallery:

```blood
app.engine.dispatch_pointer(pulse_gestures.PointerEvent.down(1, pos))
app.engine.dispatch_pointer(pulse_gestures.PointerEvent.up(1, pos))
```

That is Flutter's `PointerDownEvent` / `PointerUpEvent` through hit testing
and the gesture arena. Completed taps become `pulse_widgets.ActionTap`.

## Material

Pulse Material widgets are builders that return `WidgetNode`. The caller owns
state and rebuilds, matching the T-020/T-038 contract.

| Flutter | Pulse | Gallery |
| --- | --- | --- |
| `ThemeData.light` / `.dark` | `ThemeData.light()` / `dark()` | theme toggle |
| `Scaffold` / `AppBar` | `material_scaffold` / `material_app_bar` | every Material route |
| `ElevatedButton` / `TextButton` | `elevated_button` / `text_button` | home, dialog OK |
| `FloatingActionButton` | `floating_action_button` | `/counter` Add |
| `Card` | `material_card` | `/counter` |
| `Checkbox` / `Switch` | `material_checkbox` / `material_switch` | `/counter` |
| `TabBar` | `material_tab_bar` | `/material_kit` Overview/Controls |
| `ListTile` | `material_list_tile` | `/material_kit` Inbox |
| `LinearProgressIndicator` | `linear_progress_indicator` | `/material_kit` |
| `CircularProgressIndicator` | `circular_progress_indicator` | semantics label `progress` |
| `SnackBar` | `material_snack_bar` | `/material_kit` Saved / UNDO |
| `Drawer` | `material_drawer` | `/material_kit` Gallery drawer |
| `Slider` | `material_slider` | `/material_kit` Volume 25% → 50% |
| `AlertDialog` | `material_alert_dialog` | `/material_kit` Confirm |

Material builders added in T-047 (tests in `packages/pulse_material/material_tests.blood`;
not yet placed on a gallery route):

| Flutter | Pulse |
| --- | --- |
| `NavigationBar` | `material_navigation_bar(destinations, selected, theme)` |
| `BottomSheet` | `material_bottom_sheet(child, show_drag_handle, theme)` |
| `DropdownButton` / `PopupMenuButton` | `material_dropdown_button(value, items, open, action_id, theme)` / `material_popup_menu(items, theme)` |
| `Radio` | `material_radio(selected, label, action_id, enabled, theme)` |
| `Tooltip` | `material_tooltip(message, visible, child, theme)` |
| `Badge` / `Badge.count` | `material_badge` / `material_badge_count` |
| `ExpansionTile` | `material_expansion_tile(title, expanded, children, action_id, theme)` |
| `Stepper` | `material_stepper(steps, current, continue_id, cancel_id, theme)` |
| `DataTable` | `material_data_table(columns, rows, theme)` |

Example from the gallery Controls tab:

```blood
pulse_material.material_slider(0.25, "Volume", SLIDER_ACTION, true, theme)
```

A tap reports `SLIDER_ACTION`. The gallery then stores the next percent. That
matches the documented Material slider deviation: Pulse GestureDetector is
tap-only.

The 25% step, which wraps from 100% back to 0%, is the gallery's own choice.
Flutter's `Slider` does something different. A tap moves the thumb to the tap
position. The semantic increase and decrease step is `_semanticActionUnit`:
`1 / divisions`, or else `_adjustmentUnit`, which is 0.1 on iOS/macOS and 0.05
on other platforms (`packages/flutter/lib/src/material/slider.dart`
`_RenderSlider._adjustmentUnit`). The Drawer on this page is drawn inline in
the Overview body, not opened from a hidden edge panel.

While the dialog is open, a gallery-level barrier (`GalleryApp.modal_open`)
absorbs taps on the page underneath. System back closes the dialog first. See
`docs/deviations.md`, "Gallery-specific substitutes", items 5–6.

## Cupertino

| Flutter | Pulse | Gallery |
| --- | --- | --- |
| `CupertinoThemeData` | `CupertinoThemeData.light()` / `dark()` | `/cupertino`, `/cupertino_kit` |
| `CupertinoPageScaffold` | `cupertino_page_scaffold` | `/cupertino` |
| `CupertinoNavigationBar` | `cupertino_navigation_bar` | `/cupertino` |
| `CupertinoButton` | `cupertino_button` | Back, Show Alert |
| `CupertinoSwitch` | `cupertino_switch` | `/cupertino` Wi-Fi |
| `CupertinoTabScaffold` / `TabBar` | `cupertino_tab_scaffold` / `cupertino_tab_bar` | `/cupertino_kit` |
| `CupertinoSlider` | `cupertino_slider` | Brightness stays `40%` after tap |
| `CupertinoTextField` | `cupertino_text_field` | placeholder `Name` |
| `CupertinoAlertDialog` | `cupertino_alert_dialog` | Delete item? / Cancel |

Cupertino builders added in T-047 (tests in `packages/pulse_cupertino/cupertino_tests.blood`):

| Flutter | Pulse |
| --- | --- |
| `CupertinoActionSheet` | `cupertino_action_sheet(title, message, actions, cancel, ...)` |
| `CupertinoPicker` | `cupertino_picker(items, selected, item_extent, height, theme)` |
| `CupertinoSegmentedControl` | `cupertino_segmented_control(segments, selected, theme)` |
| `CupertinoSlidingSegmentedControl` | `cupertino_sliding_segmented_control(segments, selected, theme)` |

`CupertinoSlider` ignores taps, matching
`packages/flutter/test/cupertino/slider_test.dart` ("Slider does not move when
tapped (LTR)"). The gallery test asserts the spoken value stays `40%`.

The alert dialog is placed inside the Settings tab column, not drawn as an
overlay. Back and tab taps stay blocked until Cancel. The `Name` field is
display-only and never takes focus.

## Engine, localization, testing, CLI

| Flutter | Pulse |
| --- | --- |
| `PlatformDispatcher.locale` | `PulseEngine.set_locale` / `dispatcher.locale()` |
| `platformBrightness` | `set_platform_brightness` |
| `WidgetsBinding.reassembleApplication` | `PulseEngine.reassemble` / `hot_reload` |
| `Locale`, RTL | `pulse_localizations.Locale`, `is_rtl` |
| `MaterialLocalizations` back/search | gallery Toggle Locale → `رجوع` / `بحث` |
| `WidgetTester.tap` / `pump` | `pulse_test.WidgetTester` |
| `flutter_driver` find/tap/scroll | `pulse_driver.DriverSession` |
| `flutter doctor/create/test/build/run` | `pulse doctor/create/test/build/run` |
| `flutter build macos` | `pulse build macos` → `build/macos/app` |

Hot reload in the gallery swaps a `HotReloadPatch` function pointer and keeps
the counter `StatefulHost` value. CLI hot reload rebuilds a resident worker
and restores `i64` state plus editor text (`docs/evidence/T-039.md`).

## Services (T-013, T-042)

| Flutter | Pulse |
| --- | --- |
| `StringCodec`, `BinaryCodec`, `JSONMessageCodec`, `JSONMethodCodec` | same names in `pulse_services` |
| `BasicMessageChannel`, `EventChannel` | `BasicMessageChannel`, `EventChannel` (listen/cancel + envelope decode) |
| `SystemChannels.platform` etc. | `SystemChannels.platform()`, `.restoration()`, `.navigation()`, `.lifecycle()`, `.key_event()`, `.system()` |
| `Clipboard.setData` / `getData` / `hasStrings` | `Clipboard.set_data(mut router, data)` / `get_data` / `has_strings` |
| `HapticFeedback.lightImpact` etc. | `HapticFeedback.light_impact` and siblings |
| `SystemChrome.setPreferredOrientations` etc. | `SystemChrome.set_preferred_orientations`, `set_enabled_system_ui_mode`, `set_system_ui_overlay_style` |
| `CachingAssetBundle` / `PlatformAssetBundle` | `MemoryAssetBundle` (`load`, `load_string`, `load_structured_json`, `evict`, `clear`), `PlatformAssetBundle` |
| `RestorationManager` / `RestorationBucket` | `RestorationManager` with bucket `read` / `write` / `claim_child` / `flush_data` |

Channels take the router explicitly because Blood handlers cannot capture
it. From "Clipboard.setData sets text" in
`packages/pulse_services/t042_tests.blood`:

```blood
match Clipboard.set_data(mut r, ClipboardData.new("Hello world")) {
    .Success(_) => assert true,
    _ => assert false,
}
// the platform channel receives method "Clipboard.setData" with {"text": "Hello world"}
```

## Web plugins (T-045)

| Flutter | Pulse |
| --- | --- |
| `HashUrlStrategy` / `PathUrlStrategy` | `pulse_web_plugins.HashUrlStrategy` / `PathUrlStrategy` |
| `setUrlStrategy` / `usePathUrlStrategy` | `UrlStrategyStore.set_url_strategy` / `use_path_url_strategy` |
| `PlatformLocation` / `BrowserPlatformLocation` | `PlatformLocation` struct (`PlatformLocation.test()`, `from_browser`) |
| `Registrar` / `PluginRegistry` | `Registrar`, `PluginRegistry.registrar_for` |
| `extractPathname`, `checkBaseHref` | `extract_pathname`, `check_base_href` |

`PathUrlStrategy.new(location, false)` fails when `base_href` is empty, as in
the test "PathUrlStrategy: validates base href". The JS counterparts
(`hashGetPath`, `pathGetPath`) in `embedders/pulse_web/web/pulse_host.js` are
checked by `node embedders/pulse_web/web/host_verify.js`.

## Widget previews (T-048)

| Flutter | Pulse |
| --- | --- |
| `@Preview(...)` annotation | `Preview.new()` with fields set, turned into a `PreviewBuilder` and registered explicitly in a `PreviewRegistry` |
| `MultiPreview` | `MultiPreview.new` / `transform` |
| previewer rendering | `PreviewHost.render` / `render_all` → `PreviewSnapshot` (RGBA8888 + semantics JSON) |
| previewer catalog | `catalog_json(...)` |
| golden comparison | `compare_golden` |

The test "Preview defaults match Flutter @Preview annotation" in
`packages/pulse_widget_previews/previews_tests.blood` pins the defaults.

## GPU rasterization (T-043)

| Flutter / Impeller | Pulse |
| --- | --- |
| Impeller Metal backend | `pulse_metal.MetalRasterizer.rasterize_display_list` / `rasterize_scene` |
| device query | `pulse_metal.is_available()`, `device_name()` |
| gradient / shadow contents | `pulse_metal.fill_linear_gradient`, `fill_radial_gradient`, `fill_box_shadow`; software twins `pulse_rasterizer.draw_linear_gradient`, `draw_radial_gradient`, `draw_box_shadow` |

Metal output is read back into a `pulse_rasterizer.Surface` and compared with
the software rasterizer by `GoldenDiff` ("GPU linear gradient matches software
GoldenDiff" in `embedders/pulse_metal`). There is no on-screen `CAMetalLayer`.

## Verification, parity and benchmarks

| Flutter | Pulse |
| --- | --- |
| `flutter test` reference behaviour | `reference/traces/generate_traces.sh --verify`: 9 JSON fixtures regenerated with the pinned Flutter SDK and compared byte for byte (T-004, T-040) |
| differential tests | `pulse_parity_tests` reads those fixtures; tolerances `1e-9`, physics `1e-6` (T-040) |
| `dev/benchmarks` microbenchmarks | `blood build pulse_benchmarks.main --release`, 6 checksummed kernels (T-035) |
| `integration_test` | `apps/gallery` walkthrough binary (T-028, T-044) |
| embedder C API host | `embedders/pulse_embedder_abi/verify_c_abi.sh` (T-025) |

`bash scripts/verify_full.sh` runs all of these (see
[release-workflow.md](release-workflow.md)).

## How to read a mapping from source

Each package `lib.blood` header lists the upstream files. Evidence files name
the Flutter test that the Blood test follows. When a Dart API is absent, it
is listed in [inventory.md](inventory.md) as missing or partial, or in
[deviations.md](deviations.md) when a Pulse substitute exists.
