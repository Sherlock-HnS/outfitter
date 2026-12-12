-- Dono do corpo criado por pill (prop_ragdoll no servidor, sv.lua).
-- FILES é preenchido pelo runner com o código-fonte.
local function stub() end
local hooks, timers = {}, {}

local function vec(x) return { x = x, DistToSqr = function(a, b) return (a.x - b.x) ^ 2 end } end

local function player_(name, x, alive, outfit, pill)
    return {
        name = name, pill = pill,
        IsValid = function() return true end,
        IsPlayer = function() return true end,
        OutfitInfo = function() return outfit end,
        GetModel = function() return "models/player/group01/male_07.mdl" end,
        GetPos = function() return vec(x) end,
        Alive = function() return alive end,
    }
end

local victim = player_("vitima", 40, false, "models/roupa.mdl")
local killer = player_("killer", 10, true, "models/roupa_killer.mdl", true)
local plain  = player_("sem roupa", 0, false, nil)
local far    = player_("longe", 5000, false, "models/outra.mdl")
local players = { killer, plain, far, victim }

local noop = setmetatable({}, { __index = function() return stub end })
util, net, concommand, cvars, resource = noop, noop, noop, noop, noop
hook = { Add = function(name, id, fn) hooks[name .. "/" .. id] = fn end, Run = stub }
timer = { Create = stub, Simple = function(_, fn) timers[#timers + 1] = fn end }
game = { IsDedicated = function() return true end, SinglePlayer = function() return false end }
player = { Iterator = function() return ipairs(players) end }
pk_pills = { getMappedEnt = function(pl) return pl.pill and pl or nil end }
local cvar = { GetBool = function() return false end }
function CreateConVar() return cvar end
function GetConVar() return cvar end
function AddCSLuaFile() end
function FindMetaTable() return {} end
function IsValid(x) return x ~= nil and x ~= false and (type(x) ~= "table" or not x.IsValid or x:IsValid()) end
function isstring(x) return type(x) == "string" end
function istable(x) return type(x) == "table" end
function isentity(x) return type(x) == "table" and x.IsPlayer ~= nil end

outfitter = setmetatable({ dbg = stub, dbgn = stub, RagdollOwnerNWVar = "outfitter_rag_owner" }, { __index = _G })
package.loaded.outfitter = outfitter

FILES["lua/outfitter/sv.lua"]()
local created = hooks["OnEntityCreated/outfitter_ragdoll_owner"]
assert(created, "hook de ragdoll registrado")

local function ragdoll(model, x, nwvars)
    local nw = {}
    return {
        nw = nw,
        IsValid = function() return true end,
        GetClass = function() return "prop_ragdoll" end,
        GetModel = function() return model end,
        GetPos = function() return vec(x) end,
        GetNW2Entity = function(_, k) return nw[k] end,
        SetNW2Entity = function(_, k, v) nw[k] = v end,
        GetNWVarTable = function() return nwvars or {} end,
    }
end

local function spawn(rag)
    timers = {}
    created(rag)
    for _, fn in ipairs(timers) do fn() end
    return rag.nw.outfitter_rag_owner
end

-- killer numa pill está mais perto, mas o corpo é da vítima morta com roupa
assert(spawn(ragdoll("models/player/group01/male_07.mdl", 0)) == victim, "acha a vítima, ignora killer e quem não tem roupa")
-- NWVar da pill aponta a vítima mesmo longe
assert(spawn(ragdoll("models/player/group01/male_07.mdl", 9000, { src = far, holder = killer })) == far,
    "usa a vítima gravada pela pill")
-- modelo diferente do servidor: não é corpo de player
assert(spawn(ragdoll("models/props/barril.mdl", 0)) == nil, "ignora ragdoll que não é de player")
-- API explícita
local rag = ragdoll("x", 0)
assert(outfitter.SetRagdollOwner(rag, victim) and rag.nw.outfitter_rag_owner == victim, "SetRagdollOwner")

print("ragdoll_test ok")
