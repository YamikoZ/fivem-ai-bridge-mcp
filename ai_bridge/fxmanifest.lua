fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ai_bridge'
description 'Local HTTP bridge so an AI agent (via MCP) can inspect and test the ESX server'
version '1.0.0'

shared_scripts {
    '@es_extended/imports.lua',
}

server_scripts {
    'server/events.lua',
    'server/actions.lua',
    'server/http.lua',
}

client_scripts {
    'client/main.lua',
}

dependencies {
    'es_extended',
}
