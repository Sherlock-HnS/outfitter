-- sh_blacklist.lua
-- Lista de skins bloqueadas pela administração (Sherlock HnS).
--
-- O bloqueio vale para o addon inteiro da Oficina (ID). Uma skin bloqueada:
--   * é recusada pelo servidor quando alguém tenta vestir (NetData em sv.lua);
--   * é tirada na hora de quem já está com ela;
--   * não é desenhada em ninguém pelos clientes (hook CanOutfit), nem baixada;
--   * aparece no guarda-roupa como BLOQUEADA, sem poder ser vestida (pode ser removida).
--
-- Servidor:  SkinBlacklistAdd(actor, wsid, { reason, title, mdl }), SkinBlacklistRemove(actor, wsid),
--            IsSkinBlacklisted(wsid), GetSkinBlacklist()  -> ok, mensagem (as duas primeiras)
-- Cliente:   IsSkinBlacklisted(wsid), GetSkinBlacklist(), SkinBlacklistAdd(wsid, reason, title, mdl),
--            SkinBlacklistRemove(wsid)  (as duas últimas só para admin; o servidor confere)
-- Hook:      OutfitterBlacklistChanged() nos dois lados.
-- Console:   outfitter_blacklist_add <id ou link> [motivo], outfitter_blacklist_remove <id>, outfitter_blacklist_list
-- Dados:     data/outfitter_blacklist.json (servidor)
local Tag = 'outfitter'
module(Tag, package.seeall)

local NET_SYNC = "outfitter_blacklist"      -- servidor -> cliente: lista
local NET_ACT  = "outfitter_blacklist_act"  -- admin -> servidor: adicionar/remover
local NET_REJ  = "outfitter_blacklist_rej"  -- servidor -> cliente: a skin enviada foi recusada

local ACT_ADD, ACT_REMOVE = 1, 2

BLACKLIST_MAX_REASON = 200

local list = {} -- [wsid (texto)] = { wsid, title, mdl, reason, by, byId, at }

-- "123", 123 ou link da Oficina (…?id=123) -> "123"; outra coisa -> nil
function BlacklistKey(value)
	if value == nil or value == false then return nil end
	local s = tostring(value)
	local id = s:match("^%s*(%d+)%s*$") or s:match("[?&]id=(%d+)")
	if not id or #id > 20 then return nil end
	return id
end

function IsSkinBlacklisted(wsid)
	local key = BlacklistKey(wsid)
	return key ~= nil and list[key] ~= nil
end

function SkinBlacklistEntry(wsid)
	local key = BlacklistKey(wsid)
	return key and list[key] or nil
end

-- Mais recente primeiro
function GetSkinBlacklist()
	local out = {}
	for _, e in pairs(list) do out[#out + 1] = e end
	table.sort(out, function(a, b)
		if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
		return a.wsid < b.wsid
	end)
	return out
end

local function Cut(s, n)
	s = tostring(s or ""):gsub("[\r\n]+", " ")
	s = s:match("^%s*(.-)%s*$")
	if #s > n then s = s:sub(1, n) end
	return s
end

-- Ninguém desenha nem baixa uma skin bloqueada (cliente) e o servidor não aceita (sv.lua)
hook.Add("CanOutfit", Tag .. "_blacklist", function(pl, mdl, download_info)
	if download_info and IsSkinBlacklisted(download_info) then return false end
end)

if SERVER then
	util.AddNetworkString(NET_SYNC)
	util.AddNetworkString(NET_ACT)
	util.AddNetworkString(NET_REJ)

	local DATA_FILE = "outfitter_blacklist.json"

	local function Save()
		local ok, encoded = pcall(json.encode, GetSkinBlacklist())
		if not ok then return ErrorNoHalt("[Outfitter] falha ao salvar a lista de skins bloqueadas: " .. tostring(encoded) .. "\n") end
		file.Write(DATA_FILE, encoded)
	end

	local function Load()
		list = {}
		local raw = file.Read(DATA_FILE, "DATA")
		if not raw or raw == "" then return end
		local ok, decoded = pcall(json.decode, raw)
		if not ok or not istable(decoded) then
			file.Write("outfitter_blacklist_corrompido.txt", raw)
			return
		end
		for _, e in ipairs(decoded) do
			local key = istable(e) and BlacklistKey(e.wsid)
			if key then
				e.wsid = key
				list[key] = e
			end
		end
	end

	Load()

	-- Admins recebem tudo; os outros só o que precisam para não vestir/desenhar
	local function Payload(full)
		local out = {}
		for _, e in ipairs(GetSkinBlacklist()) do
			if full then
				out[#out + 1] = e
			else
				out[#out + 1] = { wsid = e.wsid, title = e.title }
			end
		end
		local ok, encoded = pcall(json.encode, out)
		return util.Compress(ok and encoded or "[]") or ""
	end

	local function SendTo(targets, full)
		local data = Payload(full)
		if #data > 60000 then return end
		net.Start(NET_SYNC)
		net.WriteUInt(#data, 16)
		net.WriteData(data, #data)
		net.Send(targets)
	end

	function SkinBlacklistSync(target)
		local admins, others = {}, {}
		local targets = target and { target } or player.GetHumans()
		for _, pl in ipairs(targets) do
			if IsValid(pl) then
				if pl:IsAdmin() then admins[#admins + 1] = pl else others[#others + 1] = pl end
			end
		end
		if admins[1] then SendTo(admins, true) end
		if others[1] then SendTo(others, false) end
	end

	hook.Add("PlayerInitialSpawn", Tag .. "_blacklist_sync", function(pl)
		timer.Simple(2, function()
			if IsValid(pl) then SkinBlacklistSync(pl) end
		end)
	end)

	-- Tira a skin de quem está com ela (e da fila de quem a escolheu durante a partida)
	local function StripWearers(key)
		local n = 0
		for _, pl in ipairs(player.GetAll()) do
			local mdl, download_info = pl:OutfitInfo()
			if mdl and BlacklistKey(download_info) == key then
				pl:OutfitSetInfo(nil, nil, nil, nil, nil)
				SHNetworkOutfit(pl, nil, nil, nil)
				pl.outfitter_last_worn = nil
				n = n + 1
				if not pl:IsBot() then
					pl:ChatPrint("[Outfitter] A sua skin foi bloqueada pela administração e foi retirada.")
				end
			end
			if pl.outfitter_queued then
				local _, queued_download = DecodeOutfitterPayload(pl.outfitter_queued)
				if BlacklistKey(queued_download) == key then pl.outfitter_queued = nil end
			end
		end
		return n
	end

	-- Chamado por NetData (sv.lua) quando alguém tenta vestir uma skin bloqueada
	function SkinBlacklistReject(pl, download_info)
		local e = SkinBlacklistEntry(download_info)
		pl:ChatPrint("[Outfitter] Essa skin foi bloqueada pela administração" ..
			((e and e.reason ~= "") and (": " .. e.reason) or ".") )
		net.Start(NET_REJ)
		net.Send(pl)
	end

	local function ActorInfo(actor)
		if IsValid(actor) then return actor:Nick(), actor:SteamID64() or "0" end
		return "Console", "0"
	end

	-- opts: reason, title, mdl. Retorna ok, mensagem
	function SkinBlacklistAdd(actor, wsid, opts)
		opts = opts or {}
		if actor ~= nil and not (IsValid(actor) and actor:IsAdmin()) then return false, "sem permissão" end
		local key = BlacklistKey(wsid)
		if not key then return false, "ID da Oficina inválido" end

		local by, byId = ActorInfo(actor)
		local old = list[key]
		local e = {
			wsid = key,
			title = Cut(opts.title, 120),
			mdl = Cut(opts.mdl, 200),
			reason = Cut(opts.reason, BLACKLIST_MAX_REASON),
			by = by,
			byId = byId,
			at = os.time(),
		}
		if e.title == "" and old then e.title = old.title or "" end
		if e.mdl == "" and old then e.mdl = old.mdl or "" end
		list[key] = e
		Save()

		local stripped = StripWearers(key)
		SkinBlacklistSync()
		hook.Run("OutfitterBlacklistChanged", key, e)

		local name = e.title ~= "" and ("\"" .. e.title .. "\" (" .. key .. ")") or key
		local msg = ("Skin %s bloqueada por %s%s."):format(name, by,
			stripped > 0 and (" e retirada de " .. stripped .. " jogador(es)") or "")
		print("[Outfitter] " .. msg)
		for _, pl in ipairs(player.GetHumans()) do
			if pl:IsAdmin() then pl:ChatPrint("[Outfitter] " .. msg) end
		end
		return true, msg
	end

	function SkinBlacklistRemove(actor, wsid)
		if actor ~= nil and not (IsValid(actor) and actor:IsAdmin()) then return false, "sem permissão" end
		local key = BlacklistKey(wsid)
		if not key or not list[key] then return false, "essa skin não está bloqueada" end

		list[key] = nil
		Save()
		SkinBlacklistSync()
		hook.Run("OutfitterBlacklistChanged", key, nil)

		local msg = ("Skin %s desbloqueada por %s."):format(key, ActorInfo(actor))
		print("[Outfitter] " .. msg)
		for _, pl in ipairs(player.GetHumans()) do
			if pl:IsAdmin() then pl:ChatPrint("[Outfitter] " .. msg) end
		end
		return true, msg
	end

	net.Receive(NET_ACT, function(_, pl)
		if not (IsValid(pl) and pl:IsAdmin()) then return end
		if (pl.outfitter_bl_next or 0) > CurTime() then return end
		pl.outfitter_bl_next = CurTime() + 0.5

		local act = net.ReadUInt(2)
		local wsid = net.ReadString()
		local ok, msg
		if act == ACT_ADD then
			local reason, title, mdl = net.ReadString(), net.ReadString(), net.ReadString()
			ok, msg = SkinBlacklistAdd(pl, wsid, { reason = reason, title = title, mdl = mdl })
		elseif act == ACT_REMOVE then
			ok, msg = SkinBlacklistRemove(pl, wsid)
		else
			return
		end
		if not ok then pl:ChatPrint("[Outfitter] " .. msg) end
	end)

	local function Reply(pl, msg)
		if IsValid(pl) then pl:PrintMessage(HUD_PRINTCONSOLE, msg .. "\n") else print("[Outfitter] " .. msg) end
	end

	concommand.Add("outfitter_blacklist_add", function(pl, _, args)
		if IsValid(pl) and not pl:IsAdmin() then return end
		local ok, msg = SkinBlacklistAdd(IsValid(pl) and pl or nil, args[1], { reason = table.concat(args, " ", 2) })
		Reply(pl, ok and msg or ("erro: " .. msg .. ". Uso: outfitter_blacklist_add <id ou link da Oficina> [motivo]"))
	end, nil, "(Admin) Bloqueia uma skin da Oficina para todos")

	concommand.Add("outfitter_blacklist_remove", function(pl, _, args)
		if IsValid(pl) and not pl:IsAdmin() then return end
		local ok, msg = SkinBlacklistRemove(IsValid(pl) and pl or nil, args[1])
		Reply(pl, ok and msg or ("erro: " .. msg))
	end, nil, "(Admin) Desbloqueia uma skin da Oficina")

	concommand.Add("outfitter_blacklist_list", function(pl)
		if IsValid(pl) and not pl:IsAdmin() then return end
		local all = GetSkinBlacklist()
		if not all[1] then return Reply(pl, "Nenhuma skin bloqueada.") end
		for _, e in ipairs(all) do
			Reply(pl, ("%s  %s  por %s em %s  %s"):format(e.wsid, e.title ~= "" and e.title or "-", e.by or "?",
				os.date("%d/%m/%Y %H:%M", e.at or 0), e.reason or ""))
		end
	end, nil, "(Admin) Lista as skins bloqueadas")

	return
end

-- ============================================================
-- Cliente
-- ============================================================
net.Receive(NET_SYNC, function()
	local n = net.ReadUInt(16)
	local raw = util.Decompress(net.ReadData(n) or "") or "[]"
	local ok, decoded = pcall(json.decode, raw)
	if not ok or not istable(decoded) then return end

	local fresh = {}
	for _, e in ipairs(decoded) do
		local key = istable(e) and BlacklistKey(e.wsid)
		if key then
			e.wsid = key
			fresh[key] = e
		end
	end
	list = fresh

	-- quem já estava sendo desenhado com uma skin que acabou de ser bloqueada volta ao padrão
	for _, pl in ipairs(player.GetAll()) do
		local mdl, download_info = pl:OutfitInfo()
		if mdl and IsSkinBlacklisted(download_info) and pl ~= LocalPlayer() then
			pl.outfitter_nvar = nil
			OnChangeOutfit(pl)
		end
	end

	hook.Run("OutfitterBlacklistChanged")
end)

-- O servidor recusou a skin (bloqueada): volta para o que os outros veem
net.Receive(NET_REJ, function()
	local pl = LocalPlayer()
	if not IsValid(pl) then return end

	local val = pl:GetNetData(NTag or 'OF')
	local ok, mdl, download_info, dependency_manifest, skin, bodygroups
	if val then
		ok, mdl, download_info, dependency_manifest, skin, bodygroups = pcall(DecodeOutfitterPayload, val)
		if not ok then mdl = nil end
	end
	if mdl and not IsSkinBlacklisted(download_info) then
		OnChangeOutfit(pl, mdl, download_info, skin, bodygroups, dependency_manifest)
	else
		OnChangeOutfit(pl)
	end
	notification.AddLegacy("[Outfitter] Essa skin foi bloqueada pela administração.", NOTIFY_ERROR, 5)
end)

function SkinBlacklistAdd(wsid, reason, title, mdl)
	local key = BlacklistKey(wsid)
	if not key then return false, "ID da Oficina inválido" end
	net.Start(NET_ACT)
	net.WriteUInt(ACT_ADD, 2)
	net.WriteString(key)
	net.WriteString(Cut(reason, BLACKLIST_MAX_REASON))
	net.WriteString(Cut(title, 120))
	net.WriteString(Cut(mdl, 200))
	net.SendToServer()
	return true
end

function SkinBlacklistRemove(wsid)
	local key = BlacklistKey(wsid)
	if not key then return false, "ID da Oficina inválido" end
	net.Start(NET_ACT)
	net.WriteUInt(ACT_REMOVE, 2)
	net.WriteString(key)
	net.SendToServer()
	return true
end

-- Baixa e monta a skin sem vestir, para o admin ver numa prévia (aba Denúncias / Skins bloqueadas).
-- cb(ok, erro) roda quando o modelo está pronto para um DModelPanel.
function PreviewOutfit(wsid, mdl, dependency_manifest, cb)
	local key = BlacklistKey(wsid)
	if not key or not isstring(mdl) or mdl == "" then
		if cb then cb(false, "skin sem ID da Oficina ou sem modelo") end
		return
	end
	if HasMDL(mdl) then
		if cb then cb(true) end
		return
	end
	co(function()
		local _, err = NeedWS(key, LocalPlayer(), mdl, NormalizeDependencyManifest(dependency_manifest), "force")
		local ready = HasMDL(mdl)
		if cb then cb(ready, not ready and tostring(err or "o modelo não foi encontrado no addon") or nil) end
	end)
end
