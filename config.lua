Config = {}

Config.AdminGroups = { admin = true, superadmin = true, owner = true }

-- the boombox item: use it to put the radio on your back (and again to open its panel)
Config.Item = 'boombox'
Config.ItemLabel = 'วิทยุสะพายหลัง'
Config.ItemWeight = 3

-- the radio on the back (local prop on every client near the owner). Tune live with /boomboxpos (admin)
Config.Prop = {
    model = 'jtown_boombox',               -- our own model (stream/); falls back to the game's radio if it fails to load
    fallback = 'prop_boombox_01',
    bone = 24818,                          -- SKEL_Spine3
    pos = vector3(0.02, -0.175, 0.0),
    rot = vector3(0.0, 68.0, 0.0),
}

-- the floor-standing speaker item: use it to place jtown_speaker on the floor in front of you
Config.SpeakerItem = 'speaker'
Config.SpeakerItemLabel = 'ลำโพงตั้งพื้น'
Config.SpeakerItemWeight = 8

Config.Speaker = {
    model = 'jtown_speaker',
    fallback = 'prop_speaker_06',
    placeDist = 1.35,             -- metres in front of the player when placing
    interactDist = 2.6,           -- metres: press [E] near your speaker to open panel / pick up
    hearRange = 38.0,             -- metres: floor speaker carries wider than backpack boombox
    fullVolumeRange = 5.0,
    lyricRange = 35.0,
}

Config.HearRange = 28.0          -- metres: boombox music fades out to nothing at this distance
Config.FullVolumeRange = 3.0     -- full volume this close
Config.LyricRange = 30.0         -- lyrics of boomboxes this close are drawn
Config.MaxLyrics = 5             -- at most this many radios/speakers draw lyrics at once (the nearest)
Config.DefaultVolume = 0.6
Config.SongCooldown = 2          -- seconds between song / queue submissions
Config.MaxQueue = 15             -- maximum queued songs per boombox / floor speaker (FIFO, never loops)

Config.DefaultStyle = 'aura'
Config.Styles = { 'aura', 'free', 'orbit', 'trail', 'burst', 'pop', 'karaoke', 'halo', 'neon' }
Config.Palettes = { 'jtown', 'sunset', 'ocean', 'fire', 'rainbow', 'gang' }

-- lyrics: lrclib.net (free, synced LRC); found lyrics are kept in the database
Config.Lyrics = {
    enabled = true,
    userAgent = 'nthn_music/1.0 (FiveM roleplay server)',
    retryNotFoundHours = 24,
}

Config.Text = {
    worn = 'สะพายวิทยุแล้ว วางลิงก์เพลงในหน้าต่างวิทยุได้เลย',
    removed = 'ถอดวิทยุแล้ว',
    noItem = 'คุณไม่มีวิทยุแล้ว วิทยุถูกถอดออก',
    speakerPlaced = 'วางลำโพงตั้งพื้นแล้ว วางลิงก์เพลงได้เลย (กด [E] ใกล้ลำโพงเพื่อควบคุม/เก็บ)',
    speakerRemoved = 'เก็บลำโพงตั้งพื้นแล้ว',
    speakerNoItem = 'คุณไม่มีลำโพงตั้งพื้นแล้ว ลำโพงถูกเก็บออก',
    speakerNotPlaced = 'คุณยังไม่ได้วางลำโพงตั้งพื้น',
    speakerInVehicle = 'ไม่สามารถวางลำโพงขณะอยู่ในรถได้',
    speakerPrompt = '[E] ควบคุม / เก็บลำโพงตั้งพื้น',
    badUrl = 'ลิงก์นี้ใช้ไม่ได้ รองรับ YouTube, SoundCloud หรือลิงก์ไฟล์ .mp3 .ogg .m4a',
    cooldown = 'เปลี่ยนเพลงถี่เกินไป รอ %d วินาที',
    notWearing = 'คุณยังไม่ได้สะพายวิทยุ',
    ended = 'จบคิวเพลงแล้ว — หยุดเล่นอัตโนมัติ',
    queued = 'เพิ่มเข้าคิวลำดับที่ %d แล้ว',
    queueFull = 'คิวเพลงเต็มแล้ว (สูงสุด %d เพลง)',
    skipped = 'ข้ามไปยังเพลงถัดไป',
    embedBlocked = 'เจ้าของวิดีโอนี้ไม่อนุญาตให้เปิดนอก YouTube ลองเพลงอื่น (หรือคลิปเนื้อเพลง / Topic)',
    notFound = 'ไม่พบวิดีโอนี้ หรือถูกลบไปแล้ว',
    playError = 'เปิดเพลงนี้ไม่ได้',
    stoppedByAdmin = 'แอดมินหยุดเพลงของคุณ',

    -- [nthn fix] listener mute: changes only what YOU hear
    mutePrompt = '[E] ปิด / ลดเสียงเพลงนี้',
    mutePromptOn = '[E] ปรับเสียงเพลงนี้ (ปิด/ลดไว้อยู่)',
    muteTitleSpeaker = 'ลำโพงของ %s',
    muteTitleBoombox = 'วิทยุของ %s',
    muteOff = 'ปิดเสียง',
    mute50 = 'เสียง 50%',
    mute25 = 'เสียง 25%',
    muteNorm = 'เสียงปกติ',
    muteOffDone = 'ปิดเสียงเพลงนี้แล้ว (เฉพาะคุณที่ไม่ได้ยิน)',
    mute50Done = 'ลดเสียงเพลงนี้เหลือ 50% แล้ว (เฉพาะคุณ)',
    mute25Done = 'ลดเสียงเพลงนี้เหลือ 25% แล้ว (เฉพาะคุณ)',
    muteNormDone = 'เปิดเสียงเพลงนี้ตามปกติแล้ว',
    muteReset = 'คืนเสียงเพลงทุกตัวที่เคยปิด/ลดไว้แล้ว',
}

Config.MuteDist = 2.5            -- [nthn fix] metres: [E] near another player's boombox to mute / lower it for yourself
