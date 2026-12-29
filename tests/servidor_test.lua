-- Skins do servidor (sh_server_skins.lua): cada card precisa de ID válido, nome do modelo e não
-- pode repetir. O download é da coleção do servidor, não do Outfitter.
local function check(cond, msg) assert(cond, msg) end

local env = setmetatable({ resource = { AddWorkshop = function() error("o Outfitter não força download") end } },
    { __index = _G })
env.module = function() end
env.package = { seeall = true }
env.SERVER = true
local chunk = FILES["lua/outfitter/sh_server_skins.lua"]
setfenv(chunk, env)
chunk()

local skins = env.SERVER_SKINS
check(#skins == 0, "nenhuma skin do servidor")
local ids, models = {}, {}
for _, skin in ipairs(skins) do
    check(type(skin.wsid) == "number" and not ids[skin.wsid], "ID repetido")
    check(type(skin.model) == "string" and skin.model ~= "" and not models[skin.model], "nome do modelo")
    ids[skin.wsid], models[skin.model] = true, true
    check(skin.server and type(skin.title) == "string", "card do servidor com título")
end

-- Guarda-roupa (cl_wardrobe.lua): o card do servidor escolhe o modelo nativo, sem baixar nada
local cvar, ran, callbacks, cancelled, current, blocked = "0", {}, {}, 0, nil, false
local noop = function() end
local panel, clickable = nil, {}
local function widget()
    return setmetatable({}, { __index = function() return noop end })
end
env.Color = function() return {} end
env.timer = { Create = noop }
env.hook = { Add = noop }
env.vgui = { RegisterTable = function(p) panel = p return p end, Create = widget }
env.ScrH = function() return 1080 end
env.math = setmetatable({ Round = function(v) return math.floor(v + 0.5) end }, { __index = math })
env.IsSkinBlacklisted = function() return false end
env.cvars = { AddChangeCallback = function(name, fn) callbacks[name] = fn end }
env.GetConVar = function() return { GetString = function() return cvar end } end
env.player_manager = { AllValidModels = function() return { breno = "models/breno/breno_pm.mdl" } end }
env.RunConsoleCommand = function(name, value) ran[#ran + 1] = name .. "=" .. value if name == "cl_playermodel" then cvar = value end end
env.co = function(fn) fn() end
env.SysTime = function() return 0 end
env.xpcall = function(fn) fn() return true end
env.debug = debug
env.file = { Read = function() return nil end }
env.util = { RemovePData = noop }
env.api = { get_current = function() return current end }
env.UICancelAll = function() cancelled = cancelled + 1 current = nil end
env.IsOutfitChangeBlocked = function() return blocked end
env.LocalPlayer = function() return {} end
env.surface = { PlaySound = noop }
env.notification = { AddLegacy = noop }
env.NOTIFY_HINT, env.NOTIFY_ERROR = 1, 2
local wardrobe = FILES["lua/outfitter/cl_wardrobe.lua"]
setfenv(wardrobe, env)
wardrobe()

check(#env.WardrobeCards() == 0, "sem skins do servidor não há card SERVIDOR")

-- o mecanismo continua valendo para quando a lista voltar a ter itens
env.SERVER_SKINS = {
    { wsid = 1, title = "BrenoouXL", model = "breno", server = true },
    { wsid = 2, title = "Reigen Arataka", model = "Reigen", server = true },
}
local cards = env.WardrobeCards()
check(#cards == 2, "os cards do servidor aparecem sem nada salvo")

-- o teste entra pela fila (escolha feita durante a partida), que usa o mesmo WearSkin do clique
current = { mdl = "models/outfit.mdl" }
env.OutfitQueueBusy = function() return false end
callbacks.cl_playermodel("cl_playermodel", "0", "breno")
check(cancelled == 1, "escolher no seletor do jogo tira a roupa do Outfitter")
callbacks.cl_playermodel("cl_playermodel", "breno", "none")
check(cancelled == 1, "voltar ao padrão não mexe de novo")

-- clique no card do servidor: só convars, sem download
panel.RebuildGrid({ grid = { Clear = noop, InvalidateLayout = noop, Add = function()
    local card = widget()
    clickable[#clickable + 1] = card
    return card
end } })
check(#clickable == 3, "nova skin + dois cards do servidor")
ran = {}
local breno = clickable[2] -- o primeiro é "Nova skin"
breno.DoClick()
check(table.concat(ran, " ") == "cl_playerskin=0 cl_playerbodygroups=0 cl_playermodel=breno", "clique: " .. table.concat(ran, " "))
ran = {}
clickable[3].DoClick() -- o servidor não montou o Reigen neste teste
check(#ran == 0, "sem a skin montada nada muda")
