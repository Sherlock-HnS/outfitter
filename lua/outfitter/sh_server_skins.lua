-- Skins do servidor (SHARED): playermodels da Oficina que o Sherlock HnS oferece a todos.
-- Quem entra no servidor já baixa junto e elas aparecem no guarda-roupa de todo mundo.
-- Para acrescentar uma, basta uma linha com o ID do item na Oficina.
local Tag = 'outfitter'
module(Tag, package.seeall)

SERVER_SKINS = {
    { wsid = 2662462747, title = "Reigen Arataka" },
    { wsid = 2945813057, title = "Manoel Gomes" },
    { wsid = 688491578, title = "Kasane Teto" },
    { wsid = 3800454549, title = "Breuzz Robloxiano" },
    { wsid = 3678241982, title = "Moizonn R6" },
    { wsid = 2957835275, title = "Mafia Deadpool" },
    { wsid = 3643597876, title = "BrenoouXL" },
    { wsid = 3865134631, title = "Sherlock (PM)" },
}

-- o wardrobe distingue estas das que a pessoa salvou: não dá para remover
for _, skin in ipairs(SERVER_SKINS) do
    skin.server = true
    skin.v2 = true
    -- a coleção do servidor não faz os jogadores baixarem, só isto
    if SERVER then resource.AddWorkshop(tostring(skin.wsid)) end
end
