-- sh_hns.lua
-- Integração do Outfitter com o Sherlock HnS: lista de
-- confiança, trava de troca durante a partida e troca de skin no meio dela.
-- Tudo aqui é opcional: sem o gamemode carregado nada trava.
local Tag = 'outfitter'
module(Tag, package.seeall)

-- ============================================================
-- Skin no meio da partida
-- ============================================================
outfitter_allow_midgame_skin = CreateConVar(
	"outfitter_allow_midgame_skin", "1",
	{ FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED },
	"Allow skin/bodygroup changes while a match is running (avoids precache lag when 0)"
)

function CanChangeSkinMidgame()
	return outfitter_allow_midgame_skin:GetBool()
end

-- ============================================================
-- Skin de entrada
-- A primeira skin de cada conexão (a salva) é anunciada a todos mesmo com a partida no ar; as
-- trocas seguintes vão para a fila. Anunciar não baixa nada: cada cliente segura o download até o
-- fim da partida (cl_gate.lua) e só mostra antes quem usa um modelo que ele já tem carregado.
-- ============================================================
outfitter_allow_entry_skin = CreateConVar(
	"outfitter_allow_entry_skin", "1",
	{ FCVAR_ARCHIVE, FCVAR_NOTIFY },
	"Announce a player's first outfit of the connection right away, even during a match (0 = queue it too)"
)

function AllowEntrySkin()
	return outfitter_allow_entry_skin:GetBool()
end

-- ============================================================
-- Conteúdo +18 (NSFW)
-- O servidor decide para todos: com 0 nenhum cliente baixa nem mostra skin
-- marcada como +18, mesmo com o `nsfw` do cliente ligado.
-- ============================================================
outfitter_allow_nsfw = CreateConVar(
	"outfitter_allow_nsfw", "0",
	{ FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED },
	"Allow NSFW-rated workshop outfits for everyone (0 = blocked for all clients, ignoring their 'nsfw' setting)"
)

function ServerAllowsNSFW()
	return outfitter_allow_nsfw:GetBool()
end

-- ============================================================
-- Lista de confiança: sem limite de troca, sem trava de partida.
-- Os SteamIDs de fábrica são da equipe do Sherlock HnS; para tirar
-- ou acrescentar gente sem editar o código use `outfitter_whitelist`.
-- ============================================================
OUTFITTER_WHITELIST_STEAMIDS = {
	["STEAM_0:0:763062313"] = true, -- Hello
	["STEAM_0:0:75904661"]  = true, -- Teshima
	["STEAM_0:1:565849515"] = true, -- Sherlock
}

local outfitter_whitelist = CreateConVar(
	"outfitter_whitelist", "",
	{ FCVAR_ARCHIVE, FCVAR_NOTIFY },
	"Comma-separated SteamIDs to trust beyond the built-in list (e.g. STEAM_0:0:123,STEAM_0:1:456)"
)

local outfitter_trust_hardcoded = CreateConVar(
	"outfitter_trust_hardcoded_whitelist", "1",
	{ FCVAR_ARCHIVE },
	"If 1, also trusts the built-in SteamIDs of the Sherlock HnS team. Set to 0 for a public server."
)

local function ParseExtraWhitelist()
	local t = {}
	for sid in outfitter_whitelist:GetString():gmatch("[^,%s]+") do
		t[sid] = true
	end
	return t
end

local extra_whitelist = ParseExtraWhitelist()
cvars.AddChangeCallback("outfitter_whitelist", function()
	extra_whitelist = ParseExtraWhitelist()
end, "of_whitelist_cb")

function IsWhitelistedPlayer(pl)
	if not IsValid(pl) or not pl:IsPlayer() then return false end
	local sid = pl:SteamID()
	if extra_whitelist[sid] then return true end
	return outfitter_trust_hardcoded:GetBool() and OUTFITTER_WHITELIST_STEAMIDS[sid] == true
end

-- ============================================================
-- Trava de troca durante a partida (Sherlock HnS)
--
-- O gamemode diz se a trava está ligada (sherlockhns_lock_outfit, opção do painel
-- admin) e o que é "partida em andamento" (SherlockHNS.IsLive). Sem o gamemode o
-- estado fica em 0 (aguardando) e nada trava.
-- GetGlobal* devolve o padrão passado quando a chave não existe, então o convar
-- abaixo só vale enquanto o gamemode não publicou a opção.
-- ============================================================
local LOCK_FALLBACK = CreateConVar(
	"outfitter_lock_outfit", "1",
	{ FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED },
	"Block outfit changes during a match (used only if the gamemode doesn't publish sherlockhns_lock_outfit)"
)

function IsMatchLockEnabled()
	return GetGlobalBool("sherlockhns_lock_outfit", LOCK_FALLBACK:GetBool())
end

-- Sem o helper (gamemode antigo) só ACTIVE (2) e LMS (5) contam como partida.
local function IsLive()
	local state = GetGlobalInt("sherlockhns_state", 0)
	local SH = rawget(_G, "SherlockHNS")
	if SH and SH.IsLive then return SH.IsLive(state) == true end
	return state == 2 or state == 5
end

-- Em partida = tudo que não é "entre partidas" (espera e intervalo): preparação, roleta,
-- rodada, LMS e fim. Troca de outfit só entra entre partidas.
local function InMatch()
	local state = GetGlobalInt("sherlockhns_state", 0)
	local SH = rawget(_G, "SherlockHNS")
	if SH and SH.IsBetweenMatches then return not SH.IsBetweenMatches(state) end
	return IsLive()
end

-- Joga a partida agora: runner ou killer com a partida no ar (espectador e menu ficam livres)
local function PlaysLiveMatch(pl)
	if not IsLive() then return false end
	local team = pl:Team()
	return team ~= nil and (team == TEAM_HIDERS or team == TEAM_KILLERS)
end

-- Trava ligada e partida no ar, para qualquer pessoa. É o que segura o download e a montagem nos
-- clientes (cl_gate.lua): a lista de confiança troca de skin, mas não faz os outros baixarem.
function IsMatchLocked()
	return IsMatchLockEnabled() and InMatch()
end

-- true = o servidor vai recusar (ou enfileirar) a troca de outfit deste jogador agora.
-- Vale para todo mundo fora do tempo entre partidas, inclusive espectador e quem está no menu:
-- a roupa de um espectador também é baixada pelos outros. Quem está fora da partida baixa a skin
-- dos outros na hora (cl_gate.lua), mas a própria escolha dele continua esperando.
function IsOutfitChangeBlocked(pl)
	if not IsValid(pl) or IsWhitelistedPlayer(pl) then return false end
	return IsMatchLocked()
end

-- Skin/bodygroup do mesmo outfit durante a partida: travado quando o gamemode pede
-- (sherlockhns_lock_skin) ou quando o admin desligou a troca no meio da partida
-- (outfitter_allow_midgame_skin 0). Independe da trava de outfit.
function IsSkinChangeBlocked(pl)
	if not IsValid(pl) or IsWhitelistedPlayer(pl) then return false end
	local lock = GetGlobalBool("sherlockhns_lock_skin", true) or not CanChangeSkinMidgame()
	return lock and PlaysLiveMatch(pl)
end
