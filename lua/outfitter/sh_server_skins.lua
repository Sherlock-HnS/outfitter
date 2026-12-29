-- Skins do servidor (SHARED): playermodels que o servidor monta pela coleção e que todos podem
-- usar. Não passam pelo Outfitter: o card escolhe o modelo nativo (cl_playermodel), o gamemode
-- aplica e todos veem na hora. Os arquivos chegam ao jogador porque a coleção os monta.
-- Para acrescentar uma, ponha o item na coleção e uma linha aqui, com o nome que o addon registra
-- em player_manager.AddValidModel.
local Tag = 'outfitter'
module(Tag, package.seeall)

-- A lista está vazia. Uma linha tem este formato:
--     { wsid = 1234567890, title = "Nome no card", model = "Nome no player_manager" },
SERVER_SKINS = {}

-- o wardrobe distingue estas das que a pessoa salvou: não dá para remover
for _, skin in ipairs(SERVER_SKINS) do skin.server = true end
