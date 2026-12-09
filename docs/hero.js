// Hero intro: the hero copy loads with four mistakes. One at a time, a
// SayLess-style mark flags each one, the fix animates in and the mark fades.
// Plays once per page load. The <head> script only adds `.intro` when
// reduced motion is off; without it the hero is simply the finished version.

const root = document.documentElement;
const hero = document.querySelector('.hero-copy');

if (root.classList.contains('intro') && hero) {
  root.classList.add('intro-run');
  run().catch(() => finish());
}

function finish() {
  root.classList.remove('intro', 'intro-ready');
  hero.querySelector('.marks')?.remove();
  for (const a of hero.getAnimations({ subtree: true })) a.cancel();
}

async function run() {
  const $ = (sel) => hero.querySelector(sel);
  const w1 = $('#w1 .t');
  const w2 = $('#w2 .t');
  const typo = $('.typo');
  const ins = $('.typo .ins');
  const btn = $('.btn.primary');
  const fine = $('.fine-text');
  const scribble = $('.scribble path');

  // Measure the fixed button, then show the broken headline.
  root.classList.remove('intro');
  const btnWidth = btn.getBoundingClientRect().width;
  root.classList.add('intro');
  [w1.textContent, w2.textContent] = ['more', 'less'];
  root.classList.add('intro-ready');

  // Overlay for the marks, positioned in hero-local pixels.
  const NS = 'http://www.w3.org/2000/svg';
  const overlay = document.createElement('div');
  overlay.className = 'marks';
  overlay.setAttribute('aria-hidden', 'true');
  const svg = document.createElementNS(NS, 'svg');
  overlay.append(svg);
  hero.append(overlay);

  const rel = (el) => {
    const r = el.getBoundingClientRect();
    const b = hero.getBoundingClientRect();
    const x = r.left - b.left;
    const y = r.top - b.top;
    return { x, y, w: r.width, h: r.height, r: x + r.width, b: y + r.height, cx: x + r.width / 2, cy: y + r.height / 2 };
  };
  const group = () => svg.appendChild(document.createElementNS(NS, 'g'));
  const path = (g, d, cls, extra = {}) => {
    const p = document.createElementNS(NS, 'path');
    p.setAttribute('d', d);
    p.setAttribute('class', cls);
    p.setAttribute('pathLength', '1');
    Object.assign(p.style, extra);
    g.append(p);
    return p;
  };
  // A label like SayLess draws, kept inside the hero. `place(w, h)` returns
  // [x, y]; if that runs off the edge, `fallback` gets a turn.
  const tag = (text, color, place, fallback) => {
    const t = document.createElement('span');
    t.className = `tag ${color}`;
    t.textContent = text;
    overlay.append(t);
    const W = overlay.clientWidth;
    const w = t.offsetWidth;
    const h = t.offsetHeight;
    let [x, y] = place(w, h);
    if (fallback && (x < 0 || x + w > W)) [x, y] = fallback(w, h);
    t.style.left = `${Math.max(0, Math.min(x, W - w))}px`;
    t.style.top = `${y}px`;
    return t;
  };

  const ease = 'cubic-bezier(.55,0,.35,1)';
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const draw = (p, ms) => p.animate([{ strokeDashoffset: 1 }, { strokeDashoffset: 0 }], { duration: ms, easing: ease, fill: 'forwards' }).finished;
  const pop = (el) => el.animate(
    [{ opacity: 0, scale: 0.6 }, { opacity: 1, scale: 1.08, offset: 0.6 }, { opacity: 1, scale: 1 }],
    { duration: 280, easing: 'ease-out', fill: 'forwards' },
  ).finished;
  const fade = (...els) => {
    for (const el of els) el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 350, fill: 'forwards' });
  };

  // Hand-drawn shapes
  const f = (n) => n.toFixed(1);
  const ellipse = (cx, cy, rx, ry) => {
    const a0 = -0.6;
    const a1 = a0 + Math.PI * 2 + 0.5; // overshoot the start, like a real stroke
    let d = '';
    for (let i = 0, n = 56; i <= n; i++) {
      const a = a0 + ((a1 - a0) * i) / n;
      const k = 1 + 0.035 * Math.sin(a * 3 + 1) + (i / n) * 0.07;
      d += `${i ? 'L' : 'M'}${f(cx + Math.cos(a) * rx * k)} ${f(cy + Math.sin(a) * ry * k)}`;
    }
    return d;
  };
  const box = (x0, y0, x1, y1) =>
    `M${f(x0)} ${f(y0 + 2)} L${f(x1)} ${f(y0 - 1)} L${f(x1 + 1)} ${f(y1)} L${f(x0 - 1)} ${f(y1 + 1)} L${f(x0)} ${f(y0 - 2)} L${f(x0 + 14)} ${f(y0 - 1)}`;
  const head = (tip, from, len = 15) => {
    const dx = tip.x - from.x;
    const dy = tip.y - from.y;
    const m = Math.hypot(dx, dy);
    const ux = -dx / m;
    const uy = -dy / m;
    const rot = (a) => ({ x: tip.x + (ux * Math.cos(a) - uy * Math.sin(a)) * len, y: tip.y + (ux * Math.sin(a) + uy * Math.cos(a)) * len });
    const l = rot(0.5);
    const r = rot(-0.5);
    return `M${f(l.x)} ${f(l.y)} L${f(tip.x)} ${f(tip.y)} L${f(r.x)} ${f(r.y)}`;
  };

  await wait(700);

  // 1. Headline words are swapped: a two-headed arc, then the words trade places.
  {
    const a = rel(w1);
    const b = rel(w2);
    const g = group();
    const p0 = { x: a.cx, y: a.y + a.h * 0.12 };
    const p2 = { x: b.cx, y: b.y + b.h * 0.12 };
    const p1 = { x: (p0.x + p2.x) / 2, y: Math.min(p0.y, p2.y) - Math.max(a.h, b.h) * 0.6 };
    const apexY = 0.25 * p0.y + 0.5 * p1.y + 0.25 * p2.y;
    const arc = path(g, `M${f(p0.x)} ${f(p0.y)} Q${f(p1.x)} ${f(p1.y)} ${f(p2.x)} ${f(p2.y)}`, 'red');
    const h0 = path(g, head(p0, p1), 'red');
    const h2 = path(g, head(p2, p1), 'red');
    const t = tag('Backwards', 'red', (w, h) => [p1.x - w / 2, apexY - h - 10]);
    await draw(arc, 600);
    await Promise.all([draw(h0, 140), draw(h2, 140)]);
    await pop(t);
    await wait(650);
    fade(g, t);
    await swapWords(w1, w2);
  }

  await wait(250);

  // 2. Typo in the lede: circle "ap", then the missing "p" slides in.
  {
    const r = rel(typo);
    const g = group();
    const e = path(g, ellipse(r.cx, r.cy, r.w / 2 + 16, r.h / 2 + 7), 'red');
    const t = tag('Typo: app', 'red', (w, h) => [r.r + 10, r.y - h - 2]);
    await draw(e, 550);
    await pop(t);
    await wait(600);
    fade(g, t);
    await ins.animate([{ maxWidth: '0', opacity: 0 }, { maxWidth: '1em', opacity: 1 }], { duration: 280, easing: 'ease-out', fill: 'forwards' }).finished;
  }

  await wait(250);

  // 3. Download button is clipped and crooked: box it, then it springs into place.
  {
    const r = rel(btn);
    const pad = 8;
    const g = group();
    const p = path(g, box(r.x - pad, r.y - pad, r.r + pad, r.b + pad), 'blue');
    const t = tag('Text cut off', 'blue', (w, h) => [r.x - pad, r.y - pad - h - 6]);
    await draw(p, 600);
    await pop(t);
    await wait(600);
    fade(g, t);
    const from = btn.getBoundingClientRect().width;
    await btn.animate(
      [
        { maxWidth: `${from}px`, translate: '14px 8px', rotate: '-3deg' },
        { maxWidth: `${btnWidth}px`, translate: '0 0', rotate: '0deg' },
      ],
      { duration: 600, easing: 'cubic-bezier(.3,1.35,.5,1)', fill: 'forwards' },
    ).finished;
  }

  await wait(250);

  // 4. Fine print is too faint: highlight it, then bring it up to full contrast.
  {
    const r = rel(fine);
    const g = group();
    const p = path(g, `M${f(r.x - 4)} ${f(r.cy)} L${f(r.r + 4)} ${f(r.cy + 1)}`, 'hl', { strokeWidth: `${f(r.h + 8)}px` });
    const t = tag(
      "Can't read this", 'yellow',
      (w, h) => [r.r + 12, r.cy - h / 2],
      (w) => [r.cx - w / 2, r.b + 8],
    );
    await draw(p, 500);
    await pop(t);
    await wait(600);
    fade(g, t);
    await fine.animate([{ opacity: 0.14 }, { opacity: 1 }], { duration: 450, easing: 'ease-out', fill: 'forwards' }).finished;
  }

  // Finale: underline "less".
  await wait(200);
  await draw(scribble, 700);
  await wait(400);
  finish();
}

// FLIP the two words: swap their text, then animate each from where the
// other word was, along opposite arcs.
async function swapWords(a, b) {
  const ra = a.getBoundingClientRect();
  const rb = b.getBoundingClientRect();
  [a.textContent, b.textContent] = [b.textContent, a.textContent];
  const na = a.getBoundingClientRect();
  const nb = b.getBoundingClientRect();
  const lift = ra.height * 0.35;
  const opts = { duration: 700, easing: 'cubic-bezier(.5,0,.25,1)' };
  const ax = rb.left - na.left;
  const ay = rb.top - na.top;
  const bx = ra.left - nb.left;
  const by = ra.top - nb.top;
  await Promise.all([
    a.animate([{ translate: `${ax}px ${ay}px` }, { translate: `${ax / 2}px ${ay / 2 - lift}px` }, { translate: '0 0' }], opts).finished,
    b.animate([{ translate: `${bx}px ${by}px` }, { translate: `${bx / 2}px ${by / 2 + lift}px` }, { translate: '0 0' }], opts).finished,
  ]);
}
