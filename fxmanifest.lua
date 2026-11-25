fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'JTown City'
description 'Music: boombox on the back (YouTube / SoundCloud / mp3), heard nearby, synced lyrics floating around the player'
version '1.0.0'

shared_scripts { '@nthn_protect/init.lua', '@es_extended/imports.lua', 'config.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server/lyrics.lua', 'server/main.lua' }
client_script 'client.lua'
ui_page 'web/index.html'
files { 'web/index.html', 'web/style.css', 'web/audio.js', 'web/lyrics.js', 'web/panel.js', 'stream/jtown_audio.ytyp' }
-- custom props: jtown_boombox (radio on the back) and jtown_speaker (floor speaker), stream/
data_file 'DLC_ITYP_REQUEST' 'stream/jtown_audio.ytyp'
dependencies { 'es_extended', 'oxmysql' }
