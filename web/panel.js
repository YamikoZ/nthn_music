// The boombox panel (only the wearer opens it): link, pause / stop, volume, lyric style and colours,
// plus this player's own settings for other people's radios.
(() => {
  const $ = (id) => document.getElementById(id);
  const panel = $('panel');
  const STYLE_NAMES = [
    ['aura', 'ออร่าพลังงาน', 'AURA'], ['free', 'หิ่งห้อย', 'FREE'], ['orbit', 'วงโคจร 3D', 'ORBIT'],
    ['trail', 'ทิ้งรอยตามทาง', 'TRAIL'], ['burst', 'ระเบิดกระจาย', 'BURST'], ['pop', 'เด้งเหนือหัว', 'POP'],
    ['karaoke', 'คาราโอเกะ', 'KARAOKE'], ['halo', 'วงแหวนพื้น', 'HALO'], ['neon', 'นีออนพิมพ์ดีด', 'NEON'],
  ];
  const PAL_NAMES = [['jtown', 'JTown'], ['sunset', 'Sunset'], ['ocean', 'Ocean'], ['fire', 'Fire'], ['rainbow', 'Rainbow'], ['gang', 'สีแก๊ง']];
  const LYRIC_TEXT = { searching: 'กำลังหาเนื้อเพลง…', synced: 'เนื้อเพลง ✓', plain: 'เนื้อเพลง (ไม่ตรงจังหวะ)', none: 'ไม่พบเนื้อเพลง' };

  let state = null;
  let activeId = null;
  let open = false;

  function msg(text, err) { $('msg').textContent = text || ''; $('msg').className = err ? 'err' : ''; }

  // buttons for styles and palettes
  for (const [key, name, tag] of STYLE_NAMES) {
    const b = document.createElement('button');
    b.type = 'button'; b.dataset.key = key;
    b.append(name);
    const i = document.createElement('i'); i.textContent = tag; b.appendChild(i);
    b.onclick = () => act('style', { style: key });
    $('styles').appendChild(b);
  }
  for (const [key, name] of PAL_NAMES) {
    const b = document.createElement('button');
    b.type = 'button'; b.dataset.key = key;
    const sw = document.createElement('b'); b.appendChild(sw); b.append(name);
    b.onclick = () => act('palette', { palette: key, color: $('gangColor').value });
    $('pals').appendChild(b);
  }
  function paintSwatches() {
    const { PALS, gangStops } = window.LyricPalettes || {};
    if (!PALS) return;
    for (const b of $('pals').children) {
      const st = b.dataset.key === 'gang' ? gangStops($('gangColor').value) : PALS[b.dataset.key];
      b.querySelector('b').style.background = `linear-gradient(90deg, ${st.join(', ')})`;
    }
  }
  const pressed = (list, key) => { for (const b of list.children) b.setAttribute('aria-pressed', String(b.dataset.key === key)); };

  function render() {
    if (!state) return;
    const isSpeaker = state.kind === 'speaker' || (activeId && String(activeId).startsWith('s:'));
    if ($('pSub')) $('pSub').textContent = isSpeaker ? 'JTOWN · SPEAKER' : 'JTOWN · BOOMBOX';
    if ($('pTitle')) $('pTitle').textContent = isSpeaker ? 'ลำโพงตั้งพื้น' : 'วิทยุสะพายหลัง';
    if ($('pHint')) $('pHint').textContent = isSpeaker
      ? 'YouTube, SoundCloud หรือลิงก์ไฟล์ .mp3 · คนรอบลำโพง ~38 ม. ได้ยิน'
      : 'YouTube, SoundCloud หรือลิงก์ไฟล์ .mp3 · คนในระยะ ~28 ม. ได้ยิน';
    $('removeBtn').textContent = isSpeaker ? 'เก็บลำโพง' : 'ถอดวิทยุ';
    const s = state.song;
    $('disc').classList.toggle('spin', !!(s && !s.paused));
    $('stateChip').textContent = !s ? 'ยังไม่ได้เปิดเพลง' : s.paused ? 'หยุดชั่วคราว' : 'กำลังเล่น';
    $('songTitle').textContent = s ? (s.title || 'กำลังโหลด…') : 'วางลิงก์เพลงด้านล่าง';
    const lc = $('lyricChip');
    lc.hidden = !s;
    if (s) { lc.textContent = LYRIC_TEXT[s.lyrics] || ''; lc.className = 'chip ' + (s.lyrics === 'synced' || s.lyrics === 'plain' ? 'ok' : 'ghost'); }
    $('pauseBtn').disabled = $('stopBtn').disabled = $('skipBtn').disabled = !s;
    $('pauseBtn').textContent = s && s.paused ? 'เล่นต่อ' : 'หยุดชั่วคราว';
    if ($('playBtn')) $('playBtn').textContent = s ? '+ เพิ่มคิว' : 'เล่น';
    // Render FIFO queue list
    const q = Array.isArray(state.queue) ? state.queue : [];
    if ($('qCount')) $('qCount').textContent = `${q.length} เพลง`;
    if ($('qClearBtn')) $('qClearBtn').hidden = q.length === 0;
    const ql = $('qList');
    if (ql) {
      ql.textContent = '';
      if (q.length === 0) {
        const sm = document.createElement('small');
        sm.className = 'hint';
        sm.textContent = 'ไม่มีเพลงในคิว — จบเพลงนี้จะหยุดทันที (ไม่วนซ้ำ)';
        ql.appendChild(sm);
      } else {
        q.forEach((item, idx) => {
          const row = document.createElement('div');
          row.className = 'q-item';
          const num = document.createElement('span');
          num.className = 'q-num';
          num.textContent = String(idx + 1);
          const ttl = document.createElement('span');
          ttl.className = 'q-title';
          ttl.textContent = item.title || 'เพลงในคิว';
          const del = document.createElement('button');
          del.type = 'button';
          del.className = 'q-del';
          del.title = 'ลบออกจากคิว';
          del.textContent = '×';
          del.onclick = () => act('qremove', { qid: item.qid });
          row.append(num, ttl, del);
          ql.appendChild(row);
        });
      }
    }
    if (document.activeElement !== $('vol')) $('vol').value = Math.round((state.volume ?? .6) * 100);
    $('volText').textContent = Math.round((state.volume ?? .6) * 100) + '%';
    const off = state.lyricOffset || 0;
    if ($('syncText')) {
      $('syncText').textContent = off === 0 ? 'ตรงเวลา (0.0 วิ)'
        : off < 0 ? `ช้าลง ${(Math.abs(off) / 1000).toFixed(1)} วิ`
        : `เร็วขึ้น ${(off / 1000).toFixed(1)} วิ`;
    }
    pressed($('styles'), state.style);
    pressed($('pals'), state.palette);
    if (state.color && document.activeElement !== $('gangColor')) $('gangColor').value = state.color;
    paintSwatches();
  }

  // progress bar of our active boombox / speaker song (reads real audio playback when available!)
  setInterval(() => {
    if (!open || !state || !state.song || !activeId) { $('bar').style.width = '0'; return; }
    const d = state.song.duration;
    const rawP = M.lyricPos(activeId);
    const p = rawP != null ? Math.max(0, rawP - (state.lyricOffset || 0)) : M.pos(activeId);
    $('bar').style.width = d ? Math.min(100, p / d * 100).toFixed(1) + '%' : '0';
  }, 500);

  async function act(action, data) {
    const r = await post('act', { id: activeId, action, data });
    if (!r) return msg('ไม่ได้รับผลตอบกลับ', true);
    if (r.state) { state = r.state; render(); }
    msg(r.message || '', !r.ok);
    return r;
  }

  $('urlForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    const url = $('url').value.trim();
    if (!url) return msg('วางลิงก์เพลงก่อน', true);
    const wasPlaying = !!(state && state.song);
    const r = await act('play', { url });
    if (r && r.ok) { $('url').value = ''; if (!r.message) msg(wasPlaying ? 'เพิ่มเข้าคิวแล้ว' : 'กำลังเปิดเพลง…'); }
  });
  $('pauseBtn').onclick = () => act(state && state.song && state.song.paused ? 'resume' : 'pause');
  $('skipBtn').onclick = () => act('skip');
  $('stopBtn').onclick = () => act('stop');
  if ($('qClearBtn')) $('qClearBtn').onclick = () => act('qclear');
  $('removeBtn').onclick = () => act('remove');
  for (const btn of document.querySelectorAll('[data-sync]')) {
    btn.onclick = () => {
      const val = Number(btn.dataset.sync);
      act('sync', val === 0 ? { reset: true } : { delta: val });
    };
  }
  let volTimer;
  $('vol').addEventListener('input', (e) => {
    $('volText').textContent = e.target.value + '%';
    clearTimeout(volTimer);
    volTimer = setTimeout(() => act('volume', { volume: e.target.value / 100 }), 200);
  });
  $('gangColor').addEventListener('input', paintSwatches);
  $('gangColor').addEventListener('change', () => act('palette', { palette: 'gang', color: $('gangColor').value }));

  // my own settings
  function sendSettings() {
    M.settings.others = $('others').value / 100;
    M.settings.showOthers = $('showOthers').checked;
    $('othersText').textContent = $('others').value + '%';
    post('settings', { others: M.settings.others, showOthers: M.settings.showOthers });
  }
  $('others').addEventListener('change', sendSettings);
  $('others').addEventListener('input', () => { $('othersText').textContent = $('others').value + '%'; });
  $('showOthers').addEventListener('change', sendSettings);

  function close() { post('close'); }
  $('close').onclick = close;
  window.addEventListener('keydown', (e) => { if (open && e.key === 'Escape') close(); });

  // Reliable mouse-wheel scrolling everywhere inside the panel (even over buttons/ranges in FiveM CEF)
  panel.addEventListener('wheel', (e) => {
    const body = $('panelBody');
    if (!body) return;
    const q = e.target && e.target.closest ? e.target.closest('.q-list') : null;
    if (q && q.scrollHeight > q.clientHeight + 1) {
      const atTop = q.scrollTop <= 0 && e.deltaY < 0;
      const atBot = q.scrollTop + q.clientHeight >= q.scrollHeight - 1 && e.deltaY > 0;
      if (!atTop && !atBot) {
        q.scrollTop += e.deltaY;
        e.preventDefault();
        return;
      }
    }
    body.scrollTop += e.deltaY;
    e.preventDefault();
  }, { passive: false });

  M.on('panel', (d) => {
    open = !!d.open;
    panel.hidden = !open;
    if (!open) { activeId = null; return; }
    activeId = d.id || activeId;
    state = d.state || state;
    const s = d.settings || M.settings || {};
    $('others').value = Math.round((s.others ?? 1) * 100);
    $('othersText').textContent = $('others').value + '%';
    $('showOthers').checked = s.showOthers !== false;
    msg('');
    render();
    if ($('panelBody')) $('panelBody').scrollTop = 0;
    setTimeout(() => $('url').focus({ preventScroll: true }), 50);
  });
  // our active boombox / speaker changed (title found, lyrics found, song ended ...)
  M.on('box', ({ id, state: st }) => {
    if (!activeId || id !== activeId) return;
    state = st;
    if (open) { if (!st) close(); else render(); }
  });
})();
