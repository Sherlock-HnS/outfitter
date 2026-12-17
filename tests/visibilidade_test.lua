-- Skins visíveis para todos, igualmente (Sherlock HnS): não existe mais
-- opção por jogador para desligar o Outfitter, ver só amigos, filtrar por
-- distância, bloquear outfit/título ou mudar o limite de tamanho.
-- FILES é preenchido pelo runner com o código-fonte.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error('FALHOU: ' .. what, 2) end
end

-- qualquer API do GMod que o arquivo use vira um objeto "faz nada"
local magic, uses = nil, 0
local function use()
    uses = uses + 1
    if uses > 200000 then error('laço com API falsa', 3) end
    return magic
end
magic = setmetatable({}, {
    __index = use,
    __call = use,
    __concat = function() return '' end,
})

local convars = {}
-- convar falsa com valores reais (string vazia, zero, falso)
local fakecvar = setmetatable({
    GetString = function() return '' end,
    GetInt = function() return 0 end,
    GetFloat = function() return 0 end,
    GetBool = function() return false end,
}, { __index = function() return function() end end })
local env = setmetatable({}, { __index = function(_, k)
    local v = rawget(_G, k)
    if v ~= nil then return v end
    return magic
end })
env._G = env
env.CreateClientConVar = function(name) convars[name] = true return fakecvar end
env.CreateConVar = function(name) convars[name] = true return fakecvar end
env.GetConVar = function() return fakecvar end
env.module = function() end
env.require = function() end
env.IsValid = function() return false end
env.AllowNSFW = function() return false end
env.file = { Read = function() return 'skin feia' end, Write = function() end, Exists = function() return false end }

local function run(path)
    local f = FILES[path]
    setfenv(f, env)
    uses = 0
    f()
end

run('lua/outfitter/sh.lua')
run('lua/outfitter/cl_util.lua')
env.AllowNSFW = function() return false end -- o filtro da Steam não existe no teste

for _, name in ipairs { 'outfitter_enabled', 'outfitter_friendsonly', 'outfitter_distance',
    'outfitter_distance_mode', 'outfitter_maxsize', 'outfitter_sv_distance', 'outfitter_allow_dependencies' } do
    check(not convars[name], 'opção removida: ' .. name)
end

check(env.IsEnabled() == true, 'Outfitter sempre ligado')
check(env.IsFriendly({}) == true, 'todos contam como amigos')
check(env.VisibleFilter({}, {}) == false, 'sem filtro de distância')
check(env.ShouldMountChildren() == true, 'dependências sempre montadas')
check(env.OutfitMaxSize() == 250 * 1000 * 1000, 'limite único de 250 MB')
check(#env.GetTitleBlocklist() == 0, 'sem lista pessoal de títulos')
check(env.IsTitleBlocked('skin feia', nil, '1') == false, 'título comum não é bloqueado')
check(env.IsTitleBlocked('skin NSFW', nil, '1'), 'conteúdo +18 continua bloqueado (regra do servidor)')
check(env.IsTitleBlocked('skin', { 'nudity' }, '1'), 'classificação +18 continua bloqueada')

-- api.lua: bloquear outfit de alguém não existe mais
env.CLIENT, env.SERVER = false, true
env._M = {}
run('lua/outfitter/api.lua')
local api = env._M.api
api.block('models/x.mdl')
check(api.is_blocked('models/x.mdl') == false, 'Block Outfit não esconde a skin')
check(next(api.get_blocklist()) == nil, 'lista de bloqueio sempre vazia')

-- net.lua: nenhum filtro por jogador antes de baixar a skin do outro
local net_src = FILES_TEXT and FILES_TEXT['lua/outfitter/net.lua'] or ''
check(not net_src:find('VisibleFilter', 1, true), 'net.lua sem filtro de distância')
check(not net_src:find('IsFriendly', 1, true), 'net.lua sem filtro de amigos')
check(not net_src:find('IsEnabled', 1, true), 'net.lua sem desligar o Outfitter')

-- tela de configurações sem as opções de esconder
local gui_src = FILES_TEXT and FILES_TEXT['lua/outfitter/gui.lua'] or ''
for _, cv in ipairs { '_enabled"', '_friendsonly"', '_distance"', '_distance_mode"', '_allow_dependencies"',
    '_maxsize"' } do
    check(not gui_src:find('Tag .. "' .. cv, 1, true), 'gui sem ' .. cv)
end
check(not gui_src:find('outfitter_maxsize', 1, true), 'gui não aumenta limite só para si')
check(not gui_src:find('CreateBlocklistPage', 1, true), 'gui sem aba de lista de bloqueio')

-- conteúdo +18 desligado pelo servidor (outfitter_allow_nsfw 0) mesmo com o `nsfw` do cliente ligado
do
    local ligado = setmetatable({ GetBool = function() return true end }, { __index = fakecvar })
    local sv_val = false
    env.CreateClientConVar = function() return ligado end
    env.CreateConVar = function() return fakecvar end
    env.GetConVar = function(name)
        if name == 'outfitter_allow_nsfw' then
            return setmetatable({ GetBool = function() return sv_val end }, { __index = fakecvar })
        end
        return fakecvar
    end
    run('lua/outfitter/cl_util.lua')
    env.IsSteamFilteringChat = function() return false end
    check(env.AllowNSFW() == false, 'servidor com outfitter_allow_nsfw 0 bloqueia +18 para todos')
    check(env.IsTitleBlocked('skin NSFW', nil, '1'), 'título +18 bloqueado com o servidor em 0')
    sv_val = true
    check(env.AllowNSFW() == true, 'servidor em 1 devolve a escolha ao cliente')
    env.GetConVar = function() return nil end
    check(env.AllowNSFW() == false, 'sem a convar do servidor, +18 fica bloqueado')
end

local result = 'OK ' .. checks .. ' verificacoes'
io.write(result, '\n')
return result
