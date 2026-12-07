-- Envio do outfit (cl.lua): a skin escolhida vai para o servidor, e um envio
-- dentro do limite do servidor (14 s) é adiado em vez de perdido.
-- FILES é preenchido pelo runner com o código-fonte.
local function stub() end
local noop = setmetatable({}, { __index = function() return stub end })

local now, timers, sent = 0, {}, {}
local me = { mdl = nil }
function me:OutfitInfo() return self.mdl, self.mdl and "123", 0, nil end
function me:OutfitDependencyManifest() end
function me:IsValid() return true end

RealTime = function() return now end
timer = {
    Create = function(name, delay, _, fn) timers[name] = { at = now + delay, fn = fn } end,
    Remove = function(name) timers[name] = nil end,
    Simple = stub,
}
local function advance(dt)
    now = now + dt
    for name, t in pairs(timers) do
        if t.at <= now then timers[name] = nil; t.fn() end
    end
end

hook, net, concommand, cvars = { Add = stub, Run = stub }, noop, noop, noop
function FindMetaTable() return {} end
function LocalPlayer() return me end
function IsValid(x) return x ~= nil and x ~= false end

outfitter = setmetatable({
    dbg = stub, dbgn = stub, dbge = stub,
    ShouldMountChildren = function() return false end,
    DependencyManifestID = stub,
    NetworkOutfit = function(mdl) sent[#sent + 1] = mdl or false end,
}, { __index = _G })
outfitter._M = outfitter
package.loaded.outfitter = outfitter
function module() setfenv(2, outfitter) end

FILES["lua/outfitter/cl.lua"]()
local O = outfitter
O.NetworkOutfit = function(mdl) sent[#sent + 1] = mdl or false end

me.mdl = "a.mdl"
O.BroadcastMyOutfit()
assert(#sent == 1 and sent[1] == "a.mdl", "primeiro envio sai na hora")

advance(5)
me.mdl = "b.mdl"
O.BroadcastMyOutfit()
assert(#sent == 1, "dentro do limite do servidor o envio espera")
advance(9)
assert(#sent == 1, "ainda esperando")
me.mdl = "c.mdl"
advance(2)
assert(#sent == 2 and sent[2] == "c.mdl", "depois do limite manda o estado mais novo")

advance(1)
me.mdl = nil
O.BroadcastMyOutfit()
assert(#sent == 3 and sent[3] == false, "limpar o outfit não espera")

advance(20)
me.mdl = "d.mdl"
O.BroadcastMyOutfit(1)
assert(#sent == 3, "delay pedido junta mudanças seguidas")
advance(1)
assert(#sent == 4 and sent[4] == "d.mdl", "envia após o delay")

print("envio_test ok")
