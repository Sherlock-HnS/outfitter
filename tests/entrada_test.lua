-- Skins que não apareciam para os outros: (1) a skin de quem entra com a partida no ar ficava na
-- fila, (2) o cliente perdia o aviso de quem carregou antes dele e (3) download que falhava não
-- era tentado de novo. FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

-- qualquer API do GMod que o arquivo use vira um objeto "faz nada"
local magic, uses = nil, 0
local function use()
    uses = uses + 1
    if uses > 200000 then error("laço com API falsa", 3) end
    return magic
end
magic = setmetatable({}, { __index = use, __call = use, __concat = function() return "" end })
local function stub() end
local noop = setmetatable({}, { __index = function() return stub end })

local function newenv()
    local env = setmetatable({}, { __index = function(_, k)
        local v = rawget(_G, k)
        if v ~= nil then return v end
        return magic
    end })
    env._G = env
    env.module = stub
    env.require = stub
    env.AddCSLuaFile = stub
    env.dbg, env.dbgn, env.dbge = stub, stub, stub
    env.tonumber = tonumber
    env.IsValid = function(x) return x ~= nil end
    env.isstring = function(x) return type(x) == "string" end
    env.istable = function(x) return type(x) == "table" end
    return env
end

local function load_in(env, path)
    local f = FILES[path]
    setfenv(f, env)
    uses = 0
    f()
end

-- ===== servidor: primeira skin da conexão =====
do
    local env = newenv()
    local blocked, netdata = true, {}
    local allow = true
    local function newpl()
        local saved = {}
        return {
            GetOutfitSuppress = function() return false end,
            Team = function() return 1 end,
            ChatPrint = stub, SetSkin = stub, NetDataShouldLimit = stub,
            SetNetData = function(_, _, v) netdata[#netdata + 1] = v end,
            OutfitInfo = function() return saved.mdl, saved.dl end,
            OutfitSetInfo = function(_, mdl, dl, skin) saved.mdl, saved.dl, saved.skin = mdl, dl, skin end,
            saved = saved,
        }
    end
    env.SERVER, env.CLIENT = true, false
    env.util = setmetatable({ IsModelLoaded = function() return true end }, { __index = function() return stub end })
    env.net, env.hook, env.concommand, env.cvars, env.resource, env.timer =
        noop, { Add = stub, Run = stub }, noop, noop, noop, noop
    env.game = { IsDedicated = function() return true end, SinglePlayer = function() return false end }
    local cvar = { GetBool = function() return false end }
    env.CreateConVar = function() return cvar end
    env.GetConVar = function() return cvar end
    env.FindMetaTable = function() return {} end
    env.IsOutfitChangeBlocked = function() return blocked end
    env.IsSkinChangeBlocked = function() return blocked end
    env.AllowEntrySkin = function() return allow end
    env.IsMatchLocked = function() return blocked end
    env.DecodeOutfitterPayload = function(v) return v, v .. ".dl", nil, 3 end
    env.SanityCheckNData = stub
    env.EncodeOutfitterPayload = stub
    env.SVCooldownCheck = function() return true end
    env.SVCooldownAccept, env.DependencyManifestID, env.SkinHistoryRecord = stub, stub, stub
    env.IsSkinBlacklisted = function(dl) return dl == "proibida.dl" end
    env.SkinBlacklistReject = stub
    load_in(env, "lua/outfitter/sv.lua")
    env.PrecacheModel = stub

    local pl = newpl()
    env.player = { Iterator = function() return ipairs({ pl }) end }
    check(env.NetData(pl, "OF", "a") == true, "a skin de quem entra passa com a partida no ar")
    check(pl.saved.mdl == "a" and pl.saved.skin == 3, "com a skin/textura escolhida")
    check(env.NetData(pl, "OF", "b") == false and pl.outfitter_queued == "b", "a troca seguinte vai para a fila")
    env.NetData(pl, "OF", nil)
    check(env.NetData(pl, "OF", "b") == false, "tirar e pôr outra não vira entrada de novo")

    local bad = newpl()
    check(env.NetData(bad, "OF", "proibida") == false, "skin bloqueada não passa nem na entrada")
    check(env.NetData(bad, "OF", "c") == true, "e não gasta a entrada")

    allow = false
    local late = newpl()
    check(env.NetData(late, "OF", "d") == false and late.outfitter_queued == "d",
        "outfitter_allow_entry_skin 0 volta a enfileirar a entrada")
end

-- ===== cliente: resync =====
do
    local env = newenv()
    env.SERVER, env.CLIENT = false, true
    local timers, highperf, applied = {}, true, {}
    env.timer = { Create = function(name, _, _, fn) timers[name] = fn end, Simple = stub, Remove = stub }
    env.hook = { Add = stub, Run = stub }
    env.CreateClientConVar = function() return { GetBool = function() return false end } end
    env.IsHighPerf = function() return highperf end
    env.DecodeOutfitterPayload = function(v) if v == "lixo" then return nil, "erro" end return v .. ".mdl", "1" end
    local errors = 0
    env.dbge = function() errors = errors + 1 end
    local me = {}
    local function remote(val)
        return { val = val, GetNetData = function(self) return self.val end, OutfitInfo = stub }
    end
    env.LocalPlayer = function() return me end
    load_in(env, "lua/outfitter/net.lua")
    env.OnChangeOutfit = function(pl, mdl) applied[#applied + 1] = { pl, mdl } end

    local resync = timers["outfitter_resync"]
    check(resync, "o resync é registrado")
    local other, broken, plain = remote("a"), remote("lixo"), remote(nil)
    env.player = { Iterator = function() return ipairs({ me, other, broken, plain }) end }

    resync()
    check(#applied == 0, "durante o carregamento (alto desempenho) nada é aplicado")
    highperf = false
    resync()
    check(#applied == 1 and applied[1][1] == other and applied[1][2] == "a.mdl",
        "depois do carregamento a skin que já tinha chegado é aplicada")
    resync()
    check(#applied == 1, "sem mudança não reaplica")
    check(errors == 1, "payload inválido é avisado uma vez só")
    other.val = nil
    resync()
    check(#applied == 2 and applied[2][2] == nil, "quem voltou ao padrão também é atualizado")
end

-- ===== cliente: nova tentativa de download =====
do
    local env = newenv()
    env.SERVER, env.CLIENT = false, true
    local delayed, resets = {}, {}
    env.timer = { Create = stub, Simple = function(t, fn) delayed[#delayed + 1] = { t = t, fn = fn } end }
    env.hook = { Add = stub, Run = stub }
    env.FindMetaTable = function() return {} end
    local me = {}
    env.LocalPlayer = function() return me end
    load_in(env, "lua/outfitter/cl.lua")
    env.ResetWS = function(id) resets[#resets + 1] = id end

    local pl = { outfitter_nvar = "v1" }
    for _ = 1, 5 do
        local before = #delayed
        env.ScheduleOutfitRetry(pl, "123", "download")
        if #delayed > before then delayed[#delayed].fn() end
        pl.outfitter_nvar = "v1"
    end
    check(#delayed >= 3 and delayed[1].t == 20 and delayed[3].t == 180, "tenta de novo com espera crescente")
    check(#delayed == 3, "e para depois de 3 tentativas")
    check(#resets == 3 and resets[1] == "123", "limpa a falha guardada antes de tentar")

    delayed = {}
    local blocked = { outfitter_nvar = "v1" }
    env.ScheduleOutfitRetry(blocked, "123", "blocked title")
    env.ScheduleOutfitRetry(blocked, "123", "oversize")
    env.ScheduleOutfitRetry(me, "123", "download")
    check(#delayed == 0, "bloqueio e tamanho não são repetidos, nem a própria skin")

    local changed = { outfitter_nvar = "v1" }
    env.ScheduleOutfitRetry(changed, "123", "download")
    changed.outfitter_nvar = "v2"
    delayed[1].fn()
    check(changed.outfitter_nvar == "v2", "se trocou de skin no meio, a tentativa antiga não faz nada")
end

-- ===== quem termina de carregar pede as skins de quem já estava =====
do
    local env = newenv()
    env.SERVER, env.CLIENT = true, false
    local receivers, sent, now = {}, {}, 100
    env.net = setmetatable({ Receive = function(name, fn) receivers[name] = fn end },
        { __index = function() return stub end })
    env.util = noop
    env.hook, env.concommand, env.cvars, env.resource, env.timer =
        { Add = stub, Run = stub }, noop, noop, noop, noop
    env.game = { IsDedicated = function() return true end, SinglePlayer = function() return false end }
    local cvar = { GetBool = function() return false end }
    env.CreateConVar = function() return cvar end
    env.GetConVar = function() return cvar end
    env.FindMetaTable = function() return {} end
    env.CurTime = function() return now end
    local function newpl(name)
        return { SendNetData = function(_, key, target) sent[#sent + 1] = name .. ">" .. target.name .. ":" .. key end,
            name = name }
    end
    local me, ana = newpl("eu"), newpl("ana")
    env.player = { Iterator = function() return ipairs({ me, ana }) end }
    load_in(env, "lua/outfitter/sv.lua")

    receivers.outfitter_sync(0, me)
    check(#sent == 1 and sent[1] == "ana>eu:OF", "o servidor reenvia a skin dos outros para quem pediu")
    receivers.outfitter_sync(0, me)
    check(#sent == 1, "pedidos seguidos são ignorados")
    now = now + 10
    receivers.outfitter_sync(0, me)
    check(#sent == 2, "depois do intervalo responde de novo")
end

-- ===== skin automática: o envio não depende do que vem depois de vestir =====
do
    local env = newenv()
    env.SERVER, env.CLIENT = false, true
    env.hook = { Add = stub, Run = stub }
    env.timer = { Create = stub, Simple = stub, Remove = stub, Exists = stub, Destroy = stub }
    env.FindMetaTable = function() return {} end
    local me = {}
    env.LocalPlayer = function() return me end
    load_in(env, "lua/outfitter/ui.lua")

    local order = {}
    local function mark(name) return function() order[#order + 1] = name end end
    env.co = { sleep = stub }
    env.IsSkinBlacklisted = stub
    env.SkinLoadHeld = function() return false end
    env.ERR_MATCH = "match"
    env.IsHTTPURL = function() return false end
    env.NormalizeDependencyManifest = stub
    env.SetUIFetching = stub
    env.coFetchWS = function() return "content/4000/1/a.gma" end
    env.file = { Exists = function() return true end }
    env.IsUGCFilePath = function() return true end
    env.UISetSilentApplyModel = stub
    env.OnChangeOutfit = mark("veste")
    env.BroadcastMyOutfit = mark("envia")
    env.GMAPlayerModels = function() error("addon estranho") end

    local ok = pcall(env.coDoAutowear, { mdl = "a.mdl", wsid = 1 })
    check(not ok, "o erro simulado depois de vestir acontece")
    check(table.concat(order, ",") == "veste,envia", "a skin já foi enviada ao servidor")
end

-- ===== skin salva: partida no ar e download que falha na entrada =====
do
    local env = newenv()
    env.SERVER, env.CLIENT = false, true
    env.hook = { Add = stub, Run = stub }
    env.timer = { Create = stub, Simple = stub, Remove = stub, Exists = stub, Destroy = stub }
    env.FindMetaTable = function() return {} end
    env.LocalPlayer = function() return {} end
    load_in(env, "lua/outfitter/ui.lua")

    local saved = { mdl = "a.mdl", wsid = 1, skin = 2 }
    env.util = { GetPData = function() return "salva" end }
    env.json = { decode = function() return saved end }
    env.co = { sleep = stub }
    env.IsSkinBlacklisted, env.NormalizeDependencyManifest, env.SetUIFetching = stub, stub, stub
    env.IsHTTPURL = function() return false end
    env.ERR_MATCH = "match"
    local held, result, log = true, nil, {}
    env.SkinLoadHeld = function(own) assert(own == true) return held end
    env.WardrobeQueueEntry = function(entry, silent) log[#log + 1] = "fila " .. entry.mdl .. " " .. tostring(silent) end
    env.AnnounceEntryOutfit = function(mdl, _, _, skin) log[#log + 1] = "avisa " .. mdl .. " " .. skin end
    env.ResetWS = function() log[#log + 1] = "limpa" end
    env.coFetchWS = function() log[#log + 1] = "baixa" return false, result end
    env.ScheduleSavedOutfitRetry = function(entry, err) log[#log + 1] = "repete " .. entry.mdl .. " " .. err end

    env.coDoAutowear()
    check(table.concat(log, ",") == "fila a.mdl true,avisa a.mdl 2", "na partida: espera na fila e avisa os outros, sem baixar")

    held, log = false, {}
    result = "match"
    env.coDoAutowear()
    check(table.concat(log, ",") == "limpa,baixa,fila a.mdl true,avisa a.mdl 2", "partida começou no download: mesma coisa")

    result, log = "download", {}
    pcall(env.coDoAutowear)
    check(table.concat(log, ",") == "limpa,baixa,repete a.mdl download", "falha da Steam agenda nova tentativa")
end

-- ===== a skin escolhida volta depois da troca de mapa =====
do
    local env = newenv()
    env.SERVER, env.CLIENT = false, true
    env.hook = { Add = stub, Run = stub }
    env.timer = { Create = stub, Simple = stub, Remove = stub, Exists = stub, Destroy = stub }
    env.FindMetaTable = function() return {} end
    local me = { SetBodyGroupData = stub }
    env.LocalPlayer = function() return me end
    load_in(env, "lua/outfitter/ui.lua")

    local pdata, saved = {}, nil
    env.util = {
        SetPData = function(_, k, v) pdata[k] = v end,
        RemovePData = function(_, k) pdata[k] = nil end,
    }
    env.json = { encode = function(t) saved = t return "salva" end }

    env.RememberChosenOutfit("a.mdl", "123")
    local key = next(pdata)
    check(key and saved.mdl == "a.mdl" and saved.wsid == 123, "a skin escolhida fica guardada")
    env.RememberChosenOutfit("b.mdl", "https://exemplo/b.gma")
    check(saved.mdl == "a.mdl", "link direto não sobrescreve: o autowear só baixa da Oficina")

    env.co = { make = stub }
    for _, name in next, { "UIMsg", "RemoveOutfit", "EnforceHands", "UIStateChanged", "RequestSkin" } do env[name] = stub end
    env.L = stub
    env.UICancelAll()
    check(pdata[key] == nil, "voltar ao padrão apaga a skin guardada")
end

error("OK " .. checks .. " verificacoes", 0)
