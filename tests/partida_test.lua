-- Trava da partida no cliente (cl_gate.lua, cows.lua, cl.lua) com as corrotinas reais: com a partida no
-- ar nada baixa, copia nem monta; quando ela acaba entra tudo. FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end
local function stub() end

-- ===== motor simulado =====
local now, frame, timers, repeating, ticks, errors = 0, 0, {}, {}, {}, {}
local env = setmetatable({}, { __index = _G })
env._G, env._M = env, env
env.CLIENT, env.TOOLS = true, true
env.package = { seeall = true }
env.module, env.require = stub, stub
env.Tag = "outfitter"
env.timer = {
    Simple = function(t, fn) timers[#timers + 1] = { at = now + t, fn = fn } end,
    Create = function(name, every, reps, fn) repeating[name] = { every = every, at = now + every, fn = fn, reps = reps } end,
    Remove = function(name) repeating[name] = nil end,
    Exists = function(name) return repeating[name] ~= nil end,
}
env.hook = { Add = function(ev, id, fn) if ev == "Tick" then ticks[id] = fn end end, Run = stub }
env.RealTime = function() return now end
env.SysTime = env.RealTime
env.CurTime = env.RealTime
env.FrameNumber = function() return frame end
env.ErrorNoHalt = function(...) errors[#errors + 1] = table.concat({ ... }) end
env.Msg, env.MsgN, env.print = stub, stub, stub
env.collectgarbage = stub
env.isstring = function(x) return type(x) == "string" end
env.istable = function(x) return type(x) == "table" end
env.isnumber = function(x) return type(x) == "number" end
env.IsValid = function(x) return x ~= nil and x.valid ~= false end
env.unpack = unpack
env.math = setmetatable({ Clamp = function(v, a, b) return math.min(math.max(v, a), b) end }, { __index = math })
env.string = setmetatable({ NiceSize = tostring, NiceTime = tostring }, { __index = string })
env.dbg, env.dbgn, env.dbge, env.isdbg = stub, stub, stub, stub
local cvar = { GetBool = function() return false end, SetInt = stub }
env.CreateClientConVar = function() return cvar end
env.concommand, env.cvars = { Add = stub }, { AddChangeCallback = stub }
env.notification = { AddLegacy = stub, AddProgress = stub, Kill = stub }
env.chat = { AddText = stub }
local Player = {}
env.FindMetaTable = function() return Player end
env.net = setmetatable({}, { __index = function() return stub end })
env.util = setmetatable({}, { __index = function() return stub end })
env.AddCSLuaFile = stub

local function load_in(path)
    local f = assert(FILES[path], path)
    setfenv(f, env)
    return f()
end

local state, locked = 0, true
env.GetGlobalInt = function(_, d) if state == nil then return d end return state end
env.SherlockHNS = { IsBetweenMatches = function(s) return s == 0 or s == 7 end }
local me = { valid = true, me = true }
local team, observer, menu = 1, 0, false
env.TEAM_SPECTATOR, env.OBS_MODE_NONE = 1002, 0
env.SherlockHNS.IsInMenu = function() return menu end
function me:Team() return team end
function me:GetObserverMode() return observer end
env.LocalPlayer = function() return me end
env.IsMatchLocked = function() local s = state or 0 return locked and s ~= 0 and s ~= 7 end
local trusted = false
env.IsOutfitChangeBlocked = function() return not trusted and env.IsMatchLocked() end

load_in("lua/includes/modules/co.lua")
local co = env.co
co.wait_player = function(pl) if pl.valid then return true end return false, "disconnected" end

local function advance(seconds)
    for _ = 1, math.ceil(seconds / 0.05) do
        now, frame = now + 0.05, frame + 1
        for _, fn in pairs(ticks) do fn() end
        local due = {}
        for i = #timers, 1, -1 do
            if timers[i].at <= now then table.insert(due, 1, table.remove(timers, i)) end
        end
        for _, t in ipairs(due) do t.fn() end
        local fire = {}
        for name, t in pairs(repeating) do
            if t.at <= now then fire[#fire + 1] = { name, t } end
        end
        for _, f in ipairs(fire) do
            local name, t = f[1], f[2]
            t.at = now + t.every
            if t.reps > 0 then
                t.reps = t.reps - 1
                if t.reps == 0 then repeating[name] = nil end
            end
            t.fn()
        end
    end
end

-- ===== Oficina e disco simulados =====
local in_steam_callback = false
local files, log, downloads, hang, fail = {}, {}, {}, {}, {}
local function count(what) local n = 0 for _, l in ipairs(log) do if l:find(what, 1, true) then n = n + 1 end end return n end
env.steamworks = {
    FileInfo = function(id, cb) env.timer.Simple(0.1, function() cb({ title = "skin " .. id, size = 1000, created = 0 }) end) end,
    DownloadUGC = function(id, cb)
        assert(type(id) == "string", "ID sempre em texto")
        log[#log + 1] = "baixa " .. id
        if hang[id] then return end
        env.timer.Simple(downloads[id] or 1, function()
            if fail[id] then return cb(nil) end
            in_steam_callback = true
            cb("cache/" .. id .. ".gma", {})
            in_steam_callback = false
        end)
    end,
    IsSubscribed = function() return false end,
}
env.file = {
    Exists = function(p) return files[p] == true end, Size = function() return 100000 end,
    CreateDir = stub, Write = stub, Open = stub, Time = stub,
}
env.gma = { rebuild_nolua = function(_, id)
    assert(in_steam_callback, "a Steam fecha o arquivo quando o callback termina: a cópia tem que sair dentro dele")
    log[#log + 1] = "copia " .. id return "data/" .. id .. ".gma" end }
env.HasMDL = function(mdl) return files[mdl] == true end
env.IsHTTPURL = function() return false end
env._load_info_history = {}
env.IsAddonNSFWBlocked = function(info) return info.title == "skin 18" and "18+" end
env.OutfitMaxSize = function() return 250e6 end
env.ShouldStripLuaFromDownloads = function() return true end
env.IsParanoidMode, env.IsTemporarilyAllowed, env.DidCrash, env.CRITICAL = stub, stub, stub, stub
env.SafeRunHook, env.UIMounting, env.SetUIFetching, env.UIWarnDownloadFailures = stub, stub, stub, stub
env.UIOnEnforce, env.coUIBlockedMsg, env.coUIOversizeMsg, env.coUIDependencyFailureMsg = stub, stub, stub, stub
env.ShouldMountChildren = function() return true end
env.GMABlacklist = function() return true end
env.GMAPlayerModels = function() return { {} }, { playermodels = setmetatable({}, { __index = function() return true end }) } end
env.AlreadyMounted = function() return false end
env.MountGMA = function(path)
    local id = path:match("(%d+)%.gma")
    log[#log + 1] = "monta " .. id
    files["m" .. id .. ".mdl"] = true
    return true, {}
end
env.IsEnabled = function() return true end
env.ApplyAppearance = stub
env.DependencyManifestID = function() return "" end
env.NormalizeDependencyManifest = function(m) return m end
local loaded_models = {}
env.util = setmetatable({ IsModelLoaded = function(m) return loaded_models[m] == true end }, { __index = function() return stub end })

load_in("lua/outfitter/cl_gate.lua")
load_in("lua/outfitter/cows.lua")
load_in("lua/outfitter/cl.lua")

local function newpl(name)
    local pl = setmetatable({ valid = true, name = name }, { __index = Player })
    function pl:IsValid() return self.valid end
    function pl:GetModel() return self.model or "padrao.mdl" end
    function pl:EnforceModel(mdl) self.model = mdl or nil log[#log + 1] = "veste " .. name .. " " .. tostring(mdl) return true end
    function pl:OutfitInfo() return self.outfitter_mdl, self.dl, 0 end
    function pl:OutfitDependencyManifest() return self.deps end
    function pl:OutfitSetInfo(mdl, dl, _, _, deps) self.outfitter_mdl, self.dl, self.deps, self.hash = mdl, dl, deps, tostring(mdl) .. tostring(dl) end
    function pl:OutfitHash() return self.hash end
    function pl:OutfitCheckHash(h) return self.hash == h end
    return pl
end
setmetatable(me, { __index = newpl("eu") })
local all = { me }
env.player = { Iterator = function() return ipairs(all) end }
local function wear(pl, id, deps)
    pl.outfitter_nvar = tostring(id)
    env.OnChangeOutfit(pl, "m" .. id .. ".mdl", tostring(id), 0, nil, deps)
end

-- ===== partida no ar: quem entra não faz ninguém baixar =====
state = 2
local ana = newpl("ana")
wear(ana, 1)
advance(30)
check(#log == 0, "partida no ar: não baixa, não copia, não monta e não troca modelo")
check(ana.outfitter_held, "a skin fica esperando")

state = 7
advance(10)
check(ana.model == "m1.mdl" and count("baixa 1") == 1 and count("monta 1") == 1, "no intervalo a skin entra")

-- modelo que já está carregado aparece na hora, mesmo na partida
state = 2
local bia = newpl("bia")
wear(bia, 1)
advance(2)
check(bia.model == "m1.mdl" and count("baixa") == 1, "modelo já carregado não precisa esperar")

-- montado mas não carregado (ou com dependência pendente): espera
files["m2.mdl"] = true
local caio = newpl("caio")
wear(caio, 2)
advance(3)
check(caio.model == nil, "modelo fora da memória leria o disco: espera")
loaded_models["m2.mdl"] = true
check(env.IsModelReady("m2.mdl") and not env.IsModelReady("m2.mdl", { dependencies = { "9" } }),
    "com dependência por montar também espera")
advance(2)
check(caio.model == "m2.mdl", "carregado por outro caminho: aparece")

-- ===== a partida começa no meio do download =====
state, log = 7, {}
downloads["3"] = 5
local davi = newpl("davi")
wear(davi, 3)
advance(3)
check(count("baixa 3") == 1, "download começa no intervalo")
state = 1 -- preparação
advance(20)
check(count("copia 3") == 0 and count("monta 3") == 0, "terminou de baixar na partida: não copia nem monta")
check(davi.outfitter_last_error == nil, "e não conta como erro")
state, downloads["3"] = 7, 0.1
advance(10)
check(davi.model == "m3.mdl", "entra no intervalo seguinte")

-- quem troca de skin enquanto espera fica com a última
state, log = 2, {}
local edu = newpl("edu")
wear(edu, 4)
advance(3)
wear(edu, 5)
advance(3)
state = 7
advance(10)
check(edu.model == "m5.mdl" and count("baixa 4") == 0, "só a última escolha é baixada")

-- quem sai enquanto espera não deixa nada para trás
state, log = 2, {}
local fabio = newpl("fabio")
wear(fabio, 6)
advance(2)
fabio.valid = false
state = 7
advance(5)
check(#log == 0, "quem saiu não é baixado")

-- ===== fora da partida (menu, espectador, morto): a skin dos outros baixa na hora =====
local function watching(what, set, unset, id)
    state, log = 2, {}
    set()
    local pl = newpl("visto" .. id)
    wear(pl, id)
    advance(8)
    check(pl.model == "m" .. id .. ".mdl" and count("monta " .. id) == 1, what .. ": baixa, monta e aparece na partida")
    check(env.SkinLoadHeld(true), what .. ": a própria escolha continua esperando")
    unset()
    check(env.SkinLoadHeld(), what .. ": de volta à partida, segura de novo")
end
watching("menu", function() menu = true end, function() menu = false end, 70)
watching("espectador", function() team = 1002 end, function() team = 1 end, 71)
watching("morto espectando", function() observer = 5 end, function() observer = 0 end, 72)

-- jogando: espera; morreu: baixa; reviveu com o download no meio: não copia nem monta
log = {}
downloads["73"] = 4
local rui = newpl("rui")
wear(rui, 73)
advance(5)
check(#log == 0, "jogando, espera")
observer = 5
advance(3)
check(count("baixa 73") == 1, "passou a espectar: começa a baixar")
observer = 0
advance(8)
check(count("copia 73") == 0 and count("monta 73") == 0, "voltou a jogar: a cópia e a montagem esperam")
state = 7
advance(8)
check(rui.model == "m73.mdl", "e entra no intervalo")

-- quem acabou de entrar está no menu: não espera o estado da partida chegar
env.SherlockHNS.IsInMenu = function() return true end
check(not env.SkinLoadHeld(), "no menu nem o estado desconhecido segura")
env.SherlockHNS.IsInMenu = function() return menu end

-- ===== lista de confiança, estado desconhecido, trava desligada =====
state, trusted = 2, true
check(not env.SkinLoadHeld(true) and env.SkinLoadHeld(), "a confiança vale só para o próprio cliente")
check(not env.SkinLoadHeld("force"), "a prévia pedida pelo admin passa")
trusted, locked = false, false
check(not env.SkinLoadHeld(), "trava desligada no painel libera tudo")
locked = true
state = nil
check(not env.SkinLoadHeld(), "estado que nunca chega não prende para sempre")

-- ===== um download travado não segura os outros =====
state, log = 7, {}
hang["10"] = true
local g, h = newpl("gabi"), newpl("hugo")
wear(g, 10)
wear(h, 11)
advance(10)
check(h.model == "m11.mdl", "a Steam não respondeu a um: o outro entra")
advance(300)
check(g.outfitter_last_error and g.outfitter_last_error.error == "download", "o travado vira falha depois do tempo limite")
hang["10"] = nil
advance(30)
check(g.outfitter_nvar == nil, "e é marcado para nova tentativa")

-- ===== mesmo addon como número e como texto =====
log = {}
local a, b
env.co(function() a = env.coFetchWS(12, nil, true) end)
env.co(function() b = env.coFetchWS("12") end)
advance(5)
check(a == b and a and count("baixa 12") == 1, "um download só")
fail["13"] = true
env.co(function() a = env.coFetchWS(13) end)
advance(60)
check(a == false, "falhou")
fail["13"] = nil
env.ResetWS(13)
env.co(function() a = env.coFetchWS(13) end)
advance(5)
check(a, "depois do ResetWS tenta de novo")

-- erro inesperado não deixa quem espera preso
log = {}
local rebuild = env.OutfitMaxSize
env.OutfitMaxSize = function() error("erro simulado") end
local r1, r2 = 0, 0
env.co(function() r1 = env.coFetchWS("14") end)
env.co(function() r2 = env.coFetchWS("14") end)
advance(5)
check(r1 == false and r2 == false, "os dois recebem a falha")
env.OutfitMaxSize = rebuild
check(#errors == 1, "o erro sai no console uma vez")

-- +18 continua bloqueado, dentro ou fora da partida
env.co(function() a, b = env.coFetchWS("18") end)
advance(5)
check(a == false and b == "blocked title" and count("baixa 18") == 0, "+18 nem começa a baixar")

-- ===== fim da partida: quem gastou as tentativas ganha outras =====
state = 2
advance(2)
local ivo = newpl("ivo")
ivo.outfitter_nvar, ivo.outfitter_retry = "x", { val = "x", tries = 3 }
ivo.outfitter_last_error = { error = "download", download_path = "20" }
local jo = newpl("jo")
jo.outfitter_nvar, jo.outfitter_last_error = "y", { error = "blocked title", download_path = "21" }
all = { me, ivo, jo }
state = 7
advance(2)
check(ivo.outfitter_nvar == nil and ivo.outfitter_retry == nil, "falha de download tenta de novo")
check(jo.outfitter_nvar == "y", "skin bloqueada não")

-- ===== skin salva que falhou na entrada =====
local saved, busy, queued = { mdl = "s.mdl", wsid = 50 }, false, {}
env.GetAutowear = function() return saved end
env.OutfitQueueBusy = function() return busy end
env.WardrobeQueueEntry = function(entry, silent) queued[#queued + 1] = entry assert(silent) end
me.outfitter_mdl = nil
for _ = 1, 5 do
    env.ScheduleSavedOutfitRetry({ mdl = "s.mdl", wsid = 50 }, "download")
    advance(181)
end
check(#queued == 3, "a skin salva é tentada de novo até 3 vezes")
saved, queued = { mdl = "t.mdl", wsid = 51 }, {}
env.ScheduleSavedOutfitRetry(saved, "blocked title")
env.ScheduleSavedOutfitRetry({ mdl = "outra.mdl", wsid = 52 }, "download")
advance(25)
check(#queued == 0, "bloqueada não repete, nem uma escolha que não é a salva")
env.ScheduleSavedOutfitRetry(saved, "download")
me.outfitter_mdl = "nova.mdl"
advance(25)
check(#queued == 0, "já vestiu outra: a tentativa antiga não faz nada")
me.outfitter_mdl = nil

-- a nova tentativa de um não apaga o que outro já baixou
env.co(function() a = env.coFetchWS("60") end)
advance(5)
env.ResetWS("60")
env.co(function() b = env.coFetchWS("60") end)
advance(1)
check(type(a) == "string" and a == b, "ResetWS só limpa falha")

-- ===== várias skins prontas juntas: um modelo novo por vez =====
advance(5)
local dressed = {}
for i = 30, 33 do
    files["m" .. i .. ".mdl"] = true
    local pl = newpl("p" .. i)
    pl.EnforceModel = function(self, mdl) self.model = mdl dressed[#dressed + 1] = now return true end
    wear(pl, i)
end
advance(5)
check(#dressed == 4 and dressed[4] - dressed[1] > 0.8, "os modelos novos entram espaçados")
check(#errors == 1, "nenhum erro inesperado: " .. tostring(errors[2]))

error("OK " .. checks .. " verificacoes", 0)
