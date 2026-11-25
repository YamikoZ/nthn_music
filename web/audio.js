// Shared state + the music players (YouTube iframe API, SoundCloud widget, plain audio files).
// The game tells us which boombox / floor speaker this player is close enough to hear ('audio' messages).
const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'nthn_music';
function post(name, data) {
  return fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json; charset=UTF-8' }, body: JSON.stringify(data || {}) })
    .then((r) => r.json()).catch(() => null);
}

const players = {};          // id -> active player instance
const lastVol = {};

const M = window.M = {
  me: 0, settings: {}, boxes: {}, lyrics: {}, handlers: {},
  on(type, fn) { (this.handlers[type] = this.handlers[type] || []).push(fn); },
  // Server-estimated song position (ms), used for late joiners & progress fallback
  pos(id) {
    const b = this.boxes[id], s = b && b.state && b.state.song;
    if (!s) return 0;
    return s.paused ? s.pos : s.pos + (performance.now() - b.recvAt);
  },
  // Exact lyric clock (ms): locked directly to the REAL local audio playback (+ user lyricOffset).
  // Returns null while audio is still loading/buffering so lyrics NEVER jump ahead before sound starts!
  lyricPos(id) {
    const b = this.boxes[id], st = b && b.state, s = st && st.song;
    if (!s) return null;
    const off = st.lyricOffset || 0;
    const p = players[id];
    if (p) {
      if (!p.ready) return null;
      const t = p.smoothTime ? p.smoothTime() : p.time();
      if (t == null) return null;
      // Hold lyrics while YouTube/SC/File hasn't actually begun playing audio yet
      if (!s.paused && !p.started) return null;
      return t + off;
    }
    // No local audio player (e.g. player muted others=0 but kept showOthers=true): use synced server clock
    if (!s.synced && !s.paused && this.pos(id) < 4000) return null;
    return this.pos(id) + off;
  },
};
window.addEventListener('message', ({ data }) => {
  if (!data || !data.t) return;
  for (const fn of M.handlers[data.t] || []) fn(data);
});

M.on('me', (d) => { M.me = d.id; M.settings = d.settings || {}; });
M.on('lyrics', (d) => { M.lyrics[d.key] = d.lines; M.onLyrics && M.onLyrics(d.key); });

// players -----------------------------------------------------------------------------------------------------
const host = document.getElementById('audio');

let ytReady = false;
const ytQueue = [];
window.onYouTubeIframeAPIReady = () => { ytReady = true; ytQueue.splice(0).forEach((f) => f()); };
const ytPoll = setInterval(() => {
  if (window.YT && window.YT.Player && window.YT.loaded) { clearInterval(ytPoll); window.onYouTubeIframeAPIReady(); }
}, 300);

function report(player, kind, value) {
  const b = M.boxes[player.id], st = b && b.state;
  if (!st || Number(st.owner) !== Number(M.me) || player.dead) return;
  post('report', { id: player.id, kind, value, seq: player.song.seq });
}

class YTPlayer {
  constructor(id, song, vol) {
    Object.assign(this, { id, song, vol, ready: false, started: false, playing: false, dead: false, _raw: null, _rawAt: 0 });
    this.box = document.createElement('div');
    const inner = document.createElement('div');
    this.box.appendChild(inner); host.appendChild(this.box);
    const start = () => {
      if (this.dead) return;
      const curPos = M.pos(id);
      const startSec = song.synced && curPos > 3000 ? Math.floor(curPos / 1000) : 0;
      this.p = new YT.Player(inner, {
        width: 200, height: 200, videoId: song.id,
        playerVars: { autoplay: 1, controls: 0, disablekb: 1, fs: 0, playsinline: 1, rel: 0, start: startSec },
        events: {
          onReady: () => {
            if (this.dead) return;
            this.ready = true;
            this.p.setVolume(Math.round(this.vol * 100));
            const exp = M.pos(id);
            // Only seek on ready if joining a song already playing; fresh songs start cleanly from 0:00!
            if (song.synced && exp > 3000) this.p.seekTo(exp / 1000, true);
            this.p.playVideo();
          },
          onStateChange: (e) => {
            if (this.dead) return;
            this.playing = (e.data === 1);
            if (e.data === 1) {
              const curMs = (this.p.getCurrentTime ? this.p.getCurrentTime() : 0) * 1000;
              this._raw = curMs;
              this._rawAt = performance.now();
              if (!this.started) {
                this.started = true;
                report(this, 'playing', curMs);
              }
              if (!this.durSent) {
                const d = this.p.getDuration();
                if (d > 0) { this.durSent = true; report(this, 'duration', d * 1000); }
              }
            }
            if (e.data === 0 && !this.endedSent) {
              this.endedSent = true;
              this.playing = false;
              report(this, 'ended');
            }
          },
          onError: (e) => report(this, 'error', e.data),
        },
      });
    };
    ytReady ? start() : ytQueue.push(start);
  }
  setVol(v) { this.vol = v; if (this.ready) this.p.setVolume(Math.round(v * 100)); }
  time() { return this.ready && this.p.getCurrentTime ? this.p.getCurrentTime() * 1000 : null; }
  smoothTime() {
    const raw = this.time();
    if (raw == null) return null;
    const now = performance.now();
    if (this._raw == null || Math.abs(raw - this._raw) > 5) {
      this._raw = raw;
      this._rawAt = now;
    }
    return this.playing ? (this._raw + Math.min(now - this._rawAt, 350)) : this._raw;
  }
  seek(ms) { if (this.ready) { this.p.seekTo(ms / 1000, true); this._raw = ms; this._rawAt = performance.now(); } }
  destroy() { this.dead = true; try { this.p && this.p.destroy(); } catch (e) {} this.box.remove(); }
}

class SCPlayer {
  constructor(id, song, vol) {
    Object.assign(this, { id, song, vol, ready: false, started: false, playing: false, dead: false, t: null, tAt: 0 });
    if (!window.SC || !SC.Widget) { setTimeout(() => report(this, 'error', 0), 0); return; }
    this.frame = document.createElement('iframe');
    this.frame.allow = 'autoplay';
    this.frame.src = 'https://w.soundcloud.com/player/?url=' + encodeURIComponent(song.url)
      + '&auto_play=true&buying=false&sharing=false&download=false&show_artwork=false&visual=false';
    host.appendChild(this.frame);
    const E = SC.Widget.Events;
    this.w = SC.Widget(this.frame);
    this.w.bind(E.READY, () => {
      if (this.dead) return;
      this.ready = true;
      this.w.setVolume(this.vol * 100);
      const exp = M.pos(id);
      if (song.synced && exp > 3000) this.w.seekTo(exp);
      this.w.play();
      this.w.getDuration((d) => { if (d > 0) report(this, 'duration', d); });
    });
    this.w.bind(E.PLAY, () => {
      if (this.dead) return;
      this.playing = true;
      if (!this.started) { this.started = true; report(this, 'playing', this.t || 0); }
    });
    this.w.bind(E.PAUSE, () => { this.playing = false; });
    this.w.bind(E.PLAY_PROGRESS, (e) => {
      this.t = e.currentPosition;
      this.tAt = performance.now();
      this.playing = true;
      if (!this.started) { this.started = true; report(this, 'playing', this.t); }
    });
    this.w.bind(E.FINISH, () => report(this, 'ended'));
    this.w.bind(E.ERROR, () => report(this, 'error', 0));
  }
  setVol(v) { this.vol = v; if (this.ready) this.w.setVolume(v * 100); }
  time() { return this.t == null ? null : (this.playing ? this.t + Math.min(performance.now() - this.tAt, 350) : this.t); }
  smoothTime() { return this.time(); }
  seek(ms) { if (this.ready) { this.w.seekTo(ms); this.t = ms; this.tAt = performance.now(); } }
  destroy() { this.dead = true; try { this.w && this.w.pause(); } catch (e) {} this.frame && this.frame.remove(); }
}

class FilePlayer {
  constructor(id, song, vol) {
    Object.assign(this, { id, song, ready: false, started: false, playing: false, dead: false });
    this.a = new Audio(song.url);
    this.a.loop = false;
    this.a.volume = vol;
    this.a.addEventListener('loadedmetadata', () => {
      this.ready = true;
      const exp = M.pos(id);
      if (song.synced && exp > 3000) this.a.currentTime = exp / 1000;
      if (isFinite(this.a.duration)) report(this, 'duration', this.a.duration * 1000);
    });
    this.a.addEventListener('playing', () => {
      this.ready = true;
      this.playing = true;
      if (!this.started) { this.started = true; report(this, 'playing', this.a.currentTime * 1000); }
    });
    this.a.addEventListener('pause', () => { this.playing = false; });
    this.a.addEventListener('ended', () => report(this, 'ended'));
    this.a.addEventListener('error', () => report(this, 'error', 0));
    this.a.play().catch(() => {});
  }
  setVol(v) { this.a.volume = Math.max(0, Math.min(1, v)); }
  time() { return this.a.readyState > 0 ? this.a.currentTime * 1000 : null; }
  smoothTime() { return this.time(); }
  seek(ms) { this.a.currentTime = ms / 1000; }
  destroy() { this.dead = true; this.a.pause(); this.a.removeAttribute('src'); this.a.load(); }
}

function create(id, song, vol) {
  const P = song.kind === 'yt' ? YTPlayer : song.kind === 'sc' ? SCPlayer : FilePlayer;
  const p = new P(id, song, vol);
  p.seq = song.seq;
  return p;
}
function stop(id) { if (players[id]) { players[id].destroy(); delete players[id]; } }

M.on('audio', ({ id, on, vol }) => {
  const b = M.boxes[id], song = b && b.state && b.state.song;
  if (!on || !song || song.paused) { stop(id); delete lastVol[id]; return; }
  lastVol[id] = vol;
  let p = players[id];
  if (p && p.seq !== song.seq) { stop(id); p = null; }
  if (!p) p = players[id] = create(id, song, vol);
  p.setVol(vol);
});

M.on('box', ({ id, state }) => {
  if (!state) { delete M.boxes[id]; stop(id); M.onBox && M.onBox(id); return; }
  const old = M.boxes[id] && M.boxes[id].state;
  M.boxes[id] = { state, recvAt: performance.now() };
  const s = state.song;
  const p = players[id];
  if (!s || s.paused) stop(id);
  else if ((p && p.seq !== s.seq) || (!p && (lastVol[id] || 0) > 0.004)) {
    // new song on a boombox/speaker we are already listening to: switch right away
    stop(id);
    players[id] = create(id, s, lastVol[id] || 0.5);
  }
  M.onBox && M.onBox(id, old);
});

// Keep everyone tightly synced + client-side end watchdog (in case YouTube off-screen iframe skips state 0)
setInterval(() => {
  for (const id in players) {
    const p = players[id];
    const st = M.boxes[id] && M.boxes[id].state;
    const s = st && st.song;
    if (!s || s.paused) continue;
    const t = p.time();
    if (t == null) continue;
    const dur = s.duration || (p.p && p.p.getDuration ? p.p.getDuration() * 1000 : 0);
    if (dur > 3000 && !p.durSent && Number(st.owner) === Number(M.me)) {
      p.durSent = true;
      report(p, 'duration', dur);
    }
    if (dur > 3000 && t >= dur - 400 && !p.endedSent && Number(st.owner) === Number(M.me)) {
      p.endedSent = true;
      p.playing = false;
      report(p, 'ended');
      continue;
    }
    if (!p.started || !s.synced) continue;
    const exp = M.pos(id);
    if (Math.abs(t - exp) > 850 && (!dur || exp < dur - 3000)) p.seek(exp);
  }
}, 1000);
