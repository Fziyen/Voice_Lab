// Draws a synthetic speaking-pitch trace behind the hero, styled like the app's
// pitch graph: Hz grid lines, the masculine, target and feminine bands, and a
// line of dots that scrolls right to left. Nothing here uses a microphone.
(() => {
  const canvas = document.querySelector('.trace');
  if (!canvas) return;
  const ctx = canvas.getContext('2d');
  const hzEl = document.querySelector('[data-hz]');
  const noteEl = document.querySelector('[data-note]');
  const stateEl = document.querySelector('[data-state]');
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  const LO = 70, HI = 320;          // visible Hz range
  const RANGE = [165, 220];         // "your range" as in the screenshots
  const RATE = 50;                  // pitch points per second (the app gives ~49)
  const NOTES = ['C', 'C♯', 'D', 'D♯', 'E', 'F', 'F♯', 'G', 'G♯', 'A', 'A♯', 'B'];

  let w = 0, h = 0, dpr = 1, pxPerSec = 90;
  const points = [];                // {t, f} with f = null for unvoiced
  let clock = 0;                    // seconds of synthetic speech produced

  // ---- speech generator ---------------------------------------------------
  const rand = (a, b) => a + Math.random() * (b - a);
  let phraseLeft = 0, phraseBase = 195, phraseLen = 0, phraseT = 0;
  let segLeft = 0, voiced = false, f0 = 195, slope = 0, curve = 0, segT = 0, rising = false;

  function newPhrase() {
    phraseLen = rand(1.4, 3.2);
    phraseLeft = phraseLen;
    phraseT = 0;
    phraseBase = rand(182, 208);
    rising = Math.random() < 0.3;
  }
  function newSegment() {
    if (voiced) {
      voiced = false;
      segLeft = phraseLeft <= 0 ? rand(0.35, 0.8) : rand(0.03, 0.12);
      if (phraseLeft <= 0) newPhrase();
    } else {
      voiced = true;
      segLeft = rand(0.12, 0.34);
      segT = 0;
      const decl = -9 * (phraseT / Math.max(phraseLen, 0.1));
      f0 = phraseBase + decl + rand(-14, 14);
      slope = rand(-55, 55);
      curve = rand(-180, 180);
      const last = phraseLeft < 0.45;
      if (last) slope = rising ? rand(90, 170) : rand(-110, -50);
      if (Math.random() < 0.06) slope = rand(160, 260);   // the odd excited peak
    }
  }
  function step(dt) {
    segLeft -= dt; phraseLeft -= dt; phraseT += dt; segT += dt;
    if (segLeft <= 0) newSegment();
    if (!voiced) return null;
    const f = f0 + slope * segT + curve * segT * segT + rand(-1.6, 1.6);
    return Math.min(HI - 6, Math.max(LO + 6, f));
  }

  function produce(until) {
    const dt = 1 / RATE;
    while (clock < until) {
      clock += dt;
      points.push({ t: clock, f: step(dt) });
    }
    const keep = clock - (w / pxPerSec) - 1;
    while (points.length && points[0].t < keep) points.shift();
  }

  // ---- drawing --------------------------------------------------------------
  const y = (f) => h - ((f - LO) / (HI - LO)) * h;

  function resize() {
    const r = canvas.getBoundingClientRect();
    dpr = Math.min(window.devicePixelRatio || 1, 2);
    w = r.width; h = r.height;
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
    pxPerSec = w < 700 ? 60 : 95;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  function band(lo, hi, color) {
    ctx.fillStyle = color;
    ctx.fillRect(0, y(hi), w, y(lo) - y(hi));
  }

  function drawGrid() {
    ctx.clearRect(0, 0, w, h);
    band(85, 145, 'rgba(68,147,248,0.07)');
    band(RANGE[1], 280, 'rgba(245,169,184,0.07)');
    band(RANGE[0], RANGE[1], 'rgba(63,185,80,0.08)');

    ctx.font = '11px ui-monospace, "SF Mono", Menlo, Consolas, monospace';
    ctx.textBaseline = 'bottom';
    for (let f = 100; f <= 300; f += 50) {
      const yy = Math.round(y(f)) + 0.5;
      ctx.strokeStyle = 'rgba(240,246,252,0.07)';
      ctx.lineWidth = 1;
      ctx.beginPath(); ctx.moveTo(0, yy); ctx.lineTo(w, yy); ctx.stroke();
      ctx.fillStyle = 'rgba(240,246,252,0.28)';
      ctx.textAlign = 'right';
      ctx.fillText(f + ' Hz', w - 10, yy - 3);
    }
    ctx.textAlign = 'right';
    ctx.fillStyle = 'rgba(245,169,184,0.45)';
    ctx.fillText('Feminine', w - 64, y(272));
    ctx.fillStyle = 'rgba(63,185,80,0.55)';
    ctx.fillText('Your range', w - 64, y(RANGE[0]) - 4);
    ctx.fillStyle = 'rgba(68,147,248,0.5)';
    ctx.fillText('Masculine', w - 64, y(88));
  }

  function drawTrace() {
    const now = clock;
    const xOf = (t) => w - (now - t) * pxPerSec;
    ctx.lineWidth = 1.6;
    ctx.lineJoin = 'round';
    ctx.strokeStyle = 'rgba(68,147,248,0.75)';
    ctx.beginPath();
    let open = false;
    for (const p of points) {
      if (p.f == null) { open = false; continue; }
      const x = xOf(p.t), yy = y(p.f);
      if (!open) { ctx.moveTo(x, yy); open = true; } else ctx.lineTo(x, yy);
    }
    ctx.stroke();

    ctx.fillStyle = '#4493f8';
    for (const p of points) {
      if (p.f == null) continue;
      ctx.beginPath();
      ctx.arc(xOf(p.t), y(p.f), 1.7, 0, Math.PI * 2);
      ctx.fill();
    }

    // "now" marker at the right edge
    const last = points[points.length - 1];
    if (last && last.f != null) {
      const yy = y(last.f);
      ctx.fillStyle = 'rgba(68,147,248,0.25)';
      ctx.beginPath(); ctx.arc(w - 2, yy, 9, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#fff';
      ctx.beginPath(); ctx.arc(w - 2, yy, 3, 0, Math.PI * 2); ctx.fill();
    }
  }

  // ---- readout, updated about twice a second like the app ---------------------
  let lastReadout = 0;
  function noteName(f) {
    const m = Math.round(69 + 12 * Math.log2(f / 440));
    return NOTES[((m % 12) + 12) % 12] + (Math.floor(m / 12) - 1);
  }
  function updateReadout() {
    const recent = points.filter((p) => p.f != null && p.t > clock - 0.5).map((p) => p.f);
    if (!recent.length || !hzEl) return;
    recent.sort((a, b) => a - b);
    const f = recent[recent.length >> 1];
    hzEl.textContent = f.toFixed(1);
    noteEl.textContent = noteName(f);
    const state = f < RANGE[0] ? 'below your range' : f > RANGE[1] ? 'above your range' : 'in your range';
    stateEl.textContent = state;
    stateEl.classList.toggle('in', state === 'in your range');
  }

  // ---- loop -------------------------------------------------------------------
  let running = false, visible = true, prev = 0;
  function frame(ts) {
    if (!running) return;
    const dt = Math.min((ts - prev) / 1000, 0.1);
    prev = ts;
    produce(clock + dt);
    drawGrid();
    drawTrace();
    if (ts - lastReadout > 500) { updateReadout(); lastReadout = ts; }
    requestAnimationFrame(frame);
  }
  function start() {
    if (running || reduced || !visible || document.hidden) return;
    running = true;
    prev = performance.now();
    requestAnimationFrame(frame);
  }
  function stop() { running = false; }

  resize();
  newPhrase();
  produce(w / pxPerSec + 0.5);    // fill the graph before the first frame
  drawGrid();
  drawTrace();
  updateReadout();

  new ResizeObserver(() => {
    resize();
    produce(clock + 0.001);
    drawGrid();
    drawTrace();
  }).observe(canvas);

  if (!reduced) {
    new IntersectionObserver(([e]) => {
      visible = e.isIntersecting;
      visible ? start() : stop();
    }).observe(canvas);
    document.addEventListener('visibilitychange', () => (document.hidden ? stop() : start()));
    start();
  }
})();
