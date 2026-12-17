-- Histórico de skins por jogador (sh_history.lua, servidor). FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

local function stub() end
local disk = {}
local sent = {}
local cmds = {}
local receivers = {}
local now = 1000

local env = setmetatable({}, { __index = _G })
env._G = env
env.module = function() end
env.SERVER, env.CLIENT = true, false
env.HUD_PRINTCONSOLE = 2
env.IsValid = function(x) return type(x) == "table" and x.valid ~= false end
env.istable = function(x) return type(x) == "table" end
env.isstring = function(x) return type(x) == "string" end
env.CurTime = function() return now end
env.os = { time = function() return now end, date = function() return "01/01/2026 00:00" end }
env.print = stub
env.ErrorNoHalt = stub
env.hook = { Add = stub, Run = stub }
env.util = {
    AddNetworkString = stub,
    Compress = function(s) return s end,
}
local reading = {}
env.net = {
    Start = function(name) sent[#sent + 1] = { name = name, data = {} } end,
    WriteString = function(s) table.insert(sent[#sent].data, s) end,
    WriteUInt = function(n) table.insert(sent[#sent].data, n) end,
    WriteData = function(d) table.insert(sent[#sent].data, d) end,
    Send = function(t) sent[#sent].to = t end,
    Receive = function(name, fn) receivers[name] = fn end,
    ReadString = function() return table.remove(reading, 1) end,
}
env.concommand = { Add = function(name, fn) cmds[name] = fn end }
env.file = {
    CreateDir = stub,
    Read = function(name) return disk[name] end,
    Write = function(name, data) disk[name] = data end,
}
local store = {}
env.json = {
    encode = function(t) store[#store + 1] = t; return "#" .. #store end,
    decode = function(s) return store[tonumber(s:sub(2))] end,
}
env.NormalizeDependencyManifest = function(m) return m end

local function Ply(name, sid, admin, bot)
    local p = { valid = true, name = name, sid = sid, admin = admin, bot = bot, out = {} }
    function p:Nick() return self.name end
    function p:SteamID64() return self.sid end
    function p:IsAdmin() return self.admin end
    function p:IsBot() return self.bot end
    function p:PrintMessage(_, m) self.out[#self.out + 1] = m end
    return p
end
local fulano = Ply("Fulano", "76561198000000001", false, false)
local admin = Ply("Admin", "76561198000000002", true, false)
local bot = Ply("Bot01", "90071996842377216", false, true)

setfenv(FILES["lua/outfitter/sh_history.lua"], env)
FILES["lua/outfitter/sh_history.lua"]()

-- grava
env.SkinHistoryRecord(fulano, "models/a.mdl", "123456", 2, nil, { cabelo = 1 })
local list = env.GetSkinHistory(fulano.sid)
check(#list == 1, "primeira skin entra")
check(list[1].wsid == "123456" and list[1].mdl == "models/a.mdl" and list[1].skin == 2 and list[1].uses == 1,
    "registro com ID, modelo, skin e usos")
check(list[1].bg and list[1].bg.cabelo == 1, "guarda os bodygroups")
check(disk["outfitter_skin_history/" .. fulano.sid .. ".json"] ~= nil, "grava em disco por jogador")

-- reenvio da mesma skin não conta como outro uso
env.SkinHistoryRecord(fulano, "models/a.mdl", "123456", 2)
check(env.GetSkinHistory(fulano.sid)[1].uses == 1, "reenvio não soma uso")

-- outra skin e volta: soma uso e ordena pela mais recente
now = 2000
env.SkinHistoryRecord(fulano, "models/b.mdl", "https://site/skin.gma", 0)
list = env.GetSkinHistory(fulano.sid)
check(#list == 2 and list[1].mdl == "models/b.mdl" and list[1].url == "https://site/skin.gma" and list[1].wsid == nil,
    "skin por link HTTP")
now = 3000
env.SkinHistoryRecord(fulano, "models/a.mdl", "123456", 1)
list = env.GetSkinHistory(fulano.sid)
check(list[1].mdl == "models/a.mdl" and list[1].uses == 2 and list[1].first == 1000 and list[1].last == 3000,
    "voltar a uma skin soma uso e mantém a primeira data")

-- bots e dados inválidos ficam de fora
env.SkinHistoryRecord(bot, "models/a.mdl", "123456", 0)
check(#env.GetSkinHistory(bot.sid) == 0, "bot não tem histórico")
env.SkinHistoryRecord(fulano, "", "123456", 0)
env.SkinHistoryRecord(fulano, "models/c.mdl", nil, 0)
check(#env.GetSkinHistory(fulano.sid) == 2, "sem modelo ou download não grava")
check(#env.GetSkinHistory("../../cfg/server") == 0, "SteamID64 inválido")

-- limite por jogador
for i = 1, env.SKIN_HISTORY_MAX + 5 do
    now = 4000 + i
    env.SkinHistoryRecord(fulano, "models/n" .. i .. ".mdl", tostring(1000 + i), 0)
end
list = env.GetSkinHistory(fulano.sid)
check(#list == env.SKIN_HISTORY_MAX, "limite de entradas")
check(list[1].mdl == "models/n" .. (env.SKIN_HISTORY_MAX + 5) .. ".mdl", "as antigas saem primeiro")

-- pedido pela rede: só admin
local before = #sent
reading = { fulano.sid }
receivers.outfitter_skin_history(0, fulano)
check(#sent == before, "jogador comum não consulta")
reading = { fulano.sid }
receivers.outfitter_skin_history(0, admin)
check(#sent == before + 1 and sent[#sent].to == admin and sent[#sent].data[1] == fulano.sid, "admin recebe o histórico")

-- console
cmds.outfitter_skin_history(admin, nil, { fulano.sid })
check(#admin.out == env.SKIN_HISTORY_MAX, "console lista as skins")
cmds.outfitter_skin_history(fulano, nil, { admin.sid })
check(#fulano.out == 0, "console é só para admin")

error("OK " .. checks .. " verificacoes", 0)
