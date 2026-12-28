-- Skins do servidor (SHARED): playermodels que o servidor monta pela coleção e que todos podem
-- usar. Não passam pelo Outfitter: o card escolhe o modelo nativo (cl_playermodel), o gamemode
-- aplica e todos veem na hora. Os arquivos chegam ao jogador porque a coleção os monta.
-- Para acrescentar uma, ponha o item na coleção e uma linha aqui, com o nome que o addon registra
-- em player_manager.AddValidModel.
local Tag = 'outfitter'
module(Tag, package.seeall)

SERVER_SKINS = {
    { wsid = 2662462747, title = "Reigen Arataka", model = "Reigen" },
    { wsid = 2945813057, title = "Manoel Gomes", model = "Manoel Gomes - Caneta Azul" },
    { wsid = 3494100922, title = "Kasane Teto HL1", model = "HL1 Kasane Teto" },
    { wsid = 1326571654, title = "Everson Zoio", model = "Everson Zoio Mermao" },
    { wsid = 3800454549, title = "Breuzz Robloxiano", model = "Breuzz" },
    { wsid = 3678241982, title = "Moizonn R6", model = "Moizonn" },
    { wsid = 2957835275, title = "Mafia Deadpool", model = "Deadpool Mafia" },
    { wsid = 3643597876, title = "BrenoouXL", model = "breno" },
    { wsid = 3865134631, title = "Sherlock (PM)", model = "Sherlock (PM)" },
    { wsid = 1581022941, title = "Bob Esponja", model = "Spongebob Squarepants" },
}

-- o wardrobe distingue estas das que a pessoa salvou: não dá para remover
for _, skin in ipairs(SERVER_SKINS) do skin.server = true end
