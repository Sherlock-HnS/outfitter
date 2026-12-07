# Outfitter HnS

Outfitter do **Sherlock HnS**: cada jogador usa uma skin de Workshop e **todos veem a skin de todos**, igual para todo mundo.

É um fork de [Metastruct/outfitter](https://github.com/Metastruct/outfitter) (`dev`), recomeçado do código original com os recursos do Sherlock HnS portados por cima. O README original está em [README.upstream.md](README.upstream.md).

## O que muda em relação ao original

| Recurso | Como funciona |
|---|---|
| **Skins visíveis para todos** | Sem "só amigos", distância, desligar o Outfitter, lista de bloqueio ou limite de tamanho por jogador. Dependências (texturas) sempre montadas; limite único de 250 MB. O bloqueio de conteúdo +18 continua. |
| **Skin e bodygroups no payload** | O que vai ao servidor leva modelo, download, dependências, **skin e bodygroups**. Quem entra depois ou sai e volta da vista vê igual. |
| **Reaplicação do modelo** | O cliente vigia quem tem outfit (4×/s). Se o servidor trocar o modelo (início/fim de partida, respawn, morte), o outfit volta com a skin e os bodygroups certos, sem esperar o jogador reentrar na PVS. |
| **Trava durante a partida** | Troca de outfit durante a partida fica na fila e entra quando ela acaba. Skin/bodygroup do mesmo outfit usa `sherlockhns_lock_skin`. Usa `SherlockHNS.IsLive` do gamemode. |
| **Limite de troca** | Uma troca de addon a cada `outfitter_change_cooldown` s (padrão 90). Skin/bodygroup do mesmo addon e voltar ao padrão são livres. |
| **Guarda-roupa** | Dentro do menu do Sherlock HnS (`GUIOpen(parent)`): skin atual, biblioteca salva, Oficina. O editor completo do original fica em "Opções avançadas". |
| **Corpo criado por pill** | `prop_ragdoll` criado por pill ganha a roupa do dono (`outfitter.SetRagdollOwner(rag, ply)` para marcar à mão). |
| **Envio adiado** | Uma troca feita dentro do limite do servidor (14 s) é adiada, não perdida. |
| **Lista de confiança** | Sem limite nem trava: SteamIDs de `outfitter_whitelist` e a equipe de fábrica. |

Removido de propósito: execução de autorun de Workshop no servidor (`outfitter_sv_autorun_*`) e `outfit_command`, que existiam na versão anterior deste repositório.

## Integração com o gamemode

O Outfitter só **lê** o estado do gamemode; nada precisa ser chamado:

- `GetGlobalInt("sherlockhns_state")` + `SherlockHNS.IsLive(state)`: define quando há partida.
- `GetGlobalBool("sherlockhns_lock_skin")`: trava também skin/bodygroup durante a partida (padrão ligado).
- `outfitter.IsOutfitChangeBlocked(ply)` / `outfitter.IsSkinChangeBlocked(ply)`: para o menu avisar antes de abrir.
- O modelo padrão do gamemode **não pode** ser reaplicado à toa: o servidor só deve chamar `SetModel` quando o modelo muda de fato (o Outfitter reforça o modelo no cliente e reaplica quando o servidor o troca, mas um `SetModel` repetido gera atualização desnecessária).

Servidor: `outfitter_lock_system` (`auto`/`sherlock`/`pillroulette`/`none`), `outfitter_lock_outfit`, `outfitter_allow_midgame_skin`, `outfitter_change_cooldown`, `outfitter_whitelist`, `outfitter_trust_hardcoded_whitelist`.

## Instalação e publicação

O repositório já traz as dependências (`lua/includes/modules`, `lua/gurl`), então a pasta é o addon: não precisa de `npm`.

- Branch de publicação: **`main`**. O workflow [`publish-workshop.yml`](.github/workflows/publish-workshop.yml) valida o pacote em todo PR e publica no Workshop a partir da `main`.
- Variável do repositório `WORKSHOP_ID` = ID do item (a primeira vez, rode o workflow à mão marcando `create_new`).
- Segredos: `STEAM_USER`, `STEAM_PASS`, `STEAM_SHARED_SECRET`.
- Não monte este addon junto do Outfitter original (882463775): usam os mesmos arquivos e nomes de rede. O addon avisa no console se os dois estiverem ativos.

## Testes

```bash
python -m pip install lupa
python tests/syntax.py   # todo .lua compila no LuaJIT
python tests/run.py      # testes sem o GMod (payload, trava, limite de troca, fila, sincronia, ragdoll, visibilidade)
```

Os testes rodam o código real do addon com uma API do GMod simulada. **Não substituem testar no jogo.**

## Branches

| Branch | Para quê |
|---|---|
| `main` | Versão publicada do Outfitter HnS. **Ainda não existe**: crie-a a partir de `claude/kind-hypatia-hq9bn7` depois da revisão (e, se quiser, troque a branch padrão do repositório de `dev` para `main`). |
| `dev` | Espelho do `dev` do Metastruct/outfitter, para puxar novidades do original (`git merge upstream/dev`). |
| `claude/*`, `feat/*`, `fix/*` | Trabalho em andamento; entram na `main` por PR. |

## Licença e créditos

Código original: [Meta Construct](http://metastruct.net) / Python1320 e colaboradores (ver o diálogo "sobre" no jogo). O addon original é licenciado sob [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/), conforme o [README original](README.upstream.md#license). Este fork é mantido pela Sherlock HnS.
