# Pulse

Pulse is an independent port of Flutter written in [Blood](https://blood-lang.org).
A developer can install the Blood toolchain, write an app in Blood, run it,
inspect it, change it, test it, and package a host desktop binary.

Pulse reproduces Flutter's observable behavior against a pinned Flutter
checkout. It is not a Dart transpiler and it does not embed the Flutter engine.

| Pin | Value |
| --- | --- |
| Flutter reference | `flutter/flutter` `6655482ec06e547f90abf8ae7590466f4415978d` (tag `3.47.1`, from `git tag --points-at`) |
| Flutter engine sync | `5d531788691ec3404cac0cee66ead4007b177363` |
| Blood toolchain | `blood 0.0.24 (store vintage #e480e909)` |
| Pulse version | `0.1.0-bootstrap` (`pulse_foundation.pulse_version()`) |

The Flutter checkout used as the executable oracle on the founding Mac is
`/opt/homebrew/share/flutter`. It is read-only and is never linked into Pulse.

## Requirements

- Blood 0.0.24 on `PATH` (`~/.blood/bin/blood` on the founding Mac)
- A C/Clang compiler (Apple Clang 17 was used for the commands below)
- macOS for the live AppKit counter window and the Metal GPU tests; other
  hosts can still run the headless tests
- Node.js for the web host check (v24.12.0 was used)
- For `scripts/verify_full.sh` only: the pinned Flutter SDK at
  `/opt/homebrew/share/flutter`, used to regenerate the reference fixtures

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood --version
# blood 0.0.24 (store vintage #e480e909)
git -C /opt/homebrew/share/flutter rev-parse HEAD
# 6655482ec06e547f90abf8ae7590466f4415978d
```

## Verify the workspace

From the repository root:

```sh
export PATH="$HOME/.blood/bin:$PATH"
bash scripts/verify.sh
```

`scripts/verify.sh` runs `blood --version`, `blood check`, `blood test`, smoke
builds of `pulse_counter_app`, `pulse_gallery_app` and `pulse_cli`, then
`blood lint`. On this tree (T-049) it reported
`picked=1164 executed=1164 passed=1164 failed=0` and `verify OK`. `blood lint`
exits 0; remaining findings are advice-level.

### Full matrix

```sh
bash scripts/verify_full.sh
```

`scripts/verify_full.sh` is the release gate. It runs `scripts/verify.sh`,
then each host and integration check below, and checks each one's own
success line, not only its exit code. It stops at the first failure and
prints the tail of that stage's log.

| Stage | Command it runs | Must show |
| --- | --- | --- |
| `pins` | `blood --version`, `git -C /opt/homebrew/share/flutter rev-parse HEAD` | `blood 0.0.24`, `6655482e…` |
| `workspace` | `scripts/verify.sh` | `failed=0 skipped=0 refused=0`, `verify OK` |
| `c-abi` | `embedders/pulse_embedder_abi/verify_c_abi.sh` | `C ABI VERIFY OK`, no `FAIL` lines |
| `linux-host` | `embedders/pulse_linux/native/verify_host.sh` | headless host run, GTK build or stub syntax check, `== verify OK` |
| `web-host` | `node embedders/pulse_web/web/host_verify.js` | `N passed, 0 failed` |
| `cli-resident` | `tools/pulse_cli/resident_test.sh` with a freshly built CLI | attach, tap, reload, edit, bad reload, exit |
| `counter` | `pulse_counter_app --headless-check` | exit 0 (`frame=3 … AX=2`) |
| `gallery` | `pulse_gallery_app` | `steps=61 failed=0` |
| `benchmarks` | `pulse_benchmarks` built with `--release` | 6 checksummed kernels |
| `traces` | `reference/traces/generate_traces.sh --verify` | `All 9 fixtures match byte-for-byte` |

Observed on the founding Mac (2026-12-27, base `0e206bf`):

```text
pins          ok     0s
workspace     ok    72s
c-abi         ok     1s
linux-host    ok     0s
web-host      ok     0s
cli-resident  ok     4s
counter       ok     1s
gallery       ok     1s
benchmarks    ok     0s
traces        ok     4s
blood tests:      picked=1164 executed=1164 passed=1164 failed=0
gallery:          steps=61 failed=0
trace fixtures:   9/9 byte-identical to Flutter 6655482ec06e547f90abf8ae7590466f4415978d
==> verify_full OK
```

Set `PULSE_VERIFY_LOG_DIR=/some/dir` to keep every stage log. Linux GTK,
Windows, iOS, Android and browser runs are not part of this matrix and stay
untested on this host.

The same checks without the script:

```sh
blood check
blood test
blood lint
```

## Run the gallery showcase

`apps/gallery` is the full-stack sample. One `GalleryApp` drives
`pulse_engine.PulseEngine` through Material, Cupertino, navigation, scrolling,
text input, localization, layout widgets, `dart:ui` Path/BlendMode/ColorFilter,
software rasterization and hot reload.

```sh
blood test apps/gallery --show-output
blood build pulse_gallery_app.main -o /tmp/pulse_gallery
/tmp/pulse_gallery
```

The compiled binary prints `Pulse Gallery walkthrough` with `steps=61 failed=0`
and exits 0. Routes:

| Route | What it exercises |
| --- | --- |
| `/` | Material 3 home, theme toggle, navigation |
| `/counter` | Counter, checkbox, switch, FAB, hot reload |
| `/cupertino` | Cupertino page scaffold, button, switch |
| `/list_and_input` | 10,000-row virtualized list, TextField, IME, en/ar RTL |
| `/material_kit` | TabBar, ListTile, progress, SnackBar, Drawer, Slider, AlertDialog |
| `/cupertino_kit` | TabScaffold, inert Slider, TextField, AlertDialog |
| `/layout` | Stack/Positioned, Opacity, ClipRect, Transform.translate, Path bounds, BlendMode.Multiply, ColorFilter.saturation |

## Run the macOS counter

```sh
blood test apps/counter --show-output
blood build pulse_counter_app.main -o /tmp/pulse_counter
/tmp/pulse_counter --headless-check
```

`--headless-check` walks the pinned Flutter counter fixture: pointer down/up,
hit test, tap, `setState`, frame, raster hash and accessibility value. Run the
binary with no arguments for the AppKit window.

## Pulse CLI

```sh
blood build pulse_cli.main -o /tmp/pulse
/tmp/pulse --help
/tmp/pulse --version
/tmp/pulse doctor
/tmp/pulse devices
```

Observed `--version`:

```text
Pulse version: 0.1.0-bootstrap
Blood toolchain: blood 0.0.24 (store vintage #e480e909)
```

Scaffold a new app (the generated tests pass with `blood test` in that directory):

```sh
/tmp/pulse create /tmp/my_pulse_app --name my_pulse_app
```

Package a host macOS binary:

```sh
/tmp/pulse build macos -o /tmp/pulse_pkg/macos pulse_cli.main
# writes /tmp/pulse_pkg/macos/app and pulse_package.json
```

See [docs/release-workflow.md](docs/release-workflow.md) for packaging targets
that succeed or refuse on this host.

## Repository layout

| Path | Role |
| --- | --- |
| `packages/pulse_*` | Framework, `dart:ui` equivalents, engine, text, driver |
| `embedders/` | macOS, iOS, Android, Linux, Windows, web, C ABI, Metal GPU rasterizer |
| `apps/counter` | Milestone 1 macOS counter |
| `apps/gallery` | Full-stack showcase and headless walkthrough |
| `packages/pulse_web_plugins` | URL strategies, `PlatformLocation`, plugin registry |
| `packages/pulse_widget_previews` | `@Preview` equivalent: registry, snapshots, catalog JSON |
| `packages/pulse_benchmarks` | Release-mode microbenchmarks |
| `packages/pulse_parity_tests` | Differential tests against the pinned Flutter fixtures |
| `tools/pulse_cli` | `doctor`, `create`, `test`, `build`, `run`, hot reload |
| `tools/pulse_vm_service` | Inspector / driver JSON-RPC subset |
| `reference/traces` | Pinned Flutter JSON fixtures (9) and their generator |
| `scripts/` | `verify.sh` workspace gate, `verify_full.sh` full matrix |
| `docs/` | Architecture, inventory, API mapping, deviations, evidence |

## Documentation

- [docs/architecture.md](docs/architecture.md) — Blood representation choices and milestone plan
- [docs/inventory.md](docs/inventory.md) — upstream coverage by package and platform
- [docs/api-mapping.md](docs/api-mapping.md) — Flutter/Dart symbols mapped to Pulse
- [docs/deviations.md](docs/deviations.md) — unavoidable differences, with examples
- [docs/release-workflow.md](docs/release-workflow.md) — check, test, package, refuse
- [docs/blood-0.0.24-reference.md](docs/blood-0.0.24-reference.md) — Blood syntax used by Pulse
- [docs/evidence/](docs/evidence/) — per-ticket verification records
- [AGENTS.md](AGENTS.md) — project brief and session rules

Flutter's own API samples live in `examples/api` of the pinned checkout. Pulse
keeps runnable Blood samples in `apps/gallery` and in each package's
`*_tests.blood` file. [docs/api-mapping.md](docs/api-mapping.md) names the
gallery route that exercises each mapped widget.

## Coverage status

`docs/inventory.md` is the coverage ledger. Framework foundations, Material 3
and Cupertino subsets (including the T-047 additions), layout widgets
(Wrap, grids, FittedBox, Hero, Draggable), scrolling, text input, navigation,
localization, services (assets, clipboard, haptics, chrome, restoration), the
software and Metal rasterizers, `pulse_ui` Path/Image/filters, web plugins,
widget previews, the developer CLI, and the platform embedder bridges are
implemented to the status recorded there. Still open: live device runs
outside macOS, an on-screen Metal layer, Flutter/Impeller pixel goldens, and a
published Pulse SDK archive. The temporary C state stores
(`embedders/pulse_web/native/slot.c`, `embedders/pulse_embedder_abi/native/store.c`)
are marked partial.

## License and attribution

Pulse adapts Flutter sources under the BSD 3-Clause license. The copyright
notice and disclaimer are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
Copies of the license are uneven. 18 of the 29 `packages/pulse_*` directories ship a
`LICENSE.flutter` file. The other 11 do not: `pulse_benchmarks`, `pulse_compositor`,
`pulse_display_list`, `pulse_foundation`, `pulse_geometry`, `pulse_gestures`,
`pulse_localizations`, `pulse_painting`, `pulse_semantics`, `pulse_services` and
`pulse_text`. Several of these are direct ports, for example
`pulse_gestures/arena.blood` from `packages/flutter/lib/src/gestures/arena.dart`.
Until each one carries its own copy, the repository-level
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) covers them. Adding the
missing files is tracked as a coordinator follow-up, because those paths are
outside T-044 and T-049.
