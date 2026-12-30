-- Limite de troca de skin (sh_cooldown.lua). FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

local now, cvar_value = 1000, 90
local env = setmetatable({}, { __index = _G })
env._G = env
env.module = function() end
env.CLIENT, env.SERVER = false, false
env.CurTime = function() return now end
env.CreateConVar = function() return { GetFloat = function() return cvar_value end } end
env.FCVAR_ARCHIVE, env.FCVAR_NOTIFY, env.FCVAR_REPLICATED = 1, 2, 4
env.math = setmetatable({ Clamp = function(v, a, b) return math.max(a, math.min(b, v)) end }, { __index = math })
setfenv(FILES["lua/outfitter/sh_cooldown.lua"], env)
FILES["lua/outfitter/sh_cooldown.lua"]()

local state = {}
check(env.CooldownRemaining(state, "111") == 0, "primeira skin é livre")
env.CooldownStart(state, "111")
check(env.CooldownRemaining(state, "222") == 0, "a primeira escolha não começa espera")
env.CooldownStart(state, "222")
check(env.CooldownRemaining(state, "333") == 90, "depois de trocar de addon espera 1:30")
check(env.CooldownRemaining(state, "222") == 0, "o mesmo addon (skin/bodygroup) é livre")
now = now + 60
check(env.CooldownRemaining(state, "333") == 30, "a espera diminui com o tempo")
now = now + 31
check(env.CooldownRemaining(state, "333") == 0, "acabou a espera")

-- outro modelo do mesmo addon é troca; só com o addon (antes de baixar) o atual é livre
state = {}
local K = env.CooldownKey
env.CooldownStart(state, K(1, "a.mdl"))
env.CooldownStart(state, K("1", "b.mdl"))
check(env.CooldownRemaining(state, K("1", "b.mdl")) == 0, "o modelo em uso é livre")
check(env.CooldownRemaining(state, K("1", "c.mdl")) == 90, "outro modelo do mesmo addon espera")
check(env.CooldownRemaining(state, K("1")) == 0, "reabrir o addon em uso é livre")
check(env.CooldownRemaining(state, K("11")) == 90 and env.CooldownRemaining(state, K("2")) == 90, "outro addon espera")
check(env.CooldownRemaining(state) == 90, "sem addon mostra a espera")
cvar_value = 20
check(env.CooldownRemaining(state, K("2")) == 20, "diminuir o tempo encurta a espera em curso")

cvar_value = 0
env.CooldownStart(state, "333")
check(env.CooldownRemaining(state, "444") == 0, "0 desliga o limite")

check(env.CooldownText(90) == "1:30" and env.CooldownText(5) == "0:05", "texto m:ss")
check(env.CooldownText(0.2) == "0:01", "arredonda para cima")

error("OK " .. checks .. " verificacoes", 0)
