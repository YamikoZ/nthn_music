-- nthn_music server: wearable boomboxes ("b:<src>") + floor-standing speakers ("s:<src>"),
-- what each plays and where the song is (position in ms).
-- Every client gets the same state; each client decides itself whether it is close enough to hear / see lyrics.
local T = Config.Text
local boxes = {}             -- [boxId] = { id, owner, kind, name, coords?, volume, style, palette, color, lyricOffset, song = {...}, queue = {...} }
local lastAct, lastSong = {}, {}
local seq, qseq = 0, 0

local STYLE, PAL = {}, {}
for _, s in ipairs(Config.Styles) do STYLE[s] = true end
for _, p in ipairs(Config.Palettes) do PAL[p] = true end

local function bbId(src) return 'b:' .. tostring(src) end
local function spId(src) return 's:' .. tostring(src) end

local function notify(src, msg, kind) TriggerClientEvent('esx:showNotification', src, msg, kind or 'info') end
local function isAdmin(src)
    if src == 0 then return true end
    local x = ESX.GetPlayerFromId(src)
    return x ~= nil and Config.AdminGroups[x.getGroup()] == true
end

-- what every client sees (position computed now, so late joiners land in the right place)
local function pub(boxId)
    local b = boxes[boxId]
    if not b then return nil end
    local s = b.song
    local qlist = {}
    for i, item in ipairs(b.queue or {}) do
        qlist[i] = { qid = item.qid, title = item.title, kind = item.kind }
    end
    return {
        id = b.id, owner = b.owner, kind = b.kind, name = b.name, coords = b.coords,
        volume = b.volume, style = b.style, palette = b.palette, color = b.color,
        lyricOffset = b.lyricOffset or 0,
        queue = qlist,
        song = s and {
            seq = s.seq, kind = s.kind, id = s.id, url = s.url, key = s.key, title = s.title,
            paused = s.paused, pos = s.paused and s.pausedPos or (GetGameTimer() - s.startedAt),
            lyrics = s.lyrics, duration = s.duration, synced = s.synced == true,
        } or nil,
    }
end
local function push(boxId) TriggerClientEvent('nthn_music:box', -1, boxId, pub(boxId)) end

-- links: YouTube (watch / youtu.be / shorts / music), SoundCloud, or a direct audio file
local function parseUrl(url)
    url = tostring(url or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if #url > 400 or not url:match('^https?://') then return nil end
    local id = url:match('youtu%.be/([%w_%-]+)') or url:match('[?&]v=([%w_%-]+)') or url:match('/shorts/([%w_%-]+)')
        or url:match('/embed/([%w_%-]+)') or url:match('/live/([%w_%-]+)')
    if url:match('^https?://[%w%.]*youtu%.?be') and id and #id == 11 then
        return { kind = 'yt', id = id, url = 'https://www.youtube.com/watch?v=' .. id, key = 'yt:' .. id }
    end
    if url:match('^https://[%w%.]*soundcloud%.com/') then
        local clean = url:gsub('%?.*$', '')
        return { kind = 'sc', url = clean, key = 'sc:' .. clean:sub(1, 150) }
    end
    if url:match('^https://') and (url:lower():match('%.mp3%f[^%w]') or url:lower():match('%.ogg%f[^%w]') or url:lower():match('%.m4a%f[^%w]')) then
        return { kind = 'file', url = url, key = 'file:' .. url:sub(1, 150) }
    end
    return nil
end

local function hasItem(xPlayer, itemName)
    local it = xPlayer.getInventoryItem(itemName)
    return it and (it.count or 0) > 0
end

local function removeBox(boxId, msg)
    local b = boxes[boxId]
    if not b then return end
    local owner = b.owner
    boxes[boxId] = nil
    push(boxId)
    if msg and owner then notify(owner, msg, 'info') end
end

-- items -----------------------------------------------------------------------------------------------------
MySQL.ready(function()
    MySQL.insert.await('INSERT IGNORE INTO items (name, label, weight, rare, can_remove) VALUES (?, ?, ?, 0, 1)',
        { Config.Item, Config.ItemLabel, Config.ItemWeight })
    if Config.SpeakerItem then
        MySQL.insert.await('INSERT IGNORE INTO items (name, label, weight, rare, can_remove) VALUES (?, ?, ?, 0, 1)',
            { Config.SpeakerItem, Config.SpeakerItemLabel, Config.SpeakerItemWeight })
    end
end)

-- 1. Wearable Boombox
ESX.RegisterUsableItem(Config.Item, function(src)
    local x = ESX.GetPlayerFromId(src)
    if not x then return end
    local id = bbId(src)
    if not boxes[id] then
        boxes[id] = {
            id = id, owner = src, kind = 'boombox', name = x.getName(), queue = {},
            volume = Config.DefaultVolume, style = Config.DefaultStyle, palette = 'jtown', color = '#ff3fa4',
        }
        push(id)
        notify(src, T.worn, 'success')
        TriggerClientEvent('nthn_music:worn', src, id)
    else
        TriggerClientEvent('nthn_music:openPanel', src, id)
    end
end)

-- 2. Floor-standing Speaker (jtown_speaker)
if Config.SpeakerItem then
    ESX.RegisterUsableItem(Config.SpeakerItem, function(src)
        local x = ESX.GetPlayerFromId(src)
        if not x then return end
        local id = spId(src)
        if not boxes[id] then
            TriggerClientEvent('nthn_music:requestPlaceSpeaker', src)
        else
            TriggerClientEvent('nthn_music:openPanel', src, id)
        end
    end)
end

ESX.RegisterServerCallback('nthn_music:placeSpeaker', function(src, cb, coords)
    local x = ESX.GetPlayerFromId(src)
    if not x or not hasItem(x, Config.SpeakerItem) then
        return cb({ ok = false, message = T.speakerNoItem })
    end
    if type(coords) ~= 'table' or not tonumber(coords.x) or not tonumber(coords.y) or not tonumber(coords.z) then
        return cb({ ok = false })
    end
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then
        local pc = GetEntityCoords(ped)
        local dist = #(vector3(tonumber(coords.x), tonumber(coords.y), tonumber(coords.z)) - pc)
        if dist > 6.0 then return cb({ ok = false }) end
    end
    local id = spId(src)
    if not boxes[id] then
        boxes[id] = {
            id = id, owner = src, kind = 'speaker', name = x.getName(), queue = {},
            coords = {
                x = tonumber(coords.x),
                y = tonumber(coords.y),
                z = tonumber(coords.z),
                h = tonumber(coords.h) or 0.0,
            },
            volume = Config.DefaultVolume, style = Config.DefaultStyle, palette = 'jtown', color = '#ff3fa4',
        }
        push(id)
        notify(src, T.speakerPlaced, 'success')
    end
    cb({ ok = true, id = id, state = pub(id) })
end)

-- lyrics: looked up in the background; the song may change meanwhile (seq)
local function lookup(boxId, s)
    CreateThread(function()
        local title, status, lines = Lyrics.Fetch(s, function() return s.duration end)
        local b = boxes[boxId]
        if not b or b.song ~= s then return end
        s.title = (title and title ~= '') and title or s.title
        s.lyrics = status
        if lines then TriggerClientEvent('nthn_music:lyrics', -1, s.key, lines) end
        push(boxId)
    end)
end

-- background title lookup for songs waiting in the queue
local function lookupQueueTitle(boxId, item)
    local cached = Lyrics.mem[item.key]
    if cached and cached.title and cached.title ~= '' then
        item.title = cached.title
        return
    end
    CreateThread(function()
        local title = Lyrics.Meta(item)
        local b = boxes[boxId]
        if not b or not title or title == '' then return end
        for _, q in ipairs(b.queue or {}) do
            if q == item then
                q.title = title
                push(boxId)
                return
            end
        end
    end)
end

local function startSong(b, song)
    seq = seq + 1
    song.seq = seq
    song.startedAt = GetGameTimer()
    song.paused = false
    song.pausedPos = nil
    song.lyrics = 'searching'
    song.synced = false
    song.duration = nil
    if not song.title or song.title == '' then
        song.title = song.kind == 'yt' and 'YouTube' or song.kind == 'sc' and 'SoundCloud' or 'ไฟล์เพลง'
    end
    b.lyricOffset = 0
    b.song = song
    lookup(b.id, song)
end

-- Advance to next song in FIFO queue; if queue is empty, stop completely (NEVER loop!)
local function advanceQueue(b)
    b.queue = b.queue or {}
    if #b.queue > 0 then
        local nextSong = table.remove(b.queue, 1)
        startSong(b, nextSong)
        return true
    end
    b.song = nil
    b.lyricOffset = 0
    return false
end

-- panel actions ------------------------------------------------------------------------------------------------
local acts = {}

function acts.prefs(src, b, d)
    if STYLE[d.style] then b.style = d.style end
    if PAL[d.palette] then b.palette = d.palette end
    if type(d.color) == 'string' and d.color:match('^#%x%x%x%x%x%x$') then b.color = d.color end
    if tonumber(d.volume) then b.volume = math.max(0.0, math.min(1.0, tonumber(d.volume))) end
    return true
end
acts.style = acts.prefs
acts.palette = acts.prefs
acts.volume = acts.prefs

function acts.play(src, b, d)
    local song = parseUrl(d.url)
    if not song then return false, T.badUrl end
    local wait = (lastSong[src] or 0) + Config.SongCooldown - os.time()
    if wait > 0 then return false, T.cooldown:format(wait) end
    lastSong[src] = os.time()
    song.title = song.kind == 'yt' and 'YouTube' or song.kind == 'sc' and 'SoundCloud' or 'ไฟล์เพลง'
    b.queue = b.queue or {}

    -- If a song is already playing (and not forced to replace), append to FIFO queue!
    if b.song and not d.now then
        local maxQ = Config.MaxQueue or 15
        if #b.queue >= maxQ then return false, T.queueFull:format(maxQ) end
        qseq = qseq + 1
        song.qid = qseq
        b.queue[#b.queue + 1] = song
        lookupQueueTitle(b.id, song)
        return true, T.queued:format(#b.queue)
    end

    startSong(b, song)
    return true
end

function acts.skip(src, b)
    if not b.song then return false end
    local hasNext = advanceQueue(b)
    return true, hasNext and T.skipped or T.ended
end

function acts.qremove(src, b, d)
    local qid = tonumber(d.qid)
    if not qid or not b.queue then return false end
    for i, item in ipairs(b.queue) do
        if item.qid == qid then
            table.remove(b.queue, i)
            return true
        end
    end
    return false
end

function acts.qclear(src, b)
    b.queue = {}
    return true
end

function acts.sync(src, b, d)
    if d.reset then
        b.lyricOffset = 0
    elseif tonumber(d.delta) then
        local v = (b.lyricOffset or 0) + math.floor(tonumber(d.delta))
        b.lyricOffset = math.max(-30000, math.min(30000, v))
    elseif tonumber(d.offset) then
        b.lyricOffset = math.max(-30000, math.min(30000, math.floor(tonumber(d.offset))))
    end
    return true
end

function acts.pause(src, b)
    local s = b.song
    if not s or s.paused then return false end
    s.pausedPos, s.paused = GetGameTimer() - s.startedAt, true
    return true
end

function acts.resume(src, b)
    local s = b.song
    if not s or not s.paused then return false end
    s.startedAt, s.paused = GetGameTimer() - (s.pausedPos or 0), false
    return true
end

function acts.stop(src, b)
    b.song = nil
    b.queue = {}
    b.lyricOffset = 0
    return true
end
function acts.remove(src, b)
    removeBox(b.id, b.kind == 'speaker' and T.speakerRemoved or T.removed)
    return true
end

ESX.RegisterServerCallback('nthn_music:act', function(src, cb, action, data, boxId)
    local now = GetGameTimer()
    if lastAct[src] and now - lastAct[src] < 200 then return cb({ ok = false }) end
    lastAct[src] = now
    local id = (type(boxId) == 'string' and boxId ~= '') and boxId or bbId(src)
    if action == 'state' then return cb({ ok = true, state = pub(id) }) end
    local b = boxes[id]
    local fn = acts[action]
    if not b or b.owner ~= src then
        local err = id:sub(1, 2) == 's:' and T.speakerNotPlaced or T.notWearing
        return cb({ ok = false, message = err })
    end
    if not fn then return cb({ ok = false }) end
    local ok, msg = fn(src, b, type(data) == 'table' and data or {})
    if boxes[id] then push(id) end
    cb({ ok = ok ~= false, message = msg, state = pub(id) })
end)

-- everything at once for a client that just started
ESX.RegisterServerCallback('nthn_music:all', function(src, cb)
    local list, lyrics = {}, {}
    for id in pairs(boxes) do
        list[id] = pub(id)
        local s = boxes[id].song
        local m = s and Lyrics.mem[s.key]
        if m and m.lines then lyrics[s.key] = m.lines end
    end
    cb({ boxes = list, lyrics = lyrics })
end)

-- the owner's player reports the length, the end of the song and errors (only the owner is listened to)
local ERR = { [101] = T.embedBlocked, [150] = T.embedBlocked, [100] = T.notFound, [2] = T.badUrl }
RegisterNetEvent('nthn_music:report', function(boxId, kind, value, songSeq)
    local src = source
    local id = (type(boxId) == 'string' and boxId ~= '') and boxId or bbId(src)
    local b = boxes[id]
    if not b or b.owner ~= src then return end
    local s = b.song
    if not s or s.seq ~= tonumber(songSeq) then return end
    if kind == 'playing' then
        local ms = math.max(0, math.floor(tonumber(value) or 0))
        if not s.paused and not s.synced then
            s.startedAt = GetGameTimer() - ms
            s.synced = true
            push(id)
        end
    elseif kind == 'duration' then
        local ms = tonumber(value)
        if ms and ms > 0 and ms < 4 * 3600 * 1000 and not s.duration then s.duration = math.floor(ms) push(id) end
    elseif kind == 'ended' then
        local hasNext = advanceQueue(b)
        push(id)
        if not hasNext then notify(src, T.ended) end
    elseif kind == 'error' then
        notify(src, ERR[tonumber(value) or 0] or T.playError, 'error')
        advanceQueue(b)
        push(id)
    end
end)

-- Server-side auto-advance watchdog: even if the owner walked out of earshot of their floor speaker,
-- advance to the next queued song (or hard-stop if queue is empty!) when the track finishes!
CreateThread(function()
    while true do
        Wait(1000)
        local now = GetGameTimer()
        for id, b in pairs(boxes) do
            local s = b.song
            if s and not s.paused and s.duration and s.duration > 3000 then
                if (now - s.startedAt) >= (s.duration + 1200) then
                    local hasNext = advanceQueue(b)
                    push(id)
                    if not hasNext then notify(b.owner, T.ended) end
                end
            end
        end
    end
end)

-- lost the item (sold, dropped, stashed): the radio / floor speaker is removed
CreateThread(function()
    while true do
        Wait(10000)
        for id, b in pairs(boxes) do
            local x = ESX.GetPlayerFromId(b.owner)
            if not x then
                boxes[id] = nil
                push(id)
            else
                local needItem = b.kind == 'speaker' and Config.SpeakerItem or Config.Item
                if not hasItem(x, needItem) then
                    removeBox(id, b.kind == 'speaker' and T.speakerNoItem or T.noItem)
                end
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    lastAct[src], lastSong[src] = nil, nil
    for _, id in ipairs({ bbId(src), spId(src) }) do
        if boxes[id] then boxes[id] = nil push(id) end
    end
end)

-- admin: /musicstop <id> stops songs, /boomboxoff <id> removes boombox, /speakeroff <id> removes floor speaker
RegisterCommand('musicstop', function(src, args)
    if not isAdmin(src) then return end
    local target = tonumber(args[1])
    if not target then return end
    local stopped = false
    for _, id in ipairs({ bbId(target), spId(target) }) do
        if boxes[id] and (boxes[id].song or #(boxes[id].queue or {}) > 0) then
            boxes[id].song = nil
            boxes[id].queue = {}
            push(id)
            stopped = true
        end
    end
    if stopped then notify(target, T.stoppedByAdmin, 'error') end
end, false)

RegisterCommand('boomboxoff', function(src, args)
    if not isAdmin(src) then return end
    local target = tonumber(args[1])
    if target then removeBox(bbId(target), T.stoppedByAdmin) end
end, false)

RegisterCommand('speakeroff', function(src, args)
    if not isAdmin(src) then return end
    local target = tonumber(args[1])
    if target then removeBox(spId(target), T.stoppedByAdmin) end
end, false)
