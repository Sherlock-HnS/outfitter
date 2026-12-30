-- cl_wardrobe.lua
-- Guarda-roupa do Sherlock HnS: skin atual à esquerda, biblioteca salva à direita.
local Tag = 'outfitter'
module(Tag, package.seeall)

local DATA_FILE = "sherlock_wardrobe.json"
local AUTOWEAR_KEY = Tag .. '_autowear'
local QUEUE_TIMEOUT = 300

-- Design system do Sherlock HnS (sherlockhns_client/cl_ui.lua): com o cliente
-- carregado as cores vêm de SherlockHNS.UI.Colors; sem ele, estas cópias idênticas.
local FALLBACK = {
    background = Color(18, 18, 21, 248), surface = Color(30, 30, 35), raised = Color(42, 42, 48),
    border = Color(62, 62, 70), accent = Color(210, 168, 40), onAccent = Color(20, 20, 22),
    text = Color(236, 236, 240), muted = Color(160, 160, 170), danger = Color(226, 76, 68),
}
local function HNSUI() return rawget(_G, "SherlockHNS") and SherlockHNS.UI or nil end
local C = setmetatable({}, { __index = function(_, key)
    local ui = HNSUI()
    return ui and ui.Colors and ui.Colors[key] or FALLBACK[key]
end })

-- caixa com contorno de 1 px (UI.DrawBox do cliente)
local function Box(x, y, w, h, fill, border, radius)
    draw.RoundedBox(radius, x, y, w, h, border)
    draw.RoundedBox(math.max(0, radius - 1), x + 1, y + 1, w - 2, h - 2, fill)
end

-- ============================================================
-- Fila de aplicação: um download/aplicação por vez.
-- Se pedirem outra skin enquanto uma carrega, só a última fica na espera.
-- ============================================================
local queued, running, run_id, started_at = nil, false, 0, 0

function OutfitQueueBusy()
    return running and (SysTime() - started_at) < QUEUE_TIMEOUT
end

function OutfitQueue(job)
    queued = job
    if OutfitQueueBusy() then return end

    running = true
    started_at = SysTime()
    run_id = run_id + 1
    local my_id = run_id

    co(function()
        while queued and my_id == run_id do
            local current = queued
            queued = nil
            started_at = SysTime()

            local ok, err = xpcall(current, debug.traceback)
            if not ok then ErrorNoHalt("[Outfitter] fila: " .. tostring(err) .. "\n") end
        end

        if my_id == run_id then running = false end
    end)
end

-- ============================================================
-- Persistência (garrysmod/data/sherlock_wardrobe.json no PC do jogador)
-- ============================================================
local skins
local revision = 0

local function Skins()
    if skins then return skins end
    skins = {}

    local raw = file.Read(DATA_FILE, "DATA")
    if raw and raw ~= "" then
        local ok, decoded = pcall(json.decode, raw)
        if ok and istable(decoded) then
            for _, entry in ipairs(decoded) do
                -- sem mdl: escolhida na Oficina durante a partida, o modelo é descoberto ao vestir
                if istable(entry) and tonumber(entry.wsid) then
                    skins[#skins + 1] = entry
                end
            end
        else
            -- não sobrescreve um arquivo ilegível sem guardar uma cópia
            file.Write("sherlock_wardrobe_corrompido.txt", raw)
        end
    end

    return skins
end

local function SaveSkins()
    revision = revision + 1
    local ok, encoded = pcall(json.encode, Skins())
    if not ok then return ErrorNoHalt("[Outfitter] falha ao salvar o guarda-roupa: " .. tostring(encoded) .. "\n") end
    file.Write(DATA_FILE, encoded)
end

local function FindSkin(wsid, mdl)
    for index, entry in ipairs(Skins()) do
        if tonumber(entry.wsid) == tonumber(wsid) and entry.mdl == mdl then
            return entry, index
        end
    end
end

local function RememberForNextJoin(entry)
    if entry.temporary then return end -- teste do admin (TryOutfit) não vira a skin da próxima entrada
    local ok, encoded = pcall(json.encode, entry)
    if ok then util.SetPData("0", AUTOWEAR_KEY, encoded) end
end

local function FetchTitle(entry)
    steamworks.FileInfo(tostring(entry.wsid), function(info)
        if not info or not info.title then return end
        entry.title = info.title
        SaveSkins()
    end)
end

-- o json do addon não aceita chaves numéricas esparsas: grava sempre como texto
local function StringKeys(t)
    if not istable(t) or not next(t) then return nil end
    local out = {}
    for k, v in pairs(t) do out[tostring(k)] = v end
    return out
end

local function CurrentWorkshopOutfit()
    local current = api.get_current()
    if current and tonumber(current.download_path) then return current end
end

local function SaveCurrentSkin()
    local current = CurrentWorkshopOutfit()
    if not current then return end

    local pl = LocalPlayer()
    local entry = FindSkin(current.download_path, current.mdl)
    if not entry then
        entry = { mdl = current.mdl, wsid = tonumber(current.download_path) }
        table.insert(Skins(), 1, entry)
    end

    entry.skin = current.skin or 0
    entry.bodygroup = StringKeys(current.bodygroups)
    entry.setbodygroupdata = pl:GetBodyGroupData()
    entry.hands = pl.outfitter_hands
    entry.dependency_manifest = current.dependency_manifest
    entry.v2 = true

    SaveSkins()
    FetchTitle(entry)
    RememberForNextJoin(entry)
    UIBroadcastMyOutfit()

    notification.AddLegacy("Skin salva no guarda-roupa!", NOTIFY_GENERIC, 3)
end

-- Escolha feita durante a partida: fica guardada aqui e entra entre partidas.
-- Nada é baixado antes disso (a trava existe para ninguém travar no meio da partida).
-- entrada do guarda-roupa | false = voltar ao padrão | nil = nada na fila
local pending

function WardrobePending() return pending end

local function Enqueue(value, label)
    pending = value
    surface.PlaySound("ui/buttonclick.wav")
    notification.AddLegacy("[Outfitter] " .. label .. " entra quando a partida acabar.", NOTIFY_HINT, 5)
end

local function EntryLabel(entry)
    return entry.title or (entry.mdl and MDLToUI(entry.mdl)) or ("Skin " .. tostring(entry.wsid))
end

-- Skin que não pôde entrar porque a partida está no ar. Não passa por cima de uma escolha mais nova.
-- silent: a skin salva de quem acabou de entrar, que a pessoa não escolheu agora
function WardrobeQueueEntry(entry, silent)
    if pending ~= nil then return end
    if silent then pending = entry return end
    Enqueue(entry, "\"" .. EntryLabel(entry) .. "\"")
end

-- ============================================================
-- Skins do servidor: playermodel nativo (cl_playermodel), sem baixar nada pelo Outfitter.
-- O gamemode aplica o modelo no servidor e todos veem.
-- ============================================================
local function NativeChoice()
    local cvar = GetConVar("cl_playermodel")
    local name = cvar and cvar:GetString() or ""
    if player_manager.AllValidModels()[name] then return name end
end

local function ChosenServerSkin()
    local name = NativeChoice()
    for _, entry in ipairs(SERVER_SKINS or {}) do
        if entry.model == name then return entry end
    end
end

local function WearServerSkin(entry)
    if not player_manager.AllValidModels()[entry.model] then
        return notification.AddLegacy("O servidor não montou essa skin. Avise um administrador.", NOTIFY_ERROR, 5)
    end

    OutfitQueue(function()
        -- a roupa do Outfitter cobriria o modelo, agora e na próxima entrada
        if api.get_current() then UICancelAll() end
        util.RemovePData("0", AUTOWEAR_KEY)
        RunConsoleCommand("cl_playerskin", "0")
        RunConsoleCommand("cl_playerbodygroups", "0")
        RunConsoleCommand("cl_playermodel", entry.model)
    end)
end

local function WearSkin(entry)
    if IsOutfitChangeBlocked(LocalPlayer()) then
        return Enqueue(entry, "\"" .. EntryLabel(entry) .. "\"")
    end
    pending = nil
    if entry.server then return WearServerSkin(entry) end

    -- escolhida na Oficina durante a partida: ainda não sabemos o modelo, então passa
    -- pelo fluxo normal da Oficina (baixa, escolhe o modelo e veste)
    if not entry.mdl then
        return OutfitQueue(function()
            UIChoseWorkshop(tonumber(entry.wsid), false, true)
        end)
    end

    OutfitQueue(function()
        local pl = LocalPlayer()
        if IsOutfitChangeBlocked(pl) then
            return UIError("Você não pode trocar de outfit durante a partida.")
        end

        local current_mdl = pl:OutfitInfo()
        if not CanChangeSkinMidgame() and current_mdl and current_mdl ~= "" then
            return UIError("A troca de outfit no meio do jogo está desativada. Volte ao modelo padrão antes.")
        end

        -- antes de limpar a roupa atual: em espera, nada muda
        local undo = DownloadBegin(entry.wsid, entry.mdl)
        if not undo then return end

        -- não herda skin/bodygroups da roupa anterior
        UIClearBodyGroupData()
        UIClearSkin()
        pl.outfitter_bodygroups = nil
        pl._of_bg_value = nil

        if coDoAutowear(table.Copy(entry)) then
            RememberForNextJoin(entry)
        else
            undo()
        end
    end)
end

local function ResetSkin()
    if IsOutfitChangeBlocked(LocalPlayer()) then
        return Enqueue(false, "A volta ao modelo padrão")
    end
    pending = nil
    -- entra na fila para não ser desfeito por um download em andamento
    OutfitQueue(function()
        UICancelAll()
        util.RemovePData("0", AUTOWEAR_KEY)
        -- tira também o modelo escolhido no seletor do jogo
        if NativeChoice() then RunConsoleCommand("cl_playermodel", "none") end
    end)
end

-- Modelo escolhido no seletor do jogo: a roupa do Outfitter sai para ele aparecer
cvars.AddChangeCallback("cl_playermodel", function(_, old, new)
    if old == new or not player_manager.AllValidModels()[new] then return end
    if not api.get_current() or IsOutfitChangeBlocked(LocalPlayer()) then return end
    OutfitQueue(function()
        UICancelAll()
        util.RemovePData("0", AUTOWEAR_KEY)
    end)
end, Tag .. "_native")

-- Fim da partida: aplica o que ficou na fila
timer.Create(Tag .. "_wardrobe_pending", 1, 0, function()
    if pending == nil then return end
    local pl = LocalPlayer()
    if not IsValid(pl) or SkinLoadHeld(true) then return end
    local value = pending
    pending = nil
    if value == false then ResetSkin() else WearSkin(value) end
end)

-- Oficina durante a partida: a skin escolhida vira um card do guarda-roupa e entra na
-- fila, sem baixar nada. Chamado pelo visualizador da Oficina (gui_workshop.lua).
function WardrobeQueueWorkshop(wsid, title)
    wsid = tonumber(wsid)
    if not wsid then return false end

    local entry
    for _, e in ipairs(Skins()) do
        if tonumber(e.wsid) == wsid then entry = e break end
    end
    if not entry then
        entry = { wsid = wsid, title = title, v2 = true }
        table.insert(Skins(), 1, entry)
        SaveSkins()
        if not title then FetchTitle(entry) end
    end

    Enqueue(entry, "\"" .. EntryLabel(entry) .. "\"")
    return true
end

-- Quando a skin escolhida na Oficina é vestida, o card ganha o modelo
hook.Add("OutfitApply", Tag .. "_wardrobe_fill", function(pl, mdl, download_info)
    if pl ~= LocalPlayer() or not mdl or mdl == "" then return end
    for _, e in ipairs(Skins()) do
        if not e.mdl and tonumber(e.wsid) == tonumber(download_info) then
            e.mdl = mdl
            SaveSkins()
            return
        end
    end
end)

local function OpenWorkshop()
    GUIDiscard()
    -- false: ao escolher, volta para o guarda-roupa em vez de abrir a janela antiga
    GUIWantChangeModel(nil, false)
end

-- ============================================================
-- Miniaturas da Oficina
-- ============================================================
local thumbs = {} -- [wsid] = IMaterial | false (carregando ou sem imagem)

local function Thumbnail(wsid)
    wsid = tostring(wsid)
    if thumbs[wsid] ~= nil then return thumbs[wsid] end
    thumbs[wsid] = false

    steamworks.FileInfo(wsid, function(info)
        if not info or not info.previewid then return end
        steamworks.Download(info.previewid, true, function(path)
            if not path then return end
            local mat = AddonMaterial(path)
            if mat and not mat:IsError() then thumbs[wsid] = mat end
        end)
    end)

    return false
end

-- ============================================================
-- Interface
-- ============================================================
local font_height

local function S(value)
    return math.max(1, math.Round(value * math.max(ScrH(), 600) / 1080))
end

local function CreateFonts()
    if font_height == ScrH() then return end
    font_height = ScrH()

    -- títulos na fonte de títulos do tema, corpo em Tahoma (igual ao resto do menu)
    local display = system.IsLinux() and "vcr_osd_mono" or "VCR OSD Mono"
    surface.CreateFont("HNSWardrobeTitle", { font = display, size = S(28), weight = 500, extended = true })
    surface.CreateFont("HNSWardrobeText", { font = "Tahoma", size = S(16), weight = 600, extended = true })
    surface.CreateFont("HNSWardrobeSmall", { font = "Tahoma", size = S(14), weight = 600, extended = true })
    surface.CreateFont("HNSWardrobePlus", { font = display, size = S(56), weight = 500, extended = true })
end

local function FlatButton(parent, label, on_click)
    local button = vgui.Create("DButton", parent)
    button:SetText("")
    button.label = label
    button:SetTall(S(40))

    button.Paint = function(self, w, h)
        -- mesmas variantes do skin do servidor: primário dourado, neutro com contorno
        local enabled = self:IsEnabled()
        local hover = enabled and self:IsHovered()
        local text = enabled and C.text or C.muted
        if self.primary and enabled then
            draw.RoundedBox(S(4), 0, 0, w, h, hover and (C.accentHi or C.accent) or C.accent)
            text = C.onAccent
        else
            Box(0, 0, w, h, hover and C.raised or C.surface, hover and C.muted or C.border, S(4))
        end
        draw.SimpleText(self.label, "HNSWardrobeText", w / 2, h / 2, text,
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        return true
    end

    button.DoClick = function()
        surface.PlaySound("ui/buttonclickrelease.wav")
        on_click()
    end

    return button
end

local function CardName(entry)
    return EntryLabel(entry)
end

local function ServerSkin(wsid)
    for _, entry in ipairs(SERVER_SKINS or {}) do
        if tonumber(entry.wsid) == tonumber(wsid) then return entry end
    end
end

-- Os cards da grade: os salvos e depois os do servidor. Uma cópia salva de skin do servidor
-- fica escondida, porque ela carregaria pelo Outfitter
function WardrobeCards()
    local cards = {}
    for _, entry in ipairs(Skins()) do
        if not ServerSkin(entry.wsid) then cards[#cards + 1] = entry end
    end
    for _, entry in ipairs(SERVER_SKINS or {}) do cards[#cards + 1] = entry end
    return cards
end

local function RemoveSkin(entry)
    Derma_Query("Remover \"" .. CardName(entry) .. "\" do guarda-roupa?", "Guarda-roupa",
        "Remover", function()
            local _, index = FindSkin(entry.wsid, entry.mdl)
            if not index then return end
            table.remove(Skins(), index)
            SaveSkins()
            notification.AddLegacy("Skin removida do guarda-roupa.", NOTIFY_GENERIC, 3)
        end,
        "Cancelar")
end

-- X desenhado com linhas: a fonte Tahoma não tem o caractere ✕ e o botão aparecia vazio
local function DrawCross(cx, cy, size, color)
    surface.SetDrawColor(color)
    local half = math.floor(size / 2)
    for o = -1, 1 do
        surface.DrawLine(cx - half + o, cy - half, cx + half + o, cy + half)
        surface.DrawLine(cx - half + o, cy + half, cx + half + o, cy - half)
    end
end

local function AddCard(grid, entry)
    local card = grid:Add("DButton")
    card:SetSize(S(150), S(190))
    card:SetText("")
    card:SetTooltip(CardName(entry))

    card.Paint = function(self, w, h)
        -- OutfitInfo direto: api.get_current() cria uma tabela por card a cada frame
        local cur_mdl, cur_download = LocalPlayer():OutfitInfo()
        local active
        if entry.server then
            active = cur_mdl == nil and NativeChoice() == entry.model
        else
            active = cur_mdl ~= nil and cur_mdl == entry.mdl and tonumber(cur_download) == tonumber(entry.wsid)
        end

        Box(0, 0, w, h, self:IsHovered() and C.raised or C.surface, active and C.accent or C.border, S(6))
        if active then
            surface.SetDrawColor(C.accent)
            surface.DrawOutlinedRect(0, 0, w, h, 2)
        end

        local size = w - S(16)
        local mat = Thumbnail(entry.wsid)
        if mat then
            surface.SetDrawColor(255, 255, 255, 255)
            surface.SetMaterial(mat)
            surface.DrawTexturedRect(S(8), S(8), size, size)
        else
            draw.SimpleText("?", "HNSWardrobePlus", w / 2, S(8) + size / 2, C.muted,
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end

        if IsSkinBlacklisted(entry.wsid) then
            draw.RoundedBox(S(4), S(6), S(6), S(78), S(20), C.danger)
            draw.SimpleText("BLOQUEADA", "HNSWardrobeSmall", S(45), S(16), C.text,
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        elseif pending == entry then
            draw.RoundedBox(S(4), S(6), S(6), S(56), S(20), C.accent)
            draw.SimpleText("NA FILA", "HNSWardrobeSmall", S(34), S(16), C.background,
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        elseif entry.server then
            draw.RoundedBox(S(4), S(6), S(6), S(72), S(20), Color(0, 0, 0, 190))
            draw.SimpleText("SERVIDOR", "HNSWardrobeSmall", S(42), S(16), C.accent,
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end

        local name = CardName(entry)
        surface.SetFont("HNSWardrobeSmall")
        local fits = surface.GetTextSize(name) <= w - S(16)
        draw.SimpleText(name, "HNSWardrobeSmall", fits and w / 2 or S(8), h - S(18), C.text,
            fits and TEXT_ALIGN_CENTER or TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        return true
    end

    card.DoClick = function()
        surface.PlaySound("ui/buttonclickrelease.wav")
        if IsSkinBlacklisted(entry.wsid) then
            notification.AddLegacy("Essa skin foi bloqueada pela administração. Você pode removê-la do guarda-roupa.",
                NOTIFY_ERROR, 5)
            return
        end
        WearSkin(entry)
    end

    -- botão direito: usar ou remover
    card.DoRightClick = function()
        local menu = DermaMenu()
        if not IsSkinBlacklisted(entry.wsid) then
            menu:AddOption("Usar", function() WearSkin(entry) end):SetIcon("icon16/user_suit.png")
        end
        if entry.server then return menu:Open() end
        menu:AddOption("Remover do guarda-roupa", function() RemoveSkin(entry) end):SetIcon("icon16/delete.png")
        menu:Open()
    end

    if entry.server then return end

    local remove = vgui.Create("DButton", card)
    remove:SetText("")
    remove:SetSize(S(26), S(26))
    remove:SetPos(S(150) - S(32), S(6))
    remove:SetTooltip("Remover do guarda-roupa")
    remove.Paint = function(self, w, h)
        draw.RoundedBox(S(4), 0, 0, w, h, self:IsHovered() and C.danger or Color(0, 0, 0, 190))
        DrawCross(w / 2, h / 2, math.floor(w * 0.4), C.text)
        return true
    end
    remove.DoClick = function() RemoveSkin(entry) end
end

-- O que o jogador pode estranhar. A trava é opção do painel admin: com ela desligada tudo baixa na
-- hora para todo mundo e as linhas dela não valem.
local NOTES_LOCKED = {
    "Durante a partida, skins novas de outros jogadores não baixam para quem está jogando: você vê o modelo padrão até ela acabar.",
    "Espectando ou no menu, elas baixam na hora. O jogo pode travar por um instante, mas você já entra vendo as skins.",
    "No fim da partida várias skins entram juntas e pode haver pequenas travadas. As pesadas podem levar mais de um intervalo.",
}
local NOTES_UNLOCKED = {
    "Skins novas de outros jogadores baixam na hora, inclusive durante a partida, e o jogo pode travar por um instante.",
}
local NOTES_ALWAYS = {
    "Se um download falhar, o jogo tenta de novo sozinho por alguns minutos. Até lá aparece o modelo padrão.",
}

function WardrobeNotes(lock_enabled)
    local lines = {}
    for _, line in ipairs(lock_enabled and NOTES_LOCKED or NOTES_UNLOCKED) do lines[#lines + 1] = "• " .. line end
    for _, line in ipairs(NOTES_ALWAYS) do lines[#lines + 1] = "• " .. line end
    return table.concat(lines, "\n")
end

local PANEL = {}

function PANEL:Init()
    CreateFonts()
    self:Dock(FILL)

    local left = vgui.Create("DPanel", self)
    self.left = left
    left:Dock(LEFT)
    left:DockMargin(S(12), S(12), S(6), S(12))
    -- títulos alinhados à esquerda com o filete dourado, como as outras abas do menu
    left.Paint = function(_, w)
        draw.SimpleText("Atual", "HNSWardrobeTitle", 0, 0, C.text)
        surface.SetDrawColor(C.accent)
        surface.DrawRect(0, S(32), S(48), S(3))
    end
    left:DockPadding(0, S(40), 0, 0)

    -- Dock(BOTTOM) empilha de baixo para cima
    self.btn_reset = FlatButton(left, "Voltar ao padrão", ResetSkin)
    self.btn_reset:Dock(BOTTOM)

    self.btn_remove = FlatButton(left, "Remover do guarda-roupa", function()
        local current = CurrentWorkshopOutfit()
        local saved = current and FindSkin(current.download_path, current.mdl)
        if saved then RemoveSkin(saved) end
    end)
    self.btn_remove:Dock(BOTTOM)
    self.btn_remove:DockMargin(0, 0, 0, S(6))
    self.btn_remove:SetVisible(false)

    self.btn_save = FlatButton(left, "Salvar skin", SaveCurrentSkin)
    self.btn_save.primary = true
    self.btn_save:Dock(BOTTOM)
    self.btn_save:DockMargin(0, 0, 0, S(6))

    local combo = vgui.Create("DComboBox", left)
    self.combo = combo
    combo:Dock(BOTTOM)
    combo:SetTall(S(30))
    combo:DockMargin(0, 0, 0, S(6))
    combo:SetSortItems(false)
    combo:SetVisible(false)
    combo.OnSelect = function(_, _, _, index)
        if self.filling_combo then return end
        GUIChooseMDL(index)
        self.signature = nil -- escolha recusada (espera entre trocas): a lista volta ao modelo em uso
    end

    local name = vgui.Create("DLabel", left)
    self.lbl_name = name
    name:Dock(BOTTOM)
    name:SetTall(S(48))
    name:SetWrap(true)
    name:SetContentAlignment(5)
    name:SetFont("HNSWardrobeSmall")
    name:SetTextColor(C.text)

    local preview = vgui.Create("DModelPanel", left)
    self.preview = preview
    preview:Dock(FILL)
    preview:SetFOV(30)
    preview:SetMouseInputEnabled(false)
    preview.LayoutEntity = function(panel, ent)
        ent:SetAngles(Angle(0, math.sin(RealTime() * 0.5) * 35, 0))
        panel:RunAnimation()
    end

    local right = vgui.Create("DPanel", self)
    right:Dock(FILL)
    right:DockMargin(S(6), S(12), S(12), S(12))
    right:DockPadding(0, S(40), 0, 0)
    right.Paint = function(_, w)
        draw.SimpleText("Guarda-roupa", "HNSWardrobeTitle", 0, 0, C.text)
        draw.SimpleText("v9", "HNSWardrobeSmall", w, S(6), C.muted, TEXT_ALIGN_RIGHT)
        surface.SetDrawColor(C.accent)
        surface.DrawRect(0, S(32), S(48), S(3))
    end

    local advanced = FlatButton(right, "Opções avançadas", function()
        if IsOutfitChangeBlocked(LocalPlayer()) then return end
        GUIOpenClassic()
    end)
    advanced:Dock(BOTTOM)
    advanced:DockMargin(0, S(6), 0, 0)

    local status = vgui.Create("DLabel", right)
    self.lbl_status = status
    status:Dock(BOTTOM)
    status:SetTall(S(26))
    status:SetContentAlignment(5)
    status:SetFont("HNSWardrobeSmall")
    status:SetTextColor(C.muted)

    local notes = vgui.Create("DLabel", right)
    self.lbl_notes = notes
    notes:Dock(BOTTOM)
    notes:DockMargin(0, S(8), 0, 0)
    notes:SetFont("HNSWardrobeSmall")
    notes:SetTextColor(C.muted)
    notes:SetWrap(true)
    notes:SetAutoStretchVertical(true)

    local scroll = vgui.Create("DScrollPanel", right)
    scroll:Dock(FILL)

    local grid = vgui.Create("DIconLayout", scroll)
    self.grid = grid
    grid:Dock(TOP)
    grid:SetSpaceX(S(10))
    grid:SetSpaceY(S(10))
end

function PANEL:Paint(w, h)
    -- dentro do menu o painel do menu já desenha o fundo e a borda
    if HNSUI() then return end
    Box(0, 0, w, h, C.background, C.border, S(10))
end

function PANEL:PerformLayout(w)
    self.left:SetWide(math.floor(w * 0.34))
end

function PANEL:RebuildGrid()
    self.grid:Clear()

    local new = self.grid:Add("DButton")
    self.btn_new = new
    new:SetSize(S(150), S(190))
    new:SetText("")
    new.Paint = function(btn, w, h)
        local enabled = btn:IsEnabled()
        local hover = enabled and btn:IsHovered()
        Box(0, 0, w, h, hover and C.raised or C.surface, hover and C.accent or C.border, S(6))
        local color = enabled and C.text or C.muted
        local wait = self.wait or 0
        draw.SimpleText(wait > 0 and CooldownText(wait) or "+", wait > 0 and "HNSWardrobeTitle" or "HNSWardrobePlus",
            w / 2, h / 2 - S(16), wait > 0 and C.accent or color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText(wait > 0 and "Aguarde" or "Nova skin", "HNSWardrobeText", w / 2, h / 2 + S(32), color,
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        return true
    end
    new.DoClick = function()
        surface.PlaySound("ui/buttonclickrelease.wav")
        OpenWorkshop()
    end

    for _, entry in ipairs(WardrobeCards()) do
        AddCard(self.grid, entry)
    end

    self.grid:InvalidateLayout(true)
end

function PANEL:RefreshPreview(current)
    local pl = LocalPlayer()
    local mdl = current and current.mdl or pl:GetModel()
    if not mdl or not util.IsValidModel(mdl) and not file.Exists(mdl, "GAME") then return end

    self.preview:SetModel(mdl)
    local ent = self.preview:GetEntity()
    if not IsValid(ent) then return end

    ent:SetSkin(current and tonumber(current.skin) or 0)
    local sequence = ent:LookupSequence("idle_all_01")
    if sequence > 0 then ent:ResetSequence(sequence) end

    local mins, maxs = ent:GetRenderBounds()
    local center = (mins + maxs) * 0.5
    local height = math.max(maxs.z - mins.z, 40)
    self.preview:SetLookAt(center)
    self.preview:SetCamPos(center + Vector(height * 2.4, 0, 0))
end

function PANEL:RefreshCombo()
    local list = UIGetMDLList()
    local combo = self.combo

    local current = api.get_current()
    local chosen_now = UIGetChosenMDL()
    local other_outfit = chosen_now and current and tostring(current.download_path) ~= tostring(UIGetDownloadInfoX())

    if not list or #list < 2 or other_outfit then
        combo:SetVisible(false)
    else
        self.filling_combo = true
        combo:Clear()
        for index, mdl in ipairs(list) do
            combo:AddChoice(tostring(MDLToUI(mdl.Name)), index)
        end
        local chosen = UIGetChosenMDL()
        if chosen and list[chosen] then
            combo:SetValue(tostring(MDLToUI(list[chosen].Name)))
        else
            combo:SetValue("Escolha o modelo...")
        end
        self.filling_combo = false
        combo:SetVisible(true)
    end

    self.left:InvalidateLayout()
end

function PANEL:Think()
    if (self.next_check or 0) > RealTime() then return end
    self.next_check = RealTime() + 0.2

    local pl = LocalPlayer()
    if not IsValid(pl) then return end

    if self.seen_revision ~= revision then
        self.seen_revision = revision
        self:RebuildGrid()
    end

    local current = api.get_current()
    local list = UIGetMDLList()
    local signature = table.concat({
        current and current.mdl or pl:GetModel() or "",
        current and tostring(current.download_path) or "",
        current and tostring(current.skin) or "",
        tostring(UIGetDownloadInfoX()),
        tostring(list and #list),
        tostring(UIGetChosenMDL()),
    }, "|")

    if signature ~= self.signature then
        self.signature = signature
        self:RefreshPreview(current)
        self:RefreshCombo()
    end

    local lock_enabled = IsMatchLockEnabled()
    if self.lock_enabled ~= lock_enabled then
        self.lock_enabled = lock_enabled
        self.lbl_notes:SetText(WardrobeNotes(lock_enabled))
    end

    local locked = IsOutfitChangeBlocked(pl)
    local saveable = CurrentWorkshopOutfit()
    local saved = saveable and FindSkin(saveable.download_path, saveable.mdl)

    self.btn_save:SetEnabled(not locked and saveable ~= nil)
    self.btn_save.label = saved and "Atualizar skin salva" or "Salvar skin"
    if self.btn_remove:IsVisible() ~= (saved ~= nil) then
        self.btn_remove:SetVisible(saved ~= nil)
        self.left:InvalidateLayout()
    end
    self.btn_reset:SetEnabled(current ~= nil or NativeChoice() ~= nil)
    self.wait = DownloadWait()
    if IsValid(self.btn_new) then self.btn_new:SetEnabled(self.wait <= 0) end

    if saved then
        self.lbl_name:SetText(CardName(saved))
    elseif current then
        self.lbl_name:SetText(tostring(MDLToUI(current.mdl)))
    elseif ChosenServerSkin() then
        self.lbl_name:SetText(CardName(ChosenServerSkin()))
    else
        self.lbl_name:SetText(NativeChoice() or "Modelo padrão")
    end

    if locked and pending ~= nil then
        self.lbl_status:SetText(pending == false and "Na fila: modelo padrão (entra entre partidas)."
            or ("Na fila: " .. CardName(pending) .. " (entra entre partidas)."))
    elseif locked then
        self.lbl_status:SetText("Partida em andamento: a skin escolhida entra entre partidas.")
    elseif OutfitQueueBusy() then
        self.lbl_status:SetText("Carregando skin...")
    elseif list and #list > 1 and not UIGetChosenMDL() then
        self.lbl_status:SetText("Esta skin tem vários modelos: escolha um na lista.")
    elseif saveable and not saved then
        self.lbl_status:SetText("Todos já veem esta skin. Clique em \"Salvar skin\" para guardar no guarda-roupa.")
    elseif self.wait > 0 then
        self.lbl_status:SetText("Próxima troca de skin em " .. CooldownText(self.wait) .. ".")
    else
        self.lbl_status:SetText("Clique numa skin para usar. Para tirar do guarda-roupa, use o X ou o botão direito.")
    end
end

local factory = vgui.RegisterTable(PANEL, "EditablePanel")
local wardrobe

function WardrobePanel()
    if IsValid(wardrobe) then return wardrobe end
end

function WardrobeOpen(parent)
    if IsValid(wardrobe) and wardrobe:GetParent() ~= parent then wardrobe:Remove() end
    if not IsValid(wardrobe) then
        wardrobe = vgui.CreateFromTable(factory, parent, Tag .. "_wardrobe")
    end
    wardrobe:SetVisible(true)
    return wardrobe
end

-- ============================================================
-- Teste de skin pelo admin (aba Denúncias do painel do Sherlock HnS)
-- TryOutfit veste a skin de outra pessoa sem salvar como "próxima entrada";
-- UndoTryOutfit volta ao que o admin usava antes do primeiro teste.
-- entry = { mdl, wsid, skin, bodygroup, dependency_manifest, title }
-- ============================================================
local before_try -- nil = sem teste; false = estava no padrão; tabela = skin anterior

function TryingOutfit() return before_try ~= nil end

function TryOutfit(entry)
    if not istable(entry) or not tonumber(entry.wsid) or not isstring(entry.mdl) or entry.mdl == "" then
        return false, "essa skin não é da Oficina (sem ID ou sem modelo)"
    end
    if IsSkinBlacklisted(entry.wsid) then return false, "essa skin está bloqueada; use a prévia" end

    if before_try == nil then
        local current = CurrentWorkshopOutfit()
        before_try = current and {
            mdl = current.mdl,
            wsid = tonumber(current.download_path),
            skin = current.skin or 0,
            bodygroup = StringKeys(current.bodygroups),
            dependency_manifest = current.dependency_manifest,
            temporary = true,
            v2 = true,
        } or false
    end

    WearSkin({
        mdl = entry.mdl,
        wsid = tonumber(entry.wsid),
        skin = tonumber(entry.skin) or 0,
        bodygroup = StringKeys(entry.bodygroup),
        dependency_manifest = entry.dependency_manifest,
        title = entry.title,
        temporary = true,
        v2 = true,
    })
    return true
end

function UndoTryOutfit()
    if before_try == nil then return false end
    local previous = before_try
    before_try = nil
    if previous then WearSkin(previous) else ResetSkin() end
    return true
end
