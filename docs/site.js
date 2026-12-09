// Dialogs (Features, Demos) and the demo carousel.

// Fallbacks: buttons use Invoker Commands (command/commandfor) and dialogs
// use closedby="any" for click-outside. Wire both by hand where missing.
if (!('commandForElement' in HTMLButtonElement.prototype)) {
  document.addEventListener('click', (e) => {
    const b = e.target.closest('button[commandfor]');
    const d = b && document.getElementById(b.getAttribute('commandfor'));
    if (!(d instanceof HTMLDialogElement)) return;
    const c = b.getAttribute('command');
    if (c === 'show-modal' && !d.open) d.showModal();
    else if (c === 'close') d.close();
  });
}
if (!('closedBy' in HTMLDialogElement.prototype)) {
  const outside = (e, d) => {
    const r = d.getBoundingClientRect();
    return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
  };
  for (const d of document.querySelectorAll('dialog[closedby="any"]')) {
    let pressedOutside = false;
    d.addEventListener('pointerdown', (e) => { pressedOutside = outside(e, d); });
    d.addEventListener('pointerup', (e) => { if (pressedOutside && outside(e, d)) d.close(); });
  }
}

// Demo carousel: native scroll-snap track, prev/next + markers, and only the
// visible slide's video plays.
const dlg = document.getElementById('demos');
if (dlg) {
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  const track = dlg.querySelector('.track');
  const slides = [...track.children];
  const videos = slides.map((s) => s.querySelector('video'));
  const status = dlg.querySelector('[role="status"]');
  const markers = dlg.querySelector('.markers');

  const dots = slides.map((s, i) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.setAttribute('aria-label', s.dataset.markerName);
    b.addEventListener('click', () => go(i));
    markers.append(b);
    return b;
  });

  let pending = null;
  let settled = 0;
  let current = -1;

  const nearest = () => {
    const mid = track.scrollLeft + track.clientWidth / 2;
    let best = 0;
    let bestD = Infinity;
    slides.forEach((s, i) => {
      const d = Math.abs(s.offsetLeft + s.offsetWidth / 2 - mid);
      if (d < bestD) { bestD = d; best = i; }
    });
    return best;
  };

  const mark = (i) => {
    if (i === current) return;
    current = i;
    dots.forEach((d, j) => d.setAttribute('aria-current', String(j === i)));
  };

  const play = (i) => {
    videos.forEach((v, j) => {
      if (j === i && dlg.open && !reduce.matches) v.play().catch(() => {});
      else v.pause();
    });
  };

  const scrollTo = (i, instant = false) => {
    const s = slides[i];
    track.scrollTo({
      left: s.offsetLeft - (track.clientWidth - s.offsetWidth) / 2,
      behavior: instant || reduce.matches ? 'instant' : 'smooth',
    });
  };

  // Wraps around: Next on the last demo goes back to the first.
  const go = (i) => {
    i = (i + slides.length) % slides.length;
    pending = i;
    mark(i);
    scrollTo(i);
  };

  for (const b of dlg.querySelectorAll('[data-direction]')) {
    b.addEventListener('click', () => {
      const from = pending ?? nearest();
      go(from + (b.dataset.direction === 'next' ? 1 : -1));
    });
  }

  let raf = 0;
  track.addEventListener('scroll', () => {
    if (pending !== null || raf) return;
    raf = requestAnimationFrame(() => { raf = 0; mark(nearest()); });
  }, { passive: true });

  const settle = () => {
    const i = nearest();
    if (pending !== null && i !== pending) return; // an earlier scroll ended
    pending = null;
    mark(i);
    if (i !== settled) {
      settled = i;
      status.textContent = `Demo ${i + 1} of ${slides.length}`;
    }
    play(i);
  };
  if ('onscrollend' in window) {
    track.addEventListener('scrollend', settle);
  } else {
    let t;
    track.addEventListener('scroll', () => { clearTimeout(t); t = setTimeout(settle, 120); }, { passive: true });
  }

  // Start the visible video when the dialog opens; stop everything on close.
  new MutationObserver(() => {
    if (dlg.open) {
      scrollTo(settled, true);
      mark(settled);
      play(settled);
    } else {
      play(-1);
    }
  }).observe(dlg, { attributes: true, attributeFilter: ['open'] });

  mark(0);
}
