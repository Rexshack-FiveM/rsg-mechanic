fx_version 'cerulean'
game 'gta5'
name 'rsg-mechanic'
author 'RexShack'
version '1.4.0'
repository 'https://github.com/Rexshack-FiveM/rsg-mechanic'
description 'RSG mechanic job for FiveM for GTA V Enhanced: players call a mechanic by phone, an AI mechanic comes when none is on duty, there are roadside breakdowns and workshop repairs in between, mechanics make custom number plates, and players repair their own car with a toolbox'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua', 'shared/locations.lua' }
client_scripts { 'client/main.lua', 'client/work.lua', 'client/ai.lua', 'client/workshop.lua', 'client/app.lua', 'client/plates.lua', 'client/toolbox.lua' }
server_scripts { '@rsg-core/shared/economy.lua', '@rsg-core/shared/employment.lua', 'server/main.lua', 'server/toolbox.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core' }
