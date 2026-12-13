-- Skins bloqueadas pela administração (sh_blacklist.lua, servidor). FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

local function stub() end
local disk = {}
local sent = {}
local cmds = {}
local hooks = {}

local env = setmetatable({}, { __index = _G })
env._G = env
env.module = function() end
env.SERVER, env.CLIENT = true, false
env.HUD_PRINTCONSOLE = 2
env.IsValid = function(x) return type(x) == "table" and x.valid ~= false end
env.istable = function(x) return type(x) == "table" end
env.isstring = function(x) return type(x) == "string" end
env.CurTime = function() return 0 end
env.os = { time = function() return 1000 end, date = function() return "01/01/2026 00:00" end }
env.print = stub
env.ErrorNoHalt = stub
env.timer = { Simple = function(_, fn) fn() end }
env.hook = {
    Add = function(ev, name, fn) hooks[ev] = hooks[ev] or {}; hooks[ev][name] = fn end,
    Run = stub,
}
env.util = {
    AddNetworkString = stub,
    Compress = function(s) return s end,
}
env.net = {
    Start = function(name) sent[#sent + 1] = { name = name } end,
    WriteUInt = stub, WriteData = stub,
    Send = function(t) sent[#sent].to = t end,
    Receive = stub,
}
env.concommand = { Add = function(name, fn) cmds[name] = fn end }
env.file = {
    Read = function(name) return disk[name] end,
    Write = function(name, data) disk[name] = data end,
}
-- json mínimo: guarda a tabela num registro e devolve uma chave
local store = {}
env.json = {
    encode = function(t) store[#store + 1] = t; return "#" .. #store end,
    decode = function(s) return store[tonumber(s:sub(2))] end,
}

local function Ply(name, admin, mdl, dl)
    local p = { valid = true, name = name, admin = admin, chat = {}, mdl = mdl, dl = dl }
    function p:Nick() return self.name end
    function p:SteamID64() return "7656119800000000" .. #name end
    function p:IsAdmin() return self.admin end
    function p:IsBot() return false end
    function p:ChatPrint(m) self.chat[#self.chat + 1] = m end
    function p:PrintMessage() end
    function p:OutfitInfo() return self.mdl, self.dl end
    function p:OutfitSetInfo(mdl, dl) self.mdl, self.dl = mdl, dl end
    return p
end
local admin = Ply("Admin", true, nil, nil)
local wearer = Ply("Fulano", false, "models/x.mdl", "123456")
local other = Ply("Ciclano", false, "models/y.mdl", "999")
local queued = Ply("Beltrano", false, nil, nil)
queued.outfitter_queued = "payload-123456"
local all = { admin, wearer, other, queued }
env.player = { GetAll = function() return all end, GetHumans = function() return all end }
local networked = {}
env.SHNetworkOutfit = function(pl, mdl) networked[pl] = mdl or false end
env.DecodeOutfitterPayload = function(v) return "m", v:match("(%d+)$") end

setfenv(FILES["lua/outfitter/sh_blacklist.lua"], env)
FILES["lua/outfitter/sh_blacklist.lua"]()

-- IDs e links
check(env.BlacklistKey("123") == "123", "id em texto")
check(env.BlacklistKey(123) == "123", "id em número")
check(env.BlacklistKey("https://steamcommunity.com/sharedfiles/filedetails/?id=3731746852") == "3731746852", "link da Oficina")
check(env.BlacklistKey("http://site/skin.gma") == nil, "link HTTP não é ID")
check(env.BlacklistKey(nil) == nil and env.BlacklistKey(false) == nil, "vazio")

-- permissão
local ok = env.SkinBlacklistAdd(wearer, "123456", { reason = "x" })
check(not ok and not env.IsSkinBlacklisted("123456"), "jogador comum não bloqueia")

-- bloquear: tira de quem usa e da fila
ok = env.SkinBlacklistAdd(admin, "123456", { reason = "Denúncia #4", title = "Skin feia", mdl = "models/x.mdl" })
check(ok and env.IsSkinBlacklisted("123456") and env.IsSkinBlacklisted(123456), "admin bloqueia")
check(wearer.mdl == nil and networked[wearer] == false, "quem usava perde a skin")
check(other.mdl == "models/y.mdl" and networked[other] == nil, "os outros não são tocados")
check(queued.outfitter_queued == nil, "sai da fila de quem escolheu durante a partida")
check(#wearer.chat == 1, "avisa quem perdeu a skin")
local e = env.GetSkinBlacklist()[1]
check(e.wsid == "123456" and e.title == "Skin feia" and e.reason == "Denúncia #4" and e.by == "Admin", "registro completo")

-- hook CanOutfit: ninguém desenha
check(hooks.CanOutfit.outfitter_blacklist(other, "models/x.mdl", "123456") == false, "CanOutfit recusa")
check(hooks.CanOutfit.outfitter_blacklist(other, "models/y.mdl", "999") == nil, "CanOutfit deixa as outras")

-- lista vai para admins completa e para os outros enxuta
local syncs = 0
for _, s in ipairs(sent) do if s.name == "outfitter_blacklist" then syncs = syncs + 1 end end
check(syncs >= 2, "sincroniza admins e jogadores")

-- persistência
local saved = disk["outfitter_blacklist.json"]
check(saved ~= nil, "grava em disco")
setfenv(FILES["lua/outfitter/sh_blacklist.lua"], env)
FILES["lua/outfitter/sh_blacklist.lua"]()
check(env.IsSkinBlacklisted("123456"), "carrega do disco")

-- console (sem jogador = servidor)
cmds.outfitter_blacklist_add(nil, nil, { "https://steamcommunity.com/sharedfiles/filedetails/?id=777", "nsfw", "explícito" })
check(env.IsSkinBlacklisted("777") and env.SkinBlacklistEntry("777").reason == "nsfw explícito", "console bloqueia por link")

-- desbloquear
ok = env.SkinBlacklistRemove(admin, "123456")
check(ok and not env.IsSkinBlacklisted("123456"), "admin desbloqueia")
check(not env.SkinBlacklistRemove(admin, "123456"), "desbloquear de novo falha")

error("OK " .. checks .. " verificacoes", 0)
