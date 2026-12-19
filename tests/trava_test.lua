-- Trava de troca durante a partida e lista de confiança (sh_hns.lua). FILES é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

local cvars_ = {}
local function cvar(name, default)
    local c = { v = default }
    function c:GetBool() return self.v ~= "0" and self.v ~= "" end
    function c:GetString() return self.v end
    cvars_[name] = c
    return c
end

local globals = { sherlockhns_state = 0, sherlockhns_lock_skin = true }
local env = setmetatable({}, { __index = _G })
env._G = env
env.module = function() end
env.CreateConVar = function(name, default) return cvar(name, default) end
env.cvars = { AddChangeCallback = function() end }
env.FCVAR_ARCHIVE, env.FCVAR_NOTIFY, env.FCVAR_REPLICATED = 1, 2, 4
env.TEAM_SPECTATOR, env.TEAM_HIDERS, env.TEAM_KILLERS = 1002, 1, 2
env.IsValid = function(x) return x ~= nil end
env.GetGlobalInt = function(k, d) local v = globals[k] if v == nil then return d end return v end
env.GetGlobalBool = function(k, d) local v = globals[k] if v == nil then return d end return v end
env.SherlockHNS = { IsLive = function(state) return state == 2 or state == 4 end } -- 4 = intervalo que o gamemode considera "no ar"

setfenv(FILES["lua/outfitter/sh_hns.lua"], env)
FILES["lua/outfitter/sh_hns.lua"]()

local function player(team, steamid)
    return { Team = function() return team end, SteamID = function() return steamid or "STEAM_0:0:1" end, IsPlayer = function() return true end }
end
local hider, spec = player(1), player(1002)

-- sem partida: nada trava
globals.sherlockhns_state = 0
check(not env.IsOutfitChangeBlocked(hider), "fora da partida troca livre")

-- partida: usa o helper do gamemode, inclusive estados novos
for _, state in ipairs { 2, 4 } do
    globals.sherlockhns_state = state
    check(env.IsOutfitChangeBlocked(hider), "estado " .. state .. " trava quem joga")
    check(env.IsOutfitChangeBlocked(spec), "espectador também trava no estado " .. state .. " (todos baixariam a roupa dele)")
    check(not env.IsSkinChangeBlocked(spec), "espectador troca a skin livre no estado " .. state)
end
globals.sherlockhns_state = 3
check(not env.IsOutfitChangeBlocked(hider), "estado que o gamemode não considera ao vivo não trava")

-- gamemode antigo, sem SherlockHNS.IsLive: só ACTIVE (2) e LMS (5) travam
env.SherlockHNS = nil
globals.sherlockhns_state = 5
check(env.IsOutfitChangeBlocked(hider), "LMS trava sem o helper")
globals.sherlockhns_state = 4
check(not env.IsOutfitChangeBlocked(hider), "estado desconhecido não trava sem o helper")
env.SherlockHNS = { IsLive = function(state) return state == 2 end }

-- skin do mesmo outfit
globals.sherlockhns_state = 2
check(env.IsSkinChangeBlocked(hider), "skin trava com a partida")
globals.sherlockhns_lock_skin = false
check(not env.IsSkinChangeBlocked(hider), "admin liberou a skin na partida")
cvars_.outfitter_allow_midgame_skin.v = "0"
check(env.IsSkinChangeBlocked(hider), "sem troca no meio da partida a skin trava de novo")
cvars_.outfitter_allow_midgame_skin.v = "1"
check(env.IsOutfitChangeBlocked(hider), "liberar a skin não libera o outfit")

-- lista de confiança
check(not env.IsOutfitChangeBlocked(player(1, "STEAM_0:0:75904661")), "equipe de fábrica não trava")
cvars_.outfitter_trust_hardcoded_whitelist.v = "0"
check(env.IsOutfitChangeBlocked(player(1, "STEAM_0:0:75904661")), "sem a lista de fábrica trava como todos")
check(not env.IsWhitelistedPlayer(nil), "jogador nulo não é de confiança")

-- GetGlobal* do GMod: chave nunca definida devolve o padrão passado (false/0 sem padrão)
local saved_bool = env.GetGlobalBool
env.GetGlobalBool = function(k, d) local v = globals[k] if v == nil then return d or false end return v end
cvars_.outfitter_trust_hardcoded_whitelist.v = "1"
globals.sherlockhns_state = 2
check(env.IsOutfitChangeBlocked(hider), "sem a opção do gamemode vale outfitter_lock_outfit (1)")
cvars_.outfitter_lock_outfit.v = "0"
check(not env.IsOutfitChangeBlocked(hider), "outfitter_lock_outfit 0 desliga a trava sem a opção do gamemode")
globals.sherlockhns_lock_outfit = true
check(env.IsOutfitChangeBlocked(hider), "opção do gamemode ligada trava mesmo com o convar em 0")
cvars_.outfitter_lock_outfit.v = "1"
globals.sherlockhns_lock_outfit = false
check(not env.IsOutfitChangeBlocked(hider), "admin desligou a trava de outfit no painel")
globals.sherlockhns_lock_skin = true
check(env.IsSkinChangeBlocked(hider), "trava de skin independe da trava de outfit")
globals.sherlockhns_lock_outfit = nil
env.GetGlobalBool = saved_bool

-- gamemode com IsBetweenMatches: só espera (0) e intervalo (7) liberam a troca de outfit
env.SherlockHNS = { IsLive = function(st) return st == 2 or st == 5 end,
    IsBetweenMatches = function(st) return st == 0 or st == 7 end }
for _, st in ipairs { 1, 2, 3, 5, 6 } do
    globals.sherlockhns_state = st
    check(env.IsOutfitChangeBlocked(hider), "estado " .. st .. " (fora do intervalo) trava o outfit")
end
for _, st in ipairs { 0, 7 } do
    globals.sherlockhns_state = st
    check(not env.IsOutfitChangeBlocked(hider), "estado " .. st .. " (entre partidas) libera o outfit")
end
globals.sherlockhns_state = 1
check(not env.IsSkinChangeBlocked(hider), "preparação não trava a skin (só rodada e LMS)")

-- sem o gamemode: estado 0 e sem times, nada trava
globals.sherlockhns_state = nil
env.SherlockHNS = nil
check(not env.IsOutfitChangeBlocked(hider), "sem gamemode não trava")

-- entre partidas o cliente aplica a skin de todos mesmo fora do PVS (cl.lua)
env.SherlockHNS = { IsLive = function(st) return st == 2 or st == 5 end, IsBetweenMatches = function(st) return st == 0 or st == 7 end }
for _, st in ipairs { 0, 7 } do
    globals.sherlockhns_state = st
    check(env.IsBetweenMatchesNow(), "estado " .. st .. " é entre partidas")
end
for _, st in ipairs { 1, 2, 5, 6 } do
    globals.sherlockhns_state = st
    check(not env.IsBetweenMatchesNow(), "estado " .. st .. " não é entre partidas")
end

error("OK " .. checks .. " verificacoes", 0)
