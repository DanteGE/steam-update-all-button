// Steam Update All Button
// https://github.com/DanteGE/steam-update-all-button
//
// Adds a button to Steam's Downloads page, directly left of the settings (gear) button, with the
// same size and look. One click moves everything from "Scheduled" and "Not queued" to the end of
// the download queue (just like drag & drop, so the running download is not interrupted) and
// resumes downloads if they are paused.
//
// Loaded into Steam's "SharedJSContext" by SteamUpdateAllButton.ps1 via the Chrome DevTools
// Protocol. Idempotent: loading it again is harmless, a higher VERSION replaces the old one.
(() => {
  const VERSION = 7;
  const KEY = '__steamUpdateAllButton';
  const BTN_ID = 'steam-update-all-button';
  const TIP_ID = 'steam-update-all-tooltip';

  // Fast path: CSS class of the gear's wrapper (Steam client, December 2026). Valve may rename it
  // with client updates; the gear is then found by what it does (opens steam://settings/downloads).
  const SETTINGS_WRAPPER_CLASS = 'QYmNDIL-cJk-';
  const SETTINGS_SELECTOR = `.${SETTINGS_WRAPPER_CLASS}:not(#${BTN_ID})`;
  const SETTINGS_URL = 'steam://settings/downloads';
  const SCHEDULED_SECTION_TOKEN = '#Downloads_Section_Scheduled';
  const GAP_PX = 8;

  const STRINGS = {
    en: {
      start1: 'Start 1 pending update',
      startN: (n) => `Start all ${n} pending updates`,
      busy: 'Queueing updates …',
      resume: 'Resume downloads',
      none: 'No pending updates',
      done0: 'Downloads resumed',
      done1: '1 update queued',
      doneN: (n) => `${n} updates queued`,
      error: (n) => `Error after ${n} queued updates`,
    },
    de: {
      start1: '1 wartendes Update starten',
      startN: (n) => `Alle ${n} wartenden Updates starten`,
      busy: 'Updates werden eingereiht …',
      resume: 'Downloads fortsetzen',
      none: 'Keine wartenden Updates',
      done0: 'Downloads fortgesetzt',
      done1: '1 Update eingereiht',
      doneN: (n) => `${n} Updates eingereiht`,
      error: (n) => `Fehler nach ${n} eingereihten Updates`,
    },
  };
  const steamLanguage = new URLSearchParams(location.search).get('LANGUAGE') || '';
  const T = steamLanguage.toLowerCase() === 'german' ? STRINGS.de : STRINGS.en;

  // Steam's own download icon.
  const ICON_DOWNLOAD =
    '<svg xmlns="http://www.w3.org/2000/svg" class="SVGIcon_Button SVGIcon_Download" viewBox="0 0 36 36" fill="none">' +
    '<path fill-rule="evenodd" clip-rule="evenodd" d="M29 23V27H7V23H2V32H34V23H29Z" fill="currentColor"/>' +
    '<svg x="0" y="0" width="32" height="25"><path d="M20 14.1716L24.5858 9.58578L27.4142 12.4142L18 21.8284L8.58582 12.4142L11.4142 9.58578L16 14.1715V2H20V14.1716Z" fill="currentColor"/></svg>' +
    '</svg>';
  const ICON_DONE =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 36 36" fill="none">' +
    '<path d="M14 24.2 6.8 17l-2.8 2.8 10 10 18-18-2.8-2.8z" fill="currentColor"/></svg>';

  const prev = window[KEY];
  if (prev && prev.version === VERSION) return 'already-active';
  if (prev && typeof prev.stop === 'function') prev.stop();

  if (!window.SteamClient?.Downloads || !window.downloadsStore || !window.g_PopupManager) {
    return 'steam-ui-not-ready';
  }

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  let busy = false;
  let doneUntil = 0;
  let lastResult = '';

  // ------------------------------------------------------------------ download queue

  function pending() {
    const ds = window.downloadsStore;
    let list = [];
    try { list = list.concat(ds.ScheduledTransfers || []); } catch { /* ignore */ }
    try { list = list.concat(ds.UnqueuedTransfers || []); } catch { /* ignore */ }
    return list;
  }

  async function startAll() {
    if (busy) return 0;
    const ds = window.downloadsStore;
    const rc = ds.CurrentViewingRemoteClientID;
    // Same order as Steam shows them: "Scheduled" (earliest first), then "Not queued".
    // Steam does not know the update size before an update starts, so no size sorting.
    const todo = pending().slice();
    busy = true;
    tick();
    let n = 0;
    try {
      let index = ds.QueuedTransfers.length; // index 0 is the running download: append at the end
      for (const it of todo) {
        // The same call Steam uses when an item is dragged into the queue.
        SteamClient.Downloads.SetQueueIndex(it.appid, index++, rc);
        n++;
        await sleep(120);
      }
      if (ds.CurrentViewingDownloadOverview?.paused) {
        SteamClient.Downloads.EnableAllDownloads(true, rc);
      }
      await sleep(400);
      const head = (ds.QueuedTransfers || [])[0];
      if (head && head.paused && !ds.CurrentViewingDownloadOverview?.update_appid) {
        SteamClient.Downloads.ResumeAppUpdate(head.appid, rc);
      }
      lastResult = n === 0 ? T.done0 : n === 1 ? T.done1 : T.doneN(n);
    } catch (e) {
      console.error('[Steam Update All Button]', e);
      lastResult = T.error(n);
    }
    busy = false;
    doneUntil = Date.now() + 2000;
    tick();
    return n;
  }

  // ------------------------------------------------------------------ tooltip in Steam's style
  // Rebuild of Steam's own tooltip (values from Steam's CSS). Styles are inline on purpose so they
  // do not depend on Steam's changing class names.
  const TIP_DELAY_MS = 300;
  const TIP_STYLE = {
    position: 'fixed', left: '0px', top: '0px', zIndex: '2001', pointerEvents: 'none',
    opacity: '0', transition: 'opacity .25s',
    boxSizing: 'border-box', maxWidth: '300px', padding: '5px 8px', borderRadius: '2px',
    color: '#17181c', textShadow: '1px 1px 2px #ffffff4d', userSelect: 'none', whiteSpace: 'normal',
    background: 'radial-gradient(62.67% 62.67% at 62.67% 100%, #cfd1d3 0%, #b3b8bc 100%)',
    boxShadow: '1px 1px 8px #0005, 2px 2px 16px 1px #0005',
    fontFamily: '"Motiva Sans", "Motiva Sans fallback", Arial, Helvetica, sans-serif',
    fontSize: '13px', fontWeight: '400', letterSpacing: 'normal', textTransform: 'none', textAlign: 'left',
    lineHeight: 'normal',
  };
  let tipFor = null; // button the mouse is currently over
  let tipTimer = 0;

  function tipText() {
    if (busy) return T.busy;
    if (Date.now() < doneUntil) return lastResult;
    const count = pending().length;
    if (count === 1) return T.start1;
    if (count > 1) return T.startN(count);
    if (window.downloadsStore.CurrentViewingDownloadOverview?.paused) return T.resume;
    return T.none;
  }

  function getTip(doc) {
    let tip = doc.getElementById(TIP_ID);
    if (!tip) {
      tip = doc.createElement('div');
      tip.id = TIP_ID;
      tip.setAttribute('role', 'tooltip');
      Object.assign(tip.style, TIP_STYLE);
      doc.body.appendChild(tip);
    }
    return tip;
  }

  function positionTip(btn) {
    const tip = getTip(btn.ownerDocument);
    const text = tipText();
    if (tip.textContent !== text) tip.textContent = text;
    // Measure at the top left first so the window edge does not limit the width.
    tip.style.left = '0px';
    tip.style.top = '0px';
    const b = btn.getBoundingClientRect();
    const w = tip.offsetWidth;
    const h = tip.offsetHeight;
    // Like Steam's gear tooltip: left of the button, vertically centered.
    let left = b.left - GAP_PX - w;
    let top = b.top + (b.height - h) / 2;
    if (left < 4) { // no room on the left: show below the button
      left = Math.max(4, b.left + b.width / 2 - w / 2);
      top = b.bottom + GAP_PX;
    }
    tip.style.left = `${Math.round(left)}px`;
    tip.style.top = `${Math.round(top)}px`;
  }

  function showTip(btn) {
    clearTimeout(tipTimer);
    if (tipFor && tipFor !== btn) hideTip();
    tipFor = btn;
    positionTip(btn);
    getTip(btn.ownerDocument).style.opacity = '1';
  }

  function hideTip() {
    clearTimeout(tipTimer);
    if (tipFor) {
      const tip = tipFor.ownerDocument.getElementById(TIP_ID);
      if (tip) tip.style.opacity = '0';
    }
    tipFor = null;
  }

  // ------------------------------------------------------------------ finding Steam's elements

  function popupDocuments() {
    const docs = [];
    try {
      for (const p of Array.from(window.g_PopupManager.GetPopups())) {
        const w = p?.window || p?.m_popup;
        if (w && !w.closed && w.document) docs.push(w.document);
      }
    } catch { /* ignore */ }
    return docs;
  }

  function reactFiber(el) {
    const key = Object.keys(el).find((k) => k.startsWith('__reactFiber$'));
    return key ? el[key] : null;
  }

  // Walks up React's component tree and returns true if any props match.
  function fiberHasProps(el, test, maxDepth) {
    let f = reactFiber(el);
    for (let i = 0; f && i < maxDepth; i++, f = f.return) {
      try { if (f.memoizedProps && test(f.memoizedProps)) return true; } catch { /* ignore */ }
    }
    return false;
  }

  const slowSearchAt = new WeakMap(); // doc -> time of the last slow search
  const slowSearchHit = new WeakMap(); // doc -> anchor found by the last slow search

  // The gear's positioned wrapper (the element our button is placed next to).
  function findSettingsAnchor(doc) {
    const fast = doc.querySelector(SETTINGS_SELECTOR);
    if (fast) return fast;
    const cached = slowSearchHit.get(doc);
    if (cached && cached.isConnected) return cached;
    // Slow path, at most every 5 s per window: an icon-only button whose click handler opens the
    // download settings.
    const now = Date.now();
    if (now - (slowSearchAt.get(doc) || 0) < 5000) return null;
    slowSearchAt.set(doc, now);
    for (const btn of doc.querySelectorAll('button.DialogButton')) {
      if (btn.closest('#' + BTN_ID) || (btn.textContent || '').trim() || !btn.querySelector('svg')) continue;
      const isSettings = fiberHasProps(btn, (p) => typeof p.onClick === 'function' &&
        String(p.onClick).includes(SETTINGS_URL), 6);
      if (isSettings) {
        const parent = btn.parentElement;
        const pos = parent && doc.defaultView.getComputedStyle(parent).position;
        const anchor = pos === 'absolute' || pos === 'fixed' ? parent : btn;
        slowSearchHit.set(doc, anchor);
        return anchor;
      }
    }
    return null;
  }

  // Fallback location: the "Scheduled" section header. Found by Steam's internal title token (works
  // in every Steam language), or by its German/English text.
  const SCHEDULED_TEXTS = ['geplant', 'scheduled'];
  function findScheduledHeader(doc) {
    for (const span of doc.querySelectorAll('span[id]')) {
      const text = (span.textContent || '').replace(/ /g, ' ').trim().toLowerCase();
      if (SCHEDULED_TEXTS.includes(text) ||
          fiberHasProps(span, (p) => p.sectionTitle === SCHEDULED_SECTION_TOKEN, 6)) {
        return span.parentElement;
      }
    }
    return null;
  }

  // ------------------------------------------------------------------ the button

  // Copy of the settings button, so size and look are identical.
  function buildFromSettings(settingsAnchor) {
    const wrapper = settingsAnchor.cloneNode(true);
    wrapper.id = BTN_ID;
    const btn = wrapper.matches('button')
      ? wrapper
      : wrapper.querySelector('.DialogButton, button, [role="button"]') || wrapper.firstElementChild || wrapper;
    // Steam renders its tooltip inside the same element. Do not copy it if it was visible.
    for (const child of Array.from(wrapper.children)) {
      if (child !== btn && !child.contains(btn)) child.remove();
    }
    btn.innerHTML = ICON_DOWNLOAD;
    btn.removeAttribute('disabled');
    btn.removeAttribute('title');
    btn.classList.remove('Disabled');
    return { wrapper, btn };
  }

  // Fallback look if the settings button cannot be found: same style, next to "Scheduled".
  function buildFallback(doc) {
    const btn = doc.createElement('button');
    btn.id = BTN_ID;
    btn.type = 'button';
    btn.innerHTML = ICON_DOWNLOAD;
    Object.assign(btn.style, {
      marginLeft: '12px', width: '16px', height: '16px', padding: '6px', boxSizing: 'content-box',
      border: 'none', borderRadius: '2px', background: '#3d4450', color: '#dcdedf',
      cursor: 'pointer', verticalAlign: 'middle', display: 'inline-flex',
    });
    btn.querySelector('svg').style.cssText = 'width:16px;height:16px';
    return { wrapper: btn, btn };
  }

  function wire(btn) {
    // Do not pass clicks on to Steam's elements (e.g. a click on the "Scheduled" header collapses
    // the section).
    for (const ev of ['mousedown', 'mouseup', 'pointerdown', 'pointerup']) {
      btn.addEventListener(ev, (e) => e.stopPropagation());
    }
    btn.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      showTip(btn); // tooltip stays and shows progress and result
      startAll();
    });
    btn.addEventListener('mouseenter', () => {
      clearTimeout(tipTimer);
      tipTimer = setTimeout(() => showTip(btn), TIP_DELAY_MS);
    });
    btn.addEventListener('mouseleave', hideTip);
  }

  function placeButton(doc) {
    const settings = findSettingsAnchor(doc);
    if (settings && settings.parentElement) {
      const { wrapper, btn } = buildFromSettings(settings);
      wire(btn);
      settings.parentElement.insertBefore(wrapper, settings);
      return { wrapper, btn, anchor: settings };
    }
    const header = findScheduledHeader(doc);
    if (header) {
      const { wrapper, btn } = buildFallback(doc);
      wire(btn);
      header.appendChild(wrapper);
      return { wrapper, btn, anchor: null };
    }
    return null;
  }

  function positionNextTo(wrapper, anchor) {
    // The settings button is positioned absolutely (top right). Ours sits directly left of it.
    const cs = anchor.ownerDocument.defaultView.getComputedStyle(anchor);
    if (cs.position === 'absolute' || cs.position === 'fixed') {
      const right = parseFloat(cs.right) || 0;
      wrapper.style.right = `${right + anchor.offsetWidth + GAP_PX}px`;
      wrapper.style.top = cs.top;
    } else {
      wrapper.style.marginRight = `${GAP_PX}px`;
    }
    // If Steam hides the settings button (e.g. offline), hide ours too.
    wrapper.style.display = cs.display === 'none' ? 'none' : '';
  }

  const placed = new Map(); // doc -> { wrapper, btn, anchor }

  function tick() {
    const count = pending().length;
    for (const doc of popupDocuments()) {
      let p = placed.get(doc);
      const stillValid =
        p && p.wrapper.isConnected &&
        (p.anchor ? p.anchor.isConnected && p.wrapper.parentElement === p.anchor.parentElement : true) &&
        // Settings button found again? Then move from the fallback location next to it.
        !(p.anchor === null && findSettingsAnchor(doc));
      if (!stillValid) {
        if (p) p.wrapper.remove();
        doc.getElementById(BTN_ID)?.remove();
        p = placeButton(doc);
        if (p) placed.set(doc, p); else placed.delete(doc);
      }
      if (!p) continue;
      if (p.anchor) positionNextTo(p.wrapper, p.anchor);

      const done = Date.now() < doneUntil;
      const icon = done ? 'done' : 'download';
      if (p.btn.dataset.icon !== icon) {
        p.btn.innerHTML = done ? ICON_DONE : ICON_DOWNLOAD;
        p.btn.dataset.icon = icon;
      }
      // Without pending items the button stays clickable: it then resumes paused downloads.
      p.btn.style.opacity = busy || (!done && count === 0) ? '0.4' : '';
      p.btn.style.cursor = busy ? 'default' : '';
    }
    for (const doc of Array.from(placed.keys())) {
      if (!doc.defaultView || doc.defaultView.closed) placed.delete(doc);
    }
    // Keep a visible tooltip up to date (count, progress, result) or close it.
    if (tipFor) {
      if (tipFor.isConnected) positionTip(tipFor); else hideTip();
    }
  }

  const timer = setInterval(tick, 1000);
  tick();

  window[KEY] = {
    version: VERSION,
    startAll,
    pendingCount: () => pending().length,
    stop() {
      clearInterval(timer);
      hideTip();
      for (const p of placed.values()) p.wrapper.remove();
      for (const doc of popupDocuments()) {
        doc.getElementById(BTN_ID)?.remove();
        doc.getElementById(TIP_ID)?.remove();
      }
      placed.clear();
      delete window[KEY];
    },
  };
  return 'installed-v' + VERSION;
})();
