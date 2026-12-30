-- Sincronia de skin: depois que o servidor troca o modelo de alguém (início/fim de partida, respawn,
-- morte pelo killer) o outfit volta com a skin e os bodygroups certos (cl_util.lua).
-- FILES é preenchido pelo runner.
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

local fakecvar = setmetatable({
    GetString = function() return "" end, GetInt = function() return 0 end,
    GetFloat = function() return 0 end, GetBool = function() return false end,
}, { __index = function() return function() end end })

local watch, players = nil, {}
local env = setmetatable({}, { __index = function(_, k)
    local v = rawget(_G, k)
    if v ~= nil then return v end
    return magic
end })
env._G = env
env.CreateClientConVar = function() return fakecvar end
env.CreateConVar = function() return fakecvar end
env.GetConVar = function() return fakecvar end
env.module = function() end
env.require = function() end
env.Tag = "outfitter"
env.timer = { Create = function(name, _, _, fn) if name:find("model_watch") then watch = fn end end,
    Simple = function() end, Remove = function() end }
env.player = { Iterator = function() return ipairs(players) end }
env.hook = { Add = function() end, Run = function() end }
env.concommand = magic
env.file = { Read = function() end, Write = function() end, Exists = function() return false end }
env.HasMDL = function() return true end

local me = { local_player = true }
env.LocalPlayer = function() return me end

setfenv(FILES["lua/outfitter/cl_util.lua"], env)
uses = 0
FILES["lua/outfitter/cl_util.lua"]()
check(watch, "o vigia de modelo é registrado")

-- jogador remoto com roupa "a.mdl", skin 2 e bodygroup Head=1
local function remote()
    local pl = {
        model = "models/player/group01/male_07.mdl", skin = 0, body = { [0] = 0 },
        enforce_model = "models/outfit/a.mdl", outfitter_skin = 2, outfitter_bodygroups = { Head = 1 },
        sets = 0,
    }
    function pl:GetModel() return self.model end
    function pl:SetModel(m) self.model = m self.skin = 0 self.body[0] = 0 self.sets = self.sets + 1 end -- o engine zera ao trocar o modelo
    function pl:ResetHull() end
    function pl:InvalidateBoneCache() end
    function pl:IsDormant() return false end
    function pl:GetSkin() return self.skin end
    function pl:SetSkin(n) self.skin = n end
    function pl:GetBodyGroups() return { { id = 0, name = "Head", num = 3 } } end
    function pl:GetBodygroup(id) return self.body[id] end
    function pl:SetBodygroup(id, v) self.body[id] = v end
    return pl
end

local pl = remote()
players = { pl, me }

-- o servidor reescreveu o modelo (ex.: PlayerSetModel do gamemode no início da partida)
watch()
check(pl.model == "models/outfit/a.mdl", "o outfit volta depois que o servidor trocou o modelo")
check(pl.skin == 2, "a skin volta junto")
check(pl.body[0] == 1, "o bodygroup volta junto")
check(pl.original_model == "models/player/group01/male_07.mdl", "guarda o modelo do servidor para restaurar depois")

-- nada mudou: nenhum SetModel desnecessário (o SetModel reseta a animação)
local sets = pl.sets
watch()
watch()
check(pl.sets == sets, "com o modelo certo não reaplica")

-- só a skin foi zerada: corrige sem trocar o modelo
pl.skin = 0
watch()
check(pl.skin == 2 and pl.sets == sets, "skin zerada volta sem refazer o modelo")

-- morte/respawn: o servidor troca de novo e o outfit volta de novo
pl.model = "models/player/group01/male_07.mdl"
pl.skin, pl.body[0] = 0, 0
watch()
check(pl.model == "models/outfit/a.mdl" and pl.skin == 2 and pl.body[0] == 1, "volta a cada troca do servidor")

-- sem outfit o vigia não mexe em ninguém
local plain = remote()
plain.enforce_model = nil
players = { plain }
local before = plain.model
watch()
check(plain.model == before and plain.sets == 0, "quem não tem outfit fica como está")

-- roupa nova esperando o fim da partida: a skin dela não vai para o modelo que ainda está na tela
local waiting = remote()
waiting.model, waiting.outfitter_mdl = waiting.enforce_model, "models/outfit/nova.mdl"
players = { waiting }
watch()
check(waiting.skin == 0 and waiting.body[0] == 0, "skin da roupa em espera não é aplicada na antiga")

-- voltou para a vista ainda com a roupa: o modelo original continua sendo o do servidor
local back = remote()
back.original_model, back.model = back.model, back.enforce_model
env.OnPlayerInPVS(back)
check(back.original_model == "models/player/group01/male_07.mdl", "a roupa não vira o modelo original")

-- bodygroup fora do intervalo do modelo é ignorado
local odd = remote()
odd.outfitter_bodygroups = { Head = 9 }
players = { odd }
watch()
check(odd.body[0] == 0, "bodygroup inválido para o modelo não é aplicado")

error("OK " .. checks .. " verificacoes", 0)
