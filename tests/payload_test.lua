-- Payload do outfit (sh.lua): modelo, download, dependências, skin e bodygroups viajam juntos,
-- e o formato antigo (3 campos) continua sendo lido. FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

local json = FILES["lua/outfitter/json.lua"]()

local env = setmetatable({}, { __index = _G })
env._G = env
env.module = function() end
env.CreateConVar = function() return { GetBool = function() return false end } end
env.CLIENT, env.SERVER = false, true
local PlayerMT = {}
env.FindMetaTable = function() return PlayerMT end
env.isstring = function(x) return type(x) == "string" end
env.istable = function(x) return type(x) == "table" end
env.isnumber = function(x) return type(x) == "number" end
env.math.Clamp = function(v, a, b) return math.max(a, math.min(b, v)) end
env.table.Count = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
env.util = {
    TableToJSON = function(t) return json.encode(t) end,
    JSONToTable = function(s) local ok, t = pcall(json.decode, s) return ok and t or nil end,
}
env.player = { GetAll = function() return {} end }
env.hook = { Add = function() end, Run = function() end }
env.net = { Receive = function() end }
env.Tag = "outfitter"
env.dbg, env.dbgn = function() end, function() end
setfenv(FILES["lua/outfitter/sh.lua"], env)
FILES["lua/outfitter/sh.lua"]()

local Encode, Decode = env.EncodeOutfitterPayload, env.DecodeOutfitterPayload
check(Encode and Decode, "sh.lua define o payload")

-- ida e volta com skin e bodygroups
local enc = Encode("models/a/b.mdl", 123456, nil, 3, { Head = 1, Shirt = 2 })
check(enc, "payload gerado")
local mdl, dl, dep, skin, bg = Decode(enc)
check(mdl == "models/a/b.mdl", "modelo volta igual")
check(tonumber(dl) == 123456, "workshop id volta igual")
check(dep == nil, "sem manifesto de dependências")
check(skin == 3, "skin volta igual")
check(bg and bg.Head == 1 and bg.Shirt == 2, "bodygroups voltam iguais")

-- sem bodygroups: não inventa tabela
local _, _, _, skin0, bg0 = Decode(Encode("models/a/b.mdl", 1))
check(skin0 == 0 and bg0 == nil, "skin 0 e sem bodygroups por padrão")

-- manifesto de dependências continua indo no 3º campo, com a skin depois dele
local manifest = { version = 1, dependencies = { 11, 22 } }
local _, _, dep2, skin2 = Decode(Encode("models/a/b.mdl", 5, manifest, 7))
check(dep2 and #dep2.dependencies == 2, "manifesto continua no payload")
check(skin2 == 7, "skin vem depois do manifesto")

-- formato antigo: só 3 campos, sem skin nem bodygroups
local old = '["models/a/b.mdl","99"]'
local omdl, odl, odep, oskin, obg = Decode(old)
check(omdl == "models/a/b.mdl" and tonumber(odl) == 99, "payload antigo lido")
check(odep == nil and oskin == nil and obg == nil, "payload antigo sem skin e bodygroups")

-- entradas hostis são recusadas
check(Decode('["x.txt","1"]') == nil, "só .mdl")
check(Decode('["models/a.mdl",{"a":1}]') == nil, "download em tabela é recusado")
check(Decode("{{{") == nil, "json quebrado")
local _, _, _, big = Decode('["models/a.mdl","1",false,99999]')
check(big == 1023, "skin é limitada a 10 bits")
local _, _, _, _, hostile = Decode('["models/a.mdl","1",false,0,{"Head":999,"x":"y"}]')
check(hostile and hostile.Head == 255 and hostile.x == nil, "bodygroup limitado e valor inválido descartado")

-- hash estável: o mesmo conjunto de bodygroups dá o mesmo hash, e outra skin dá outro
local function hash(skin, bodygroups)
    local pl = setmetatable({}, { __index = PlayerMT })
    pl:OutfitSetInfo("models/a/b.mdl", 1, skin, bodygroups)
    return pl:OutfitHash()
end
check(hash(1, { A = 1, B = 2, C = 3 }) == hash(1, { C = 3, B = 2, A = 1 }), "ordem das chaves não muda o hash")
check(hash(1, { A = 1 }) ~= hash(2, { A = 1 }), "outra skin, outro hash")
check(hash(1, { A = 1 }) ~= hash(1, { A = 2 }), "outro bodygroup, outro hash")

error("OK " .. checks .. " verificacoes", 0)
