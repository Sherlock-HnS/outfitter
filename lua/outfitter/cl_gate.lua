-- cl_gate.lua
-- Trava da partida no cliente: com ela ligada e a partida no ar, este cliente não baixa,
-- não copia, não monta e não carrega modelo novo do disco. São as etapas que travam o jogo:
--   1. gma.rebuild_nolua: lê e regrava o addon inteiro num quadro só (a Steam fecha o arquivo
--      quando o callback do download termina, então não dá para dividir);
--   2. game.MountGMA: monta o addon e recarrega os modelos que estavam como erro;
--   3. o primeiro SetModel de um modelo: lê malha e texturas do disco.
-- A escolha de cada um continua chegando pela rede. O que está carregado aparece na hora; o resto
-- espera aqui e entra junto quando a partida acaba. Quem está espectando ou no menu não joga agora, então
-- baixa a skin dos outros na hora (IsWatching).
local Tag = 'outfitter'
module(Tag, package.seeall)

-- Motivo devolvido por quem parou por causa da trava. Não é falha: não fica guardado como erro
-- e quem chamou tenta de novo depois da partida.
ERR_MATCH = "match"

local UNKNOWN_GRACE = 15
local since = RealTime()
hook.Add("InitPostEntity", Tag .. "_gate", function() since = RealTime() end)

-- Quem acabou de entrar ainda não recebeu o estado da partida, e o valor padrão (0) parece
-- "entre partidas". Nos primeiros segundos, estado desconhecido conta como partida.
local function StateUnknown()
	local SH = rawget(_G, "SherlockHNS")
	if not (SH and SH.IsBetweenMatches) then return false end
	if GetGlobalInt("sherlockhns_state", -1) ~= -1 then return false end
	return RealTime() - since < UNKNOWN_GRACE
end

-- Este cliente está fora da partida: menu, espectador por escolha, na fila ou morto espectando.
-- Mesma regra do IsBystander do gamemode, que só existe no servidor.
function IsWatching()
	local pl = LocalPlayer()
	if not IsValid(pl) then return false end
	local SH = rawget(_G, "SherlockHNS")
	if SH and SH.IsInMenu and SH.IsInMenu(pl) then return true end
	return pl:Team() == TEAM_SPECTATOR or pl:GetObserverMode() ~= OBS_MODE_NONE
end

-- own: nil/false = skin de outra pessoa (livre para quem está fora da partida); true = a do próprio jogador (a lista de confiança passa);
-- "force" = pedido explícito do admin (prévia de skin denunciada)
function SkinLoadHeld(own)
	if own == "force" then return false end
	if not own and IsWatching() then return false end
	if StateUnknown() then return true end
	if own then return IsOutfitChangeBlocked(LocalPlayer()) end
	return IsMatchLocked()
end

-- Modelos já vestidos nesta sessão: estão na memória, reaplicar não lê nada do disco.
local applied = {}
function MarkModelApplied(mdl) applied[mdl] = true end

function IsModelReady(mdl, dependency_manifest)
	if not HasMDL(mdl) then return false end
	if applied[mdl] then return true end
	-- Com dependências ainda não montadas as texturas virariam erro até a troca de mapa
	-- (o MountGMA não recarrega material com erro).
	if dependency_manifest and dependency_manifest.dependencies[1] then return false end
	return util.IsModelLoaded(mdl) == true
end

-- Um modelo novo por vez: no fim da partida várias skins ficam prontas juntas e carregar todas
-- no mesmo quadro travaria o jogo. Só dentro de corrotina.
local SLOT_GAP = 0.3
local next_slot = 0
function coModelSlot(mdl)
	if applied[mdl] then return end
	local now = RealTime()
	local at = math.max(next_slot, now)
	next_slot = at + SLOT_GAP
	if at > now then co.sleep(at - now) end
end

-- Devolve o quadro depois de SLICE segundos de leitura/checagem. Fora de corrotina não faz nada.
local SLICE = 0.004
local slice_frame, slice_start
function coBreathe()
	if not co.running() then return end
	local frame, now = FrameNumber(), SysTime()
	if frame ~= slice_frame then
		slice_frame, slice_start = frame, now
	elseif now - slice_start > SLICE then
		co.waittick()
	end
end

-- Chama start(cb) e espera o cb. Aguenta callback imediato, repetido, atrasado ou que nunca vem
-- (a Steam faz os quatro). Ao estourar o tempo devolve nil, "timeout".
function coAwait(timeout, start)
	local cb = co.newcb()
	local done, waiting, res
	local function finish(...)
		if done then return end
		done = true
		if waiting then return cb(...) end
		res = { n = select("#", ...), ... }
	end

	start(finish)
	if done then return unpack(res, 1, res.n) end

	timer.Simple(timeout, function() finish(nil, "timeout") end)
	waiting = true
	return co.waitcb(cb)
end

local function propagate(ok, err, ...)
	if not ok then error(err, 0) end
	return err, ...
end

-- Fila com no máximo `max` trabalhos ao mesmo tempo. O co.worker guardava o trabalho atual numa
-- variável só: um que falhasse ou não voltasse prendia os outros até a troca de mapa.
function MakePool(max, work)
	local queue, running = {}, 0
	local pump

	local function finish(job, ...)
		running = running - 1
		pump()
		job.cb(...)
	end

	local function run(job)
		co.waittick() -- quem pediu precisa estar esperando antes de receber a resposta
		finish(job, xpcall(work, debug.traceback, unpack(job, 1, job.n)))
	end

	pump = function()
		while running < max and queue[1] do
			running = running + 1
			co(run, table.remove(queue, 1))
		end
	end

	return function(...)
		local cb = co.newcb()
		queue[#queue + 1] = { cb = cb, n = select("#", ...), ... }
		pump()
		return propagate(co.waitcb(cb))
	end
end

-- Fim da partida, ou saiu dela para espectar: quem tinha falhado ganha novas tentativas
local was_held = false
timer.Create(Tag .. "_gate", 1, 0, function()
	local held = SkinLoadHeld()
	if was_held and not held then RetryFailedOutfits() end
	was_held = held
end)
