-- sh_cooldown.lua
-- Limite de troca de skin: uma troca a cada outfitter_change_cooldown segundos.
-- Desligado por padrão (0): a skin pode ser trocada a qualquer momento.
-- No Sherlock HnS o tempo é definido no painel admin (o gamemode escreve nesta convar).
-- "Troca" = usar outro addon ou outro modelo do mesmo addon. Mudar skin/bodygroup do mesmo modelo,
-- voltar ao padrão e a primeira skin de cada mapa (normalmente a salva, que carrega sozinha) são livres.
-- Quem está na whitelist do Outfitter e os admins (que testam skins denunciadas) não têm limite.
local Tag = 'outfitter'
module(Tag, package.seeall)

local NET = "outfitter_cooldown"
local NTag = 'OF' -- payload do outfit (net.lua)

local COOLDOWN_DEFAULT = "0"
local COOLDOWN_OLD_DEFAULTS = { ["600"] = true, ["90"] = true }

outfitter_change_cooldown = CreateConVar(
    "outfitter_change_cooldown", COOLDOWN_DEFAULT,
    { FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED },
    "Seconds a player waits between outfit changes (0 disables the limit)"
)

-- Um addon pode ter dezenas de modelos: trocar entre eles também é troca. Sem mdl a chave é só o
-- addon (antes de baixar ainda não se sabe o modelo).
function CooldownKey(download_info, mdl)
    if download_info == nil then return nil end
    return tostring(download_info) .. "|" .. tostring(mdl or "")
end

local function SameOutfit(current, key)
    if current == nil or key == nil then return false end
    if current == key then return true end
    return key:sub(-1) == "|" and current:sub(1, #key) == key
end

-- state = { key = addon|modelo atual, ready_at = quando a próxima troca é liberada }
function CooldownRemaining(state, key)
    local cooldown = outfitter_change_cooldown:GetFloat()
    if cooldown <= 0 then return 0 end
    if SameOutfit(state.key, key) then return 0 end
    -- se o admin diminuir o tempo, quem já esperava não fica preso ao antigo
    return math.Clamp((state.ready_at or 0) - CurTime(), 0, cooldown)
end

function CooldownStart(state, key)
    if state.key == key then return end
    if state.key ~= nil then
        state.ready_at = CurTime() + math.max(0, outfitter_change_cooldown:GetFloat())
    end
    state.key = key
end

function CooldownText(seconds)
    seconds = math.ceil(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Sem limite de troca: lista de confiança e admins
function CooldownExempt(pl)
    return IsValid(pl) and (IsWhitelistedPlayer(pl) or pl:IsAdmin())
end

local function WaitMessage(wait)
    return "Você poderá trocar de skin de novo em " .. CooldownText(wait) .. "."
end

if SERVER then
    util.AddNetworkString(NET)

    -- A convar é FCVAR_ARCHIVE: servidores que já rodaram uma versão antiga
    -- guardaram o padrão dela (10 minutos ou 1:30) e continuariam com ele. Migra
    -- uma única vez; se o admin escolher um desses valores depois disso, fica.
    -- Roda depois do server.cfg, quando o valor arquivado já foi carregado.
    local MIGRATION_FILE = "outfitter_cooldown_v3.txt"
    hook.Add("InitPostEntity", Tag .. "_cooldown_migrate", function()
        if file.Exists(MIGRATION_FILE, "DATA") then return end
        if COOLDOWN_OLD_DEFAULTS[outfitter_change_cooldown:GetString()] then
            RunConsoleCommand("outfitter_change_cooldown", COOLDOWN_DEFAULT)
        end
        file.Write(MIGRATION_FILE, "1")
    end)

    -- por SteamID, para reconectar não zerar o tempo
    local states = {}

    local function StateOf(pl)
        local id = pl:SteamID()
        states[id] = states[id] or {}
        return states[id]
    end

    -- rejected: o servidor recusou a troca; o cliente desfaz a skin que já
    -- tinha aplicado na própria tela, para ver o mesmo que os outros
    local function Sync(pl, state, rejected)
        net.Start(NET)
        net.WriteString(state.key or "")
        net.WriteFloat(math.max(0, (state.ready_at or 0) - CurTime()))
        net.WriteBool(rejected == true)
        net.Send(pl)
    end

    function SVCooldownCheck(pl, key)
        if CooldownExempt(pl) then return true end

        local state = StateOf(pl)
        local wait = CooldownRemaining(state, key)
        if wait <= 0 then return true end

        pl:ChatPrint("[Outfitter] " .. WaitMessage(wait))
        Sync(pl, state, true)
        return false
    end

    -- Reconectar não zera a espera aqui, mas zerava no cliente: ele deixava
    -- escolher outra skin, mostrava na própria tela e o servidor recusava.
    hook.Add("PlayerInitialSpawn", Tag .. "_cooldown_sync", function(pl)
        timer.Simple(3, function()
            if not IsValid(pl) or CooldownExempt(pl) then return end
            local state = states[pl:SteamID()]
            if state and state.key then Sync(pl, state) end
        end)
    end)

    function SVCooldownAccept(pl, key)
        if CooldownExempt(pl) then return end

        local state = StateOf(pl)
        CooldownStart(state, key)
        Sync(pl, state)
    end
end

if CLIENT then
    local mine = {}

    local function Exempt()
        return CooldownExempt(LocalPlayer())
    end

    -- volta para a skin que o servidor tem (a que os outros veem)
    local function RevertToServerOutfit()
        local pl = LocalPlayer()
        if not IsValid(pl) then return end

        local mdl, download_info, dependency_manifest, skin, bodygroups
        local val = pl:GetNetData(NTag)
        if val then
            local ok
            ok, mdl, download_info, dependency_manifest, skin, bodygroups = pcall(DecodeOutfitterPayload, val)
            if not ok then mdl = nil end
        end

        dbg("cooldown", "troca recusada pelo servidor, voltando para", mdl or "padrão")
        if mdl then
            OnChangeOutfit(pl, mdl, download_info, skin, bodygroups, dependency_manifest)
        else
            OnChangeOutfit(pl)
        end
    end

    net.Receive(NET, function()
        local key = net.ReadString()
        local ready_at = CurTime() + net.ReadFloat()
        local rejected = net.ReadBool()
        if rejected then RevertToServerOutfit() end
        if key == "" then return end

        -- mesmo addon: nunca encurta uma espera que já começou aqui, no download
        if mine.key == key then
            mine.ready_at = math.max(mine.ready_at or 0, ready_at)
        else
            mine.key, mine.ready_at = key, ready_at
        end
    end)

    -- Segundos de espera para usar esse addon/modelo; sem nada, para escolher uma skin nova.
    -- Só com o addon, o atual é livre: ele já está baixado e a escolha do modelo confere de novo.
    function DownloadWait(download_info, mdl)
        if Exempt() then return 0 end
        return CooldownRemaining(mine, CooldownKey(download_info, mdl))
    end

    -- Chame antes de baixar. Devolve false se ainda está em espera;
    -- senão devolve uma função que desfaz a troca caso o download falhe.
    function DownloadBegin(download_info, mdl)
        local wait = DownloadWait(download_info, mdl)
        if wait > 0 then
            UIError(WaitMessage(wait))
            notification.AddLegacy("[Outfitter] " .. WaitMessage(wait), NOTIFY_ERROR, 5)
            return false
        end
        if Exempt() then return function() end end

        local key = CooldownKey(download_info, mdl)
        local old_key, old_ready_at = mine.key, mine.ready_at
        CooldownStart(mine, key)
        return function()
            if mine.key == key then
                mine.key, mine.ready_at = old_key, old_ready_at
            end
        end
    end
end
