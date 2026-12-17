-- sh_history.lua
-- Histórico de skins de cada jogador (Sherlock HnS).
--
-- Toda skin que o servidor aceita (NetData em sv.lua, inclusive a que saiu da fila da partida)
-- entra no histórico de quem vestiu. Vale com o jogador offline: a staff consulta pela ficha.
--
-- Servidor:  SkinHistoryRecord(pl, mdl, download_info, skin, dependency_manifest, bodygroups),
--            GetSkinHistory(steamid64)  -> lista, a mais recente primeiro
-- Cliente:   RequestSkinHistory(steamid64, cb)  (só admin; cb(lista, steamid64))
--            HasOutfitModel(mdl)  -> o modelo já está montado neste computador?
-- Hook:      OutfitterSkinHistory(steamid64, lista) no cliente quando a resposta chega.
-- Console:   outfitter_skin_history <steamid64>
-- Dados:     data/outfitter_skin_history/<steamid64>.json (servidor)
--
-- Entrada: { wsid ou url, mdl, skin, bg, deps, first, last, uses }
local Tag = 'outfitter'
module(Tag, package.seeall)

local NET_HIST = "outfitter_skin_history"

SKIN_HISTORY_MAX = 60 -- por jogador; as mais antigas saem

local function ValidSID64(sid)
	return isstring(sid) and sid:match("^7656%d+$") ~= nil and #sid <= 20
end

if SERVER then
	util.AddNetworkString(NET_HIST)

	local DIR = "outfitter_skin_history"
	file.CreateDir(DIR)

	local function Path(sid) return DIR .. "/" .. sid .. ".json" end

	local function Load(sid)
		local raw = file.Read(Path(sid), "DATA")
		if not raw or raw == "" then return {} end
		local ok, decoded = pcall(json.decode, raw)
		if not ok or not istable(decoded) then return {} end
		local out = {}
		for _, e in ipairs(decoded) do
			if istable(e) and isstring(e.mdl) and (e.wsid or e.url) then out[#out + 1] = e end
		end
		return out
	end

	local function Sort(list)
		table.sort(list, function(a, b) return (a.last or 0) > (b.last or 0) end)
	end

	local function Save(sid, list)
		local ok, encoded = pcall(json.encode, list)
		if not ok then
			return ErrorNoHalt("[Outfitter] falha ao salvar o histórico de skins: " .. tostring(encoded) .. "\n")
		end
		file.Write(Path(sid), encoded)
	end

	function GetSkinHistory(sid)
		if not ValidSID64(sid) then return {} end
		local list = Load(sid)
		Sort(list)
		return list
	end

	-- Chamado por NetData (sv.lua) depois que o servidor aceitou a skin
	function SkinHistoryRecord(pl, mdl, download_info, skin, dependency_manifest, bodygroups)
		if not IsValid(pl) or pl:IsBot() then return end
		if not isstring(mdl) or mdl == "" or download_info == nil then return end
		local sid = pl:SteamID64()
		if not ValidSID64(sid) then return end

		local dl = tostring(download_info)
		local wsid = dl:match("^%d+$")
		local key = dl .. "|" .. mdl
		local now = os.time()

		local list = Load(sid)
		local entry
		for _, e in ipairs(list) do
			if tostring(e.wsid or e.url) .. "|" .. e.mdl == key then
				entry = e
				break
			end
		end

		-- reenvio da mesma skin (entrar de novo, sair da fila) não conta como outro uso
		local again = pl.outfitter_hist_key == key
		pl.outfitter_hist_key = key

		if not entry then
			entry = { wsid = wsid, url = not wsid and dl or nil, mdl = mdl, first = now, uses = 0 }
			list[#list + 1] = entry
		end
		if not again or entry.uses == 0 then entry.uses = (entry.uses or 0) + 1 end
		entry.last = now
		entry.skin = tonumber(skin) or 0
		entry.bg = istable(bodygroups) and next(bodygroups) and bodygroups or nil
		entry.deps = NormalizeDependencyManifest(dependency_manifest)

		Sort(list)
		while #list > SKIN_HISTORY_MAX do list[#list] = nil end
		Save(sid, list)
		hook.Run("OutfitterSkinHistoryRecorded", pl, entry)
		return entry
	end

	local function Payload(sid)
		local ok, encoded = pcall(json.encode, GetSkinHistory(sid))
		return util.Compress(ok and encoded or "[]") or ""
	end

	net.Receive(NET_HIST, function(_, pl)
		if not (IsValid(pl) and pl:IsAdmin()) then return end
		if (pl.outfitter_hist_next or 0) > CurTime() then return end
		pl.outfitter_hist_next = CurTime() + 0.3

		local sid = net.ReadString()
		if not ValidSID64(sid) then return end
		local data = Payload(sid)
		if #data > 60000 then data = util.Compress("[]") or "" end
		net.Start(NET_HIST)
		net.WriteString(sid)
		net.WriteUInt(#data, 16)
		net.WriteData(data, #data)
		net.Send(pl)
	end)

	concommand.Add("outfitter_skin_history", function(pl, _, args)
		if IsValid(pl) and not pl:IsAdmin() then return end
		local function Reply(msg)
			if IsValid(pl) then pl:PrintMessage(HUD_PRINTCONSOLE, msg .. "\n") else print(msg) end
		end
		local sid = args[1]
		if not ValidSID64(sid) then return Reply("Uso: outfitter_skin_history <steamid64>") end
		local list = GetSkinHistory(sid)
		if not list[1] then return Reply("Nenhuma skin no histórico de " .. sid .. ".") end
		for _, e in ipairs(list) do
			Reply(("%s  %s  skin %d  %dx  última vez %s"):format(e.wsid or e.url, e.mdl, e.skin or 0, e.uses or 1,
				os.date("%d/%m/%Y %H:%M", e.last or 0)))
		end
	end, nil, "(Admin) Lista as skins que um jogador já usou")

	return
end

-- ============================================================
-- Cliente
-- ============================================================
local waiting = {} -- [steamid64] = { cb, ... }

net.Receive(NET_HIST, function()
	local sid = net.ReadString()
	local n = net.ReadUInt(16)
	local raw = util.Decompress(net.ReadData(n) or "") or "[]"
	local ok, list = pcall(json.decode, raw)
	if not ok or not istable(list) then list = {} end

	local cbs = waiting[sid]
	waiting[sid] = nil
	for _, cb in ipairs(cbs or {}) do cb(list, sid) end
	hook.Run("OutfitterSkinHistory", sid, list)
end)

function RequestSkinHistory(sid, cb)
	if not ValidSID64(sid) then return false end
	local me = LocalPlayer()
	if not (IsValid(me) and me:IsAdmin()) then return false end
	if cb then
		waiting[sid] = waiting[sid] or {}
		table.insert(waiting[sid], cb)
	end
	net.Start(NET_HIST)
	net.WriteString(sid)
	net.SendToServer()
	return true
end

function HasOutfitModel(mdl)
	return isstring(mdl) and mdl ~= "" and HasMDL(mdl) or false
end
