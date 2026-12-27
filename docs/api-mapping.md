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
| `pulse_rendering` | `rendering` | T-008, T-037 |
| `pulse_semantics` | `semantics` | T-007 |
| `pulse_services` | `services` codecs, channels, keyboard, text editing | T-013 |
| `pulse_widgets` | `widgets` framework and basic widgets | T-009, T-037 |
| `pulse_navigation` | `widgets/navigator.dart` | T-019 |
| `pulse_scrolling` | `widgets` scrollable / sliver / ListView | T-022 |
| `pulse_text_input` | `widgets` focus / editable text | T-023 |
| `pulse_material` | `material` | T-020, T-038 |
| `pulse_cupertino` | `cupertino` | T-021, T-038 |
| `pulse_localizations` | `flutter_localizations` | T-016 |
| `pulse_text` | `txt` / `TextPainter` | T-033 |
| `pulse_ui` | remaining `dart:ui` Path, Image, filters | T-041 |
| `pulse_compositor` | engine `flow` | T-014 |
| `pulse_rasterizer` | software raster / goldens | T-018 |
| `pulse_engine` | engine shell, `PlatformDispatcher` | T-027 |
| `pulse_test` | `flutter_test` | T-017 |
| `pulse_driver` | `flutter_driver` | T-039 |
| `tools/pulse_cli` | `flutter_tools` | T-015, T-039 |
| `tools/pulse_vm_service` | VM service / inspector | T-039 |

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

## How to read a mapping from source

Each package `lib.blood` header lists the upstream files. Evidence files name
the Flutter test that the Blood test follows. When a Dart API is absent, it
is listed in [inventory.md](inventory.md) as missing or partial, or in
[deviations.md](deviations.md) when a Pulse substitute exists.
