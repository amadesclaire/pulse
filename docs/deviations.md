# Pulse deviations from Flutter

Pulse preserves Flutter's observable behavior where Blood 0.0.24 and the
current packages allow it. This file lists differences that a Flutter
developer will notice. Ticket evidence files keep the source lines and the
tests that pin each substitute.

Pinned reference: `flutter/flutter@6655482ec06e547f90abf8ae7590466f4415978d`.
Blood: `0.0.24 (store vintage #e480e909)`.

## Language and representation

Blood 0.0.24 has no GC, no `dyn` trait objects, no capturing stored closures,
and affine ownership. Pulse therefore uses arenas keyed by `NodeId`, tagged
enums instead of widget subclasses, and `action_id` tables instead of
closures. See [architecture.md](architecture.md).

| Flutter | Pulse | Example |
| --- | --- | --- |
| Heap widgets with identity | `WidgetNode` values in owner slabs | `stateful_host(COUNTER_STATE, COUNTER_TAG)` |
| `onPressed: () { ... }` | `action_id` + `TapHandler { on_tap: fn(i64) -> i64 }` | gallery counter increment |
| `State` of any type | `StatefulHost` state is `i64` | counter, checkbox, switches |
| `async` / `Future` | synchronous `fails { ... }` | image decode, CLI packaging |
| UTF-16 string offsets | UTF-8 byte offsets | `"héllo"` length 6 in Pulse, 5 in Dart |

Richer gallery state that does not fit in `i64` (TextField `str`, scroll
`f64`, slider percent) lives on `GalleryApp` and is painted by rebuilding
the tree.

## Framework

**Widgets (T-009, T-037).** `GestureDetector` is a render-object widget.
Unmount is immediate. `Text` is a leaf paragraph. Duplicate sibling keys fail
in all builds. `Expanded` / `Positioned` parent data is read only from the
direct child list, so a component that returns `Expanded` is rejected.
`Form` and `Overlay` are value models the app rebuilds. Opacity multiplies
draw colors; there is no `saveLayer`.

**Rendering and painting (T-008, T-034).** Display lists record rect/rrect
draws. Path, oval and `drawDRRect` fills are incomplete at the canvas layer.
`pulse_ui.Path` exists as a geometry object (gallery `/layout` uses
`get_bounds`) and is not yet the canvas path painter.

**Material / Cupertino (T-020, T-021, T-038).** Builders return surfaces.
Dialogs, drawers and snack bars have no route, barrier or animation of their
own. The gallery places the Material alert dialog in a `Stack` over the
scaffold, with no scrim painted. A gallery-level barrier takes the place of
`ModalBarrier` (see "Gallery-specific substitutes"). The Drawer is drawn inline
in the Overview body, not as a hidden panel that slides in. The Cupertino alert
dialog is a child of the Settings column, not an overlay. Material sliders
report a tap and the caller supplies the next value.
Cupertino sliders ignore taps, matching Flutter. Progress indicators are
static. Tab indicator width uses `label.len() * font_size`. Cupertino
`TextField` paints text and reports taps; IME stays on the Material gallery
field.

**Navigation (T-019, T-028).** `maybe_pop` refuses to pop the last route.
The gallery renders only the top route's tree. Covered-route `StatefulHost`
state resets on re-push. The list-route TextField is the exception: it lives
while `/list_and_input` stays in history.

**Scrolling and text input (T-022, T-023).** Gallery list scrolling uses
`ScrollController.apply_user_drag`. Focus is a flat registration list.
Clipboard is a caller-owned `str`. There is no `flutter/textinput` channel;
gallery IME enters through `ime_compose` / `ime_commit` after a focus check.
Tap-outside unfocus follows the macOS rule.

**Engine (T-027).** Platform callbacks are an ordered event log. Root
builders receive `AppContext`; `StatefulHost` builders cannot. Hot reload
swaps function pointers in one process, or rebuilds a CLI worker. Raster
surfaces use logical pixels; `device_pixel_ratio` does not scale the bitmap.
Lifecycle starts as `None` with frames enabled.

**Services (T-013).** Method error envelopes omit `stacktrace` on encode and
discard it on decode. `KeyEvent` stores a logical key only. Channel handlers
are synchronous.

**Localization (T-016).** Seven locales ship, including `en` and `ar`. The
gallery toggles those two and checks RTL plus `رجوع` / `بحث`.

## dart:ui (`pulse_ui`, T-041)

- Path combine is a flattened polygon boolean, not Skia `SkPathOps`.
- Path metrics flatten curves.
- Image decode supports PNG. JPEG, GIF, WebP and HEIC are absent.
- `Image` lifetime is explicit through `ImageStore`.
- Filters are CPU color math or recorded parameters.
- `PlatformUi` is a local snapshot, not an OS callback.

Gallery `/layout` shows Path bounds, `BlendMode.Multiply` of red over
green (`0xFF000000`), and `ColorFilter.saturation(0.0)` of the light theme
primary. It does not decode an image.

## Text, raster, compositor

`pulse_text` lays out spans with pinned Flutter fixtures (T-033). The
software rasterizer writes RGBA8888 and compares surfaces with `GoldenDiff`
(T-018). Gallery goldens compare Pulse screens to each other. There is no
pinned Flutter pixel golden for the gallery. `embedders/pulse_metal` is a
scaffold on this tree; inventory still lists Metal as planned.

## Tooling

**CLI (T-015, T-039).** Package names must be Blood identifiers.
`pulse doctor` always exits 0. `pulse devices` lists the host and
`headless`. There is no Dart isolate: hot reload rebuilds a native worker.
VM service transport is `build/pulse.sock`, not a Dart VM Service URI.

**Packaging.** On this Mac, `pulse build macos` writes a host executable.
`pulse build apk` prints `pulse: no packager for apk on this host` and exits
2. `pulse build web` fails because Apple Clang has no `wasm32` backend.

## Embedders and bridges

| Target | Status on this tree |
| --- | --- |
| macOS AppKit counter | Live window and `--headless-check` verified (T-010, T-036) |
| Gallery | Headless walkthrough only; no AppKit gallery window |
| iOS / Android | Host bridges and smoke apps; live device runtime untested on this Mac |
| Linux / Windows | Headless host checks; live window runtime untested on this Mac |
| Web | Wasm ABI + Canvas2D runner; temporary `native/slot.c` state slot |
| C embedder ABI | `@export` ABI verified with a clang host; temporary `native/store.c` |

Temporary C stores are partial. Replacement depends on Blood gaining mutable
module state or opaque ABI handles. The ABI tests keep the boundary visible.

## Gallery-specific substitutes

These are application choices on top of package deviations:

1. Theme and locale live on the engine dispatcher. Field text, scroll
   offset and the Material/Cupertino Kit widget state live on `GalleryApp`.
   The kit state is reset whenever its route is pushed (item 6).
2. `StatefulHost` builders pin the light theme because `fn(i64)` cannot read
   platform brightness. Scaffold chrome still follows the dispatcher.
3. Navigation calls `navigator.push` / `maybe_pop` and remounts the tree.
4. Material Kit dialogs use `pulse_widgets.stack` as a local overlay.
5. A modal barrier is emulated. `showDialog` pushes a `DialogRoute`, and its
   `ModalBarrier` (`packages/flutter/lib/src/widgets/modal_barrier.dart`)
   absorbs pointers aimed at the page underneath. In the gallery,
   `GalleryApp.modal_open()` is true while `/material_kit` or `/cupertino_kit`
   shows its dialog. During that time `tap_at` drops every tap except the
   dialog's own (`DIALOG_OK`, `CUP_DIALOG_CANCEL`) and does not report them, so
   the page's Back, tabs and tiles are inert. `navigate_back()` dismisses the
   dialog before popping the page, matching the dialog route being topmost.
   The filter acts on app-handled actions. The engine applies `StatefulHost`
   tap handlers before the filter runs, and no such handler is mounted on
   either kit route. Tapping the barrier itself does not dismiss the dialog
   (Flutter's default is `barrierDismissible: true`), because Pulse has no
   barrier widget to hit-test.
6. Route State is reset on push. A popped route's `State` objects are thrown
   away in Flutter. Pushing `/material_kit` again runs a fresh `initState`:
   Overview tab, "3 unread", "Saved" visible, Volume back to 25%, dialog
   closed. Pushing `/cupertino_kit` again opens on the Home tab with no alert
   and an empty `Name` controller. `GalleryApp.navigate` resets these fields
   because they live on `GalleryApp` and not in per-route `State`.
7. The Cupertino `Name` field (`cup_field`) is display-only. It paints its
   placeholder and reports `CUP_FIELD` taps, which the gallery does not act
   on. It never takes focus, keys or IME. Only the `/list_and_input` Material
   TextField is wired to `FocusManager`.

## Untested at documentation time

- Live gallery window, pointer-drag flings, obscured fields, DPR-scaled
  rasterization
- Successful web/wasm packaging on this Mac
- APK, AAB, iOS, Windows, and non-host Linux artifacts
- Flutter golden pixels for gallery screens
- OS-driven brightness and accessibility callbacks
- Full Material/Cupertino catalogs beyond the inventory tables
