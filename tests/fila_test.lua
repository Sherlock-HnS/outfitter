-- Fila da troca bloqueada durante a partida (sv.lua). FILES é preenchido pelo
-- runner com o código-fonte: o lua_shared não tem dofile.
local function stub() end
local blocked, saved, netdata = false, {}, {}
local rejected
local pl = {
    GetOutfitSuppress = function() return false end,
    Team = function() return 1 end,
    ChatPrint = stub,
    SetSkin = stub,
    NetDataShouldLimit = stub,
    SetNetData = function(_, _, v) netdata[#netdata + 1] = v end,
    OutfitInfo = function() return saved.mdl, saved.dl end,
    OutfitSetInfo = function(_, mdl, dl) saved.mdl, saved.dl = mdl, dl end,
}

local noop = setmetatable({}, { __index = function() return stub end })
util, net, hook, concommand, cvars, resource, timer = noop, noop, { Add = stub, Run = stub }, noop, noop, noop, noop
game = { IsDedicated = function() return true end, SinglePlayer = function() return false end }
player = { Iterator = function() return ipairs({ pl }) end }
local cvar = { GetBool = function() return false end }
function CreateConVar() return cvar end
function GetConVar() return cvar end
function AddCSLuaFile() end
function FindMetaTable() return {} end
function IsValid(x) return x ~= nil end
function isstring(x) return type(x) == "string" end
function istable(x) return type(x) == "table" end

outfitter = setmetatable({
    dbg = stub, dbgn = stub,
    IsOutfitChangeBlocked = function() return blocked end,
    IsMatchLocked = function() return blocked end,
    IsSkinChangeBlocked = function() return false end,
    DecodeOutfitterPayload = function(v) return v, v .. ".dl" end,
    EncodeOutfitterPayload = stub,
    SanityCheckNData = stub,
    SVCooldownCheck = function() return true end,
    SVCooldownAccept = stub, CooldownKey = stub,
    AllowEntrySkin = function() return false end,
    PrecacheModel = stub,
    DependencyManifestID = stub,
    IsSkinBlacklisted = function(dl) return dl == "proibida.dl" end,
    SkinBlacklistReject = function(_, dl) rejected = dl end,
}, { __index = _G })
package.loaded.outfitter = outfitter
util.IsModelLoaded = nil
util = setmetatable({ IsModelLoaded = function() return true end }, { __index = function() return stub end })

FILES["lua/outfitter/sv.lua"]()
local O = outfitter

-- o precache faria os clientes carregarem o modelo no meio da partida: espera ela acabar
do
    local loaded = {}
    util.IsModelLoaded = function(m) loaded[#loaded + 1] = m return true end
    blocked = true
    O.PrecacheModel("entrada.mdl")
    O.ApplyQueuedOutfits()
    assert(#loaded == 0, "nenhum precache com a partida no ar")
    blocked = false
    O.ApplyQueuedOutfits()
    O.ApplyQueuedOutfits()
    assert(#loaded == 1 and loaded[1] == "entrada.mdl", "entra uma vez quando a partida acaba")
end
O.PrecacheModel = stub

local function send(v) return O.NetData(pl, "OF", v) end

assert(send("a") == true, "primeira skin passa")
blocked = true
assert(send("b") == false and pl.outfitter_queued == "b", "troca bloqueada vai para a fila")
O.ApplyQueuedOutfits()
assert(#netdata == 0 and saved.mdl == "a", "nada é aplicado com a partida rolando")
blocked = false
O.ApplyQueuedOutfits()
assert(saved.mdl == "b" and netdata[1] == "b" and pl.outfitter_queued == nil, "fila entra no fim da partida")
O.ApplyQueuedOutfits()
assert(#netdata == 1, "não reaplica")

blocked = true
send("c")
send(nil) -- voltar ao padrão descarta a fila
assert(pl.outfitter_queued == nil, "envio novo substitui a fila")

-- voltar ao padrão e pôr outra roupa no meio da partida também vai para a fila
blocked = false
assert(send("d") == true and saved.mdl == "d", "roupa antes da partida")
blocked = true
assert(send(nil) == true and saved.mdl == nil, "voltar ao padrão passa")
assert(send("e") == false and pl.outfitter_queued == "e", "roupa nova depois de tirar vai para a fila")
assert(send("d") == true and saved.mdl == "d", "a mesma roupa que tirou volta na hora")
blocked = false

-- skin bloqueada pela administração: recusada, nem entra na fila
blocked = true
assert(send("proibida") == false and rejected == "proibida.dl" and pl.outfitter_queued == nil, "skin bloqueada é recusada")
blocked = false

error("OK fila de skin", 0)
