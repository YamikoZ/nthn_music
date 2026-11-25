-- Song title (YouTube / SoundCloud oEmbed) and synced lyrics (lrclib.net), cached in the database.
Lyrics = { mem = {} }
local L = Config.Lyrics

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS nthn_music_lyrics (
        song_key VARCHAR(160) NOT NULL PRIMARY KEY,
        title VARCHAR(200) NULL,
        status VARCHAR(16) NOT NULL,
        lyric_lines LONGTEXT NULL,
        fetched_at INT NOT NULL
    )]])
end)

local function http(url)
    local p = promise.new()
    PerformHttpRequest(url, function(code, body) p:resolve({ code = code, body = body }) end, 'GET', '',
        { ['User-Agent'] = L.userAgent, ['Accept'] = 'application/json' })
    return Citizen.Await(p)
end

local function enc(s)
    return (tostring(s):gsub('[^%w%-_%.~]', function(c) return ('%%%02X'):format(c:byte()) end))
end

local function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')) end

-- "ARTIST - Song (Official MV) [4K] | Label" -> "ARTIST - Song"
local function cleanTitle(title)
    local t = tostring(title or '')
    t = t:gsub('%b()', ' '):gsub('%b[]', ' '):gsub('【.-】', ' '):gsub('「.-」', ' '):gsub('『.-』', ' ')
    t = t:gsub('|.*$', ''):gsub('｜.*$', '')
    for _, w in ipairs({ 'Official Music Video', 'Official Video', 'Official MV', 'Official Audio', 'Lyric Video', 'Lyrics', 'Visualizer', 'M/V' }) do
        t = t:gsub(w:gsub('%a', function(c) return '[' .. c:upper() .. c:lower() .. ']' end), ' ')
    end
    t = t:gsub('%f[%w]MV%f[%W]', ' '):gsub('%s+', ' ')
    return trim(t)
end

-- song title from the link (empty for a plain mp3 link)
function Lyrics.Meta(song)
    local url
    if song.kind == 'yt' then
        url = 'https://www.youtube.com/oembed?format=json&url=' .. enc('https://www.youtube.com/watch?v=' .. song.id)
    elseif song.kind == 'sc' then
        url = 'https://soundcloud.com/oembed?format=json&url=' .. enc(song.url)
    else
        local name = song.url:match('/([^/%?]+)%.%w+%f[^%w]') or song.url:match('/([^/%?]+)$') or 'mp3'
        return (name:gsub('%%20', ' '):gsub('[_%+]', ' ')), nil
    end
    local r = http(url)
    if r.code ~= 200 or not r.body then return nil, nil end
    local ok, data = pcall(json.decode, r.body)
    if not ok or type(data) ~= 'table' then return nil, nil end
    local title, author = tostring(data.title or ''), tostring(data.author_name or '')
    if song.kind == 'sc' then title = title:gsub(' by .-$', '') end
    return title:sub(1, 200), author:gsub(' %- Topic$', ''):sub(1, 100)
end

local function parseLrc(s)
    local out = {}
    for line in (tostring(s) .. '\n'):gmatch('(.-)\r?\n') do
        local stamps, text = {}, line
        while true do
            local m, sec, rest = text:match('^%[(%d+):(%d+%.?%d*)%](.*)$')
            if not m then break end
            stamps[#stamps + 1] = math.floor((tonumber(m) * 60 + tonumber(sec)) * 1000)
            text = rest
        end
        text = trim(text):sub(1, 140)
        for _, t in ipairs(stamps) do out[#out + 1] = { t = t, text = text } end
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    while #out > 400 do table.remove(out) end
    return out
end

-- plain (untimed) lyrics: spread the lines over the song
local function spreadPlain(s, durationMs)
    local lines = {}
    for line in (tostring(s) .. '\n'):gmatch('(.-)\r?\n') do
        line = trim(line)
        if line ~= '' then lines[#lines + 1] = line:sub(1, 140) end
    end
    if #lines == 0 or not durationMs or durationMs < 30000 then return nil end
    local a, b = durationMs * .08, durationMs * .94
    local out = {}
    for i, text in ipairs(lines) do out[i] = { t = math.floor(a + (b - a) * (i - 1) / #lines), text = text } end
    return out
end

-- "abc - def!" -> "abcdef" (Thai / Korean / Japanese letters stay)
local function norm(s) return (tostring(s or ''):lower():gsub('[%p%s]', '')) end
local function has(v) return type(v) == 'string' and v ~= '' end

-- one lrclib search. Returns the best hit as
--   tier 1: synced lyrics, same length (+-8 s)           -> 'synced'
--   tier 2: synced lyrics of another version (live, cover, remix: +-60 s), times stretched to this length -> 'plain'
--   tier 3: plain lyrics (+-60 s), spread over the song  -> 'plain'
-- A hit only counts when its track name appears in what we searched for (no random songs).
local function search(query, durationMs)
    local r = http('https://lrclib.net/api/search?q=' .. enc(query))
    if r.code ~= 200 or not r.body then return nil end
    local ok, list = pcall(json.decode, r.body)
    if not ok or type(list) ~= 'table' then return nil end
    local nq = norm(query)
    local best
    for _, it in ipairs(list) do
        local tn = type(it) == 'table' and norm(it.trackName) or ''
        if tn ~= '' and not it.instrumental and nq:find(tn, 1, true) then
            local itMs = (tonumber(it.duration) or 0) * 1000
            local diff = (durationMs and itMs > 0) and math.abs(itMs - durationMs) or 0
            local tier
            if has(it.syncedLyrics) and diff < 8000 then tier = 1
            elseif has(it.syncedLyrics) and diff < 60000 then tier = 2
            elseif has(it.plainLyrics) and diff < 60000 then tier = 3 end
            if tier and (not best or tier < best.tier or (tier == best.tier and diff < best.diff)) then
                best = { tier = tier, diff = diff, it = it, ms = itMs }
            end
        end
    end
    if not best then return nil end
    local it = best.it
    if best.tier == 1 then return 'synced', parseLrc(it.syncedLyrics), 1 end
    if best.tier == 2 then
        local lines, k = parseLrc(it.syncedLyrics), (durationMs and best.ms > 0) and durationMs / best.ms or 1
        for _, l in ipairs(lines) do l.t = math.floor(l.t * k) end
        return 'plain', lines, 2
    end
    local lines = spreadPlain(it.plainLyrics, durationMs or best.ms)
    if lines then return 'plain', lines, 3 end
    return nil
end

-- "A x B & C feat. D" -> "A"
local function firstArtist(s)
    s = tostring(s or '')
    for _, sep in ipairs({ ' x ', ' X ', ' & ', ',', ' feat', ' Feat', ' FEAT', ' ft%.', ' Ft%.', ' with ' }) do
        local i = s:find(sep)
        if i then s = s:sub(1, i - 1) end
    end
    return trim(s)
end

-- the searches to try, best guess first (at most 5)
local function queries(title, artist)
    local base, out, seen = cleanTitle(title), {}, {}
    local function add(q)
        q = trim(q):gsub('%s+', ' ')
        if #q >= 2 and not seen[q:lower()] and #out < 5 then seen[q:lower()] = true out[#out + 1] = q end
    end
    if has(artist) and not base:lower():find(artist:lower(), 1, true) then add(firstArtist(artist) .. ' ' .. base) end
    add(base)
    -- "Artist - Song" or "Song - Artist"
    local a, b
    for _, dash in ipairs({ '%-', '–', '—', '~' }) do
        a, b = base:match('^(.-)%s+' .. dash .. '%s+(.+)$')
        if a then break end
    end
    if a then
        add(b .. ' ' .. firstArtist(a))
        add(a .. ' ' .. firstArtist(b))
        add(b)
    elseif has(artist) then
        add(base)
    end
    return out
end

--- returns title, status ('synced' | 'plain' | 'none'), lines
--- getDuration(): the song length the owner's player reported (may be nil for a few seconds)
function Lyrics.Fetch(song, getDuration)
    local key = song.key
    local cached = Lyrics.mem[key]
    if cached then return cached.title, cached.status, cached.lines end

    local row = MySQL.single.await('SELECT title, status, lyric_lines, fetched_at FROM nthn_music_lyrics WHERE song_key = ?', { key })
    if row and (row.status ~= 'none' or os.time() - row.fetched_at < L.retryNotFoundHours * 3600) then
        local lines = row.lyric_lines and json.decode(row.lyric_lines) or nil
        Lyrics.mem[key] = { title = row.title, status = row.status, lines = lines }
        return row.title, row.status, lines
    end

    local title, artist = Lyrics.Meta(song)
    local status, lines = 'none', nil
    if L.enabled and title and title ~= '' then
        -- wait a moment for the owner's player to report the length (better match)
        local t = GetGameTimer() + 4000
        while not getDuration() and GetGameTimer() < t do Wait(250) end
        local dur = getDuration()
        -- try a few ways of writing the title; stop at the first exact (synced, same length) hit
        local bestTier
        for _, q in ipairs(queries(title, artist)) do
            local st, ls, tier = search(q, dur)
            if st and (not bestTier or tier < bestTier) then status, lines, bestTier = st, ls, tier end
            if bestTier == 1 then break end
        end
    end

    Lyrics.mem[key] = { title = title, status = status, lines = lines }
    MySQL.insert('INSERT INTO nthn_music_lyrics (song_key, title, status, lyric_lines, fetched_at) VALUES (?, ?, ?, ?, ?) '
        .. 'ON DUPLICATE KEY UPDATE title = VALUES(title), status = VALUES(status), lyric_lines = VALUES(lyric_lines), fetched_at = VALUES(fetched_at)',
        { key, title, status, lines and json.encode(lines) or nil, os.time() })
    return title, status, lines
end
