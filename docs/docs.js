// Shared docs behaviors: responsive navbar popover, accessible tabs,
// invoker-command copy buttons, scroll-spy sidebar, and Pulse halftone art.
(() => {
  'use strict';

  // 1. Responsive navbar: switch between inline links and native popover
  //    based on actual measured fit (no brittle breakpoint).
  const header = document.querySelector('.site-header');
  const inner = header?.querySelector('.header-inner');
  const menu = header?.querySelector('#site-menu');
  const menuBtn = header?.querySelector('.menu-button');

  if (header && inner && menu && menuBtn) {
    const supportsPopover = Object.hasOwn(HTMLElement.prototype, 'popover');
    let lastWidth = 0;

    if (!supportsPopover) {
      menuBtn.addEventListener('click', () => {
        if (header.classList.contains('is-wide')) return;
        const open = menu.classList.toggle(':popover-open');
        menuBtn.setAttribute('aria-expanded', String(open));
      });
      document.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && menu.classList.contains(':popover-open')) {
          menu.classList.remove(':popover-open');
          menuBtn.setAttribute('aria-expanded', 'false');
          menuBtn.focus();
        }
      });
    }

    function syncNav() {
      const w = header.clientWidth;
      const wasWide = header.classList.contains('is-wide');
      if (!wasWide && w <= lastWidth && lastWidth > 0) return;
      lastWidth = w;

      const wasOpen = !wasWide && (
        supportsPopover
          ? menu.matches(':popover-open')
          : menu.classList.contains(':popover-open')
      );

      header.classList.add('is-measuring');
      header.classList.add('is-wide');
      menu.removeAttribute('popover');
      const fits = inner.scrollWidth <= inner.clientWidth + 1;

      if (!fits) {
        header.classList.remove('is-wide');
        menu.setAttribute('popover', 'auto');
        if (wasOpen) {
          if (supportsPopover) {
            try { menu.showPopover(); } catch {}
          } else {
            menu.classList.add(':popover-open');
          }
        }
      } else {
        menu.classList.remove(':popover-open');
      }

      requestAnimationFrame(() => header.classList.remove('is-measuring'));
    }

    const ro = new ResizeObserver(syncNav);
    ro.observe(header);
    ro.observe(menu);
    syncNav();
  }

  // 2. Copy button logic (Invoker Commands + click fallback + live region)
  const timers = new WeakMap();
  let lastMessage = '';

  function legacyCopy(text) {
    const previousFocus = document.activeElement;
    const field = Object.assign(document.createElement('textarea'), { value: text });
    field.setAttribute('readonly', '');
    field.style.cssText = 'position:fixed;inset-block-start:0;opacity:0';
    document.body.append(field);
    field.select();
    try {
      return document.execCommand('copy');
    } finally {
      field.remove();
      previousFocus?.focus?.({ preventScroll: true });
    }
  }

  function reportCopy(button, ok) {
    const tip = button.nextElementSibling;
    clearTimeout(timers.get(button));
    button.removeAttribute('data-copied');
    button.removeAttribute('data-failed');
    let message = ok ? 'Copied' : 'Copy failed';
    if (message === lastMessage) message += '\u00A0';
    lastMessage = message;
    if (tip) tip.textContent = '';
    void button.offsetWidth;
    button.setAttribute(ok ? 'data-copied' : 'data-failed', '');
    requestAnimationFrame(() => {
      if (tip) tip.textContent = message;
    });
    timers.set(button, setTimeout(() => {
      button.removeAttribute('data-copied');
      button.removeAttribute('data-failed');
      if (tip) tip.textContent = '';
    }, 1800));
  }

  function extractCopyText(target) {
    if (target.dataset.copyText) return target.dataset.copyText;
    // For tabbed demo panels, copy the active tabpanel's commands
    if (target.classList.contains('panel-body')) {
      const active = target.querySelector('[role="tabpanel"]:not([hidden])');
      if (active?.dataset.copy) return active.dataset.copy;
      return active ? active.innerText.trim() : '';
    }
    return target.innerText.trim();
  }

  async function runCopy(button, target) {
    const text = extractCopyText(target);
    if (!text) return;
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(text);
      } else if (!legacyCopy(text)) {
        throw new Error('Copy failed');
      }
      reportCopy(button, true);
    } catch {
      if (legacyCopy(text)) {
        reportCopy(button, true);
      } else {
        reportCopy(button, false);
      }
    }
  }

  if ('CommandEvent' in window) {
    document.addEventListener('command', (event) => {
      if (event.command === '--copy') {
        runCopy(event.source, event.target);
      }
    }, true);
  } else {
    document.addEventListener('click', (event) => {
      if (event.defaultPrevented) return;
      const button = event.target.closest('button[command="--copy"]');
      if (!button) return;
      const target = document.getElementById(button.getAttribute('commandfor'));
      if (target) runCopy(button, target);
    });
  }

  // Enhance article <pre> blocks with declarative copy buttons
  let snippetIndex = 0;
  document.querySelectorAll('article pre').forEach((pre) => {
    if (pre.closest('.snippet')) return;
    const id = pre.id || `code-snippet-${++snippetIndex}`;
    pre.id = id;
    const section = pre.closest('section');
    const heading = section?.querySelector('h2')?.textContent?.replace(/^\d+\s*/, '').trim();
    const label = heading ? `Copy ${heading} code` : 'Copy code';

    const wrap = document.createElement('div');
    wrap.className = 'snippet';

    const copyWrap = document.createElement('span');
    copyWrap.className = 'copy-wrap';

    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'copy';
    btn.setAttribute('command', '--copy');
    btn.setAttribute('commandfor', id);
    btn.setAttribute('aria-label', label);
    btn.textContent = 'Copy';

    const tip = document.createElement('span');
    tip.className = 'copy-tip';
    tip.setAttribute('role', 'status');

    copyWrap.append(btn, tip);
    pre.replaceWith(wrap);
    wrap.append(pre, copyWrap);
  });

  // 3. Accessible tabbed panels (roving tabindex + arrow keys + beforematch)
  document.querySelectorAll('.panel').forEach((panel) => {
    const tablist = panel.querySelector('[role="tablist"]');
    const tabs = [...panel.querySelectorAll('[role="tab"]')];
    const panels = [...panel.querySelectorAll('[role="tabpanel"]')];
    if (!tablist || !tabs.length || tabs.length !== panels.length) return;

    function selectTab(index, moveFocus = false) {
      tabs.forEach((tab, i) => {
        const on = i === index;
        tab.setAttribute('aria-selected', String(on));
        tab.tabIndex = on ? 0 : -1;
        tab.toggleAttribute('focusgroupstart', on);
      });
      panels.forEach((p, i) => {
        const on = i === index;
        if (on) {
          p.removeAttribute('hidden');
          p.tabIndex = 0;
        } else {
          p.hidden = 'until-found';
          p.removeAttribute('tabindex');
        }
      });
      tabs[index].scrollIntoView({ block: 'nearest', inline: 'nearest' });
      if (moveFocus) tabs[index].focus();
    }

    tabs.forEach((tab, i) => {
      tab.addEventListener('click', () => selectTab(i));
      tab.addEventListener('keydown', (e) => {
        let next = null;
        if (e.key === 'ArrowRight') next = (i + 1) % tabs.length;
        else if (e.key === 'ArrowLeft') next = (i - 1 + tabs.length) % tabs.length;
        else if (e.key === 'Home') next = 0;
        else if (e.key === 'End') next = tabs.length - 1;
        if (next !== null) {
          e.preventDefault();
          selectTab(next, true);
        }
      });
    });

    panels.forEach((p, i) => {
      p.addEventListener('beforematch', () => selectTab(i));
    });

    const initial = Math.max(0, tabs.findIndex((t) => t.getAttribute('aria-selected') === 'true'));
    selectTab(initial);
  });

  // 4. Scroll-spy on sticky "ON THIS PAGE" sidebar
  const tocLinks = [...document.querySelectorAll('aside nav[aria-label="On this page"] a')];
  if (tocLinks.length) {
    const targets = tocLinks.map((a) => document.querySelector(a.hash)).filter(Boolean);
    function track() {
      let active = tocLinks[0];
      for (let i = 0; i < targets.length; i++) {
        if (targets[i].getBoundingClientRect().top < 110) {
          active = tocLinks[i];
        }
      }
      tocLinks.forEach((l) => l.classList.toggle('current', l === active));
    }
    addEventListener('scroll', track, { passive: true });
    track();
  }

  // 5. Procedural Pulse Hero Canvas:
  //    3D-projected concentric pulse-ripple wave surfaces, screened into a
  //    crimson halftone dot field matching the Blood/clot visual family.
  const canvas = document.querySelector('canvas[data-art="pulse"]');
  if (canvas) {
    const ctx = canvas.getContext('2d');
    const W = canvas.width;
    const H = canvas.height;
    let seed = 419;
    function random() {
      seed = (seed * 16807) % 2147483647;
      return seed / 2147483647;
    }
    const tau = Math.PI * 2;

    // Ambient radial glow
    const glow = ctx.createRadialGradient(600, 450, 30, 600, 450, 500);
    glow.addColorStop(0, '#53000788');
    glow.addColorStop(1, '#39000200');
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, W, H);

    // Ambient red dust field
    for (let i = 0; i < 3800; i++) {
      const a = random() * tau;
      const r = Math.sqrt(random());
      ctx.fillStyle = `rgba(255,40,48,${(random() * (1 - r) * 1.2).toFixed(3)})`;
      ctx.fillRect(600 + 585 * r * Math.cos(a), 450 + 440 * r * Math.sin(a), 3, 3);
    }

    // Registration crosshairs
    for (const [x, y] of [[154, 279], [989, 170], [1071, 603], [337, 732], [604, 94], [94, 570]]) {
      ctx.fillStyle = '#ff454a';
      ctx.fillRect(x - 10, y - 1, 22, 2);
      ctx.fillRect(x - 1, y - 10, 2, 22);
    }

    // Project a 3D radial damped pulse wave (concentric ripples radiating from
    // a central crest) and screen its lighting into crimson halftone dots.
    function ripple(cx, cy, R, angle, tilt, freq, amp, step) {
      const c = Math.cos(angle), s = Math.sin(angle);
      const ct = Math.cos(tilt), st = Math.sin(tilt);
      const n = Math.ceil((R * 2.2) / step) + 6;
      const z = new Float32Array(n * n).fill(-4);
      const light = new Float32Array(n * n);

      function height(r) {
        // Smooth radial pulse wave fading to 0 at r = 1
        const env = Math.pow(Math.max(0, 1 - r * r), 1.35);
        return amp * Math.cos(freq * r) * env;
      }

      const rSteps = n * 2;
      for (let j = 0; j <= rSteps; j++) {
        const r = j / rSteps;
        const h = height(r);
        const eps = 0.001;
        const dh = (height(Math.min(1, r + eps)) - height(Math.max(0, r - eps))) / (2 * eps);
        const len = Math.hypot(1, dh);
        const count = Math.max(1, Math.ceil(6.5 * n * r));

        for (let k = 0; k < count; k++) {
          const a = (tau * k) / count;
          const u = Math.cos(a), v = Math.sin(a);
          const x = r * u;
          const y = r * v * ct - h * st;
          const d = r * v * st + h * ct;
          const ix = Math.round(n / 2 + ((x * c - y * s) * R) / step);
          const iy = Math.round(n / 2 + ((x * s + y * c) * R) / step);
          if (ix < 0 || ix >= n || iy < 0 || iy >= n) continue;
          const idx = iy * n + ix;
          if (d <= z[idx]) continue;
          z[idx] = d;

          // Surface normal of revolution z = height(r)
          const nx = (-dh * u) / len;
          const ny0 = (-dh * v) / len;
          const nz0 = 1 / len;
          const ny = ny0 * ct - nz0 * st;
          const nz = ny0 * st + nz0 * ct;

          const l = -0.44 * (nx * c - ny * s) - 0.68 * (nx * s + ny * c) + 0.58 * nz;
          const crest = Math.max(0, h / amp) * 0.22;
          light[idx] = 0.10 + 0.78 * Math.max(0, l) + 0.42 * Math.pow(1 - Math.abs(nz), 2.5) + crest + 0.12 * d;
        }
      }

      for (let i = 0; i < z.length; i++) {
        if (z[i] < -3) continue;
        const px = cx + (i % n - n / 2) * step;
        const py = cy + (Math.floor(i / n) - n / 2) * step;
        const b = Math.min(1, light[i] + (random() - 0.5) * 0.30);
        ctx.fillStyle = '#150608';
        ctx.fillRect(px, py, step, step);
        if (b < 0.05) continue;
        const r = Math.floor(118 + 137 * Math.min(1, b * 2.4));
        const g = Math.floor(8 + 60 * Math.pow(b, 3));
        const bl = Math.floor(15 + 55 * Math.pow(b, 3));
        ctx.fillStyle = `rgb(${r},${g},${bl})`;
        const w = step * (0.2 + 0.84 * Math.sqrt(b));
        ctx.fillRect(px + random() * 2.2, py + random() * 2.2, w, w);
      }
    }

    // Companion pulse ripples + hero central pulse wave
    ripple(228, 182, 96, 0.48, 0.96, 3.2 * Math.PI, 0.24, 4);
    ripple(962, 722, 128, -0.42, -0.92, 3.6 * Math.PI, 0.24, 4);
    ripple(594, 446, 368, -0.42, -0.82, 6.2 * Math.PI, 0.24, 5);
  }
})();
