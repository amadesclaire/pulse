# Blood 0.0.24 Verified Quick Reference for Pulse Workers

Verified against `~/.blood/bin/blood` (`blood 0.0.24 (store vintage #e480e909)`) via `blood guide`, `blood guide std`, `blood guide language`, `blood guide ownership`, `blood guide effects`, `blood guide ffi`, `blood guide testing`, and `blood guide traps`.

**NEVER infer Blood syntax from Rust or Dart.** When unsure, run `blood guide <topic>` or `blood show <sym> --sig` or `blood map --sig std/<file>.blood`.

## Core Syntax Rules
- **No imports:** Reference items by full dot path (`pulse_foundation.Duration`, `std.f64.sqrt`), never `::`. Only `@prelude` items (`Vec`, `Option`, `Result`, `Map`, `Set`, `Eq`, `Ord`, `Hash`, `Show`, `Ordering`) are bare.
- **Comments:** `//` and `///` ONLY. No `/* */`.
- **Semicolons:** Omit `;` at end of statements.
- **Mutability:** `let x = 1` is mutable by default. **Do NOT write `let mut`.**
- **Parameters & call sites:**
  - `x: T` = read borrow
  - `mut x: T` = exclusive mutable borrow (call site must repeat `mut x`, except dot receiver `v.push(...)` which is automatic)
  - `move x: T` = takes ownership (call site must repeat `move x` unless passing a fresh expression)
- **Methods:** `pub fn Type.method(self_arg: Type, ...) -> Ret` (first param named freely, e.g. `o: Offset`, `mut s: Scheduler`).
- **Derives:** `@derive(Copy, Eq, Ord, Hash, Show)`. **NEVER** derive `Clone` (`.clone()` is built-in) and never `impl` structural traits (`std.Clone`, `std.Copy`, `Discard`).
- **Enums:** Use `.Variant` when type is known (`Option.Some(x)` or `.Some(x)`, `.None`). No bare `Some(x)` / `Ok(x)`.
- **No `as` casts:** Use `.to_u8()`, `.to_u64()`, `.to_i64()`, `.to_f64()`, `.to_f32()`.
- **No `dyn` trait objects, no associated types, no generic trait methods, no operator overloading for arithmetic:** Use tagged `enum`s, `<T: Trait>`, or `service`/`layer` effects; write explicit methods (`Offset.add`, `Duration.sub`, etc.).
- **Strings:** `"$name"` or `"${expr}"`; append with `s.push(t)` (no `+`).
- **Length:** `.len()` (method, never `.len` field).

## Common Stdlib APIs (Verified)
- **`std.f64`:** `INFINITY`, `NEG_INFINITY`, `NAN`, `PI`, `TAU`, `EPSILON`, `MAX`, `MIN`, `is_finite(x)`, `is_infinite(x)`, `is_nan(x)`, `abs(x)`, `sqrt(x)`, `floor(x)`, `ceil(x)`, `min(a, b)`, `max(a, b)`, `clamp(x, lo, hi)` (requires `lo <= hi`), `lerp(a, b, t)`, `hypot(x, y)`, `atan2(y, x)`, `sin(x)`, `cos(x)`, `pow(x, y)`, `exp(x)`, `ln(x)`, `copysign(x, y)`, `signum(x)`.
- **`Vec<T>`:** `Vec.new<T>()`, `Vec.with_capacity<T>(n)`, `.len()`, `.is_empty()`, `.push(move x)`, `.pop()` (fails `NotFound`), `.clear()`, `.get(i)` (clones, fails `NotFound`), `.get_view(i) -> Option<view T>`, `v[i]` (borrows/traps), `.truncate(n)`, `.retain(...)`, `.sort_by(...)`.
  - No `move v[i]`; use `std.Vec.replace(mut v, i, move x)` or `std.Vec.take(mut v, i)`.
- **`Map<K, V>`:** `Map.new<K, V>()`, `.insert(move k, move v)`, `.remove(k) -> Option<V>`, `.shift_remove(k) -> Option<V>`, `.contains(k)`, `.get(k)` (clones, fails `NotFound`), `.lookup(k) -> Option<V>`, `.get_view(k) -> Option<view V>`, `.keys_view()`.
- **Loops:**
  - `for i in 0..n { ... }`, `for x in xs { ... }`, `for x in mut xs { ... }`, `for x in move xs { ... }`
  - `while cond { ... }`
  - `loop (i: u64 = 0, acc: u64 = 0) { if i >= n { break acc }; continue(i + 1, acc + i) }`
- **Errors & Effects:**
  - `pub fn f(x: T) -> U needs { S } fails { E }`
  - `fail E.Variant` / `?` / `??` / `try { f()? } catch { E.Variant => ... }`
  - `defer cleanup(...)` / `errdefer ...`
- **Closures:** Inline closures work directly in calls (`xs.filter { x => ... }`). Stored function pointers (`fn(A) -> B`) cannot capture environment — for stateful callbacks/listeners in Pulse, use ID-keyed handlers or tagged action enums!

## FFI (C / Objective-C on macOS)
In `package.blood`:
```blood
Package {
    name: "pulse_macos_probe"
    version: "0.1.0"
    ffi: Ffi {
        symbols: ["pulse_macos_*"]
        macos: Link {
            c_sources: ["native/macos_host.m"]
            frameworks: ["Cocoa", "CoreGraphics", "CoreText", "QuartzCore"]
        }
    }
}
```
In Blood source:
```blood
extern service MacHost {
    fn pulse_macos_ping() -> i32 = "pulse_macos_ping"
}
```
- `@export("sym_name") pub fn callback(...) -> i32` exports a C-callable callback (no generics, no `fails`).
- Use `std.ffi.CStr`, `c"literal"`, `@ptr x: [T]`, `@repr(C)` structs.
- `provide { MacHost } { ... }` (or root `main` / test) wires the `extern service`.

## Testing & Verification Commands
```sh
export PATH="$HOME/.blood/bin:$PATH"
blood check
blood test [PACKAGE_OR_FILE] [-k FILTER] --show-output
blood lint
```
Put tests in sibling `*_tests.blood` files or inline `test "name" { assert ... }` blocks.
**CRITICAL FILENAME TRAP:** NEVER name a non-test library file `*_test.blood` or `*_tests.blood` (e.g., use `hit_testing.blood`, NEVER `hit_test.blood`)! Blood automatically puts `*_test.blood` / `*_tests.blood` files into a test-only batch that `blood test` loads but `blood build` EXCLUDES!
