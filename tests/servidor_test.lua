-- Skins do servidor (sh_server_skins.lua): quem entra precisa baixar todas, e cada card
-- precisa de ID válido e não repetido.
local function check(cond, msg) assert(cond, msg) end

local function load_as(server)
    local sent = {}
    local env = setmetatable({ SERVER = server, CLIENT = not server,
        resource = { AddWorkshop = function(id) sent[#sent + 1] = id end } }, { __index = _G })
    env.module = function() end
    env.package = { seeall = true }
    local chunk = FILES["lua/outfitter/sh_server_skins.lua"]
    setfenv(chunk, env)
    chunk()
    return env.SERVER_SKINS, sent
end

local skins, sent = load_as(true)
check(#skins == 7, "sete skins do servidor")
check(#sent == #skins, "o servidor pede o download de todas")
local seen = {}
for i, skin in ipairs(skins) do
    check(sent[i] == string.format("%.0f", skin.wsid), "ID enviado como texto, sem notação científica: " .. sent[i])
    check(not seen[skin.wsid], "ID repetido")
    seen[skin.wsid] = true
    check(skin.server and type(skin.title) == "string", "card do servidor com título")
end

local _, client_sent = load_as(false)
check(#client_sent == 0, "o cliente não chama resource.AddWorkshop")
