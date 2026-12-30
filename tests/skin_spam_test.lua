-- outfitter_skin_set repetido (sv.lua): poucos reenvios a todos, sem perder a última skin.
local function stub() end
local now, recv, timers, sent, input = 100, {}, {}, {}, 0
local noop = setmetatable({}, { __index = function() return stub end })
local cvar = { GetBool = function() return false end }
local env = setmetatable({}, { __index = _G })
env._G, env.module = env, stub
env.CurTime = function() return now end
env.net = setmetatable({ Receive = function(k, f) recv[k] = f end, ReadUInt = function() return input end }, { __index = noop })
env.util = setmetatable({ IsModelLoaded = function() return true end }, { __index = noop })
env.timer = setmetatable({ Simple = function(d, f) timers[#timers + 1] = { at = now + d, f = f } end }, { __index = noop })
env.hook, env.concommand, env.cvars, env.resource, env.player = noop, noop, noop, noop, noop
env.game = { IsDedicated = function() return true end }
env.CreateConVar, env.GetConVar = function() return cvar end, function() return cvar end
env.FindMetaTable = function() return {} end
env.IsValid = function(x) return x ~= nil end
env.isstring = function(x) return type(x) == "string" end
env.dbg, env.dbgn = stub, stub
env.IsMatchLocked, env.IsOutfitChangeBlocked, env.IsSkinChangeBlocked, env.IsSkinBlacklisted = stub, stub, stub, stub
env.AllowEntrySkin, env.SanityCheckNData, env.DependencyManifestID = stub, stub, stub
env.SVCooldownCheck, env.SVCooldownAccept, env.CooldownKey = function() return true end, stub, stub
env.DecodeOutfitterPayload = function() return "novo.mdl", "2", nil, 4 end
env.SHNetworkOutfit = function(_, _, _, _, n) sent[#sent + 1] = n end
setfenv(FILES["lua/outfitter/sv.lua"], env)()

local cur = { "a.mdl", "1", 0 }
local pl = {
    OutfitInfo = function() return cur[1], cur[2], cur[3] end,
    OutfitSetInfo = function(_, m, d, s) cur = { m, d, s } end,
    GetOutfitSuppress = stub, NetDataShouldLimit = stub, SetSkin = stub, ChatPrint = stub,
}
local function advance(dt)
    now = now + dt
    for i = #timers, 1, -1 do
        if timers[i].at <= now then table.remove(timers, i).f() end
    end
end
local function skin(n) input = n recv.OFSkin(0, pl) end

for i = 1, 200 do skin(i % 2 + 1) advance(0.05) end -- 10 s de bind
assert(#sent <= 4, "reenvios demais em 10 s: " .. #sent)
skin(7)
advance(4)
assert(sent[#sent] == 7, "a última skin escolhida não se perde")

-- outfit novo com skin própria descarta a skin que esperava a vez
advance(10)
skin(1)
skin(2)
assert(env.NetData(pl, "OF", "x") == true and cur[3] == 4, "outfit novo aceito")
local n = #sent
skin(4)
advance(4)
assert(#sent == n and cur[3] == 4 and #timers == 0, "a skin antiga não volta por cima da nova")

error("OK skin em rajada", 0)
