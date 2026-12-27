// Browser runner for the T-024 Pulse WebAssembly embedder.
// Loads pulse_web.wasm, paints the RGBA8888 buffer to Canvas2D ImageData,
// forwards PointerEvents, pumps frames on requestAnimationFrame, and mirrors
// the semantics JSON into accessible DOM buttons.
// Flutter counterpart: engine/src/flutter/lib/web_ui/lib/src/engine/pointer_binding.dart
// and semantics/tappable.dart @ 6655482ec06e547f90abf8ae7590466f4415978d.
//
// Wasm load assumptions (unverified on this host: Apple Clang has no wasm32
// backend and wasm-ld is absent):
//   blood guide ffi lists `--export-memory` as a wasm ld_flags value; this
//   toolchain rejects `blood build --export-memory` as an unknown flag.
//   instantiateStreaming(response, {}) needs blood_alloc / blood_free / memory
//   from the module; slot.c is linked into the same module, so an empty import
//   object may suffice. Neither assumption was executed here.

(function () {
  const WIDTH = 800;
  const HEIGHT = 600;
  const canvas = document.getElementById("pulse");
  const semanticsRoot = document.getElementById("semantics");
  const status = document.getElementById("status");
  const ctx = canvas.getContext("2d");
  let hostExports = null;

  function setStatus(text) {
    status.textContent = text;
  }

  function wasmExports(instance) {
    const e = instance.exports;
    if (typeof e.__wasm_call_ctors === "function") {
      e.__wasm_call_ctors();
    }
    return e;
  }

  function alloc(e, n) {
    const ptr = e.blood_alloc(n, 16) >>> 0;
    if (ptr === 0) {
      throw new Error("blood_alloc failed for " + n + " bytes");
    }
    return ptr;
  }

  function copyOut(e, fn, capHint) {
    let cap = capHint;
    for (;;) {
      const ptr = alloc(e, cap);
      const needed = fn(ptr, cap) | 0;
      if (needed < 0) {
        e.blood_free(ptr, cap);
        throw new Error("copy failed: " + needed);
      }
      if (needed > cap) {
        e.blood_free(ptr, cap);
        cap = needed;
        continue;
      }
      const bytes = new Uint8Array(e.memory.buffer, ptr, needed).slice();
      e.blood_free(ptr, cap);
      return bytes;
    }
  }

  function paint(e) {
    const rgbaLen = WIDTH * HEIGHT * 4;
    const bytes = copyOut(e, e.pulse_web_copy_rgba, rgbaLen);
    const image = new ImageData(new Uint8ClampedArray(bytes.buffer), WIDTH, HEIGHT);
    ctx.putImageData(image, 0, 0);
  }

  function sendTapAt(e, x, y) {
    const ts = BigInt(Math.round(performance.now() * 1000));
    e.pulse_web_pointer_event(0, x, y, ts);
    e.pulse_web_pointer_event(2, x, y, ts + 1n);
  }

  function buttonCenter(node) {
    const r = node.rect || {};
    const left = r.left || 0;
    const top = r.top || 0;
    const right = r.right || 0;
    const bottom = r.bottom || 0;
    return {
      x: (left + right) / 2,
      y: (top + bottom) / 2,
    };
  }

  function mirrorSemantics(e) {
    const bytes = copyOut(e, e.pulse_web_copy_semantics_json, 256);
    const json = new TextDecoder().decode(bytes);
    let snap;
    try {
      snap = JSON.parse(json);
    } catch (err) {
      setStatus("semantics JSON parse failed");
      return;
    }
    semanticsRoot.replaceChildren();
    const nodes = snap.nodes || [];
    for (const node of nodes) {
      if (node.role !== "button" && !node.is_button) {
        continue;
      }
      const el = document.createElement("div");
      el.setAttribute("role", "button");
      el.setAttribute("aria-label", node.aria_label || node.label || "");
      el.tabIndex = 0;
      const r = node.rect || {};
      el.style.left = (r.left || 0) + "px";
      el.style.top = (r.top || 0) + "px";
      el.style.width = Math.max(0, (r.right || 0) - (r.left || 0)) + "px";
      el.style.height = Math.max(0, (r.bottom || 0) - (r.top || 0)) + "px";
      const center = buttonCenter(node);
      const activate = (ev) => {
        if (ev) {
          ev.preventDefault();
        }
        if (!hostExports) {
          return;
        }
        sendTapAt(hostExports, center.x, center.y);
      };
      el.addEventListener("click", activate);
      el.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") {
          activate(ev);
        }
      });
      semanticsRoot.appendChild(el);
    }
  }

  function canvasPoint(ev) {
    const rect = canvas.getBoundingClientRect();
    const scaleX = canvas.width / rect.width;
    const scaleY = canvas.height / rect.height;
    return {
      x: (ev.clientX - rect.left) * scaleX,
      y: (ev.clientY - rect.top) * scaleY,
    };
  }

  function bindPointer(e) {
    const send = (phase, ev) => {
      const p = canvasPoint(ev);
      const ts = Math.round(ev.timeStamp * 1000);
      e.pulse_web_pointer_event(phase, p.x, p.y, BigInt(ts));
    };
    canvas.addEventListener("pointerdown", (ev) => {
      canvas.setPointerCapture(ev.pointerId);
      send(0, ev);
    });
    canvas.addEventListener("pointermove", (ev) => send(1, ev));
    canvas.addEventListener("pointerup", (ev) => send(2, ev));
    canvas.addEventListener("pointercancel", (ev) => send(3, ev));
  }

  async function boot() {
    const response = await fetch("pulse_web.wasm");
    if (!response.ok) {
      throw new Error("missing pulse_web.wasm (" + response.status + ")");
    }
    const { instance } = await WebAssembly.instantiateStreaming(response, {});
    const e = wasmExports(instance);
    if (!e.memory) {
      throw new Error("pulse_web.wasm did not export memory");
    }
    hostExports = e;
    const rc = e.pulse_web_init(WIDTH, HEIGHT) | 0;
    if (rc !== 0) {
      throw new Error("pulse_web_init failed: " + rc);
    }
    bindPointer(e);
    let last = performance.now();
    const tick = (now) => {
      const dtUs = Math.round((now - last) * 1000);
      last = now;
      const painted = e.pulse_web_pump_frame(BigInt(dtUs)) | 0;
      if (painted === 1) {
        paint(e);
        mirrorSemantics(e);
      }
      requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
    setStatus("Pulse web host running");
  }

  boot().catch((err) => {
    setStatus(String(err && err.message ? err.message : err));
  });
})();
