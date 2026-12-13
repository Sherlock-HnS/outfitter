-- sh_cooldown.lua
-- Limite de troca de skin: uma troca a cada outfitter_change_cooldown segundos (padrão 1:30).
-- A troca já fica bloqueada durante a partida (sherlockhns_lock_skin), então o
-- limite só precisa segurar o spam entre rodadas.
-- "Troca" = usar um addon de outfit diferente do atual. Mudar skin/bodygroup/modelo do mesmo addon,
-- voltar ao padrão e a primeira skin de cada mapa (normalmente a salva, que carrega sozinha) são livres.
-- Quem está na whitelist do Outfitter e os admins (que testam skins denunciadas) não têm limite.
local Tag = 'outfitter'
module(Tag, package.seeall)

local NET = "outfitter_cooldown"
local NTag = 'OF' -- payload do outfit (net.lua)

local COOLDOWN_DEFAULT = "90"
local COOLDOWN_OLD_DEFAULT = "600"

outfitter_change_cooldown = CreateConVar(
    "outfitter_change_cooldown", COOLDOWN_DEFAULT,
    { FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED },
    "Seconds a player waits between outfit changes (0 disables the limit)"
)

-- state = { key = addon atual, ready_at = quando a próxima troca é liberada }
function CooldownRemaining(state, key)
    if outfitter_change_cooldown:GetFloat() <= 0 then return 0 end
    if key ~= nil and state.key == tostring(key) then return 0 end
    return math.max(0, (state.ready_at or 0) - CurTime())
end

function CooldownStart(state, key)
    key = tostring(key)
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

    -- A convar é FCVAR_ARCHIVE: servidores que já rodaram a versão antiga
    -- guardaram o padrão de 10 minutos e continuariam com ele. Migra uma única
    -- vez; se o admin escolher 600 de novo depois disso, o valor fica.
    -- Roda depois do server.cfg, quando o valor arquivado já foi carregado.
    local MIGRATION_FILE = "outfitter_cooldown_v2.txt"
    hook.Add("InitPostEntity", Tag .. "_cooldown_migrate", function()
        if file.Exists(MIGRATION_FILE, "DATA") then return end
        if outfitter_change_cooldown:GetString() == COOLDOWN_OLD_DEFAULT then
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

    -- segundos de espera para usar `key`; sem key, para escolher uma skin nova
    function DownloadWait(key)
        if Exempt() then return 0 end
        return CooldownRemaining(mine, key)
    end

    -- Chame antes de baixar. Devolve false se ainda está em espera;
    -- senão devolve uma função que desfaz a troca caso o download falhe.
    function DownloadBegin(key)
        local wait = DownloadWait(key)
        if wait > 0 then
            UIError(WaitMessage(wait))
            notification.AddLegacy("[Outfitter] " .. WaitMessage(wait), NOTIFY_ERROR, 5)
            return false
        end
        if Exempt() then return function() end end

        local old_key, old_ready_at = mine.key, mine.ready_at
        CooldownStart(mine, key)
        return function()
            if mine.key == tostring(key) then
                mine.key, mine.ready_at = old_key, old_ready_at
            end
        end
    end
end
