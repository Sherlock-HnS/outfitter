local Tag = 'outfitter'
local NTag = 'OF'
local NTagSkin = 'OFSkin'
local NET_SYNC = 'outfitter_sync'


module(Tag, package.seeall)

local Player = FindMetaTable "Player"

util.AddNetworkString(Tag)
util.AddNetworkString(NTag)
util.AddNetworkString(NTagSkin)
function RateLimitMessage(pl, rem)
	local msg = "[Outfitter] you need to wait before sending a new outfit (" .. math.ceil(rem) .. " s remaining)"
	pl:ChatPrint(msg)
end

local precache_ent
local precached, precached_n = {}, 0
local precache_waiting = {}
function PrecacheModel(mdl)
	-- O precache faz todo cliente que tem o arquivo carregar o modelo na hora: espera a partida acabar.
	if IsMatchLocked() then
		precache_waiting[mdl] = true
		return
	end

	local loaded = util.IsModelLoaded(mdl)
	if loaded then return end

	-- cada modelo diferente entra uma vez só, e a lista tem teto
	if not precached[mdl] then
		if precached_n >= 1024 then return end
		precached[mdl] = true
		precached_n = precached_n + 1
	end

	dbg("ADDING TO LIST", ('%q'):format(mdl))

	if StringTable then
		StringTable("modelprecache"):AddString(true, mdl)
		return
	end

	if not precache_ent or not precache_ent:IsValid() then
		precache_ent = ents.Create 'base_entity'
		if not precache_ent or not precache_ent:IsValid() then return end

		precache_ent:SetNoDraw(true)
		precache_ent:Spawn()
		precache_ent:SetNoDraw(true)
	end

	precache_ent:SetModel(mdl)
end

local m1 = "models/player/kleiner.mdl"
local m2 = "models/player/combine_soldier.mdl"
-- Fix movement fuckup, but break everything else (test with cl_predict 0)
function CyclePlayerModel(pl)
	assert(pl:IsValid() and pl:IsPlayer())
	local tid = ("%s_%s"):format(Tag, tostring(pl:EntIndex()))
	local omdl = pl:GetModel()
	if not pl:IsValid() then return end
	local nmdl = omdl:lower() == m1 and m2 or m1
	pl:SetModel(nmdl)
	timer.Create(tid, 0.1, 1, function()
		if not pl:IsValid() then return end
		local cmdl = pl:GetModel()
		if hook.Run("OutfitterCyclePlayerModel", pl, omdl, cmdl, nmdl) == false then return end
		if cmdl ~= nmdl then
			Msg "OF: ?! "
			print(omdl, cmdl, nmdl)
		end                                                 -- return end
		pl:SetModel(omdl)
	end)
end

net.Receive(Tag, function(len, pl)
	--no longer needed
	--dbg("CyclePlayerModel",pl)
	--CyclePlayerModel(pl)
end)

function Player.OutfitSuppress(pl, suppress, token)
	assert(IsValid(pl) and pl:IsPlayer(), "OutfitSuppress: expected a player")
	if token == nil or type(token) ~= 'string' or token == '' then
		return false, 'OutfitSuppress: token must be a string'
	end

	local set = pl.outfitter_suppress_set or {}
	local order = pl.outfitter_suppress_order or {}
	pl.outfitter_suppress_set = set
	pl.outfitter_suppress_order = order

	if suppress then
		if set[token] then return false end
		if not next(order) then
			pl.outfitter_suppress_saved = pl:GetNetData(NTag)
			pl:OutfitSetInfo(nil, nil, nil, nil, nil)
			SHNetworkOutfit(pl, nil, nil, nil)
		end
		set[token] = true
		order[#order + 1] = token
		pl:SetNW2String(SuppressNWVar, token, true)

		return true
	end

	if not set[token] then return false end
	set[token] = nil
	for i, tk in ipairs(order) do
		if tk == token then
			table.remove(order, i)
			break
		end
	end

	if not next(order) then
		local d = pl.outfitter_suppress_saved
		pl.outfitter_suppress_saved = nil
		if d then
			pl:SetNetData(NTag, d)
		else
			SHNetworkOutfit(pl, nil, nil, nil)
		end
		pl:SetNW2String(SuppressNWVar, '', true)
	else
		pl:SetNW2String(SuppressNWVar, order[1], true)
	end

	return true
end

function NetData(pl, k, val)
	if k ~= NTag then return end
	dbgn(2, "NetData", "receiving outfit from", pl)

	if pl:GetOutfitSuppress() then return false end

	if not isstring(val) and val ~= nil then
		dbg(pl, "val", type(val))
		return false
	end

	pl.outfitter_queued = nil -- um envio novo substitui o que estava na fila

	local mdl, download_info, dependency_manifest, payload_skin, payload_bodygroups
	if val then
		if #val > 2048 * 2 or #val == 0 then
			dbg("NetData", "badval", #val, pl)
			return false
		end

		mdl, download_info, dependency_manifest, payload_skin, payload_bodygroups = DecodeOutfitterPayload(val)
		if not mdl then
			dbg("NetData", pl, "undecodable payload", tostring(val):sub(1, 256))
			return false
		end

		local sanity = SanityCheckNData(mdl, download_info, dependency_manifest)
		if sanity ~= nil then
			dbg("NetData", pl, "sanity check fail", tostring(val):sub(1, 256))
			return sanity
		end
	end

	-- skin bloqueada pela administração (sh_blacklist.lua)
	if val and IsSkinBlacklisted(download_info) then
		SkinBlacklistReject(pl, download_info)
		return false
	end

	if hook.Run("CanOutfit", pl, mdl, download_info) == false then return false end

	-- primeira skin desta conexão (a salva, que veste sozinha ao entrar): não espera o fim da partida
	local is_entry = val ~= nil and not pl.outfitter_entry_done and AllowEntrySkin()

	if val and not is_entry then
		-- Troca de outfit durante a partida: fica na fila e entra quando ela acabar (ApplyQueuedOutfits).
		-- Mesmo outfit com outra skin/bodygroup não é troca de outfit; a skin tem a própria trava.
		-- Quem voltou ao padrão no meio da partida compara com a roupa que tirou: sem isso
		-- "tirar e pôr outra" passava pela trava e todo mundo baixava a roupa nova na hora.
		local cur_mdl, cur_download = pl:OutfitInfo()
		if cur_mdl == nil and pl.outfitter_last_worn then
			cur_mdl, cur_download = pl.outfitter_last_worn[1], pl.outfitter_last_worn[2]
		end
		local is_different = cur_mdl ~= mdl or tostring(cur_download) ~= tostring(download_info)
		if is_different and IsOutfitChangeBlocked(pl) then
			dbg("NetData", pl, "outfit change BLOCKED (match in progress, team", pl:Team() .. ")")
			pl.outfitter_queued = val
			pl:ChatPrint("[Outfitter] Partida em andamento: sua nova skin será aplicada quando ela acabar.")
			return false
		end
	end

	local skin = payload_skin or pl.outfitter_skin or 0
	if val and not is_entry and skin ~= (pl.outfitter_skin or 0) and IsSkinChangeBlocked(pl) then
		skin = pl.outfitter_skin or 0
	end

	if val then
		-- uma troca de addon ou modelo a cada outfitter_change_cooldown segundos (sh_cooldown.lua)
		if not SVCooldownCheck(pl, CooldownKey(download_info, mdl)) then return false end

		local should, remaining = pl:NetDataShouldLimit(NTag, util.IsModelLoaded(mdl) and 3 or 14)
		if should then
			RateLimitMessage(pl, math.abs(remaining))
			dbg("NetData", pl, "ratelimiting", string.NiceTime(math.ceil(math.abs(remaining))))
			return false
		end

		SVCooldownAccept(pl, CooldownKey(download_info, mdl))

		-- a skin que esperava a vez (NTagSkin) é mais velha que a deste envio
		if payload_skin and pl.outfitter_skin_pending then
			pl.outfitter_skin_pending = nil
			pl.outfitter_skin = skin
		end
	end

	if val then
		pl.outfitter_last_worn = nil
		pl.outfitter_entry_done = true
	else
		local old_mdl, old_download = pl:OutfitInfo()
		if old_mdl then pl.outfitter_last_worn = { old_mdl, old_download } end
	end

	pl:OutfitSetInfo(mdl, download_info, skin, payload_bodygroups, dependency_manifest)

	dbg("NetData", pl, "outfit", mdl, download_info, DependencyManifestID(dependency_manifest), "skin", skin)

	if not val then return true end

	-- histórico de skins do jogador (sh_history.lua), consultado pela staff na ficha
	if SkinHistoryRecord then SkinHistoryRecord(pl, mdl, download_info, skin, dependency_manifest, payload_bodygroups) end

	if hook.Run("OutfitterCanSkin", pl) ~= false then
		dbgn(8, "setskin", pl, skin)
		pl:SetSkin(skin)
	end

	PrecacheModel(mdl)
	-- CyclePlayerModel(pl) -- it needs to happen after networking

	-- o payload replicado leva a skin já validada (a trava pode ter mantido a anterior)
	if skin ~= payload_skin then
		return true, EncodeOutfitterPayload(mdl, download_info, dependency_manifest, skin, payload_bodygroups)
	end

	return true
end

-- Fila da troca bloqueada: passa por NetData de novo (cooldown, sanidade) e só então replica.
function ApplyQueuedOutfits()
	if next(precache_waiting) and not IsMatchLocked() then
		local waiting = precache_waiting
		precache_waiting = {}
		for mdl in next, waiting do PrecacheModel(mdl) end
	end

	for _, pl in player.Iterator() do
		local val = pl.outfitter_queued
		if val and not IsOutfitChangeBlocked(pl) then
			pl.outfitter_queued = nil
			local ok, override = NetData(pl, NTag, val)
			if ok == true then pl:SetNetData(NTag, override or val) end
		end
	end
end

timer.Create(Tag .. "_queued", 1, 0, ApplyQueuedOutfits)

-- O envio das skins no PlayerInitialSpawn acontece com o cliente ainda carregando e não há
-- garantia de que chegue. Quem termina de carregar pede de novo (net.lua).
local SYNC_GAP = 5

util.AddNetworkString(NET_SYNC)
net.Receive(NET_SYNC, function(len, pl)
	if not IsValid(pl) or (pl.outfitter_sync_next or 0) > CurTime() then return end
	pl.outfitter_sync_next = CurTime() + SYNC_GAP

	for _, other in player.Iterator() do
		if other ~= pl then other:SendNetData(NTag, pl) end
	end
end)

-- Cada skin aceita é reenviada a todos. Com 0,25 s, um bind de outfitter_skin_set mandava 4 por
-- segundo sem passar por nenhum limite.
local SKIN_GAP = 3

local function HandleSkin(pl, n)
	local mdl, download_info, skin, bodygroups, dependency_manifest = pl:OutfitInfo()
	dbgn(7, "setskin", pl, n, mdl and "" or "NO OUTFIT?")

	if mdl and n ~= (skin or 0) and IsSkinChangeBlocked(pl) then
		dbg("setskin", pl, "BLOCKED (match in progress, team", pl:Team() .. ")")
		pl:ChatPrint("[Outfitter] Você não pode trocar de skin durante a partida.")
		return
	end

	if hook.Run("OutfitterCanSkin", pl, n, mdl ~= nil) == false then return end

	pl.outfitter_skin = n
	if not mdl then return end -- sem outfit enviado ainda: a skin fica guardada para o próximo envio

	pl:SetSkin(n)

	-- todos recebem a skin nova pelo payload (também quem entra depois)
	if n ~= (skin or 0) then
		pl:OutfitSetInfo(mdl, download_info, n, bodygroups, dependency_manifest)
		SHNetworkOutfit(pl, mdl, download_info, dependency_manifest, n, bodygroups)
	end
end

-- Uma rajada de skins (arrastar o seletor) não pode perder a última: o que chega dentro do
-- intervalo fica pendente e é aplicado quando ele passa.
net.Receive(NTagSkin, function(len, pl)
	if not IsValid(pl) then return end
	local n = net.ReadUInt(10)

	local wait = (pl.outfitter_skin_next or 0) - CurTime()
	if wait > 0 then
		pl.outfitter_skin_pending = n
		-- um timer por vez, mesmo que a pendente tenha sido descartada por um envio de outfit
		if not pl.outfitter_skin_timer then
			pl.outfitter_skin_timer = true
			timer.Simple(wait + 0.01, function()
				if not IsValid(pl) then return end
				pl.outfitter_skin_timer = nil
				local pending = pl.outfitter_skin_pending
				pl.outfitter_skin_pending = nil
				if pending then
					pl.outfitter_skin_next = CurTime() + SKIN_GAP
					HandleSkin(pl, pending)
				end
			end)
		end
		return
	end

	pl.outfitter_skin_pending = nil
	pl.outfitter_skin_next = CurTime() + SKIN_GAP
	HandleSkin(pl, n)
end)

util.AddNetworkString('OFDebug')

-- Debug: admin copies their own outfit (incl. skin + bodygroups) onto a bot.
net.Receive('OFDebug', function(len, pl)
	if not IsValid(pl) or not pl:IsAdmin() then return end

	local bot = net.ReadEntity()
	if not IsValid(bot) or not bot:IsPlayer() or not bot:IsBot() then return end

	local mdl = net.ReadString()
	local download_info = net.ReadString()
	local dep_manifest_s = net.ReadString()
	local skin = net.ReadUInt(10)
	local bodygroups_s = net.ReadString()

	if mdl == "" then mdl = nil end
	if download_info == "" then download_info = nil end

	local dep_manifest
	if dep_manifest_s ~= "" then
		local ok, d = pcall(json.decode, dep_manifest_s)
		if ok then dep_manifest = d end
	end

	dbgn(2, "OFDebug", pl, "copying outfit to bot", bot, mdl, download_info, "skin", skin, "bg", bodygroups_s)

	SHNetworkOutfit(bot, mdl, download_info, dep_manifest)

	bot.outfitter_skin = skin
	pcall(function() bot:SetSkin(skin) end)

	if bodygroups_s ~= "" then
		pcall(function() bot:SetBodyGroups(bodygroups_s) end)
	end
end)

if not game.IsDedicated() and not game.SinglePlayer() then
	hook.Add("OnEntityCreated", Tag, function(e)
		if e:IsPlayer() and e:IsListenServerHost() then
			e:SetNWBool("IsListenServerHost", true)
		end
	end)
end

-- ============================================================
-- Ragdoll de morte criado por pill/addon (prop_ragdoll no servidor).
--
-- A roupa do Outfitter só existe nos clientes: no servidor o player tem o
-- modelo do gamemode. Pills que matam e criam o próprio corpo
-- (ents.Create("prop_ragdoll") + victim:GetModel()) geravam um corpo com o
-- modelo padrão: o player "perdia a skin" ao ser morto pela pill. O ragdoll
-- nativo (hl2mp_ragdoll) já era coberto pelo cliente (OnDeathRagdollCreated).
--
-- Aqui o servidor descobre de quem é o corpo e grava em RagdollOwnerNWVar;
-- o cliente desenha a roupa por cima (cl_util.lua). Addons podem marcar o
-- dono direto com outfitter.SetRagdollOwner(rag, ply).
-- ============================================================
local RAG_MAX_DIST_SQR = 300 * 300

function SetRagdollOwner(rag, pl)
	if not (IsValid(rag) and IsValid(pl) and pl:IsPlayer()) then return false end
	rag:SetNW2Entity(RagdollOwnerNWVar, pl)
	return true
end

-- Quem pode ser o dono: tem roupa, o modelo do servidor é o do corpo e não
-- está numa pill (o killer que segura/mata a vítima também fica perto dela).
local function Eligible(pl, mdl)
	if not (IsValid(pl) and pl:IsPlayer() and pl:OutfitInfo()) then return false end
	if (pl:GetModel() or ""):lower() ~= mdl then return false end
	local pills = rawget(_G, "pk_pills")
	if pills and pills.getMappedEnt and IsValid(pills.getMappedEnt(pl)) then return false end
	return true
end

-- Vivo pesa como se estivesse mais longe: na dúvida, o corpo é de quem morreu.
local ALIVE_PENALTY_SQR = 150 * 150

local function Score(pl, pos)
	return pl:GetPos():DistToSqr(pos) + (pl:Alive() and ALIVE_PENALTY_SQR or 0)
end

local function FindRagdollOwner(rag)
	local mdl = (rag:GetModel() or ""):lower()
	if mdl == "" then return nil end
	local pos = rag:GetPos()

	-- Pills que já guardam a vítima numa NWVar (Captain Clark, Stalker...)
	local ok, vars = pcall(rag.GetNWVarTable, rag)
	if ok and istable(vars) then
		local best, bestS
		for _, v in pairs(vars) do
			if isentity(v) and Eligible(v, mdl) then
				local sc = Score(v, pos)
				if not bestS or sc < bestS then best, bestS = v, sc end
			end
		end
		if best then return best end
	end

	local best, bestS = nil, RAG_MAX_DIST_SQR + ALIVE_PENALTY_SQR
	for _, pl in player.Iterator() do
		if Eligible(pl, mdl) then
			local sc = Score(pl, pos)
			if sc <= bestS then best, bestS = pl, sc end
		end
	end
	return best
end

hook.Add("OnEntityCreated", Tag .. "_ragdoll_owner", function(ent)
	if not IsValid(ent) or ent:GetClass() ~= "prop_ragdoll" then return end

	-- o addon ainda vai chamar SetModel/SetPos depois do ents.Create
	timer.Simple(0, function()
		if not IsValid(ent) or IsValid(ent:GetNW2Entity(RagdollOwnerNWVar)) then return end
		local owner = FindRagdollOwner(ent)
		if owner then SetRagdollOwner(ent, owner) end
	end)
end)

CreateConVar("_outfitter_version", "0.13.20260801", FCVAR_NOTIFY)

CreateConVar("outfitter_workshop_enabled", "0", FCVAR_ARCHIVE, "Make clients download and mount workshop addon 882463775")
local function ApplyOutfitterWorkshop()
	if GetConVar("outfitter_workshop_enabled"):GetBool() then
		resource.AddWorkshop("882463775")
		dbgn(1, "outfitter_workshop_enabled=1, requiring workshop addon 882463775 for clients")
	else
		resource.AddSingleFile "materials/icon64/outfitter.png"
		-- linux gets stuck? resource.AddSingleFile "resource/localization/en/outfitter.properties"
	end
end
cvars.AddChangeCallback("outfitter_workshop_enabled", ApplyOutfitterWorkshop)
ApplyOutfitterWorkshop()


function TestOutfitsOnBots()
	local t = {
		{ "models/alvaroports/vrchat/spectrelightpm.mdl",      3731746852, { version = 1, dependencies = { "3486238431" } } },
		{ "models/pdthcloaker/pdthcloaker.mdl",                   "https://g3cf.metastruct.net/playermodel_test_1.gma" },
		{ "models/player/dewobedil/persona/yu/default_p.mdl",    1640675931 },
		{ "models/player/fillipuster/fillipuster.mdl",            1982247237 },
		{ "models/epangelmatikes/revan/revan.mdl",                2018997751 },
		{ "models/pechenko_121/deadpool/chr_deadpool2.mdl",       200700693 },
		{ "models/pechenko_121/deadpool/chr_deadpoolclassic.mdl", 200700693 },
		{ "models/raptor_player/raptor_player_red.mdl",           609850164 },
		{ "models/player/scoutplayer/scout.mdl",                  352668843 },
		{ "models/player/vimeinen.mdl",                           572932796 },
		{ "models/argonian.mdl",                                  646729594 },
		{ "models/captainbigbutt/vocaloid/apocalypse_miku.mdl",   629121990 },
		{ "models/player_chibiterasu.mdl",                        503568129 },
	}
	for k, v in next, player.GetBots() do
		local of = t[(k - 1) % (#t) + 1]
		PrecacheModel(of[1])
		SHNetworkOutfit(v, unpack(of))
	end
end

-- Add me to server.cfg
concommand.Add("outfitter_testmode", function(pl)
	if IsValid(pl) and not pl:IsSuperAdmin() then return end

	timer.Simple(3, function()
		if not player.GetBots()[1] then
			RunConsoleCommand "bot"
			--RunConsoleCommand"bot"
			--RunConsoleCommand"bot"
			--RunConsoleCommand"bot"
			RunConsoleCommand("bot_zombie", '1')
		end
		timer.Simple(1, function()
			player.GetBots()[1]:GodEnable()
			TestOutfitsOnBots()
		end)
	end)
end, nil, "(Admin) Spawn bots with test outfits")
