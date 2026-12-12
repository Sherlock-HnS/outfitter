-- sh_hns.lua
-- Integração do Outfitter com o Sherlock HnS (e com o PillRoulette): lista de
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
-- Trava de troca durante a partida
-- ============================================================
local LOCK_SYSTEM = CreateConVar(
	"outfitter_lock_system", "auto",
	{ FCVAR_ARCHIVE, FCVAR_REPLICATED },
	"Outfit lock integration: auto | sherlock | pillroulette | none"
)

local LOCK_FALLBACK = CreateConVar(
	"outfitter_lock_outfit", "1",
	{ FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED },
	"Block outfit changes during a match (used only if the gamemode doesn't provide pr_lock_outfit)"
)

local function ShouldBlockOutfit()
	if GetGlobalBool("pr_lock_outfit", nil) ~= nil then
		return GetGlobalBool("pr_lock_outfit", true)
	end
	return LOCK_FALLBACK:GetBool()
end

-- Sherlock HnS: o gamemode diz o que é "partida em andamento" (SherlockHNS.IsLive),
-- então estados novos, como o intervalo entre partidas, entram sem mexer aqui.
-- Sem o helper (gamemode antigo) só ACTIVE (2) e LMS (5) travam.
local function SH_Available()
	return GetGlobalInt("sherlockhns_state", nil) ~= nil
end

local function SH_IsLive()
	local state = GetGlobalInt("sherlockhns_state", 0)
	local SH = rawget(_G, "SherlockHNS")
	if SH and SH.IsLive then return SH.IsLive(state) == true end
	return state == 2 or state == 5
end

local function SH_IsBlocked(pl)
	if not ShouldBlockOutfit() or not SH_IsLive() then return false end
	local team = pl:Team()
	if team == TEAM_SPECTATOR then return false end
	return team == TEAM_HIDERS or team == TEAM_KILLERS
end

-- PillRoulette / Pill-Legacy
local function PR_Available()
	return GetGlobalBool("pr_hs_active", nil) ~= nil
end

local function PR_IsBlocked(pl)
	if not ShouldBlockOutfit() or not GetGlobalBool("pr_hs_active", false) then return false end
	local role = pl:GetNWString("pr_role", "none")
	return role == "tagger" or role == "runner"
end

-- true = o servidor vai recusar (ou enfileirar) a troca de outfit deste jogador agora
function IsOutfitChangeBlocked(pl)
	if not IsValid(pl) or IsWhitelistedPlayer(pl) then return false end

	local mode = LOCK_SYSTEM:GetString():lower()
	if mode == "none" then return false end
	if mode == "sherlock" then return SH_Available() and SH_IsBlocked(pl) or false end
	if mode == "pillroulette" then return PR_Available() and PR_IsBlocked(pl) or false end

	-- Com o gamemode do Sherlock carregado ele decide. Sem isso, um GetGlobalBool que
	-- devolve false (e não nil) para chave nunca definida faria PR_Available() valer
	-- sempre e a trava do Sherlock nunca seria consultada.
	if rawget(_G, "SherlockHNS") and SH_Available() then return SH_IsBlocked(pl) end
	if PR_Available() then return PR_IsBlocked(pl) end
	if SH_Available() then return SH_IsBlocked(pl) end
	return false
end

-- Skin/bodygroup do mesmo outfit durante a partida: travado quando o gamemode pede
-- (sherlockhns_lock_skin) ou quando o admin desligou a troca no meio da partida
-- (outfitter_allow_midgame_skin 0).
function IsSkinChangeBlocked(pl)
	if not IsValid(pl) or IsWhitelistedPlayer(pl) then return false end
	if GetGlobalBool("sherlockhns_lock_skin", true) == false and CanChangeSkinMidgame() then return false end
	return IsOutfitChangeBlocked(pl)
end
