-- nthn_music client: wearable boombox ("b:<src>") + floor-standing speaker ("s:<src>"),
-- distance-based audio volume, [E] interaction near your placed speaker, and synced 3D world lyrics.
local P = Config.Prop
local S = Config.Speaker
local me = GetPlayerServerId(PlayerId())
local boxes = {}          -- [boxId] = public state
local props = {}          -- [boxId] = local object (on back or placed on floor)
local audio = {}          -- [boxId] = last volume sent (nil = not playing here)
local anchors = {}        -- nearest active sources drawing lyrics: { id, kind, ped?, coords?, obj?, vis }
local panelOpen = false
local activePanelId = nil

local function myBoomboxId() return 'b:' .. tostring(me) end
local function mySpeakerId() return 's:' .. tostring(me) end

-- personal settings (this player only)
local settings = { others = 1.0, showOthers = true, style = Config.DefaultStyle, palette = 'jtown', color = '#ff3fa4', volume = Config.DefaultVolume }
do
    local raw = GetResourceKvpString('nthn_music:settings')
    local ok, saved = pcall(json.decode, raw or '')
    if ok and type(saved) == 'table' then for k, v in pairs(saved) do settings[k] = v end end
end
local function saveSettings() SetResourceKvp('nthn_music:settings', json.encode(settings)) end

local function ui(msg) SendNUIMessage(msg) end

-- state from the server ----------------------------------------------------------------------------------
local function setBox(id, st)
    id = tostring(id)
    boxes[id] = st or false   -- false: gone, cleaned up (prop, audio) by the loop below
    ui({ t = 'box', id = id, state = st })
end
RegisterNetEvent('nthn_music:box', setBox)
RegisterNetEvent('nthn_music:lyrics', function(key, lines) ui({ t = 'lyrics', key = key, lines = lines }) end)

local function loadAll()
    ESX.TriggerServerCallback('nthn_music:all', function(data)
        if type(data) ~= 'table' then return end
        for key, lines in pairs(data.lyrics or {}) do ui({ t = 'lyrics', key = key, lines = lines }) end
        for id, st in pairs(data.boxes or {}) do setBox(id, st) end
    end)
end
CreateThread(function()
    while not (ESX.PlayerLoaded or (ESX.IsPlayerLoaded and ESX.IsPlayerLoaded())) do Wait(500) end
    me = GetPlayerServerId(PlayerId())
    ui({ t = 'me', id = me, settings = settings })
    loadAll()
end)

-- Also send 'me' immediately once NUI is ready so live resource restarts never leave M.me == 0!
CreateThread(function()
    Wait(400)
    me = GetPlayerServerId(PlayerId())
    ui({ t = 'me', id = me, settings = settings })
end)

-- panel ---------------------------------------------------------------------------------------------------
local function openPanel(boxId)
    local id = (type(boxId) == 'string' and boxId ~= '') and boxId or myBoomboxId()
    if not boxes[id] then
        local msg = id:sub(1, 2) == 's:' and Config.Text.speakerNotPlaced or Config.Text.notWearing
        return ESX.ShowNotification(msg, 'error')
    end
    activePanelId = id
    panelOpen = true
    me = GetPlayerServerId(PlayerId())
    SetNuiFocus(true, true)
    ui({ t = 'me', id = me, settings = settings })
    ui({ t = 'panel', open = true, id = id, state = boxes[id], settings = settings })
end
local function closePanel()
    if not panelOpen then return end
    panelOpen = false
    activePanelId = nil
    SetNuiFocus(false, false)
    ui({ t = 'panel', open = false })
end
RegisterNetEvent('nthn_music:openPanel', openPanel)
RegisterNetEvent('nthn_music:worn', function(boxId)
    local id = (type(boxId) == 'string' and boxId ~= '') and boxId or myBoomboxId()
    -- bring back the style / colours / volume this player used last time
    ESX.TriggerServerCallback('nthn_music:act', function() openPanel(id) end, 'prefs',
        { style = settings.style, palette = settings.palette, color = settings.color, volume = settings.volume }, id)
end)
RegisterCommand('boombox', function() openPanel(myBoomboxId()) end, false)
RegisterCommand('speaker', function() openPanel(mySpeakerId()) end, false)

-- place floor-standing jtown_speaker in front of player --------------------------------------------------
RegisterNetEvent('nthn_music:requestPlaceSpeaker', function()
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then
        return ESX.ShowNotification(Config.Text.speakerInVehicle, 'error')
    end
    local pos = GetOffsetFromEntityInWorldCoords(ped, 0.0, S.placeDist or 1.35, 0.0)
    local ok, gz = GetGroundZFor_3dCoord(pos.x, pos.y, pos.z + 1.5, false)
    local z = ok and gz or (pos.z - 0.95)
    -- jtown_speaker front (-Y) faces BACK toward the player when heading == player heading!
    local heading = GetEntityHeading(ped)
    ESX.TriggerServerCallback('nthn_music:placeSpeaker', function(reply)
        if not reply or not reply.ok then
            if reply and reply.message then ESX.ShowNotification(reply.message, 'error') end
            return
        end
        local id = reply.id or mySpeakerId()
        if reply.state then setBox(id, reply.state) end
        ESX.TriggerServerCallback('nthn_music:act', function() openPanel(id) end, 'prefs',
            { style = settings.style, palette = settings.palette, color = settings.color, volume = settings.volume }, id)
    end, { x = pos.x, y = pos.y, z = z, h = heading })
end)

RegisterNUICallback('close', function(_, cb) closePanel() cb({ ok = true }) end)
RegisterNUICallback('act', function(data, cb)
    if type(data) ~= 'table' then return cb({ ok = false }) end
    local id = (type(data.id) == 'string' and data.id ~= '') and data.id or activePanelId or myBoomboxId()
    local d = type(data.data) == 'table' and data.data or {}
    if data.action == 'prefs' or data.action == 'style' or data.action == 'palette' or data.action == 'volume' then
        for _, k in ipairs({ 'style', 'palette', 'color', 'volume' }) do if d[k] ~= nil then settings[k] = d[k] end end
        saveSettings()
    end
    ESX.TriggerServerCallback('nthn_music:act', function(reply)
        if reply and reply.ok and data.action == 'remove' then closePanel() end
        cb(reply or { ok = false })
    end, data.action, d, id)
end)
RegisterNUICallback('settings', function(data, cb)
    if type(data) == 'table' then
        if tonumber(data.others) then settings.others = math.max(0.0, math.min(1.0, tonumber(data.others))) end
        if data.showOthers ~= nil then settings.showOthers = data.showOthers == true end
        saveSettings()
        for id in pairs(audio) do audio[id] = -1 end   -- resend volumes
    end
    cb({ ok = true })
end)
-- our own player reports the length / end / errors of our song
RegisterNUICallback('report', function(data, cb)
    if type(data) == 'table' then
        local id = (type(data.id) == 'string' and data.id ~= '') and data.id or myBoomboxId()
        if boxes[id] and boxes[id].owner == me and boxes[id].song then
            TriggerServerEvent('nthn_music:report', id, data.kind, data.value, data.seq)
        end
    end
    cb({ ok = true })
end)
AddEventHandler('esx:onPlayerDeath', closePanel)

-- props: wearable boombox + placed floor speaker ---------------------------------------------------------
local loadingModel = false
local function loadModelHash(primary, fallback)
    local hash = joaat(primary)
    if not IsModelInCdimage(hash) and fallback then hash = joaat(fallback) end
    if not HasModelLoaded(hash) then
        if loadingModel then return nil end
        loadingModel = true
        RequestModel(hash)
        local t = GetGameTimer() + 5000
        while not HasModelLoaded(hash) and GetGameTimer() < t do Wait(50) end
        loadingModel = false
        if not HasModelLoaded(hash) then return nil end
    end
    return hash
end

local function ensureBoomboxProp(id, ped)
    local obj = props[id]
    if obj and DoesEntityExist(obj) and IsEntityAttachedToEntity(obj, ped) then return end
    if obj and DoesEntityExist(obj) then DeleteEntity(obj) end
    props[id] = nil
    local hash = loadModelHash(P.model, P.fallback)
    if not hash then return end
    local c = GetEntityCoords(ped)
    obj = CreateObject(hash, c.x, c.y, c.z - 5.0, false, false, false)
    SetEntityCollision(obj, false, false)
    AttachEntityToEntity(obj, ped, GetPedBoneIndex(ped, P.bone), P.pos.x, P.pos.y, P.pos.z, P.rot.x, P.rot.y, P.rot.z, true, true, false, true, 1, true)
    props[id] = obj
end

local function ensureSpeakerProp(id, coords)
    local obj = props[id]
    if obj and DoesEntityExist(obj) then return end
    props[id] = nil
    local hash = loadModelHash(S.model, S.fallback)
    if not hash then return end
    obj = CreateObjectNoOffset(hash, coords.x, coords.y, coords.z, false, false, false)
    SetEntityHeading(obj, coords.h or 0.0)
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    SetEntityCollision(obj, true, true)
    props[id] = obj
end

local function dropProp(id)
    if props[id] and DoesEntityExist(props[id]) then DeleteEntity(props[id]) end
    props[id] = nil
end

-- admin: tune the radio position live, then copy the printed line into config.lua
RegisterCommand('boomboxpos', function(_, args)
    local group = ESX.PlayerData and ESX.PlayerData.group
    if not Config.AdminGroups[group] then return end
    local n = {}
    for i = 1, 6 do n[i] = tonumber(args[i]) end
    if not n[6] then return ESX.ShowNotification('/boomboxpos x y z rx ry rz (ตอนนี้ ' .. tostring(P.pos) .. ' ' .. tostring(P.rot) .. ')') end
    P.pos, P.rot = vector3(n[1], n[2], n[3]), vector3(n[4], n[5], n[6])
    for id, b in pairs(boxes) do if b and b.kind == 'boombox' then dropProp(id) end end
    print(('pos = vector3(%.3f, %.3f, %.3f), rot = vector3(%.1f, %.1f, %.1f),'):format(n[1], n[2], n[3], n[4], n[5], n[6]))
end, false)

-- [nthn fix] listener volume: anyone can mute / lower another player's boombox or speaker FOR THEMSELVES only.
-- Kept per owner (kind + character name) so it sticks when they pick the speaker up and place it again.
local T = Config.Text
local muted = {}          -- ['speaker|Name'] = 0.0 .. <1.0 (missing = normal volume)
do
    local ok, saved = pcall(json.decode, GetResourceKvpString('nthn_music:muted') or '')
    if ok and type(saved) == 'table' then
        for k, v in pairs(saved) do if tonumber(v) then muted[k] = tonumber(v) end end
    end
end
local function muteKey(st) return st and ((st.kind or '?') .. '|' .. tostring(st.name or st.owner)) end
local function muteOf(st) local k = muteKey(st) return (k and muted[k]) or 1.0 end
local function saveMuted() SetResourceKvp('nthn_music:muted', json.encode(muted)) end
local function setMute(st, v)
    local k = muteKey(st)
    if not k then return end
    muted[k] = (v < 1.0) and v or nil
    saveMuted()
    for id in pairs(audio) do audio[id] = -1 end   -- resend volumes
end
RegisterCommand('musicreset', function()
    muted = {}
    saveMuted()
    for id in pairs(audio) do audio[id] = -1 end
    ESX.ShowNotification(T.muteReset, 'success')
end, false)

local MUTE_OPTS = {
    { v = 0.0,  icon = 'fas fa-volume-mute', title = T.muteOff,  msg = T.muteOffDone },
    { v = 0.5,  icon = 'fas fa-volume-down', title = T.mute50,   msg = T.mute50Done },
    { v = 0.25, icon = 'fas fa-volume-off',  title = T.mute25,   msg = T.mute25Done },
    { v = 1.0,  icon = 'fas fa-volume-up',   title = T.muteNorm, msg = T.muteNormDone },
}
local wheelUntil = 0      -- a wheel of ours is open until then (time cap in case nthn_ui restarts meanwhile)
local function openMuteWheel(id)
    local st = boxes[id]
    if not st then return end
    local cur = muteOf(st)
    local items = {}
    for i, o in ipairs(MUTE_OPTS) do
        items[i] = { icon = o.icon, title = o.title, disabled = math.abs(cur - o.v) < 0.001 }
    end
    local title = (st.kind == 'speaker' and T.muteTitleSpeaker or T.muteTitleBoombox):format(tostring(st.name or '?'))
    wheelUntil = GetGameTimer() + 30000
    local ok, opened = pcall(function()
        return exports.nthn_ui:Wheel({ title = title, items = items }, function(i)
            wheelUntil = 0
            local o = i and MUTE_OPTS[i]
            if not o then return end
            setMute(boxes[id] or st, o.v)
            ESX.ShowNotification(o.msg, 'info')
        end)
    end)
    if not ok or not opened then
        -- nthn_ui is not running: plain toggle mute / normal
        wheelUntil = 0
        local o = cur > 0.0 and MUTE_OPTS[1] or MUTE_OPTS[4]
        setMute(st, o.v)
        ESX.ShowNotification(o.msg, 'info')
    end
end

--- nearest boombox / speaker of ANOTHER player that is playing (or that we turned down) within reach
local function nearestOther(mine)
    local best, bestD
    for id, st in pairs(boxes) do
        if st and st.owner ~= me and (st.song or muteOf(st) < 1.0) then
            local d
            if st.kind == 'speaker' then
                if st.coords then
                    d = #(vector3(st.coords.x, st.coords.y, st.coords.z) - mine)
                    if d > (S.interactDist or 2.6) then d = nil end
                end
            else
                local pid = GetPlayerFromServerId(st.owner)
                local ped = pid ~= -1 and GetPlayerPed(pid) or 0
                if ped ~= 0 then
                    d = #(GetEntityCoords(ped) - mine)
                    if d > (Config.MuteDist or 2.5) then d = nil end
                end
            end
            if d and (not bestD or d < bestD) then best, bestD = id, d end
        end
    end
    return best
end

-- [E] near our own placed floor speaker -> panel; near someone else's music -> mute wheel
-- (uses custom J-Town ESX.TextUI / ESX.HideUI!)
local promptShown = nil
local function setPrompt(text)
    if text == promptShown then return end
    promptShown = text
    if text then ESX.TextUI(text, 'info') else ESX.HideUI() end
end

CreateThread(function()
    local distLimit = S.interactDist or 2.6
    while true do
        local wait = 600
        if not panelOpen and GetGameTimer() >= wheelUntil then
            local mine = GetEntityCoords(PlayerPedId())
            local sp = boxes[mySpeakerId()]
            local ownD = (sp and sp.coords) and #(vector3(sp.coords.x, sp.coords.y, sp.coords.z) - mine) or nil
            if ownD and ownD <= distLimit then
                setPrompt(T.speakerPrompt)
                wait = 0
                if IsControlJustReleased(0, 38) then
                    setPrompt(nil)
                    openPanel(mySpeakerId())
                end
            else
                local other = nearestOther(mine)
                if other then
                    setPrompt(muteOf(boxes[other]) < 1.0 and T.mutePromptOn or T.mutePrompt)
                    wait = 0
                    if IsControlJustReleased(0, 38) then
                        setPrompt(nil)
                        openMuteWheel(other)
                    end
                else
                    setPrompt(nil)
                    wait = (ownD and ownD < 15.0) and 200 or 300
                end
            end
        else
            setPrompt(nil)
        end
        Wait(wait)
    end
end)

-- who hears what, who draws lyrics (4x a second) -----------------------------------------------------------
local function falloff(d, fullR, hearR)
    if d <= fullR then return 1.0 end
    local f = 1.0 - (d - fullR) / (hearR - fullR)
    return math.max(0.0, f) ^ 1.6
end

CreateThread(function()
    while true do
        local myPed = PlayerPedId()
        local mine = GetEntityCoords(myPed)
        local near = {}
        for id, st in pairs(boxes) do
            local isSpeaker = st and st.kind == 'speaker'
            local isMine = st and st.owner == me
            local ped, spVec = 0, nil
            local d = 9999.0

            if st then
                if isSpeaker and st.coords then
                    spVec = vector3(st.coords.x, st.coords.y, st.coords.z)
                    d = #(spVec - mine)
                    if d < 110.0 then ensureSpeakerProp(id, st.coords) else dropProp(id) end
                else
                    local pid = GetPlayerFromServerId(st.owner)
                    if pid ~= -1 then ped = GetPlayerPed(pid) end
                    if ped ~= 0 then d = #(GetEntityCoords(ped) - mine) end
                    if ped ~= 0 and d < 90.0 then ensureBoomboxProp(id, ped) else dropProp(id) end
                end
            else
                dropProp(id)
            end

            local hearR  = isSpeaker and (S.hearRange or 38.0) or Config.HearRange
            local fullR  = isSpeaker and (S.fullVolumeRange or 5.0) or Config.FullVolumeRange
            local lyricR = isSpeaker and (S.lyricRange or 35.0) or Config.LyricRange
            local active = isSpeaker and (spVec ~= nil) or (ped ~= 0)

            local song = st and st.song
            local vol = 0.0
            if song and not song.paused and active and d <= hearR then
                vol = (st.volume or 0.6) * falloff(d, fullR, hearR) * (isMine and 1.0 or settings.others * muteOf(st)) -- [nthn fix] per-source mute
            end
            if vol > 0.004 then
                if not audio[id] or math.abs(audio[id] - vol) > 0.015 then
                    audio[id] = vol
                    ui({ t = 'audio', id = id, on = true, vol = vol })
                end
            elseif audio[id] then
                audio[id] = nil
                ui({ t = 'audio', id = id, on = false })
            end

            if song and (song.lyrics == 'synced' or song.lyrics == 'plain') and active and d <= lyricR
                and (isMine or (settings.showOthers and muteOf(st) > 0.0)) then -- [nthn fix] muted: no lyrics either
                near[#near + 1] = { id = id, isSpeaker = isSpeaker, isMine = isMine, ped = ped, spVec = spVec, d = d }
            end
            if not st then boxes[id] = nil end
        end

        table.sort(near, function(a, b) return a.d < b.d end)
        local list = {}
        for i = 1, math.min(#near, Config.MaxLyrics) do
            local a = near[i]
            if a.isSpeaker then
                local obj = props[a.id]
                a.vis = a.isMine or (obj and DoesEntityExist(obj) and HasEntityClearLosToEntity(myPed, obj, 17)) or (a.d < 12.0)
            else
                a.vis = a.isMine or HasEntityClearLosToEntity(myPed, a.ped, 17)
            end
            list[#list + 1] = a
        end
        anchors = list
        Wait(250)
    end
end)

-- every frame while someone / a speaker near draws lyrics: camera + anchor positions ----------------------
CreateThread(function()
    local showing, last = false, 0
    while true do
        if #anchors > 0 and not IsPauseMenuActive() and not IsScreenFadedOut() then
            local now = GetGameTimer()
            if now - last >= 15 then
                last = now
                local cc, cr = GetFinalRenderedCamCoord(), GetFinalRenderedCamRot(2)
                local list = {}
                for _, a in ipairs(anchors) do
                    if a.isSpeaker then
                        local obj = props[a.id]
                        local c = (obj and DoesEntityExist(obj)) and GetEntityCoords(obj) or a.spVec
                        if c then
                            list[#list + 1] = { id = a.id, x = c.x, y = c.y, z = c.z + 0.15, vis = a.vis }
                        end
                    elseif DoesEntityExist(a.ped) then
                        local c = GetEntityCoords(a.ped)
                        list[#list + 1] = { id = a.id, x = c.x, y = c.y, z = c.z - 0.98, vis = a.vis }
                    end
                end
                ui({ t = 'frame', cam = { x = cc.x, y = cc.y, z = cc.z, rx = cr.x, rz = cr.z, fov = GetFinalRenderedCamFov() }, a = list })
                showing = true
            end
            Wait(0)
        else
            if showing then ui({ t = 'frame', a = {} }) showing = false end
            Wait(200)
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    setPrompt(nil)
    for id in pairs(props) do dropProp(id) end
    if panelOpen then SetNuiFocus(false, false) end
end)
