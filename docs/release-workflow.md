# Pulse release workflow

This is the verified path from a clean tree to a host desktop artifact.
Commands were run on the founding Mac (Darwin 25.6.0) with Blood 0.0.24.
Pulse does not publish packages or upload store builds from this repository.

## 1. Confirm the pins

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood --version
# blood 0.0.24 (store vintage #e480e909)
git -C /opt/homebrew/share/flutter rev-parse HEAD
# 6655482ec06e547f90abf8ae7590466f4415978d
```

The Flutter tree is the behavioral oracle. Release artifacts must not link it.

## 2. Check, test, lint

Workspace gate used by CI-style verification:

```sh
bash scripts/verify.sh
```

Observed on this tree at T-049 (base `0e206bf`):

```text
blood 0.0.24 (store vintage #e480e909)
ok: check
ok listed=0 picked=1164 executed=1164 passed=1164 failed=0 skipped=0 refused=0
ok: built pulse_counter_app.main -> /tmp/pulse_verify_counter_bin
ok: built pulse_gallery_app.main -> /tmp/pulse_verify_gallery_bin
ok: built pulse_cli.main -> /tmp/pulse_verify_cli_bin
==> verify OK
```

`blood lint` exits 0. Advice-level findings (large Copy structs, bool flags,
unmarked Copy) do not fail the gate.

Ticket acceptance for the showcase:

```sh
blood check && blood test apps/gallery --show-output && \
  blood build pulse_gallery_app.main -o /tmp/pulse_t044_gallery && \
  /tmp/pulse_t044_gallery && blood lint
```

The gallery binary must print `steps=61 failed=0` and exit 0.

Counter headless gate:

```sh
blood test apps/counter --show-output
blood build pulse_counter_app.main -o /tmp/pulse_counter
/tmp/pulse_counter --headless-check
```

### Full-matrix gate

```sh
bash scripts/verify_full.sh
```

This runs `scripts/verify.sh` and then, in order: the C embedder ABI host
(`verify_c_abi.sh`), the Linux headless host plus GTK syntax/build check
(`verify_host.sh`), the Node web host check (`host_verify.js`), the CLI
resident hot-reload end-to-end test (`resident_test.sh`), the counter
`--headless-check`, the gallery walkthrough, the release benchmarks, and
`generate_traces.sh --verify` against the pinned Flutter SDK. Each stage must
print its own success line; an exit code of 0 without it fails the run. Build
products go to a temporary directory that is removed afterwards.

Observed on the founding Mac at T-049:

```text
blood tests:      picked=1164 executed=1164 passed=1164 failed=0
gallery:          steps=61 failed=0
trace fixtures:   9/9 byte-identical to Flutter 6655482ec06e547f90abf8ae7590466f4415978d
==> verify_full OK
```

The stage table and timings are in the [README](../README.md#full-matrix).
Full logs are in [evidence/T-049.md](evidence/T-049.md).

### Release benchmarks

```sh
blood build pulse_benchmarks.main --release -o /tmp/pulse_bench
/tmp/pulse_bench          # or --quick
```

Each of the 6 kernels prints one JSON line. The binary exits 1 if any
checksum differs from its expected value. One run at T-049:

```text
{"name":"bench_geometry_constraints", "iterations":10000, "total_us":63, "per_iter_ns":6, "checksum":1505000}
{"name":"bench_render_layout_paint", "iterations":100, "total_us":1222, "per_iter_ns":12229, "checksum":42150}
{"name":"bench_virtualized_listview_scroll", "iterations":500, "total_us":1529, "per_iter_ns":3059, "checksum":34982500}
{"name":"bench_software_rasterizer", "iterations":20, "total_us":6746, "per_iter_ns":337341, "checksum":10096064007578201316}
{"name":"bench_standard_codec", "iterations":1000, "total_us":189, "per_iter_ns":189, "checksum":156716}
{"name":"bench_semantics_diff", "iterations":200, "total_us":2256, "per_iter_ns":11282, "checksum":10200}
```

Timings vary between runs. Checksums must not.

## 3. Build the developer CLI

```sh
blood build pulse_cli.main -o /tmp/pulse
/tmp/pulse --version
/tmp/pulse doctor
/tmp/pulse devices
```

Observed:

```text
Pulse version: 0.1.0-bootstrap
Blood toolchain: blood 0.0.24 (store vintage #e480e909)

Pulse doctor

[✓] blood   blood 0.0.24 (store vintage #e480e909)
[✓] clang   Apple clang version 17.0.0 (clang-1700.6.3.2)
[✓] host OS   macos

Available devices:
  macos     (host desktop)
  headless  (headless test driver)
```

`pulse doctor` is informational and exits 0.

## 4. Scaffold and test an app

```sh
/tmp/pulse create /tmp/pulse_t044_create --name pulse_t044_demo
# Created Pulse app 'pulse_t044_demo' ...
#   package.blood, lib.blood, app_tests.blood
cd /tmp/pulse_t044_create && blood test --show-output
# picked=1 executed=1 passed=1
```

`pulse create` refuses to overwrite existing generated files unless
`--overwrite` is passed. Names must be Blood identifiers (`my-app` is
rejected).

## 5. Package a host desktop binary

```sh
/tmp/pulse build macos -o /tmp/pulse_t044_pkg/macos pulse_cli.main
```

Observed:

```text
ok: built pulse_cli.main -> /tmp/pulse_t044_pkg/macos/app
Built macos artifact in /tmp/pulse_t044_pkg/macos/app
```

Artifacts:

| File | Contents |
| --- | --- |
| `/tmp/pulse_t044_pkg/macos/app` | Runnable host executable |
| `/tmp/pulse_t044_pkg/macos/pulse_package.json` | `{"target":"macos","binary":"app"}` |

Default output directory without `-o` is `build/<target>/`. `--release`
forwards to `blood build --release`.

`pulse build --help`:

```text
Usage: pulse build [--release] [-o <out>] [macos|linux|windows|web|apk|bundle|ios] [entry]

Host desktop targets emit native executables. Web emits WASI when supported.
With a target, -o names the output directory (default build/<target>).
Mobile and cross-desktop packaging are unavailable.
```

On this Mac the host target is `macos`. `linux` and `windows` packaging
refuse because they are not the host.

## 6. Targets that must fail closed

These commands were executed and must not write a success manifest:

```sh
/tmp/pulse build apk -o /tmp/pulse_t044_pkg/apk pulse_cli.main
# pulse: no packager for apk on this host
# exit 2

/tmp/pulse build web -o /tmp/pulse_t044_pkg/web pulse_cli.main
# Apple Clang cannot target wasm32-wasip1
# exit 1
```

A missing or empty artifact also fails packaging (`pulse: missing or empty
build output`). Do not treat a non-zero packaging exit as a release.

## 7. Run and reload

Ordinary programs:

```sh
/tmp/pulse run --no-hot pulse_gallery_app.main
```

Resident hot reload (`pulse run --hot`, the default) expects an app that
serves `pulse_vm_service` on stdin/stdout and `build/pulse.sock`. The
end-to-end check is `sh tools/pulse_cli/resident_test.sh <pulse-cli>`, run
from the repository root (also part of `verify_full.sh`). Then:

```sh
/tmp/pulse reload
/tmp/pulse attach
/tmp/pulse inspect
```

Attach, inspect and reload must run from the same working directory as the
resident process. The gallery walkthrough uses in-process `HotReloadPatch`
rather than the CLI dylib path.

## 8. What a Pulse release is today

A releasable host build is:

1. `bash scripts/verify_full.sh` exit 0. This covers the pins,
   `scripts/verify.sh`, the C ABI, Linux and web host checks, CLI resident
   hot reload, the gallery walkthrough, counter `--headless-check`, release
   benchmarks and 9/9 Flutter trace fixtures.
2. `pulse build macos` produced a non-empty `app` and `pulse_package.json`

Still outside this workflow:

- Store-signed iOS/Android packages
- Linux/Windows artifacts built on those hosts (embedders exist; this Mac
  cannot produce those binaries)
- A successful `wasm32-wasip1` web artifact on Apple Clang, and a live
  browser run of `pulse_host.js`
- An on-screen Metal (`CAMetalLayer`) presenter; Metal is verified off-screen
- Publishing to a package registry
- Pixel-identical Flutter goldens for every screen

Record the Blood version, Flutter pin, `verify_full.sh` summary and packaging
manifest with any candidate binary. Differences from Flutter that affect
users are listed in [deviations.md](deviations.md).
