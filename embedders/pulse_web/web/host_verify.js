// Node.js verification of embedders/pulse_web/web/pulse_host.js (T-045).
// Flutter counterparts @ 6655482ec06e547f90abf8ae7590466f4415978d:
//   engine/src/flutter/lib/web_ui/lib/ui_web/src/ui_web/navigation/url_strategy.dart
//   packages/flutter_web_plugins/test/navigation/url_strategy_test.dart
//   engine/src/flutter/lib/web_ui/lib/src/engine/pointer_binding.dart
//
// This harness loads pulse_host.js without a browser, checks URL-strategy
// helpers against the pinned Hash/Path rules, then boots a fake DOM + wasm
// ABI and asserts pointer, paint, and semantics-mirror behavior.

"use strict";

const fs = require("fs");
const path = require("path");
const vm = require("vm");

const hostPath = path.join(__dirname, "pulse_host.js");
let failed = 0;
let passed = 0;

function assert(cond, message) {
  if (!cond) {
    failed += 1;
    console.error("FAIL: " + message);
  } else {
    passed += 1;
  }
}

function assertEq(got, want, message) {
  if (got !== want) {
    failed += 1;
    console.error("FAIL: " + message + " got=" + JSON.stringify(got) + " want=" + JSON.stringify(want));
  } else {
    passed += 1;
  }
}

function loadHost(sandbox) {
  const source = fs.readFileSync(hostPath, "utf8");
  vm.runInNewContext(source, sandbox, { filename: "pulse_host.js" });
  return sandbox;
}

function makeClassList() {
  return { add() {}, remove() {} };
}

function makeElement(id) {
  const listeners = {};
  const el = {
    id: id,
    children: [],
    attributes: {},
    style: {},
    tabIndex: 0,
    textContent: "",
    width: 800,
    height: 600,
    classList: makeClassList(),
    setAttribute(name, value) {
      this.attributes[name] = String(value);
    },
    getAttribute(name) {
      return this.attributes[name];
    },
    addEventListener(type, fn) {
      if (!listeners[type]) {
        listeners[type] = [];
      }
      listeners[type].push(fn);
    },
    dispatch(type, ev) {
      const list = listeners[type] || [];
      for (const fn of list) {
        fn(ev);
      }
    },
    replaceChildren() {
      this.children = [];
    },
    appendChild(child) {
      this.children.push(child);
    },
    getBoundingClientRect() {
      return { left: 0, top: 0, width: 800, height: 600 };
    },
    setPointerCapture() {},
    getContext() {
      return {
        putImageData(image) {
          el.lastImage = image;
        },
      };
    },
  };
  return el;
}

function makeDocument() {
  const canvas = makeElement("pulse");
  const semantics = makeElement("semantics");
  const status = makeElement("status");
  return {
    canvas,
    semantics,
    status,
    getElementById(id) {
      if (id === "pulse") {
        return canvas;
      }
      if (id === "semantics") {
        return semantics;
      }
      if (id === "status") {
        return status;
      }
      return null;
    },
    createElement(tag) {
      return makeElement(tag);
    },
  };
}

function makeWasm(options) {
  const calls = [];
  let count = 0;
  const memory = new WebAssembly.Memory({ initial: 64 });
  const jsonFor = (n) =>
    JSON.stringify({
      nodes: [
        {
          id: 1,
          role: "button",
          is_button: true,
          label: "Increment",
          value: String(n),
          aria_label: "Increment " + n,
          rect: { left: 350, top: 280, right: 450, bottom: 334 },
        },
      ],
    });

  function writeBytes(ptr, bytes) {
    const view = new Uint8Array(memory.buffer, ptr, bytes.length);
    view.set(bytes);
    return bytes.length;
  }

  const exports = {
    memory,
    __wasm_call_ctors() {},
    blood_alloc(n) {
      return 1024;
    },
    blood_free() {},
    pulse_web_init(w, h) {
      calls.push(["init", w, h]);
      if (w === 0 || h === 0) {
        return -2;
      }
      count = 0;
      return 0;
    },
    pulse_web_pointer_event(phase, x, y, ts) {
      calls.push(["pointer", phase, x, y, ts]);
      if (phase === 2 && x === 400 && y === 307) {
        count += 1;
      }
      return 0;
    },
    pulse_web_pump_frame() {
      calls.push(["pump"]);
      return 1;
    },
    pulse_web_copy_rgba(ptr, cap) {
      const rgba = new Uint8Array(800 * 600 * 4);
      rgba[0] = 255;
      if (cap < rgba.length) {
        return rgba.length;
      }
      return writeBytes(ptr, rgba);
    },
    pulse_web_copy_semantics_json(ptr, cap) {
      const bytes = Buffer.from(jsonFor(count), "utf8");
      if (cap < bytes.length) {
        return bytes.length;
      }
      return writeBytes(ptr, bytes);
    },
  };

  return {
    calls,
    instance: { exports },
    missing: options && options.missing,
  };
}

async function main() {
  const syntax = require("child_process").spawnSync(process.execPath, ["--check", hostPath], {
    encoding: "utf8",
  });
  assertEq(syntax.status, 0, "node --check pulse_host.js");

  const document = makeDocument();
  const wasm = makeWasm();
  const rafQueue = [];
  const sandbox = {
    console,
    document,
    window: {},
    location: { pathname: "/", search: "", hash: "" },
    history: {
      entries: [{ state: null, url: "/" }],
      pushState(state, title, url) {
        this.entries.push({ state, url });
      },
      replaceState(state, title, url) {
        this.entries[this.entries.length - 1] = { state, url };
      },
    },
    performance: { now: () => 16 },
    requestAnimationFrame(fn) {
      rafQueue.push(fn);
      return rafQueue.length;
    },
    fetch: async (url) => {
      if (String(url).indexOf("pulse_web.wasm") === -1) {
        return { ok: false, status: 404 };
      }
      return {
        ok: true,
        status: 200,
        arrayBuffer: async () => new ArrayBuffer(8),
      };
    },
    WebAssembly: {
      Memory: WebAssembly.Memory,
      instantiateStreaming: async () => ({ instance: wasm.instance }),
      instantiate: async () => ({ instance: wasm.instance }),
    },
    ImageData: class ImageData {
      constructor(data, width, height) {
        this.data = data;
        this.width = width;
        this.height = height;
      }
    },
    Uint8Array,
    Uint8ClampedArray,
    TextDecoder,
    BigInt,
    Error,
    JSON,
    Math,
    module: { exports: {} },
    exports: {},
  };
  sandbox.globalThis = sandbox;
  sandbox.window = sandbox;

  loadHost(sandbox);
  const api = sandbox.module.exports;
  assert(api && typeof api.hashGetPath === "function", "pulse_host.js exports hashGetPath");
  assert(api && typeof api.hashPrepareExternalUrl === "function", "pulse_host.js exports hashPrepareExternalUrl");
  assert(api && typeof api.pathGetPath === "function", "pulse_host.js exports pathGetPath");
  assert(api && typeof api.pathPrepareExternalUrl === "function", "pulse_host.js exports pathPrepareExternalUrl");
  assert(api && typeof api.boot === "function", "pulse_host.js exports boot");

  if (api && api.hashGetPath) {
    assertEq(api.hashGetPath(""), "/", "empty hash is /");
    assertEq(api.hashGetPath("#"), "/", "bare # is /");
    assertEq(api.hashGetPath("#/"), "/", "#/ is /");
    assertEq(api.hashGetPath("#/foo"), "/foo", "#/foo is /foo");
    assertEq(api.hashGetPath("#foo"), "foo", "#foo keeps foo");
  }
  if (api && api.hashPrepareExternalUrl) {
    assertEq(api.hashPrepareExternalUrl("/", "", "/menu?foo=bar"), "/#/menu?foo=bar", "hash prepare /menu");
    assertEq(api.hashPrepareExternalUrl("/main", "", "/menu?foo=bar"), "/main#/menu?foo=bar", "hash prepare with pathname");
    assertEq(api.hashPrepareExternalUrl("/main", "?foo=bar", "/menu?foo=bar"), "/main?foo=bar#/menu?foo=bar", "hash prepare with search");
    assertEq(api.hashPrepareExternalUrl("/", "", "/"), "/", "home page omits /#/");
    assertEq(api.hashPrepareExternalUrl("/main", "?foo=bar", "/"), "/main?foo=bar", "home page keeps search");
  }
  if (api && api.pathGetPath) {
    assertEq(api.pathGetPath("", "", "", ""), "/", "empty pathname becomes /");
    assertEq(api.pathGetPath("foo", "", "", ""), "/foo", "path prepends slash");
    assertEq(api.pathGetPath("/foo/", "", "", "/foo"), "/", "base /foo/ + /foo/ is /");
    assertEq(api.pathGetPath("/foo", "", "", "/foo"), "/", "base /foo/ + /foo is /");
    assertEq(api.pathGetPath("/foo/bar", "?q=1", "#fragment=1", "/foo"), "/bar?q=1", "path omits hash by default");
    assertEq(api.pathGetPath("/foo/bar", "?q=1", "#fragment=1", "/foo", true), "/bar?q=1#fragment=1", "includeHash keeps fragment");
  }
  if (api && api.pathPrepareExternalUrl) {
    assertEq(api.pathPrepareExternalUrl("", "/foo"), "/foo/", "empty route becomes /foo/");
    assertEq(api.pathPrepareExternalUrl("/", "/foo"), "/foo/", "/ becomes /foo/");
    assertEq(api.pathPrepareExternalUrl("/bar", "/foo"), "/foo/bar", "/bar becomes /foo/bar");
    let threw = false;
    try {
      api.pathPrepareExternalUrl("foo", "/foo");
    } catch (err) {
      threw = true;
    }
    assert(threw, "path route without leading slash throws");
  }

  if (api && api.boot) {
    await api.boot();
    assertEq(document.status.textContent, "Pulse web host running", "boot sets running status");
    assert(wasm.calls.some((c) => c[0] === "init" && c[1] === 800 && c[2] === 600), "boot calls pulse_web_init(800,600)");
    assert(rafQueue.length > 0, "boot schedules requestAnimationFrame");
    rafQueue.shift()(32);
    assert(document.canvas.lastImage && document.canvas.lastImage.width === 800, "first frame paints 800px ImageData");
    assert(document.semantics.children.length === 1, "semantics mirror creates one button");
    assertEq(document.semantics.children[0].getAttribute("role"), "button", "mirrored node is role=button");
    assertEq(document.semantics.children[0].getAttribute("aria-label"), "Increment 0", "aria-label joins label and value");

    document.canvas.dispatch("pointerdown", {
      pointerId: 1,
      clientX: 400,
      clientY: 307,
      timeStamp: 1,
    });
    document.canvas.dispatch("pointerup", {
      pointerId: 1,
      clientX: 400,
      clientY: 307,
      timeStamp: 2,
    });
    const phases = wasm.calls.filter((c) => c[0] === "pointer").map((c) => c[1]);
    assert(phases.indexOf(0) !== -1 && phases.indexOf(2) !== -1, "canvas pointerdown/up reach the ABI");
    rafQueue.shift()(40);
    assertEq(document.semantics.children[0].getAttribute("aria-label"), "Increment 1", "canvas tap increments the counter");

    document.semantics.children[0].dispatch("click", { preventDefault() {} });
    rafQueue.shift()(48);
    assertEq(document.semantics.children[0].getAttribute("aria-label"), "Increment 2", "semantics click taps the button");
  }

  const missingDoc = makeDocument();
  const missingSandbox = Object.assign({}, sandbox, {
    document: missingDoc,
    fetch: async () => ({ ok: false, status: 404 }),
    module: { exports: {} },
    requestAnimationFrame() {
      return 1;
    },
  });
  missingSandbox.globalThis = missingSandbox;
  missingSandbox.window = missingSandbox;
  loadHost(missingSandbox);
  if (missingSandbox.module.exports && missingSandbox.module.exports.boot) {
    await missingSandbox.module.exports.boot();
    assert(
      String(missingDoc.status.textContent).indexOf("missing pulse_web.wasm") !== -1,
      "missing wasm reports status",
    );
  }

  if (failed > 0) {
    console.error("host_verify: " + passed + " passed, " + failed + " failed");
    process.exit(1);
  }
  console.log("host_verify: " + passed + " passed, 0 failed");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
