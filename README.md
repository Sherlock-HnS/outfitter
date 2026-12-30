# Outfitter HnS

Outfitter do **Sherlock HnS**: cada jogador usa uma skin de Workshop e **todos veem a skin de todos**, igual para todo mundo.

É um fork de [Metastruct/outfitter](https://github.com/Metastruct/outfitter) (`dev`), recomeçado do código original com os recursos do Sherlock HnS portados por cima. O README original está em [README.upstream.md](README.upstream.md).

## O que muda em relação ao original

| Recurso | Como funciona |
|---|---|
| **Skins visíveis para todos** | Sem "só amigos", distância, desligar o Outfitter, lista de bloqueio ou limite de tamanho por jogador. Dependências (texturas) sempre montadas; limite único de 250 MB. O bloqueio de conteúdo +18 continua. |
| **Quem entra vê e é visto** | A primeira skin de cada conexão (a salva, que veste sozinha) é anunciada a todos mesmo com a partida no ar (`outfitter_allow_entry_skin 0` desliga). Com a trava ligada, quem já tem o modelo carregado vê na hora e os outros baixam quando a partida acabar. O cliente confere a skin de todos a cada segundo, então um aviso que chegou durante o carregamento não se perde. |
| **Pedido de sincronia** | Quem termina de carregar pede ao servidor as skins de quem já estava nele. `outfitter_status` no console mostra o que o cliente sabe da skin de cada jogador, inclusive as que estão esperando a partida acabar (`held`). |
| **Nova tentativa** | Download ou montagem da skin de outra pessoa que falha é tentado de novo em 20 s, 1 min e 3 min, e outra vez no fim de cada partida com a trava ligada. A própria skin salva também é tentada de novo se o download dela falhar na entrada. Skin bloqueada ou grande demais não repete. |
| **Skin e bodygroups no payload** | O que vai ao servidor leva modelo, download, dependências, **skin e bodygroups**. Quem entra depois ou sai e volta da vista vê igual. |
| **Reaplicação do modelo** | O cliente vigia quem tem outfit (4×/s). Se o servidor trocar o modelo (início/fim de partida, respawn, morte), o outfit volta com a skin e os bodygroups certos, sem esperar o jogador reentrar na PVS. |
| **Trava durante a partida** | Desligada por padrão no gamemode. Ligada no painel admin, com a partida no ar o cliente de quem está jogando não começa a baixar, copia, monta ou carrega do disco uma skin nova (`cl_gate.lua`), nem o servidor faz precache. A troca de outfit fica na fila e tudo entra quando a partida acaba. Um download da Steam que já estava em andamento pode terminar, mas a cópia e a montagem esperam. Skin/bodygroup do mesmo outfit usa `sherlockhns_lock_skin`. A lista de confiança passa só para a própria skin, no próprio cliente. |
| **Espectador e menu** | Quem está no menu, espectando, na fila ou morto espectando baixa a skin dos outros assim que ela chega, mesmo com a trava ligada. A troca da própria skin continua na fila. O guarda-roupa explica isso ao jogador. |
| **Fila de download** | Até 3 downloads ao mesmo tempo e uma montagem por vez. Download sem resposta da Steam vira falha em 5 min e não segura os outros. Modelos novos entram espaçados em 0,3 s. |
| **Limite de troca** | Desligado por padrão. Com `outfitter_change_cooldown` acima de 0, uma troca a cada tantos segundos; outro modelo do mesmo addon também conta. No Sherlock HnS o tempo fica no painel admin (Partida › Regras). Skin/bodygroup do mesmo modelo e voltar ao padrão são livres, mas a skin (`outfitter_skin_set`) só é reenviada aos outros a cada 3 s, sempre com a última escolhida. Admins não têm limite (testam skins denunciadas). |
| **Guarda-roupa** | Dentro do menu do Sherlock HnS (`GUIOpen(parent)`): skin atual, biblioteca salva, Oficina. O editor completo do original fica em "Opções avançadas". |
| **Skins do servidor** | Lista em `lua/outfitter/sh_server_skins.lua`, com o nome que cada addon registra em `player_manager`. O item precisa estar na coleção do servidor. Os cards, marcados como SERVIDOR, não passam pelo Outfitter: escolhem o playermodel nativo (`cl_playermodel`), que o gamemode aplica para todos. Escolher um modelo no seletor do jogo também tira a roupa do Outfitter. Hoje a lista está vazia. |
| **Tirar do guarda-roupa** | X no canto do card, botão direito no card (Usar / Remover) ou "Remover do guarda-roupa" embaixo da skin atual. |
| **Skins bloqueadas** | Admins bloqueiam um addon da Oficina para todos (`sh_blacklist.lua`): o servidor recusa, tira de quem já usa e nenhum cliente desenha ou baixa. No guarda-roupa aparece como BLOQUEADA. A listagem fica no painel admin do Sherlock HnS (Jogadores › Skins bloqueadas) e no console: `outfitter_blacklist_add <id ou link> [motivo]`, `outfitter_blacklist_remove <id>`, `outfitter_blacklist_list`. Dados em `data/outfitter_blacklist.json`. |
| **Histórico de skins** | Toda skin que o servidor aceita entra no histórico do jogador (`sh_history.lua`): addon, modelo, skin, bodygroups, quantas vezes usou, primeira e última vez. Vale com o jogador offline. A staff vê pela ficha do jogador no painel do Sherlock HnS (botão **Histórico**, com **Baixar modelo** para quem não tem a skin) e pelo console: `outfitter_skin_history <steamid64>`. No cliente: `outfitter.RequestSkinHistory(steamid64, cb)` (admin) e `outfitter.HasOutfitModel(mdl)`. Até 60 skins por jogador em `data/outfitter_skin_history/<steamid64>.json`. |
| **Prévia e teste (admin)** | `outfitter.PreviewOutfit(wsid, mdl, deps, cb)` monta a skin sem vestir; `outfitter.TryOutfit(entry)` veste sem virar a skin da próxima entrada e `outfitter.UndoTryOutfit()` volta à anterior. Usados pela aba Denúncias do painel. |
| **Corpo criado por pill** | `prop_ragdoll` criado por pill ganha a roupa do dono (`outfitter.SetRagdollOwner(rag, ply)` para marcar à mão). |
| **Envio adiado** | Uma troca feita dentro do limite do servidor (14 s) é adiada, não perdida. O cliente confere a cada 6 s se o servidor tem a skin que está na tela dele e reenvia se não tiver (até 5 vezes). |
| **Lista de confiança** | Sem limite nem trava: SteamIDs de `outfitter_whitelist` e a equipe de fábrica. |

Removido de propósito: execução de autorun de Workshop no servidor (`outfitter_sv_autorun_*`) e `outfit_command`, que existiam na versão anterior deste repositório.

## Integração com o gamemode

O Outfitter só **lê** o estado do gamemode; nada precisa ser chamado:

- `GetGlobalInt("sherlockhns_state")` + `SherlockHNS.IsLive(state)`: define quando há partida.
- `GetGlobalBool("sherlockhns_lock_skin")`: trava também skin/bodygroup durante a partida (o gamemode publica desligado).
- `outfitter.IsOutfitChangeBlocked(ply)` / `outfitter.IsSkinChangeBlocked(ply)`: para o menu avisar antes de abrir.
- O modelo padrão do gamemode **não pode** ser reaplicado à toa: o servidor só deve chamar `SetModel` quando o modelo muda de fato (o Outfitter reforça o modelo no cliente e reaplica quando o servidor o troca, mas um `SetModel` repetido gera atualização desnecessária).

Servidor: `outfitter_lock_outfit` (só vale enquanto o gamemode não publica a opção `sherlockhns_lock_outfit` do painel admin), `outfitter_allow_midgame_skin`, `outfitter_allow_entry_skin`, `outfitter_change_cooldown`, `outfitter_whitelist`, `outfitter_trust_hardcoded_whitelist`, `outfitter_allow_nsfw` (padrão 0: skin +18 bloqueada para todos, e a opção "Permitir NSFW" some do menu do cliente; 1 devolve a escolha a cada jogador).

## Instalação e publicação

O repositório já traz as dependências (`lua/includes/modules`, `lua/gurl`), então a pasta é o addon: não precisa de `npm`.

- Branch de publicação: **`dev`** (a padrão). O workflow [`publish-workshop.yml`](.github/workflows/publish-workshop.yml) valida o pacote em todo PR e publica no Workshop a partir da `dev`.
- Variável do repositório `WORKSHOP_ID` = ID do item (a primeira vez, rode o workflow à mão marcando `create_new`).
- Segredos: `STEAM_USER`, `STEAM_PASS`, `STEAM_SHARED_SECRET`.
- Não monte este addon junto do Outfitter original (882463775): usam os mesmos arquivos e nomes de rede. O addon avisa no console se os dois estiverem ativos.

## Testes

```bash
python -m pip install lupa
python tests/syntax.py   # todo .lua compila no LuaJIT
python tests/bench_gc.py # custo da coleta de lixo na cópia do addon (só Lua, sem disco)
python tests/run.py      # testes sem o GMod (payload, trava, download na partida, limite de troca, fila, sincronia, ragdoll, visibilidade, histórico)
```

Os testes rodam o código real do addon com uma API do GMod simulada. **Não substituem testar no jogo.**

## Branches

| Branch | Para quê |
|---|---|
| `dev` | Versão publicada do Outfitter HnS (padrão). Para puxar novidades do original: `git merge upstream/dev` (remoto `https://github.com/Metastruct/outfitter`). |
| `claude/*`, `feat/*`, `fix/*` | Trabalho em andamento; entram na `dev` por PR. |

## Licença e créditos

Código original: [Meta Construct](http://metastruct.net) / Python1320 e colaboradores (ver o diálogo "sobre" no jogo). O addon original é licenciado sob [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/), conforme o [README original](README.upstream.md#license). Este fork é mantido pela Sherlock HnS.
