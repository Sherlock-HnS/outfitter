## Dependências

Todas já estão versionadas neste repositório (`lua/includes/modules`, `lua/gurl`, `lua/autorun/**`), a pasta é o addon e não precisa de `npm`.
Elas vêm dos pacotes abaixo, do Metastruct; ao atualizar uma, copie o arquivo para o mesmo lugar e rode `python tests/run.py`.

| Pacote | Obrigatório | Para quê |
|---|---|---|
| [gurl](https://github.com/Metastruct/gurl) | Recomendado | Validação de URLs e conversão para link de download nos outfits por HTTP. Sem ele, cai no comportamento padrão. |
| [co / coext / helpers](https://github.com/Metastruct/glua_utilities.git) | Sim | Coroutines e utilitários |
| [gmod-imageutils](https://github.com/Metastruct/gmod-imageutils.git) | Sim | Imagens |
| [gmod-sqliteext](https://github.com/Metastruct/sqliteext.git) | Sim | SQLite |
| [gmod-clientchatcommand](https://github.com/Metastruct/glua_utilities.git) | Sim | Comandos de chat do cliente |
| [netext](https://github.com/Metastruct/glua_utilities.git) | Sim | `SetNetData` / `GetNetData` |

## Developers: Mount Flow

Outfitter downloads and mounts outfits from either the Steam Workshop or HTTP URLs. The below diagram shows the full flow including dependency resolution.

```mermaid
flowchart TD
    A[Player pastes workshop/gma URL or picks from the workshop browser] --> B{URL type}
    B -->|Workshop ID| F[coResolveWSDependencies]
    B -->|HTTP URL| D[MakeURLDownloadable]

    F --> G[coPlanWSDependencies<br/>calculate total size]
    G --> H{Over maxsize?}
    H -->|Yes| I[Reject outfit, now what]
    H -->|No| J[Download dependencies]

    D --> K[coFetchGMA via HTTP]

    J --> L[coFetchWS for each dependency<br/>steamworks.DownloadUGC]
    K --> M[HEAD request / size check]
    M --> N[HTTP GET full download]

    L --> O[GMABlacklist check]
    N --> O

    O --> P[GMAPlayerModels parse<br/>mdlinspect inspection]
    P --> Q[Optional: Strip Lua files]
    Q --> R[coMountWS<br/>game.MountGMA]

    R --> S[Apply outfit to player]
```

### Trava da partida (Sherlock HnS)

`SkinLoadHeld` (`cl_gate.lua`) é conferido antes de cada etapa pesada: antes de começar o download, antes de cada tentativa, depois do download (antes da cópia sem Lua), antes de montar e antes do primeiro `SetModel`. Quem para por ela devolve `ERR_MATCH`, que não fica guardado como falha, e tenta de novo quando a partida acaba.

As etapas que travam o jogo, por ordem do fluxo:

1. `gma.rebuild_nolua`: relê e regrava o addon inteiro num quadro só. A Steam fecha o arquivo quando o callback do download termina, então não dá para dividir.
2. `game.MountGMA`: monta o addon e recarrega os modelos que estavam como erro.
3. Primeiro `SetModel`: lê malha e texturas do disco.

### Planned extra features

- [ ] Documentation!
    - [ ] Hooks
    - [ ] High performance mode (allows preventing loading more outfits during gameplay)
    - [ ] How to enforce models on players instead of letting them decide
- [ ] Chat commands integration for admin mods
- [ ] Further protections to make things less crashy and less exploitable (10% done)
- [ ] Bodygroups support! (30% done)
- [ ] Automatic wearing of outfit on join (0% done)
- [ ] Hooks for servers to control various aspects of the addon (0% done)
- [ ] Player Appearance Customizer 3 (PAC3) linking to autowear outfit with PAC! (0% done)
- [ ] Blacklisting workshop addons based on title text (0% done)
- [ ] Ignoring players (0% done, you can ignore non-steamfriends)
- [ ] An external addon to make outfits lag-free in a VAC-safe way! (0% done)

### Planned bug fixes

 - [ ] Make blacklist less aggressive
 - [ ] Disable debug printing
 - [ ] Make certain outfits not lag when player dies 
 - [ ] Improve finding hands model for a model 
