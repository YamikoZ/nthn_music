// Lyrics in the world: every nearby boombox wearer gets a "show" that draws the current lyric line
// around them in the chosen style. Positions are GTA world coordinates (metres, z up), projected with
// the game camera the client sends every frame.
(() => {
  const fx = document.getElementById('fx');
  const TAU = Math.PI * 2, D2R = Math.PI / 180, REF = 5;
  const rnd = (a, b) => a + Math.random() * (b - a);
  const sign = () => (Math.random() < .5 ? -1 : 1);
  const V = (x, y, z) => ({ x, y, z });

  const PALS = {
    jtown: ['#ff3fa4', '#b54dff', '#38c8ff'],
    sunset: ['#ffb347', '#ff6a3d', '#ff3f8e'],
    ocean: ['#2f8bff', '#38d6ff', '#3dffc2'],
    fire: ['#ffe14d', '#ff8a1f', '#ff2d2d'],
    rainbow: ['#ff4d4d', '#ffb84d', '#f8ff4d', '#4dff88', '#4dd2ff', '#8f6bff', '#ff4dd8'],
  };

  // colours --------------------------------------------------------------------------------------------
  const hex2rgb = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  const rgb2hex = (r) => '#' + r.map((v) => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join('');
  function rgb2hsl([r, g, b]) {
    r /= 255; g /= 255; b /= 255;
    const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2;
    if (mx === mn) return [0, 0, l];
    const d = mx - mn, s = l > .5 ? d / (2 - mx - mn) : d / (mx + mn);
    const h = mx === r ? (g - b) / d + (g < b ? 6 : 0) : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
    return [h * 60, s, l];
  }
  function hsl2hex(h, s, l) {
    h = ((h % 360) + 360) % 360;
    const c = (1 - Math.abs(2 * l - 1)) * s, x = c * (1 - Math.abs(((h / 60) % 2) - 1)), m = l - c / 2;
    const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x];
    return rgb2hex([(r + m) * 255, (g + m) * 255, (b + m) * 255]);
  }
  function gangStops(hex) {
    if (!/^#[0-9a-f]{6}$/i.test(hex || '')) hex = '#ff3fa4';
    const [h, s, l] = rgb2hsl(hex2rgb(hex)), S = Math.max(.65, s);
    return [hsl2hex(h, S, Math.min(.6, Math.max(.45, l))), hsl2hex(h + 25, S, .68), hsl2hex(h - 30, S, .55)];
  }
  window.LyricPalettes = { PALS, gangStops };
  function palColor(stops, f) {
    f = ((f % 1) + 1) % 1;
    const n = stops.length, x = f * n, i = Math.floor(x) % n, j = (i + 1) % n, t = x - Math.floor(x);
    const a = hex2rgb(stops[i]), b = hex2rgb(stops[j]);
    return rgb2hex(a.map((v, k) => v + (b[k] - v) * t));
  }

  // text: Thai has no spaces and stacks marks on letters -> Intl.Segmenter
  const segW = (() => { try { return new Intl.Segmenter(undefined, { granularity: 'word' }); } catch (e) { return null; } })();
  const segG = (() => { try { return new Intl.Segmenter(undefined, { granularity: 'grapheme' }); } catch (e) { return null; } })();
  const graphemes = (t) => (segG ? Array.from(segG.segment(t), (p) => p.segment) : Array.from(t));
  function words(t) {
    if (!segW) return t.split(/\s+/).filter(Boolean);
    const out = [];
    for (const p of segW.segment(t)) {
      if (p.isWordLike) out.push(p.segment);
      else if (out.length && p.segment.trim()) out[out.length - 1] += p.segment;
    }
    return out;
  }
  // lyric lines ready to draw: words, letters and how long each line lasts
  const prepared = {};
  function lines(key) {
    if (prepared[key]) return prepared[key];
    const raw = M.lyrics[key];
    if (!raw) return null;
    prepared[key] = raw.map((l, i) => {
      const next = raw[i + 1];
      const dur = Math.max(1200, Math.min(8000, (next ? next.t : l.t + 5000) - l.t));
      const text = String(l.text || '');
      return { t: l.t, dur, text, words: text ? words(text) : [], chars: graphemes(text) };
    });
    return prepared[key];
  }

  // camera ------------------------------------------------------------------------------------------------
  let cam = null, anchors = [];
  M.on('frame', (d) => {
    anchors = d.a || [];
    if (!d.cam) return;
    const p = d.cam.rx * D2R, y = d.cam.rz * D2R, cp = Math.cos(p), sp = Math.sin(p), cy = Math.cos(y), sy = Math.sin(y);
    const f = V(-sy * cp, cy * cp, sp), r = V(cy, sy, 0);
    cam = { pos: V(d.cam.x, d.cam.y, d.cam.z), f, r, u: V(sy * sp, -cy * sp, cp), tan: Math.tan((d.cam.fov || 50) * D2R / 2) };
  });
  function project(p) {
    if (!cam) return null;
    const vx = p.x - cam.pos.x, vy = p.y - cam.pos.y, vz = p.z - cam.pos.z;
    const z = vx * cam.f.x + vy * cam.f.y + vz * cam.f.z;
    if (z < .3) return null;
    const x = vx * cam.r.x + vy * cam.r.y, y = vx * cam.u.x + vy * cam.u.y + vz * cam.u.z;
    const W = innerWidth, H = innerHeight;
    return { x: (1 + x / (z * cam.tan * (W / H))) / 2 * W, y: (1 - y / (z * cam.tan)) / 2 * H, z, s: Math.max(.2, Math.min(1.6, REF / z)) * (H / 1080) };
  }
  const depthZ = (z) => Math.max(1, Math.round(5000 - z * 100));

  // shows -------------------------------------------------------------------------------------------------
  const shows = {};
  function newShow(id) {
    const el = document.createElement('div');
    el.className = 'show';
    fx.appendChild(el);
    return { id, el, P: V(0, 0, 0), things: [], cur: -1, wordsShown: 0, anchor: { pos: null, vel: V(0, 0, 0) }, stops: PALS.jtown, palKey: '' };
  }
  function setPalette(S, st) {
    const key = st.palette + (st.palette === 'gang' ? st.color : '');
    if (S.palKey === key) return;
    S.palKey = key;
    S.stops = st.palette === 'gang' ? gangStops(st.color) : (PALS[st.palette] || PALS.jtown);
    const mid = S.stops[Math.floor(S.stops.length / 2)];
    S.el.style.setProperty('--glow', mid);
    S.el.style.setProperty('--glow-2', S.stops[0]);
    S.el.style.setProperty('--glow-soft', 'rgba(' + hex2rgb(mid).join(',') + ', .45)');
  }

  function tint(S, el, now) {
    const n = el._ch.length;
    el._ch.forEach((s, i) => { s.style.color = palColor(S.stops, el._seed + i / Math.max(1, n) * .55 - now * .00035); });
  }
  function gradWord(S, text, cls) {
    const el = document.createElement('span');
    el.className = cls;
    el._ch = graphemes(text).map((g) => { const s = document.createElement('span'); s.textContent = g; el.appendChild(s); return s; });
    el._seed = Math.random();
    tint(S, el, performance.now());
    return el;
  }
  function mk(S, text, cls = 'w wg') {
    let el;
    if (cls.split(' ').includes('wg')) el = gradWord(S, text, cls);
    else { el = document.createElement('span'); el.className = cls; el.textContent = text; }
    S.el.appendChild(el);
    return el;
  }
  function div(S, cls) { const el = document.createElement('div'); el.className = cls; S.el.appendChild(el); return el; }

  // the wearer's body on screen: things behind it are dimmed (the page is always drawn over the game)
  function bodyBox(S) {
    const f = project(S.P), h = project(V(S.P.x, S.P.y, S.P.z + 1.85));
    S.body = f && h ? { x: f.x, top: h.y, bottom: f.y, half: (f.y - h.y) * .24, z: f.z } : null;
  }
  function put(S, el, p, extra, alpha) {
    const q = project(p);
    if (!q) { el.style.opacity = 0; return null; }
    let a = alpha * Math.min(1, (q.z - .3) / .8);
    const b = S.body;
    if (b && q.z > b.z + .15 && Math.abs(q.x - b.x) < b.half + 20 * q.s && q.y > b.top - 10 && q.y < b.bottom) a *= .2;
    el.style.transform = `translate(${q.x}px, ${q.y}px) translate(-50%, -50%) scale(${q.s.toFixed(3)}) ${extra || ''}`;
    el.style.zIndex = depthZ(q.z);
    el.style.opacity = a.toFixed(2);
    if (el._ch) tint(S, el, performance.now());
    return q;
  }
  function fadeThings(S) {
    const now = performance.now();
    for (const t of S.things) if (!t.dying && !t.persist) { t.dying = now; if (t.pos && !t.vel) t.vel = V(0, 0, 0); }
  }
  function clearShow(S) {
    for (const t of S.things) t.el.remove();
    S.things = []; S.glow = null; S.row = S.fill = S.items = S.pool = null; S.cur = -1;
  }
  function spring(s, target, k, d, dt) {
    for (const a of ['x', 'y', 'z']) {
      s.vel[a] += ((target[a] - s.pos[a]) * k - s.vel[a] * d) * dt;
      s.pos[a] += s.vel[a] * dt;
    }
  }
  const chest = (S) => V(S.P.x, S.P.y, S.P.z + 1.25);
  const atBody = (S, a, r, h) => V(S.P.x + Math.cos(a) * r, S.P.y + Math.sin(a) * r, S.P.z + h);

  // aura pieces ----------------------------------------------------------------------------------------------
  function auraBit(S, t, now, dt, alpha) {
    const f = Math.min(1, (now - t.born) / t.life), e = 1 - Math.pow(1 - f, 1.6);
    const pos = atBody(S, t.ang + f * t.spin * Math.PI, t.rad * (1 - f * .35), t.y0 + e * t.rise);
    const flick = t.big ? 1 : .55 + .45 * Math.sin(now * .04 + t.ang * 9);
    const q = put(S, t.el, pos, t.big ? '' : `scale(${(.5 + (1 - f) * .4).toFixed(3)})`, alpha * flick);
    if (q && !t.big) {
      const c = palColor(S.stops, t.hue + f * .5 - now * .0003);
      t.el.style.color = c;
      t.el.style.textShadow = `0 0 6px ${c}, 0 0 14px ${c}`;
    }
  }
  function auraGlow(S, t, now, dt, alpha) {
    const b = S.body;
    if (!b) { t.el.style.opacity = 0; return; }
    const h = b.bottom - b.top, beat = 1 + .07 * Math.pow(1 - (now % 536) / 536, 2), z = depthZ(b.z);
    let w, hh, x, y, rot = '', op, zi;
    if (t.layer === 0) { w = h * .95 * beat; hh = h * 1.3 * beat; x = b.x - w / 2; y = b.bottom - hh * .97; op = .9; zi = z - 2; }
    else if (t.layer === 1) { w = h * 1.05 * beat; hh = w; x = b.x - w / 2; y = b.bottom - h * .55 - hh / 2; rot = ` rotate(${(now * .12) % 360}deg) scaleY(1.45)`; op = .55; zi = z - 1; }
    else { w = h * .7; hh = h * 1.05 * beat; x = b.x - w / 2; y = b.bottom - hh * .95; op = .3; zi = z + 1; }
    t.el.style.width = w + 'px'; t.el.style.height = hh + 'px';
    t.el.style.transform = `translate(${x}px, ${y}px)${rot}`;
    t.el.style.zIndex = zi;
    t.el.style.opacity = (op * alpha).toFixed(2);
  }
  // a label above the head that trails the player a little
  function bill(S, row) { S.el.appendChild(row); S.things.push({ kind: 'bill', el: row }); }

  // styles: line(S, L) when a new line starts, word(S, w, i, L) per sung word, frame(S, now, p, L, dt), step(S, t, now, dt)
  const STYLES = {
    aura: {
      line(S, L) {
        fadeThings(S);
        S.pool = L.chars.filter((c) => c.trim()); S.k = 0;
        if (!S.glow || !S.glow.every((g) => g.el.isConnected)) {
          S.glow = ['', 'flame', 'front'].map((cls, i) => {
            const g = { persist: true, el: div(S, 'aura-glow ' + cls), layer: i, custom: auraGlow };
            S.things.push(g); return g;
          });
        }
      },
      word(S, w) {
        S.things.push({ el: mk(S, w, 'w wg aurw'), born: performance.now(), life: 2300, ang: rnd(0, TAU), rad: .62, spin: rnd(2.2, 2.8) * sign(), rise: 2.7, y0: .2, big: true, custom: auraBit });
      },
      frame(S, now, p, L, dt) {
        if (!S.pool || !S.pool.length) return;
        S.acc = (S.acc || 0) + dt * 14;
        while (S.acc >= 1) {
          S.acc -= 1;
          if (S.things.length > 140) continue;
          S.things.push({ el: mk(S, S.pool[S.k++ % S.pool.length], 'ch'), born: now, life: rnd(1100, 1700), ang: rnd(0, TAU), rad: rnd(.38, .7),
            spin: rnd(1.4, 2.6) * sign(), rise: rnd(2.1, 2.7), y0: rnd(0, .25), hue: Math.random(), custom: auraBit });
        }
      },
    },
    free: {
      line(S) { fadeThings(S); },
      word(S, w) {
        const c = chest(S);
        S.things.push({ kind: 'free', el: mk(S, w), pos: V(c.x + rnd(-.3, .3), c.y + rnd(-.3, .3), c.z + rnd(-.2, .3)), vel: V(rnd(-1, 1), rnd(-1, 1), rnd(.5, 1.5)),
          ph: [rnd(0, TAU), rnd(0, TAU), rnd(0, TAU)], sp: rnd(.35, .6), rad: rnd(.85, 1.5), hi: rnd(.7, 2.1) });
      },
      step(S, t, now, dt) {
        const a = now / 1000 * t.sp;
        spring(t, V(S.P.x + Math.cos(a + t.ph[0]) * t.rad, S.P.y + Math.sin(a * .9 + t.ph[2]) * t.rad, S.P.z + t.hi + Math.sin(a * 1.3 + t.ph[1]) * .35), 3.2, 2.2, dt);
      },
    },
    orbit: {
      line(S) { fadeThings(S); },
      word(S, w, i, L) { S.things.push({ kind: 'orbit', el: mk(S, w), pos: chest(S), vel: V(0, 0, 0), a0: i * (TAU / L.words.length) }); },
      step(S, t, now, dt) {
        const a = t.a0 + now * .0011;
        spring(t, atBody(S, a, 1.35, 1.3 + Math.sin(a * 2) * .12), 18, 7, dt);
      },
    },
    trail: {
      line() {},
      word(S, w) { S.things.push({ kind: 'trail', el: mk(S, w), pos: V(S.P.x + rnd(-.5, .5), S.P.y + rnd(-.5, .5), S.P.z + rnd(1, 1.7)), vel: V(rnd(-.1, .1), rnd(-.1, .1), .3), born: performance.now(), life: 4200 }); },
      step(S, t, now, dt) { t.pos.x += t.vel.x * dt; t.pos.y += t.vel.y * dt; t.pos.z += t.vel.z * dt; },
    },
    burst: {
      line() {},
      word(S, w) {
        const a = rnd(0, TAU), sp = rnd(2.6, 3.6), c = chest(S);
        S.things.push({ kind: 'burst', el: mk(S, w), pos: V(c.x, c.y, c.z + .1), vel: V(Math.cos(a) * sp, Math.sin(a) * sp, rnd(1.6, 2.6)), born: performance.now(), life: 2600 });
      },
      step(S, t, now, dt) {
        const drag = Math.pow(.18, dt);
        t.vel.x *= drag; t.vel.y *= drag; t.vel.z = t.vel.z * drag - 1.2 * dt;
        t.pos.x += t.vel.x * dt; t.pos.y += t.vel.y * dt; t.pos.z += t.vel.z * dt;
      },
    },
    pop: {
      line(S) { fadeThings(S); S.row = document.createElement('div'); S.row.className = 'bill'; bill(S, S.row); },
      word(S, w) { S.row.querySelector('.now')?.classList.remove('now'); S.row.appendChild(gradWord(S, w, 'w wg pop now')); },
      frame(S, now) { if (S.row) for (const el of S.row.children) if (el._ch) tint(S, el, now); },
    },
    karaoke: {
      line(S, L) {
        fadeThings(S);
        if (!L.text) { S.fill = null; return; }
        const row = document.createElement('div'); row.className = 'bill';
        const k = document.createElement('span'); k.className = 'kara';
        const base = document.createElement('span'); base.className = 'base'; base.textContent = L.text;
        S.fill = gradWord(S, L.text, 'fill wg');
        k.append(base, S.fill); row.appendChild(k); bill(S, row);
      },
      word() {},
      frame(S, now, p) {
        if (!S.fill) return;
        tint(S, S.fill, now);
        S.fill.style.clipPath = `inset(-20% ${(100 - p * 100).toFixed(1)}% -20% -2%)`;
      },
    },
    halo: {
      line(S, L) {
        fadeThings(S);
        if (!L.chars.length) { S.items = null; return; }
        let chars = [...L.chars, ' ', '✦', ' '];
        while (chars.length < 30) chars = chars.concat(L.chars, [' ', '✦', ' ']);
        S.n = chars.length;
        S.items = chars.map((c, i) => { const t = { kind: 'halo', el: mk(S, c, 'ch'), i }; t.el.style.opacity = 0; S.things.push(t); return t; });
      },
      word() {},
      frame(S, now, p) {
        if (!S.items || !cam) return;
        const shown = Math.ceil(Math.min(1, p * 1.25) * S.n), spin = now * .0004, R = 1.25, flat = Math.max(.35, Math.abs(cam.f.z) + .2);
        for (const t of S.items) {
          if (t.dying) continue;
          const a = t.i / S.n * TAU + spin;
          const q = project(atBody(S, a, R, .04)), q2 = project(atBody(S, a + .05, R, .04));
          if (!q || !q2) { t.el.style.opacity = 0; continue; }
          const ang = Math.atan2(q2.y - q.y, q2.x - q.x) / D2R, c = palColor(S.stops, t.i / S.n - now * .0002);
          t.el.style.color = c; t.el.style.textShadow = `0 0 10px ${c}`;
          t.el.style.transform = `translate(${q.x}px, ${q.y}px) translate(-50%, -50%) rotate(${ang}deg) scale(${q.s.toFixed(3)}, ${(q.s * flat).toFixed(3)})`;
          t.el.style.zIndex = depthZ(q.z);
          t.el.style.opacity = t.i < shown ? 1 : 0;
        }
      },
    },
    neon: {
      line(S, L) {
        fadeThings(S);
        const row = document.createElement('div'); row.className = 'bill'; row.style.gap = '0';
        S.caret = document.createElement('span'); S.caret.className = 'caret'; row.appendChild(S.caret);
        bill(S, row); S.row = row; S.chars = L.chars; S.shown = 0;
      },
      word() {},
      frame(S, now, p) {
        if (!S.row) return;
        const want = Math.ceil(p * S.chars.length);
        while (S.shown < want) {
          const i = S.shown++, el = document.createElement('span'), c = palColor(S.stops, i / S.chars.length * .9);
          el.className = 'ch flick'; el.textContent = S.chars[i]; el.style.color = '#fff';
          el.style.textShadow = `0 0 4px #fff, 0 0 12px ${c}, 0 0 26px ${c}`;
          S.row.insertBefore(el, S.caret);
        }
      },
    },
  };

  function stepThings(S, now, dt) {
    if (!S.anchor.pos) S.anchor.pos = V(S.P.x, S.P.y, S.P.z + 2.4);
    spring(S.anchor, V(S.P.x, S.P.y, S.P.z + 2.4), 14, 6.5, dt);
    const style = STYLES[S.styleKey];
    S.things = S.things.filter((t) => {
      const age = t.born ? now - t.born : 0;
      let alpha = 1;
      if (t.dying) {
        alpha = 1 - (now - t.dying) / 600;
        if (alpha <= 0) { t.el.remove(); return false; }
      } else if (t.life) {
        alpha = Math.min(1, age / 250, (t.life - age) / 700);
        if (age >= t.life) { t.el.remove(); return false; }
      }
      if (t.custom) { t.custom(S, t, now, dt, alpha); return true; }
      if (t.kind === 'bill') {
        const q = project(S.anchor.pos);
        if (!q) { t.el.style.opacity = 0; return true; }
        t.el.style.transform = `translate(${q.x}px, ${q.y}px) translate(-50%, -100%) scale(${q.s.toFixed(3)})`;
        t.el.style.zIndex = depthZ(q.z);
        t.el.style.opacity = alpha.toFixed(2);
        return true;
      }
      if (t.kind === 'halo') { if (t.dying) t.el.style.opacity = Math.min(+t.el.style.opacity || 0, alpha).toFixed(2); return true; }
      if (t.dying) t.pos.z += .8 * dt;
      else (STYLES[t.kind] || style).step?.(S, t, now, dt);
      put(S, t.el, t.pos, '', alpha);
      return true;
    });
  }

  // which line of the song we are on
  function findLine(ls, pos, from) {
    let i = Math.max(-1, Math.min(from, ls.length - 1));
    if (i >= 0 && ls[i].t > pos) i = -1;
    while (i + 1 < ls.length && ls[i + 1].t <= pos) i++;
    return i;
  }

  // a new song / style on a boombox: start its show over
  M.onBox = (id) => {
    const S = shows[id];
    if (!S) return;
    const st = M.boxes[id] && M.boxes[id].state;
    const song = st && st.song;
    if (!st || !song || S.seq !== song.seq || S.styleKey !== st.style) clearShow(S);
  };

  let last = performance.now();
  function frame(now) {
    const dt = Math.min(.05, (now - last) / 1000); last = now;
    const live = {};
    for (const a of anchors) {
      live[a.id] = true;
      const S = shows[a.id] || (shows[a.id] = newShow(a.id));
      S.leaving = 0;
      S.P = V(a.x, a.y, a.z);
      S.el.style.opacity = a.vis ? 1 : 0;
    }
    for (const id in shows) {
      const S = shows[id];
      if (!live[id]) {
        if (!S.leaving) { S.leaving = now; fadeThings(S); for (const t of S.things) t.persist = false, t.dying = t.dying || now; }
        if (now - S.leaving > 700 || !cam) { clearShow(S); S.el.remove(); delete shows[id]; continue; }
        stepThings(S, now, dt);
        continue;
      }
      const st = M.boxes[id] && M.boxes[id].state, song = st && st.song;
      const ls = song && lines(song.key);
      bodyBox(S);
      if (!st || !song || !ls) { fadeThings(S); stepThings(S, now, dt); continue; }
      setPalette(S, st);
      if (S.seq !== song.seq || S.styleKey !== st.style) { clearShow(S); S.seq = song.seq; S.styleKey = st.style; }
      const style = STYLES[S.styleKey] || STYLES.aura;
      const pos = M.lyricPos(id);
      if (pos == null) { fadeThings(S); stepThings(S, now, dt); continue; }
      const idx = findLine(ls, pos, S.cur < 0 ? -1 : S.cur);
      if (idx >= 0) {
        const L = ls[idx], local = pos - L.t;
        if (idx !== S.cur) { S.cur = idx; S.wordsShown = 0; style.line(S, L); }
        const n = L.words.length, gap = n ? Math.min(L.dur * .75 / n, 650) : 1;
        const due = Math.min(n, Math.max(0, Math.floor(local / gap) + 1));
        while (S.wordsShown < due) { style.word(S, L.words[S.wordsShown], S.wordsShown, L); S.wordsShown++; }
        const p = Math.max(0, Math.min(1, local / Math.min(L.dur * .85, gap * n + 400)));
        style.frame?.(S, now, p, L, song.paused ? 0 : dt);
      } else if (S.cur !== -1) {
        S.cur = -1; fadeThings(S);
      }
      stepThings(S, now, dt);
    }
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);

  M.onLyrics = (key) => { delete prepared[key]; };
})();
