// Plays the looping clips only while they're on screen, reveals sections on scroll,
// and opens gallery screenshots in a lightbox. No tracking, no third-party code.
(() => {
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  // ---- looping clips ----
  const clips = document.querySelectorAll('video[data-autoplay], .hero-stage video');
  if (reduced) {
    // Show the poster frames; people can still play the trailer themselves.
    clips.forEach((v) => { v.removeAttribute('autoplay'); v.pause(); });
  } else if ('IntersectionObserver' in window) {
    const io = new IntersectionObserver((entries) => {
      for (const e of entries) {
        const v = e.target;
        if (e.isIntersecting) {
          if (v.preload === 'none') v.preload = 'auto';
          v.play().catch(() => {});
        } else {
          v.pause();
        }
      }
    }, { rootMargin: '120px 0px', threshold: 0.15 });
    clips.forEach((v) => io.observe(v));
  }

  // ---- reveal on scroll ----
  if (!reduced && 'IntersectionObserver' in window) {
    const targets = document.querySelectorAll('.section-head, .card, .strip, .player, .windows, .privacy, .tile, .gallery');
    const ro = new IntersectionObserver((entries) => {
      for (const e of entries) {
        if (e.isIntersecting) { e.target.classList.add('in'); ro.unobserve(e.target); }
      }
    }, { rootMargin: '0px 0px -8% 0px' });
    targets.forEach((t) => {
      // Leave anything already on screen as it is.
      if (t.getBoundingClientRect().top < innerHeight) return;
      t.classList.add('reveal');
      ro.observe(t);
    });
  }

  // ---- gallery ----
  const gallery = document.querySelector('.gallery');
  document.querySelectorAll('[data-scroll]').forEach((b) => {
    b.addEventListener('click', () => {
      const dir = Number(b.dataset.scroll);
      gallery.scrollBy({ left: dir * gallery.clientWidth * 0.8, behavior: reduced ? 'auto' : 'smooth' });
    });
  });

  const box = document.querySelector('.lightbox');
  if (box && typeof box.showModal === 'function') {
    const img = box.querySelector('img');
    document.querySelectorAll('.shot').forEach((s) => {
      s.addEventListener('click', () => {
        const src = s.querySelector('img');
        img.src = src.src;
        img.alt = src.alt;
        box.showModal();
      });
    });
    box.querySelector('.close').addEventListener('click', () => box.close());
    box.addEventListener('click', (e) => { if (e.target === box) box.close(); });
  }
})();
