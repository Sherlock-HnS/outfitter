local Tag = 'outfitter'
local NTag = 'OF'
local NTagSkin = 'OFSkin'

module(Tag, package.seeall)


-- Incoming new outfit
-- We dont' know if model or download_info exist
local function RESET(pl)
	pl:EnforceModel(false)
	pl.outfitter_mdl = nil
	pl.outfitter_download_info = nil

	hook.Run("OutfitApply", pl, "", "")
end
local function SET(pl)
	local mdl, download_info = pl:OutfitInfo()

	if mdl and not IsEnabled() then return false, "disabled" end
	if hook.Run("PreOutfitApply", pl, mdl, download_info) == false then return false, "hook" end

	if DidCrash('setmdl', mdl) then
		dbge("EnforceModel", "CRASH", mdl, download_info)
		return false, "crash"
	end

	CRITICAL("setmdl", mdl)
	local ret = pl:EnforceModel(mdl)
	CRITICAL(false)

	pl.outfitter_mdl = mdl
	pl.outfitter_download_info = download_info
	if mdl and ret then
		MarkModelApplied(mdl)
		ApplyAppearance(pl)
	end
	if not ret then
		dbge("SET FAIL?", ret, mdl, download_info)
	end
	UIOnEnforce(pl)

	hook.Run("OutfitApply", pl, mdl, download_info)

	return ret
end

function DisableEverything()
	dbg("DisableEverything")
	for _, pl in player.Iterator() do
		if pl.outfitter_nvar then
			pl.outfitter_nvar = nil

			--TODO: Add instant skip to unset
			pl:SetWantOutfit(false)
		end
	end
end

function RefreshPlayers()
	for _, pl in player.Iterator() do
		OnPlayerVisible(pl)
	end
end

function RefreshDependencies()
	local players = {}
	for _, pl in player.Iterator() do
		local dependency_manifest = pl:OutfitDependencyManifest()
		if dependency_manifest and #dependency_manifest.dependencies > 0 then
			players[#players + 1] = pl
		end
	end

	return co(function()
		for _, pl in next, players do
			if pl:IsValid() then
				if pl == LocalPlayer() then
					local mdl, download_info, skin, bodygroups = pl:OutfitInfo()
					if mdl then
						OnChangeOutfit(pl, mdl, download_info, skin, bodygroups, pl:OutfitDependencyManifest())
					end
				else
					pl.outfitter_nvar = nil
					OnPlayerVisible(pl)
				end
			end
			co.sleep(.25)
		end
	end)
end

function EnableEverything()
	dbg("EnableEverything")
	RefreshPlayers()
end

local Player = FindMetaTable "Player"

------- player outfit changing --------

function Player.SetWantOutfit(pl, mdl, download_info, skin, bodygroups, dependency_manifest)
	dbg("SetWantOutfit", pl, not mdl and "unset" or ('%q'):format(tostring(mdl)),
		not download_info and "-" or ('%q'):format(tostring(download_info)), DependencyManifestID(dependency_manifest))

	assert(pl and pl:IsValid())
	pl:GetModel()
	assert((mdl and download_info ~= nil) or (not mdl and download_info == nil))
	assert(mdl ~= "")
	assert(tonumber(download_info) ~= 0)

	mdl = mdl or false

	pl:OutfitSetInfo(mdl, download_info, skin, bodygroups, dependency_manifest)

	local thread = pl.outfitter_co_thread

	assert(thread ~= true)

	local status = thread and coroutine.status(thread)

	if status and status ~= "dead" then
		return
	end

	local status = pl.outfitter_changing
	if status then
		dbge("ChangeOutfitThread", "was already changing?", pl)
	end

	pl.outfitter_co_thread = true
	pl.outfitter_co_thread = co(ChangeOutfitThread, pl)
end

function OnChangeOutfit(pl, ...)
	pl:SetWantOutfit(...)
end

-- Download ou montagem que falha (Steam instável, tempo esgotado) deixava o jogador com o
-- modelo padrão na tela de quem falhou até ele trocar de skin. Tenta de novo algumas vezes.
local RETRY_DELAYS = { 20, 60, 180 }
local RETRY_NEVER = {
	["blocked title"] = true, oversize = true, banned = true,
	undownloadable = true, nomdls = true,
}

function ScheduleOutfitRetry(pl, download_info, err)
	if pl == LocalPlayer() or RETRY_NEVER[err] then return end

	local val = pl.outfitter_nvar
	if not val then return end

	local state = pl.outfitter_retry
	if not state or state.val ~= val then
		state = { val = val, tries = 0 }
		pl.outfitter_retry = state
	end

	local delay = RETRY_DELAYS[state.tries + 1]
	if not delay then return end
	state.tries = state.tries + 1

	dbg("ScheduleOutfitRetry", pl, download_info, err, "nova tentativa em", delay, "s")
	timer.Simple(delay, function()
		-- saiu, trocou de skin ou já vestiu por outro caminho: nada a fazer
		if not IsValid(pl) or pl.outfitter_nvar ~= val or pl.outfitter_mdl then return end

		if tonumber(download_info) then ResetWS(download_info) end
		pl.outfitter_nvar = nil -- o resync (net.lua) aplica de novo
	end)
end

-- Fim da partida (cl_gate.lua): quem gastou as tentativas ganha outras
function RetryFailedOutfits()
	for _, pl in player.Iterator() do
		local last = pl.outfitter_last_error
		if last and pl ~= LocalPlayer() and pl.outfitter_nvar and not pl.outfitter_mdl and not RETRY_NEVER[last.error] then
			pl.outfitter_retry = nil
			if tonumber(last.download_path) then ResetWS(last.download_path) end
			pl.outfitter_nvar = nil -- o resync (net.lua) aplica de novo
		end
	end
end

-- A skin salva era tentada uma vez só: se a Steam falhasse na entrada, o jogador ficava sem ela até a
-- troca de mapa, e os outros também. Volta pela fila do guarda-roupa, que respeita a trava da partida.
local own_retry
function ScheduleSavedOutfitRetry(entry, err)
	if RETRY_NEVER[err] or not tonumber(entry.wsid) then return end

	local function still_wanted()
		local saved = GetAutowear()
		return saved and saved.mdl == entry.mdl and tostring(saved.wsid) == tostring(entry.wsid)
	end
	if not still_wanted() then return end -- escolha feita agora: quem escolheu já viu o erro

	local key = entry.mdl .. "|" .. tostring(entry.wsid)
	if not own_retry or own_retry.key ~= key then own_retry = { key = key, tries = 0 } end
	local delay = RETRY_DELAYS[own_retry.tries + 1]
	if not delay then return end
	own_retry.tries = own_retry.tries + 1

	dbg("ScheduleSavedOutfitRetry", key, err, "nova tentativa em", delay, "s")
	timer.Create(Tag .. "_own_retry", delay, 1, function()
		-- vestiu, escolheu ou está baixando outra coisa: a escolha mais nova vale
		local pl = LocalPlayer()
		if not IsValid(pl) or pl:OutfitInfo() or OutfitQueueBusy() or not still_wanted() then return end
		WardrobeQueueEntry(entry, true)
	end)
end

function ChangeOutfitThread(pl)
	pl.outfitter_changing = true
	pl.outfitter_last_error = nil

	local _, download_info = pl:OutfitInfo()
	if download_info then
		_load_info_history[download_info] = {state = "loading", time = SysTime()}
	end

	co.waittick() -- detach, need to check player validity after this

	for i = 1, 8192 do
		assert(i < 8000, "loop fuckup")

		if i > 1 then
			co.sleep(.5)
		end

		local ok, err = co.wait_player(pl)
		if not ok then
			dbg("ChangeOutfitThread", "ABORT", pl, "VANISH", err)
			return
		end

		local hash    = pl:OutfitHash()
		local ret, err = ChangeOutfitThreadWorker(pl, hash)

		local ok, err2 = co.wait_player(pl) -- Check for player validity
		if not ok then
			dbg("ChangeOutfitThread", "ABORT", pl, "VANISH", err2)
			return
		end

		if not ret then
			dbg("ChangeOutfit", pl, "ChangeOutfitThreadWorker ERROR:", err or "???")
		end

		local newhash = pl:OutfitHash()
		-- ERR_MATCH: a partida começou no meio; volta ao início, onde espera ela acabar
		if err ~= ERR_MATCH and pl:OutfitCheckHash(hash) then
			if i > 1 then
				dbgn(3, "ChangeOutfitThread", "finished changing after", i, "iterations", pl)
			end
			break
		end
	end
	pl.outfitter_changing = false
end

local function HBAD(pl, hash)
	local ok = pl:OutfitCheckHash(hash)
	return not ok
end

-- Espera a vez de carregar o modelo e confere se ainda é para vestir
local function coBeforeSet(pl, hash, mdl, dependency_manifest)
	coModelSlot(mdl)
	if not co.wait_player(pl) then return false, "noplayer" end
	if HBAD(pl, hash) then return false, "outdated" end
	if SkinLoadHeld(pl == LocalPlayer()) and not IsModelReady(mdl, dependency_manifest) then return false, ERR_MATCH end
	return true
end

-- DoChangeOutfit: NO callback. NOT to be called from coroutine.

--TODO: change to iterative to fix shit
function ChangeOutfitThreadWorker(pl, hash)
	assert(pl:OutfitCheckHash(hash))
	assert(not HBAD(pl, hash))

	local mdl, download_info, skin, bodygroups = pl:OutfitInfo()
	local dependency_manifest = pl:OutfitDependencyManifest()
	mdl = mdl or false

	dbg("ChangeOutfit", "BEGIN", pl, mdl or "unset", download_info)

	-- 1. Check whether we just want to reset
	if not mdl then
		RESET(pl)
		return true
	end

	-- Partida no ar: só passa o que já está carregado. O resto espera aqui, antes de qualquer download.
	local own = pl == LocalPlayer()
	while SkinLoadHeld(own) and not IsModelReady(mdl, dependency_manifest) do
		pl.outfitter_held = true
		co.sleep(1)
		if not co.wait_player(pl) then return false, "noplayer" end
		if HBAD(pl, hash) then
			pl.outfitter_held = nil
			return false, "outdated"
		end
	end
	pl.outfitter_held = nil

	-- 2. If model exists then just apply it
	local exists = HasMDL(mdl)
	if exists then
		if tonumber(download_info) then
			local fileinfo = co_steamworks_FileInfo(download_info)
			if istable(fileinfo) and IsAddonNSFWBlocked(fileinfo, download_info) then
				dbg("ChangeOutfit", download_info, "NSFW blocked on re-mount")
				_load_info_history[download_info] = {state = "error", error = "blocked title", mdl = mdl, time = SysTime()}
				if IsValid(pl) then
					pl.outfitter_last_error = {error = "blocked title", download_path = download_info, mdl = mdl, time = SysTime()}
					coUIBlockedMsg(pl, download_info)
				end
				return false, "blocked title"
			end
			-- The model may have been mounted before its required items.
			if ShouldMountChildren() and not SkinLoadHeld(own) then
				local ok, err, err2 = coMountWSChildren(download_info, dependency_manifest, own)
				if not ok and err == ERR_MATCH then return false, ERR_MATCH end
				if not ok then
					dbg("ChangeOutfit", download_info, "child mount fail", err, err2)
					coUIDependencyFailureMsg(pl, download_info, err, err2)
				end
			end

			local ok, err = co.wait_player(pl)
			if not ok then
				dbg("ChangeOutfit", "ABORT", pl, "VANISH", err)
				return false, "noplayer"
			end

			if HBAD(pl, hash) then return false, "outdated" end
		end

		local ret = hook.Run("CanOutfit", pl, pl:OutfitInfo())
		if ret == false then
			return false, "canoutfit"
		end

		local ok, err = coBeforeSet(pl, hash, mdl, dependency_manifest)
		if not ok then return false, err end

		local ok, err = SET(pl, mdl, download_info, skin, bodygroups)
		if not ok and IsEnabled() then
			dbge("DoChangeOutfit", "Setting model failed, but file.Existed", err, mdl)
		end
		if ok and download_info then
			_load_info_history[download_info] = {state = "ready", mdl = mdl, time = SysTime()}
		end
		if ok then
			pl.outfitter_last_error = nil
		end

		return true
	end

	------------ TIME PASSES ONLY HERE -------------
	local ok, err = AcquireAssets(download_info, pl, mdl, dependency_manifest)
	if not ok and err == ERR_MATCH then return false, ERR_MATCH end
	local acquire_failed = not ok and (err or "unknown")
	if not ok then
		dbg("DoChangeOutfit", "NeedWS failed", err, "continuing...", pl, mdl, download_info)
		if err == 'oversize' then
			coUIOversizeMsg(pl, download_info)
		elseif err == 'blocked title' then
			coUIBlockedMsg(pl, download_info)
		end
		if download_info then
			_load_info_history[download_info] = {state = "error", error = err or "unknown", mdl = mdl, time = SysTime()}
		end
		-- the player may have left while the assets were being fetched
		if IsValid(pl) then
			pl.outfitter_last_error = {error = err or "unknown", download_path = download_info, mdl = mdl, time = SysTime()}
		end
	end

	local ok, err = co.wait_player(pl) -- so check for player validity
	if not ok then
		dbg("ChangeOutfit", "ABORT", pl, "VANISH", err)
		return false, "noplayer"
	end
	------------------------------------------------

	-- 3. Time passed, we may need to abort if some new outfit is waiting
	if HBAD(pl, hash) then return false, "outdated" end

	-- 4. if model doesnt exist then screw it
	if not HasMDL(mdl) then
		dbg("DoChangeOutfit", "HasMDL()=false", pl, mdl, download_info)
		RESET(pl)
		if acquire_failed then ScheduleOutfitRetry(pl, download_info, acquire_failed) end
		return false, "mdl"
	end

	-- 5. Check CanOutfit
	local ret = hook.Run("CanOutfit", pl, pl:OutfitInfo())
	if ret == false then
		return false, "canoutfit"
	end

	-- 6. The hook may have changed our outfit
	local ok, err = coBeforeSet(pl, hash, mdl, dependency_manifest)
	if not ok then return false, err end

	-- 7. Actually set the outfit!
	SET(pl, mdl, download_info, skin, bodygroups)
	pl.outfitter_last_error = nil
	if download_info then
		_load_info_history[download_info] = {state = "ready", mdl = mdl, time = SysTime()}
	end

	dbg("ChangeOutfit", "FINISHED", pl, mdl or "unset", download_info)

	return true
end

function AcquireAssets(download_info, pl, mdl, dependency_manifest)
	if download_info and tonumber(download_info) then
		return NeedWS(download_info, pl, mdl, dependency_manifest, pl == LocalPlayer())
	end
	if IsHTTPURL(download_info) then
		local ok, err = AllowedHTTPURLFor(download_info, pl)
		if not ok then return nil, err end

		return NeedHTTPGMA(download_info, pl, mdl)
	end
	return nil, 'invalid download_info'
end

function RemoveOutfit()
	timer.Remove(Tag .. "_broadcast") -- um envio adiado mandaria a roupa removida
	timer.Remove(Tag .. "_announce")
	NetworkOutfit()
	OnChangeOutfit(LocalPlayer())
end

-- BroadcastMyOutfit: manda ao servidor o outfit atual com skin e bodygroups.
-- O servidor recusa um envio que chega menos de 14 s depois do anterior (NetDataShouldLimit
-- em sv.lua). Uma troca feita nesse intervalo ficava só na tela de quem trocou. Agora o envio
-- espera o intervalo e manda o estado mais novo.
local BROADCAST_GAP = 15
local BROADCAST_TIMER = Tag .. "_broadcast"
local last_broadcast = -math.huge

local function SendMyOutfitNow()
	timer.Remove(BROADCAST_TIMER)
	local pl = LocalPlayer()
	if not IsValid(pl) then return end

	local mdl, download_info, skin, bodygroups = pl:OutfitInfo()
	local dependency_manifest = pl:OutfitDependencyManifest()
	if not ShouldMountChildren() then dependency_manifest = nil end
	skin = tonumber(skin) or 0
	dbg("BroadcastMyOutfit", mdl, download_info, skin, bodygroups, DependencyManifestID(dependency_manifest))

	-- limpar o outfit não conta no limite do servidor
	if mdl then last_broadcast = RealTime() end
	NetworkOutfit(mdl, download_info, dependency_manifest, skin, bodygroups)
end

-- delay opcional junta várias mudanças seguidas (ex.: bodygroups) num envio só
function BroadcastMyOutfit(delay)
	local mdl, download_info = LocalPlayer():OutfitInfo()

	local wait = tonumber(delay) or 0
	if mdl then wait = math.max(wait, last_broadcast + BROADCAST_GAP - RealTime()) end

	if wait > 0 then
		dbg("BroadcastMyOutfit", "envio em", math.ceil(wait), "s")
		timer.Create(BROADCAST_TIMER, wait, 1, SendMyOutfitNow)
	else
		SendMyOutfitNow()
	end

	return mdl, download_info
end

hook.Add("PlayerSlowThink", Tag, function(pl)
	if pl:InPVS() then
		OnPlayerVisible(pl)
	end
end)

-- O que está na minha tela tem que ser o que o servidor mostra aos outros. Um envio pode se perder
-- (servidor descarta logo após a entrada) ou ser recusado pelo limite de tempo, e a skin ficava só
-- para quem a usa até trocar de novo. Compara de tempos em tempos e reenvia.
local CHECK_EVERY, CHECK_TRIES = 6, 5
local check_key, check_tries

function CheckMyBroadcast()
	local pl = LocalPlayer()
	if not IsValid(pl) or pl.outfitter_changing or timer.Exists(BROADCAST_TIMER) then return end

	local mdl, download_info = pl:OutfitInfo()
	if not mdl or not download_info or pl:GetOutfitSuppress() then return end
	-- na partida o servidor põe a troca na fila e publica quando ela acabar
	if IsOutfitChangeBlocked(pl) or IsSkinBlacklisted(download_info) then return end

	local key = mdl .. "|" .. tostring(download_info)
	if key ~= check_key then check_key, check_tries = key, 0 end

	local val = pl:GetNetData(NTag)
	local sv_mdl, sv_download
	if val then sv_mdl, sv_download = DecodeOutfitterPayload(val) end
	if sv_mdl == mdl and tostring(sv_download) == tostring(download_info) then
		check_tries = 0
		return
	end

	if check_tries >= CHECK_TRIES or RealTime() - last_broadcast < CHECK_EVERY then return end
	check_tries = check_tries + 1
	dbg("CheckMyBroadcast", "servidor sem a minha roupa, reenviando", check_tries)
	BroadcastMyOutfit()
end

timer.Create(Tag .. "_check_broadcast", CHECK_EVERY, 0, CheckMyBroadcast)

-- Entrou com a partida no ar: avisa a todos qual é a skin salva sem baixar nada. Todos baixam
-- juntos no fim da partida, em vez de só depois de o dono terminar o próprio download.
local ANNOUNCE_TIMER = Tag .. "_announce"
function AnnounceEntryOutfit(mdl, download_info, dependency_manifest, skin, bodygroups)
	local function send()
		last_broadcast = RealTime()
		NetworkOutfit(mdl, download_info, dependency_manifest, skin, bodygroups)
	end
	send()
	timer.Create(ANNOUNCE_TIMER, 16, 3, function()
		local pl = LocalPlayer()
		if not IsValid(pl) then return end
		-- chegou, ou o jogador já vestiu/escolheu outra coisa
		if pl:GetNetData(NTag) ~= nil or pl:OutfitInfo() then return timer.Remove(ANNOUNCE_TIMER) end
		send()
	end)
end
